# SPDX-License-Identifier: GPL-3.0-or-later
"""Compare the component manifests, baked assemblies and flight data.

Run --measure after node tools/bake.mjs (exteriors plus pilot cockpits).
Without a bake, --check verifies the recorded measurements and report
against today's roster, physical data, and machine-checked tank fits.
"""
from collections import Counter
import argparse
import csv
import hashlib
import json
from pathlib import Path
import struct

import fuel_tanks as fuel
import equipment_mounts

ROOT = Path(__file__).resolve().parents[1]
MEASUREMENTS = ROOT / "data/validation/airframe-components.json"
REPORT = ROOT / "docs/airframe-baseline.md"


def read(path):
    return json.loads(path.read_text("utf8"))


def inputs(key, spec, fits):
    geometry = [spec["plan"], read(ROOT/f"data/gear/{key}.json"), fits,
                read(ROOT/"data/installation-mounts.json")[key], equipment_mounts.drive_map(key,spec),
                read(ROOT/"data/tank-plans.json")["aircraft"][key]]
    return hashlib.sha256(json.dumps(geometry, sort_keys=True).encode()).hexdigest()[:16]


def roster(root=ROOT):
    records = {}
    for path in sorted((root/"native/components/known/aircraft").glob("*.json")):
        row = read(path)
        key = row["id"]
        if key != path.stem or row["kind"] != "aircraft" or row["seat"] not in ("pilot", "ai"):
            raise ValueError(f"{path}: inconsistent aircraft component")
        files = {f["path"] for f in row["files"] if not f.get("development") and not f.get("optional")}
        if row["roles"]["exterior"] not in files or not (root/f"data/fdm/aircraft/{key}/{key}.xml").is_file():
            raise ValueError(f"{key}: missing exterior role or flight model")
        if row["seat"] == "pilot" and row["roles"].get("cockpit") not in files:
            raise ValueError(f"{key}: pilot without a required cockpit")
        records[key] = row
    if not records or records.keys() != {p.stem for p in (root/"data/shells").glob("*.json")}:
        raise ValueError("reconcile the component inventory with the physical shells")
    return records


def mesh(folder, key):
    document = read(folder/(key+".json"))
    size = (folder/(key+".bin")).stat().st_size
    if document["key"] != key or not size:
        raise ValueError(f"{key}: missing mesh data")
    for node in document["nodes"]:
        if "mesh" in node:
            vo, nv, io, ni = node["mesh"]
            if min(vo, io) < 0 or min(ni, nv) < 3 or ni % 3 or max(vo+44*nv, io+4*ni) > size:
                raise ValueError(f"{key}: invalid mesh range")
    return document["nodes"]


def expected_bays(spec, layout):
    seam = spec["plan"]["ribs"][spec["plan"]["division"]][0]
    groups = Counter()
    if layout["panels"]:
        distinct={(panel["part"],panel["circuit"],panel["bay"],panel["style"]) for panel in layout["panels"]}
        for part,circuit,_,_ in distinct:
            for side in (0,1):
                tank=3 if circuit==2 else side+1
                groups[(part-1+side,f"tank{tank} bay"+(" outer" if part>4 else ""))]+=1
        return groups
    for name in ("wing", "root"):
        for bay in layout[name]:
            a, b = bay["inner_m"], bay["outer_m"]
            for side in range(2):
                tank = 3 if name == "root" else side+1
                if min(seam, b)-a >= .01:
                    groups[(3+side, f"tank{tank} bay")] += 1
                if b-max(a, seam) >= .01:
                    groups[(5+side, f"tank{tank} bay outer")] += 1
    return groups


def verify_wings(key,nodes,stream,panels):
    """The port side reverses winding, not its mass or chord position."""
    expected={}
    wing,root=0,0
    for p in panels:
        for direction in (-1,1):
            part=p["part"]-int(direction<0)
            circuit=3 if p["circuit"]==2 else 1 if direction<0 else 2
            slot=root if circuit==3 else wing
            expected[(part,circuit,slot)]=(p,direction)
            if circuit==3:root+=1
        if p["circuit"]==0:wing+=1
    for node in nodes:
        if not node["name"].startswith("wing wall "):continue
        anchor=nodes[node["parent"]]
        idx=int(node["name"].split()[-1])
        item=(node["part"],int(anchor["name"][4]),idx)
        if item not in expected or not node["props"].get("inside_part"):
            raise ValueError(f"{key}: unexpected wing wall {item}")
        p,side=expected.pop(item)
        if p["style"] in ("flap","fixed"):
            expected_parent="flap" if p["style"]=="flap" else "fixed wing tank"
            if nodes[anchor["parent"]]["name"]!=expected_parent:
                raise ValueError(f"{key}: unsupported wing accessory {idx}")
        m=node["absolute"]
        start,count,offset,size=node["mesh"]
        if abs(m[11]-p["center"][2])>.00003 or count!=len(p["points"]):
            raise ValueError(f"{key}: baffle datum {item}")
        stream.seek(start)
        for v,q in zip(struct.iter_unpack("<3f32x",stream.read(count*44)),p["points"]):
            placed=[m[9+k]+sum(m[3*j+k]*v[j] for j in range(3)) for k in range(3)]
            if max(abs(a-b) for a,b in zip(placed,(q[0]*side,*q[1:])))>.00003:
                raise ValueError(f"{key}: wrong wing-panel vertex {item}")
        stream.seek(offset)
        indices=list(struct.iter_unpack("<3I",stream.read(size*4)))
        if indices!=[(i,j,k) if side>0 else (i,k,j) for i,j,k in p["faces"]]:
            raise ValueError(f"{key}: incorrect wing winding {item}")
    if expected:raise ValueError(f"{key}: incomplete wing walls {list(expected)[:3]}")
    return wing*2+root


def verify_chambers(key, nodes, stream, chambers):
    """Match every vertex, triangle, slope origin and structural carrier.

    A matching count alone would miss old geometry or a box in place of a
    saddle. The Godot shader needs each chamber's own longitudinal datum.
    """
    if not chambers or len(nodes) != len(chambers):
        raise ValueError(f"{key}: {len(nodes)} body meshes for {len(chambers)} closed chambers")
    labels = {node["name"]: node for node in nodes}
    for i, c in enumerate(chambers):
        name = f"fuel wall {i}"
        node = labels.get(name)
        if node is None or node["part"] != c["part"] or not node["props"].get("inside_part"):
            raise ValueError(f"{key} {c['name']}: missing tank or wrong support")
        offset, count, start, size = node["mesh"]
        m = node["absolute"]
        if abs(m[11]-c["center"][2]) > .00002:
            raise ValueError(f"{key} {c['name']}: liquid reference frame")
        stream.seek(offset)
        verts = list(struct.iter_unpack("<3f32x", stream.read(count*44)))
        if len(verts) != len(c["points"]):
            raise ValueError(f"{key} {c['name']}: number of wall vertices")
        for p, q in zip(verts, c["points"]):
            if any(abs(m[9+k]+sum(m[3*j+k]*p[j] for j in range(3))-q[k]) > .00002 for k in range(3)):
                raise ValueError(f"{key} {c['name']}: baked vertex differs from physical wall")
        stream.seek(start)
        triangles = list(struct.iter_unpack("<3I", stream.read(size*4)))
        if triangles != list(map(tuple, c["faces"])):
            raise ValueError(f"{key} {c['name']}: shape connectivity differs")


def verify_hardware(key, nodes, stream, fits):
    """Require real housings as well as four anchored, load-bearing feet.

    Transform vertices through the complete rest hierarchy, including
    translated nacelles and radar units carried by moving inlet cones.
    An empty tag, a set of bolts on its own, or an adjacent unit on the
    other side of the aeroplane cannot pass as the missing component.
    """
    mounts = read(ROOT/"data/installation-mounts.json")[key]
    children = [[] for _ in nodes]
    for i, node in enumerate(nodes):
        if node["parent"]>=0:
            children[node["parent"]].append(i)
    for tag,part,center,half in fits:
        select = [i for i,n in enumerate(nodes) if n["name"]==tag and n["part"]==part]
        if len(select)!=1:
            raise ValueError(f"{key}: {len(select)} {tag} assemblies on carrier {part}")
        index = select[0]
        rails = [i for i in children[index] if nodes[i]["name"]=="installation rails"]
        if len(rails)!=1 or not any("mesh" in nodes[i] for i in children[rails[0]]):
            raise ValueError(f"{key} {tag}: no visible attachment")
        hardware = mounts[tag]
        def support(label,position=None):
            matches=[nodes[i] for i in children[rails[0]] if nodes[i]["name"]==label]
            if len(matches)!=1 or matches[0]["part"]!=part:
                raise ValueError(f"{key} {tag}: missing {label}")
            point=matches[0]["absolute"][9:]
            if position and max(abs(a-b) for a,b in zip(point,position))>.00003:
                raise ValueError(f"{key} {tag}: displaced {label}")
            return point
        for number, at in enumerate(hardware["feet"]):
            support(f"installation foot {number}",at)
            if "sockets" in hardware:support(f"sump socket {number}",hardware["sockets"][number])
            else:support(f"case seat {number}")
        if "sockets" in hardware:support("outlet union",hardware["union"])
        pending = [i for i in children[index] if i not in rails]
        points, near = 0, 0
        while pending:
            current = pending.pop()
            node = nodes[current]
            pending.extend(children[current])
            if "mesh" not in node:
                continue
            if node["part"]!=part or not node["props"].get("inside_part"):
                raise ValueError(f"{key} {tag}: wrong housing carrier or exterior geometry")
            offset, count, _, _ = node["mesh"]
            m = node["absolute"]
            stream.seek(offset)
            for v in struct.iter_unpack("<3f32x",stream.read(count*44)):
                p = [m[9+k]+sum(m[3*j+k]*v[j] for j in range(3)) for k in range(3)]
                points += 1
                near += all(abs(x-c)<=h+.004 for x,c,h in zip(p,center,half))
        if points < 12 or not near or near*2 < points:
            raise ValueError(f"{key} {tag}: {near}/{points} vertices within the installed housing")
    if len(fits)!=len(mounts):
        raise ValueError(f"{key}: stale equipment support table")
    return sum(len(row["feet"]) for row in mounts.values())


def measure(key, pilot, spec, entry, fits, folder):
    from tank_bays import swept_edges
    nodes = mesh(folder, key)
    layout = fuel.layout(key, spec, entry)
    # The same circuit can occur on the keel, aft body and both wing roots.
    # Compare every carrier, wall and pickup, including trim surfaces.
    def point(part, xyz):
        return part, tuple(round(x, 4) for x in xyz)

    bays = expected_bays(spec, layout)
    pumps = Counter((f"tank{i+1}", point(p[0], p[1])) for i, p in enumerate(layout["pumps"]) if p)
    labels = set()
    bladders = []
    children = Counter(n["parent"] for n in nodes if "mesh" in n)
    triangles = [0, 0]
    for i, node in enumerate(nodes):
        tag, part = node["name"], node["part"]
        labels.add((tag, part))
        if tag in ("tank1", "tank2", "tank3"):
            pumps[(tag, point(part, node["absolute"][9:]))] -= 1
            if not children[i]:
                raise ValueError(f"{key}: empty pump {tag}")
        if tag.startswith(("tank1 bay", "tank2 bay", "tank3 bay")) and part in range(3, 7):
            bays[(part, tag)] -= 1
            if not children[i]:
                raise ValueError(f"{key}: empty wing bay {tag}")
        if "mesh" not in node:
            continue
        triangles[int(bool(node["props"].get("inside_part")))] += node["mesh"][3]//3
        if part not in (3, 4, 5, 6) and nodes[node["parent"]]["name"] == "tank3 bay":
            bladders.append(node)
    with (folder/(key+".bin")).open("rb") as stream:
        verify_chambers(key, bladders, stream, layout["chambers"])
        panels=verify_wings(key,nodes,stream,layout["panels"])
        pads = verify_hardware(key,nodes,stream,fits)
    for kind, counter in (("wing bays", bays), ("pumps", pumps)):
        if any(counter.values()):
            raise ValueError(f"{key}: {kind} differ from physics: {+counter} / {-counter}")
    cockpit = 0
    if pilot:
        cockpit = sum(n["mesh"][3]//3 for n in mesh(folder, key+".pit") if "mesh" in n)
    if min(triangles) <= 0 or (pilot and not cockpit):
        raise ValueError(f"{key}: empty exterior, internal assembly or pilot cockpit")
    # Evidence of separate moving geometry. Tests in native/tests/movement.gd
    # subsequently exercise the joints with real servo and engine states.
    features = Counter(n["name"] for n in nodes)
    actuators = ["aileron","flap","leading edge","roll spoiler","stabilator",
                 "rudder","airbrake","canard","dorsal brake","sweep hinge"]
    # The NK-12 has two contra-rotating propellers on one engine.
    # An exhaust may be attached to the aft fuselage (stacked Avons).
    # In that case use its shaft binding rather than its skin carrier.
    propulsors = Counter(n["props"].get("engine",n["part"]-(7 if n["part"]<16 else 14))
                         for n in nodes if n["name"] in
                         ("jet pipe","mixed exhaust","bypass and exhaust","propeller"))
    if set(propulsors)!=set(range(spec["engine_count"])) or any(
            count!=(2 if key=="An-22" else 1) for count in propulsors.values()):
        raise ValueError(f"{key}: propulsors per shaft {propulsors}")
    engines=len(propulsors)
    return dict(exterior=triangles[0], inside=triangles[1], cockpit=cockpit, pads=pads, panels=panels,
                surfaces={n:features[n] for n in actuators if features[n]}, engines=engines,
                leading=swept_edges(ROOT, folder, key, spec, nodes), inputs=inputs(key, spec, fits),
                legs=sorted(part for label, part in labels if label == "gear swing"),
                missing=sorted(tag for tag, part, *_ in fits if (tag, part) not in labels),
                tanks=fuel.fingerprint(entry))


def report(roster_, fleet, fits, tanks, measured):
    data = ROOT/"data"
    limits = read(data/"skin-limits.json")
    inlet = read(data/"traits/inlet_sections.json")
    checked = read(data/"validation/tank-fit.json")
    if measured.keys() != roster_.keys():
        raise ValueError("aircraft measurements do not match the inventory")
    with (data/"traits/avionics.csv").open(encoding="utf8") as source:
        pages = {r["aircraft"]: r["kind"] for r in csv.DictReader(source) if r["item"] == "display_pages"}
    pilots = sum(row["seat"] == "pilot" for row in roster_.values())
    lines = ["# 机队内外模型与系统差距表", "",
             f"按组件清单统计，{pilots} 型可驾驶，{len(roster_)-pilots} 型 AI。米格‑29A 排在首行供比较。"
             "角色按驾驶席权限区分。表中为本地开发模型的测量值，试玩包与实拍验收另记。", "",
             "## 外形、活动件与座舱", "",
             "面数取离线烘焙的原始三角面，内构按内部标记分组，外模列含其余表面与挂架。"
             "面数只说明绘制规模。支柱按部件编号核对。蒙皮列只表示有无检查限额，进气列取已有截面记录。"
             "收放、带载、外形误差和气动仍须逐型复验。", "",
             "| 机型 | 席位 | 外模面 | 内构面 | 驾驶舱面 | 支柱 | 蒙皮限额 | 进气截面 | 仪表页面依据 |",
             "| --- | --- | ---: | ---: | ---: | ---: | --- | --- | --- |"]
    fuel_lines = ["", "## 内部设备、支承与燃油", "",
                  "分舱按机身及配平箱、单翼湿舱、单侧中央翼段的实际闭合容积数列出。翼内隔板划出的空间各有液面，仍可属于同一只油箱。B-52H 含两只固定翼下箱，闪电含随襟翼移动的部分。已查油泵安装点、箱壁逐顶点位置、面片连接和承载部件。"
                  "设备列为安装表中能按实物、位置、支承和四个安装脚匹配的数量。"
                  "装机质量已含在支承件内，估计的单件质量仅用于损伤和安装强度计算。", "",
                  "登记内油与可用上限均为 kg，几何容积为 L。按每箱容积和质量份额计算上限，按供油顺序核算满油至空油的纵向重心行程。"
                  "容积不够的机型仍须复查资料、外形和设备占位。", "",
                  "前缘间距取同展向范围内，油箱前壁与活动面 33 个偏角的包络相距的最小弦长百分比。没有重叠展向或没有活动前缘时留空。", "",
                  "| 机型 | 闭合箱体 / 翼 / 中央翼 | 设备 | 前缘间距 | 登记内油 | 几何容积 | 可用上限 | 纵向行程 mm | 安装脚 |",
                  "| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |"]
    equipment = ["", "## 设备和活动件", "",
                 "动力列逐台核对排气通道或螺旋桨。发电机按装机传动关系计数，写在同一括号中的发动机可以给同一台机组供能。"
                 "数字是模拟器动力单元的次序，从 1 起。引气驱动、共轴双发电机和一对发动机共用一个发电机的情况见"
                 "[传动表](../data/equipment-drives.json)。活动面计数指可单独动作的节点，不衡量飞行性能。", "",
                 "| 机型 | 动力 | 发电机动力源 | 蓄电池 | 液压支路 | 活动面 |",
                 "| --- | ---: | --- | ---: | ---: | ---: |"]
    for key in sorted(roster_, key=lambda k: (k != "MiG-29A", roster_[k]["seat"] != "pilot", k)):
        spec, m = fleet[key], measured[key]
        pilot = roster_[key]["seat"] == "pilot"
        if not spec["engines"] or (pilot and not spec.get("player")) or pilot != bool(m["cockpit"]):
            raise ValueError(f"{key}: flight profile or cockpit mismatch")
        legs = len(read(data/f"gear/{key}.json")["legs"])
        if m["legs"] != [13, 14, 15]+list(range(35, 35+legs-3)):
            raise ValueError(f"{key}: gear carriers differ from the flight model")
        duct = "偏窄" if key in inlet["short"] else "已量" if key in inlet["sections"] else "未列"
        page = {"fitted": "拟合", "shared": "共用", "published": "公开", "photo": "实拍"}.get(pages.get(key), "待核")
        lines.append(f"| {key} | {'可飞' if pilot else 'AI'} | {m['exterior']} | {m['inside']} | {m['cockpit'] or '—'} "
                     f"| {legs} | {'有' if key in limits else '缺'} | {duct} | {page if pilot else '—'} |")
        layout = fuel.layout(key, spec, tanks[key])
        if m["inputs"] != inputs(key, spec, fits[key]):
            raise ValueError(f"{key}: remeasure after a change to ribs, gear or equipment")
        if m["tanks"] != fuel.fingerprint(tanks[key]) or m["tanks"] != checked[key]["tanks"]:
            raise ValueError(f"{key}: stale tank geometry")
        gap = fuel.hinge_gap(m["leading"], layout["wing"]+layout["root"])
        if gap is not None and gap < 0.:
            raise ValueError(f"{key}: tank enters the leading edge by {-gap:.2%} chord")
        clearance = "—" if gap is None else f"{gap:.2%}"
        if spec["fuel_capacity_kg"] != fuel.usable_kg(spec, layout):
            raise ValueError(f"{key}: regenerate the flight model")
        count = len(fits[key])
        required = ["battery", "power", "hydraulic1", "hydraulic2"]
        drives = equipment_mounts.drive_map(key,spec)
        installed = {row[0] for row in fits[key]}
        absent = (set(required)|set(drives))-installed
        if absent or m["missing"] or m["pads"]!=count*4:
            raise ValueError(f"{key}: missing installations {absent} or unverified feet")
        if m["engines"]!=spec["engine_count"] or not m["surfaces"]:
            raise ValueError(f"{key}: check powerplants and control surfaces")
        sources = " ".join("("+"/".join(str(i+1) for i in src)+")" for src,_ in drives.values())
        batteries = sum(tag.startswith("battery") for tag in installed)
        hydraulics = sum(tag.startswith("hydraulic") for tag in installed)
        equipment.append(f"| {key} | {m['engines']} | {sources} | {batteries} | {hydraulics} | {sum(m['surfaces'].values())} |")
        if m["panels"]!=2*len(layout["panels"]):
            raise ValueError(f"{key}: remeasure the actual wing diaphragms")
        bays = " / ".join(map(str,[len(layout["chambers"]),
                        sum(p["circuit"]==0 for p in layout["panels"]),
                        sum(p["circuit"]==2 for p in layout["panels"])]))
        fuel_lines.append(f"| {key} | {bays} | {count-len(m['missing'])}/{count} | {clearance} | {fuel.rated_kg(spec):g} "
                          f"| {sum(layout['volume'])*1000:.1f} | {spec['fuel_capacity_kg']:.3f} "
                          f"| {1000*fuel.travel(spec, layout):.1f} | {m['pads']} |")
    return "\n".join(lines+fuel_lines+equipment+["", "数据取自 [组件清单](../native/components/known/aircraft/)、"
        "[装机表](../data/installations.json)、[油箱](../data/fuel-tanks.json)与[逐型资料](../data/traits/)。"
        "重新烘焙外模与玩家座舱后执行 `python tools/airframe_baseline.py --measure`，"
        "用 `python tools/airframe_baseline.py --check` 核对记录。", ""])


def run(measure_models=False):
    rows = roster()
    fleet = read(ROOT/"data/fleet.json")
    fits = read(ROOT/"data/installations.json")
    tanks = fuel.table()
    if measure_models:
        measured = {k: measure(k, r["seat"] == "pilot", fleet[k], tanks[k],
                               fits[k], ROOT/"local/bake") for k, r in rows.items()}
    else:
        measured = read(MEASUREMENTS)
    text = report(rows, fleet, fits, tanks, measured)
    if measure_models:
        MEASUREMENTS.write_text(json.dumps(measured, indent=2)+"\n", encoding="utf8", newline="\n")
        REPORT.write_text(text, encoding="utf8", newline="\n")
    elif REPORT.read_text("utf8") != text:
        raise ValueError("stale airframe report, remeasure the fleet")
    return len(rows)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--measure", action="store_true")
    mode.add_argument("--check", action="store_true")
    print(run(parser.parse_args().measure), "aircraft")
