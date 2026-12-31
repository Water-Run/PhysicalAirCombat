# SPDX-License-Identifier: GPL-3.0-or-later
"""Publish the installed FDM turbine maps for the native preview calculator."""
import argparse
from pathlib import Path
import json
import math
from bisect import bisect_right
from xml.etree import ElementTree

ROOT=Path(__file__).resolve().parents[1]
DATA=ROOT/"data"

def read_engine(path):
    e=ElementTree.parse(path).getroot()
    if e.tag!="turbine_engine":return None
    wet=e.findtext("augmented")=="1"
    name="AugThrust" if wet else "MilThrust"
    v=e.find("maxthrust" if wet else "milthrust")
    tables=e.findall(f"function[@name='{name}']//table/tableData")
    if len(tables)>1:raise ValueError(f"{path}: {name} holds {len(tables)} tables")
    table=tables[0].text if tables else None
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

def paired_map(engine):
    """Solve max-power / governed-pitch equilibrium using installed XML.

    The gallery interpolates this table. Individual live aircraft keep
    integrating rotor torque and governor pitch in FGPropeller.
    """
    root=DATA/"fdm/engine"
    key=engine["id"]
    power=ElementTree.parse(root/(key+".xml"))
    prop=ElementTree.parse(root/("disk-"+key+".xml"))
    def table(tree,path):
        return [list(map(float,r.split())) for r in tree.findtext(path+"/tableData").splitlines() if r.strip()]
    height=table(power,"function[@name='EnginePowerVC']/table")
    ct=table(prop,"table[@name='C_THRUST']")
    cp=table(prop,"table[@name='C_POWER']")
    if ct[0]!=cp[0] or [r[0] for r in ct[1:]]!=[r[0] for r in cp[1:]]:
        raise ValueError(f"Unmatched propeller coefficient axes for {key}")
    n=float(prop.findtext("maxrpm"))/60
    d=float(prop.findtext("diameter"))*.3048
    p=float(power.findtext("maxpower"))*745.699872
    def mix(x,x0,x1):
        return max(0.,min(1.,(x-x0)/(x1-x0)))
    def column(table,x):
        lo=max(0,min(len(table)-2,bisect_right([r[0] for r in table],x)-1))
        a,b=table[lo:lo+2]
        t=mix(x,a[0],b[0])
        return [(1.-t)*u+t*v for u,v in zip(a[1:],b[1:])]
    def point(h,mach):
        temp=288.15-.0065*min(11000.,h)
        press=101325.*(temp/288.15)**5.25588*math.exp(-max(0.,h-11000.)*9.80665/(287.05*temp))
        rho=press/(287.05*temp)
        j=mach*math.sqrt(1.4*287.05*temp)/(n*d)
        target=p*column(height,h/.3048)[0]/(rho*n**3*d**5)
        draw=column(cp[1:],j)
        loads=column(ct[1:],j)
        index=next((i for i,x in enumerate(draw[1:]) if x>=target),len(draw)-2)
        t=mix(target,draw[index],draw[index+1]) if draw[index]!=draw[index+1] else 0.
        return ((1.-t)*loads[index]+t*loads[index+1])*rho*n*n*d**4
    static=round(point(0.,0.),2)
    heights=list(range(0,15001,1500))
    mach=[0.,.04,.08,.12,.16,.20,.24,.28,.32,.36,.4,.44,.48,.5,.52,.54,.56,.58,.6,.64,.68,.72,.8,.95,1.25,1.75,2.5]
    profile=json.loads((DATA/"av90.json").read_text("utf8"))
    return dict(thrust_n=static,dry_n=static,wet=False,paired=True,
                rated_kw=round(.001*p,3),rpm=round(n*60),rotor=profile,
                heights=heights,map=[[m,*[round(point(h,m)/static,7) for h in heights]] for m in mach])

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
    for spec in fleet.values():
        for engine in spec["engines"]:
            if engine.get("paired") and engine["id"] not in engines:
                engines[engine["id"]]=paired_map(engine)
    dest=DATA/"thrust.json"
    result=json.dumps(engines,ensure_ascii=False,separators=(",",":"))+"\n"
    if args.check:
        if dest.read_text("utf8")!=result:raise SystemExit("Regenerate data/thrust.json with tools/performance.py")
    else:dest.write_text(result,encoding="utf8",newline="\n")
    print(len(engines),"turbine maps")

if __name__=="__main__":main()
