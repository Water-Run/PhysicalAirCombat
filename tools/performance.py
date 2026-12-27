# SPDX-License-Identifier: GPL-3.0-or-later
"""Publish the installed FDM turbine maps for the native preview calculator."""
import argparse
from pathlib import Path
import json
from xml.etree import ElementTree

ROOT=Path(__file__).resolve().parents[1]
DATA=ROOT/"data"

def read_engine(path):
    e=ElementTree.parse(path).getroot()
    if e.tag!="turbine_engine":return None
    wet=e.findtext("augmented")=="1"
    name="AugThrust" if wet else "MilThrust"
    v=e.find("maxthrust" if wet else "milthrust")
    table=e.findtext(f"function[@name='{name}']/table/tableData")
    if not table or v is None:return None
    if v.get("unit")!="LBS":raise ValueError(path)
    lines=[list(map(float,row.split())) for row in table.splitlines() if row.strip()]
    if not all(len(row)==1+len(lines[0]) for row in lines[1:]):raise ValueError(path)
    dry=e.find("milthrust")
    if dry is None or dry.get("unit")!="LBS":raise ValueError(path)
    return dict(thrust_n=round(float(v.text)*4.44822161526,2),wet=wet,
                dry_n=round(float(dry.text)*4.44822161526,2),bypass=float(e.findtext("bypassratio")),
                idle_n1=float(e.findtext("idlen1")),idle_n2=float(e.findtext("idlen2")),
                heights=[round(h*.3048,3) for h in lines[0]],map=lines[1:])

def main():
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--check",action="store_true")
    args=cli.parse_args()
    fleet=json.loads((DATA/"fleet.json").read_text("utf8"))
    ids={engine["id"] for f in fleet.values() for engine in f["engines"] if engine["drive"]=="jet"}
    engines={}
    for key in sorted(ids):
        spec=read_engine(DATA/"fdm/engine"/(key+".xml"))
        if spec:engines[key]=spec
    dest=DATA/"thrust.json"
    result=json.dumps(engines,ensure_ascii=False,separators=(",",":"))+"\n"
    if args.check:
        if dest.read_text("utf8")!=result:raise SystemExit("Regenerate data/thrust.json with tools/performance.py")
    else:dest.write_text(result,encoding="utf8",newline="\n")
    print(len(engines),"turbine maps")

if __name__=="__main__":main()
