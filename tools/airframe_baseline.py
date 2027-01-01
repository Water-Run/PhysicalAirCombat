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

ROOT = Path(__file__).resolve().parents[1]
MEASUREMENTS = ROOT / "data/validation/airframe-components.json"
REPORT = ROOT / "docs/airframe-baseline.md"


def read(path):
    return json.loads(path.read_text("utf8"))


def inputs(key, spec, fits):
    geometry = [spec["plan"], read(ROOT/f"data/gear/{key}.json"), fits]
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


def body_bounds(node, stream):
    """Recover the volume represented by a rounded bladder mesh. Its wall
    is inset by 4 mm on each side in tools/modeler/fuel_cells.ts.
    """
    start, count, _, _ = node["mesh"]
    stream.seek(start)
    m = node["absolute"]
    axes = zip(*struct.iter_unpack("<3f32x", stream.read(count*44)))
    half = [max(abs(min(axis)), abs(max(axis))) for axis in axes]
    return tuple(round(.004+sum(abs(m[3*j+i])*half[j] for j in range(3)), 4) for i in range(3))


def measure(key, pilot, spec, entry, fits, folder):
    from tank_bays import swept_edges
    nodes = mesh(folder, key)
    layout = fuel.layout(key, spec, entry)
    # The same circuit can occur on the keel, aft body and both wing roots.
    # Compare actual carriers and positions, not just the number of boxes.
    def point(part, xyz):
        return part, tuple(round(x, 4) for x in xyz)

    cells = Counter((point(part, c), tuple(round(v, 4) for v in h)) for part, c, h, _ in layout["cells"])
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
        if part in (0, 1, 2) and nodes[node["parent"]]["name"] == "tank3 bay":
            bladders.append(node)
    with (folder/(key+".bin")).open("rb") as stream:
        for node in bladders:
            cells[(point(node["part"], node["absolute"][9:]), body_bounds(node, stream))] -= 1
    for kind, counter in (("body cells", cells), ("wing bays", bays), ("pumps", pumps)):
        if any(counter.values()):
            raise ValueError(f"{key}: {kind} differ from physics: {+counter} / {-counter}")
    cockpit = 0
    if pilot:
        cockpit = sum(n["mesh"][3]//3 for n in mesh(folder, key+".pit") if "mesh" in n)
    if min(triangles) <= 0 or (pilot and not cockpit):
        raise ValueError(f"{key}: empty exterior, internal assembly or pilot cockpit")
    return dict(exterior=triangles[0], inside=triangles[1], cockpit=cockpit,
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
                  "分舱按机身格数、单侧翼箱段数、单侧中央翼段数列出。已查油泵安装点、机身格中心及半尺寸和翼段归属。"
                  "设备列为安装表中能按标签和支承匹配的数量。未匹配也可能是命名差异。"
                  "设备质量归在支承件内，单件质量和安装强度仍需标定。", "",
                  "登记内油与可用上限均为 kg，几何容积为 L。按每箱容积和质量份额计算上限，按供油顺序核算满油至空油的纵向重心行程。"
                  "容积不够的机型仍须复查资料、外形和设备占位。", "",
                  "前缘间距取同展向范围内，油箱前壁与活动面 33 个偏角的包络相距的最小弦长百分比。没有重叠展向或没有活动前缘时留空。", "",
                  "| 机型 | 机身 / 翼 / 中央翼 | 设备 | 前缘间距 | 登记内油 | 几何容积 | 可用上限 | 纵向行程 mm | 未匹配设备 |",
                  "| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |"]
    equipment = ["", "## 系统有读数但没有独立安装点的项目", "",
                 "按现有电源、液压和发动机回路反查装机表。每台发动机按现有程序检查对应的发电机，"
                 "两条液压回路分开查。空缺表示无法逐件核对支承或位置，实际设备数量还需逐型查证。"
                 "例如只登记了油泵的机型，即使上表设备全部匹配，仍会在这里列出缺项。", "",
                 "| 机型 | 未登记的安装点 |", "| --- | --- |"]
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
        required += [f"generator{i+1}" for i in range(len(spec["engines"]))]
        absent = sorted(set(required)-{row[0] for row in fits[key]})
        if absent:
            equipment.append(f"| {key} | {', '.join(absent)} |")
        bays = " / ".join(str(len(layout[part])) for part in ("cells", "wing", "root"))
        fuel_lines.append(f"| {key} | {bays} | {count-len(m['missing'])}/{count} | {clearance} | {fuel.rated_kg(spec):g} "
                          f"| {sum(layout['volume'])*1000:.1f} | {spec['fuel_capacity_kg']:.3f} "
                          f"| {1000*fuel.travel(spec, layout):.1f} | {', '.join(m['missing']) or '—'} |")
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
