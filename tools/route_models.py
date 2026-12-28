# SPDX-License-Identifier: GPL-3.0-or-later
"""Inventory the next six models without changing the shared aircraft registry.

The optional --bake mode checks that this invocation produced each requested
mesh. A successful exporter exit or a leftover file is insufficient. The
native scene probe and flight checks are separate.
"""
import argparse
import json
from pathlib import Path
import re
import subprocess
import sys
import xml.etree.ElementTree as ET

import numpy as np

ROOT=Path(__file__).resolve().parents[1]
ROUTES=json.loads(Path(__file__).with_name("route_models.json").read_text("utf8"))
MODELS={r["id"]:r for r in ROUTES}


def mesh(archive,key):
    """Measure the neutral export in right/up/aft metres, before deformation."""
    meta=archive/(key+".json")
    raw=archive/(key+".bin")
    if not meta.exists() and not raw.exists():
        return None
    if not meta.is_file() or not raw.is_file():
        raise ValueError(f"{key} export has only one of its binary and metadata pair")
    doc=json.loads(meta.read_text("utf8"))
    if doc.get("key")!=key or doc.get("format")!=1:
        raise ValueError(f"{key} has mismatched export identity")
    payload=raw.read_bytes()
    low=np.full(3,np.inf)
    high=-low
    meshes=0
    vertices=0
    for node in doc["nodes"]:
        if "mesh" not in node:continue
        start,count,offset,length=node["mesh"]
        if not all(isinstance(v,int) and v>=0 for v in node["mesh"]) or count<3 or length<3 or length%3:
            raise ValueError(f"Invalid triangle layout in {key}")
        points=np.frombuffer(payload,dtype="<f4",count=count*11,offset=start).reshape(count,11)
        indices=np.frombuffer(payload,dtype="<u4",count=length,offset=offset)
        transform=np.asarray(node["absolute"],float).reshape(4,3)
        if indices.max()>=count or not np.isfinite(points).all() or not np.isfinite(transform).all():
            raise ValueError(f"Invalid geometry in {key}")
        if not key.endswith(".pit") and (node["part"]>=24 or
                node["props"].get("inside_part") or node["props"].get("internals")):
            continue
        xyz=points[:,:3]@transform[:3]+transform[3]
        low=np.minimum(low,xyz.min(axis=0))
        high=np.maximum(high,xyz.max(axis=0))
        vertices+=len(xyz)
        meshes+=1
    if not meshes or np.any(high<=low):
        raise ValueError(f"{key} has no measurable exterior")
    span,height,length=high-low
    return dict(meshes=meshes,vertices=vertices,dimensions_m=[round(v,5) for v in (length,span,height)])


def layout_valid(profile,reference):
    units=profile.get("engines",[])
    if len(units)!=reference["engines"] or profile.get("engine_count")!=len(units):return False
    points=np.asarray([e["point"] for e in units],float)
    if points.shape!=(len(units),3) or not np.isfinite(points).all():return False
    aft,right,up=points.T
    middle=np.isclose(right,0.,atol=.02)
    kind=reference["layout"]
    if kind=="single":return bool(middle.all())
    if kind=="stacked":
        return bool(middle.all() and np.ptp(up)>.1 and np.ptp(aft)>.1)
    if kind=="rear_three" and not (middle.sum()==1 and (aft>0.).all()):return False
    off=right[~middle]
    if not len(off) or not np.allclose(np.sort(off),np.sort(-off),atol=.03):return False
    if kind=="four_twin_pods":
        return len(set(round(v,2) for v in off[off>0]))==4
    return kind in ("paired","rear_three")


def assess(root,reference,archive):
    name=reference["id"]
    data=root/"data"
    profile=json.loads((data/"fleet.json").read_text("utf8")).get(name)
    xml=data/f"fdm/aircraft/{name}/{name}.xml"
    catalogue=(root/"src/aircraft/catalogue.inc").read_text("utf8")
    seat=re.search(r'registry\.add\(\{"'+re.escape(name)+r'",\s*Seat::(\w+)',catalogue)
    config=profile is not None
    report=dict(id=name,round=reference["round"],role="pilot" if reference["pilot"] else "AI",
                basis=reference["basis"],reference_m=reference["dimensions_m"],
                profile=config,catalogue=seat[1] if seat else None,flight_xml=xml.is_file())
    issues=[]
    if config:
        reported="player" if reference["pilot"] else "ai_only"
        if not seat or seat[1]!=reported or bool(profile.get("player"))!=reference["pilot"]:
            issues.append("seat")
        if not layout_valid(profile,reference):issues.append("engine_layout")
        report["configured_m"]=[profile["length_m"],profile["span_m"]]
        ribs=profile["plan"]["ribs"]
        report["rib_span_m"]=round(2*max(r[0] for r in ribs),5)
        report["tip_difference_mm"]=round((profile["span_m"]-report["rib_span_m"])*500.,3)
        report["engine_count"]=len(profile.get("engines",[]))
    elif seat or xml.exists():
        issues.append("partial_registration")
    if xml.is_file():
        document=ET.parse(xml).getroot()
        if document.get("name")!=name:issues.append("flight_id")
        names=[unit.get("file") for unit in document.findall("propulsion/engine")]
        if not config or names!=[unit["id"] for unit in profile["engines"]]:
            issues.append("flight_engines")
        span=document.find("metrics/wingspan")
        units={"FT":.3048,"M":1.}
        if (span is None or span.get("unit") not in units or not config or
                abs(float(span.text)*units[span.get("unit")]-profile["span_m"])>.001):
            issues.append("flight_span")
        report["flight_contacts"]=len(document.findall("ground_reactions/contact[@type='BOGEY']"))
    elif config:
        issues.append("flight_data")
    report["dedicated_ribs"]=name in json.loads((data/"planforms.json").read_text("utf8"))
    report["shell"]=(data/f"shells/{name}.json").is_file()
    report["gear"]=(data/f"gear/{name}.json").is_file()
    report["installations"]=name in json.loads((data/"installations.json").read_text("utf8"))
    report["exterior"]=mesh(archive,name)
    if report["exterior"]:
        observed=report["exterior"]["dimensions_m"]
        report["reference_difference_m"]=[round(a-b,5) for a,b in zip(observed,reference["dimensions_m"])]
    if reference["pilot"]:report["cockpit"]=mesh(archive,name+".pit")
    report["issues"]=issues
    return report


def requested(models):
    return [key for model in models for key in (
        [model["id"],model["id"]+".pit"] if model["pilot"] else [model["id"]])]


def timestamp(path):
    return path.stat().st_mtime_ns if path.is_file() else None


def fresh_export(root,keys):
    paths=[root/"local/bake"/(key+"."+suffix) for key in keys for suffix in ("bin","json")]
    old={path:timestamp(path) for path in paths}
    subprocess.run(["node","tools/bake.mjs",*keys],cwd=root,check=True)
    return [p.name for p in paths if timestamp(p) is None or timestamp(p)==old[p]]


def main():
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("models",nargs="*",help="candidate IDs, defaults to all six")
    cli.add_argument("--output",type=Path,help="optional JSON report")
    cli.add_argument("--bake",action="store_true",help="run the exporter and require fresh mesh pairs")
    cli.add_argument("--require-data",action="store_true",help="fail for incomplete simulation inputs")
    args=cli.parse_args()
    if any(name not in MODELS for name in args.models):cli.error("Select a model from tools/route_models.json")
    models=[MODELS[k] for k in args.models] if args.models else ROUTES
    missing=fresh_export(ROOT,requested(models)) if args.bake else []
    reports=[assess(ROOT,m,ROOT/"local/bake") for m in models]
    if args.output:
        args.output.parent.mkdir(parents=True,exist_ok=True)
        args.output.write_text(json.dumps(reports,ensure_ascii=False,indent=2)+"\n",encoding="utf8",newline="\n")
    for r in reports:
        print(r["id"],r["role"],"registered",r["catalogue"],"xml",r["flight_xml"],
              "dedicated gear",r["gear"],"exterior",bool(r["exterior"]),
              "cockpit",bool(r.get("cockpit")) if r["role"]=="pilot" else "-",
              "issues",r["issues"])
    if missing:print("No new export for",", ".join(missing),file=sys.stderr)
    failed=any(r["issues"] or (args.require_data and not r["profile"]) for r in reports)
    return int(failed or bool(missing))


if __name__=="__main__":sys.exit(main())
