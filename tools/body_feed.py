# SPDX-License-Identifier: GPL-3.0-or-later
"""Fuel-bearing groups and the wet positions of their delivery screens.

A polygonal compartment supplies its own geometry. For a parameter-only
model adjacent boxes describe one connected space unless a separate bank
is identified. Neither the group nor the feed line adds fuel capacity.
"""
import csv
import io
import json
import math
from pathlib import Path
import fuel_surface

CONFIG=json.loads((Path(__file__).resolve().parents[1]/"data/body-feed.json").read_text("utf8"))["aircraft"]


def partition(key,boxes,capacity,density):
    """Cut the existing envelope, retaining volume and first moment."""
    cfg=CONFIG.get(key,{})
    def split(box,axis,fraction):
        carrier,centre,half=box
        if not 0.<fraction<1.:raise ValueError(key+" invalid tank partition")
        def piece(offset,length):
            p,h=list(centre),list(half)
            p[axis]+=h[axis]*offset
            h[axis]*=length
            return [carrier,p,h]
        return piece(fraction-1.,fraction),piece(fraction,1.-fraction)
    if "proportioner" in cfg:
        # The two reservoirs abut the same structural break. Slice all
        # parallel lobes at the same z, preserving each original envelope.
        pair=cfg["proportioner"]
        n,m=pair["front_sections"],pair["rear_sections"]
        volume=pair["reference_lb"]*.45359237/density
        def cut(rows,front):
            depth=volume/sum(4.*h[0]*h[1] for _,_,h in rows)
            ends=[p[2]+(-1 if front else 1)*h[2] for _,p,h in rows]
            if max(ends)-min(ends)>1.e-6:raise ValueError(key+" reservoir wall is discontinuous")
            return zip(*(split(row,2,depth/(2.*row[2][2]) if front else 1.-depth/(2.*row[2][2]))
                         for row in rows))
        forward,fwd=cut(boxes[:n],False)
        aft,rear=cut(boxes[n:n+m],True)
        # No F-1/F-2 partition drawing. Use equal longitudinal halves
        # in the remaining forward volume, away from the reservoirs.
        f1,f2=zip(*(split(row,2,.5) for row in forward))
        return [*fwd,*aft,*f2,*f1,*rear,*boxes[n+m:]]
    if "trap_lb" in cfg:
        first=capacity*math.prod(boxes[0][2])/sum(math.prod(b[2]) for b in boxes)
        return [*split(boxes[0],1,cfg["trap_lb"]*.45359237/first),*boxes[1:]]
    if "split_forward" in cfg:
        n=cfg["split_forward"]
        front,aft=zip(*(split(b,2,.5) for b in boxes[:n]))
        return [*front,*aft,*boxes[n:]]
    return boxes


def low_drain(c,seed,r):
    """Fit a small screen in the lobe reached by its pickup tube."""
    x,y,z=seed
    probes=[fuel_surface.column(c,[x+dx*r,y,z+dz*r]) for dx in (-1,0,1) for dz in (-1,0,1)]
    if not all(probes):raise ValueError(c["name"]+" drain crosses an unoccupied lobe")
    bottom=max(p[0] for p in probes)
    top=min(p[1] for p in probes)
    if top-bottom<2.*r+.002:raise ValueError(c["name"]+" drain has no clearance")
    return [x,bottom+r+.002,z]


def groups(key,boxes):
    if not boxes:return []
    cfg=CONFIG.get(key,{})
    names=cfg.get("groups",[dict(name="BODY",end=len(boxes))])
    if "proportioner" in cfg:
        pair=cfg["proportioner"]
        n,m=pair["front_sections"],pair["rear_sections"]
        names=[dict(name="FWD",end=n,paired_fore_aft=True),
               dict(name="AFT",end=n+m,paired_fore_aft=True),
               dict(name="F-2",end=2*n+m,to=["FWD"],fill=1,paired_fore_aft=True),
               dict(name="F-1",end=3*n+m,to=["F-2"],fill=2,paired_fore_aft=True),
               dict(name="A-1",end=len(boxes),to=["AFT"],fill=1,paired_fore_aft=True)]
    rows=[]
    start=0
    for g in names:
        stop=g["end"]
        assert start<stop<=len(boxes),key
        pieces=boxes[start:stop]
        weights=[8.*math.prod(b[2]) for b in pieces]
        volume=sum(weights)
        center=[sum(b[1][k]*m for b,m in zip(pieces,weights))/volume for k in range(3)]
        mask=sum(1<<j for j,d in enumerate(names) if d["name"] in g.get("to",[]))
        assert mask.bit_count()==len(g.get("to",[])) and not mask&(1<<len(rows))
        rows.append(dict(name=g["name"],first=start,count=stop-start,center=center,volume=volume,
                         outlets=mask,rank=g.get("fill",0),paired=g.get("paired_fore_aft",False)))
        start=stop
    assert start==len(boxes) and len(rows)<32,key
    return rows


def loading(key,boxes,capacity):
    cfg=CONFIG.get(key,{})
    if "groups" not in cfg and "proportioner" not in cfg:return None
    rows=groups(key,boxes)
    total=sum(c["volume"] for c in rows)
    for row in rows:
        row["kg"]=capacity*row["volume"]/total
    return dict(rows=rows,margin=cfg.get("aft_margin_lb",0.)*.45359237,limit=capacity)


def contents(profile,fuel):
    rows=profile["rows"]
    kg=[0.]*len(rows)
    # Aft balance stock occupies part of its own tank, not a fourth tank.
    kg[-1]=min(fuel,profile["margin"],rows[-1]["kg"])
    fuel-=kg[-1]
    for rank in sorted(set(row["rank"] for row in rows)):
        space=[row["kg"]-m if row["rank"]==rank else 0. for m,row in zip(kg,rows)]
        if sum(space)<=0.:continue
        portion=min(1.,fuel/sum(space))
        kg=[m+v*portion for m,v in zip(kg,space)]
        if portion<1.:break
        fuel=max(0.,fuel-portion*sum(space))
    return kg


def stations(key,layout):
    cfg=CONFIG.get(key,{})
    if layout["cells"]:
        for group in groups(key,layout["cells"]):
            first=group["first"]
            # Use the floor of the lowest available member. The screen
            # remains inside it even if two sections have different depths.
            idx=min(range(first,first+group["count"]),key=lambda i:(
                layout["cells"][i][1][1]-layout["cells"][i][2][1],
                -math.prod(layout["cells"][i][2]),i))
            _,(x,y,z),half,_=layout["cells"][idx]
            r=min(.019,.22*min(half))
            h=y-half[1]+r+min(.003,.1*half[1])
            # Undrawn chambers have no separate sump drawing. A shallow
            # lower passage is represented by a non-return drain at
            # either end, keeping both holes within the fitted box.
            long_floor=half[2]>2.*half[1] and half[2]>2.*r
            reach=half[2]-2.*r if group["paired"] or long_floor else 0.
            # A split low point is a pair of sumps. Choosing the first
            # indexed half would make a symmetric system prefer one slip.
            mirror=any(c==[-x,y,z] and b==half for _,c,b,_ in
                       layout["cells"][first:first+group["count"]])
            yield (group["name"],first,group["count"],idx,group["outlets"],group["rank"],
                   [x,h,z-reach],[-x if mirror and x else x,h,z+reach],r)
        return
    for i,c in enumerate(layout["chambers"]):
        label=c["name"]
        if label in layout["ports"]:
            x,y,z,size,_=layout["ports"][label]
            r=.29*size
        else:
            _,(x,y,z),(w,h,d)=layout["pumps"][2]
            r=.29*min(.115,w*.39,d*.51,h*.70)
        bounds=fuel_surface.column(c,[x,y,z])
        if not bounds:raise ValueError(key+" "+label+" uncovered installation")
        low,high=bounds
        r=min(r,(high-low)*.22)
        gap=min(.003,r*.45)
        inlet=[x,low+r+gap,z]
        other=[x,high-r-gap,z] if label==cfg.get("paired_vertical") else inlet
        if label in cfg.get("drains",{}):
            inlet,other=(low_drain(c,seed,r) for seed in cfg["drains"][label])
            if inlet[0]!=other[0] and inlet[2]!=other[2]:
                # Each lobe has a non-return inlet at both stations.
                for point in (inlet,other):
                    opposite=low_drain(c,[-point[0],point[1],point[2]],r)
                    point[1]=max(point[1],opposite[1])
        bank=label.removesuffix("-L").removesuffix("-R")
        priority=int(bank in cfg.get("transfer_first",[]))
        yield label,i,1,i,0,priority,inlet,other,r


def generate(layouts,val):
    import fuel_tanks as ft
    rows=[];plans=[]
    vec=lambda p:"{"+",".join(map(val,p))+"}"
    out=io.StringIO()
    report=csv.writer(out,lineterminator="\n")
    report.writerow(["aircraft","chamber","pieces","transfer_rank","outlets","screen_count","bore_radius_mm",
                     "pickup_y_m","accumulator_l","air_supply_kpa","basis"])
    for key,layout in layouts.items():
        cfg=CONFIG.get(key,{})
        acc=cfg.get("accumulator",{})
        ports=list(stations(key,layout))
        if not ports:
            report.writerow([key,"none",0,"","",0,"","","","","no body account"])
            continue
        i=len(rows)
        valves=ft.transfers(key,layout["chambers"],ft.wing_cells.plans().get(key,{}))
        mount=-1
        for j,(name,start,n,index,mask,rank,p,q,r) in enumerate(ports):
            if name==acc.get("installed_in"):mount=j
            outlets=mask if layout["cells"] else valves[j][0]
            rows.append("    {"+",".join([json.dumps(name),str(start),str(n),str(index),str(outlets),
                                        str(rank),vec(p),vec(q),val(r)])+"},")
            count=4 if p[0]!=q[0] and p[2]!=q[2] else 1+(p!=q)
            report.writerow([key,name,n,rank," / ".join(t[0] for k,t in enumerate(ports) if outlets&(1<<k)),
                             count,round(r*1000.,4)," / ".join(str(round(y,5)) for y in sorted({p[1],q[1]})),
                             acc.get("capacity_l","") if mount==j else "",acc.get("air_feed_kpa","") if mount==j else "",
                             cfg.get("source","installed mesh and pump" if layout["chambers"] else "connected volume fit")])
        assert not acc or mount>=0,key
        values=[json.dumps(key),str(i),str(len(ports)),str(mount),
                val(acc.get("capacity_l",0)*.001),val(acc.get("air_feed_kpa",0)*1000.),
                val(acc.get("air_bore_mm",0)*.001),val(cfg.get("aft_margin_lb",0)*.45359237)]
        if pair:=cfg.get("proportioner"):
            if [t["order"] for t in layout["tanks"]]!=[1,1,2]:
                raise ValueError(key+" reservoirs must fill before wing storage")
            names=[p[0] for p in ports]
            # Left wing supplies A-1. Right wing supplies F-1.
            values.extend(["{"+str(names.index("A-1"))+","+str(names.index("F-1"))+"}",
                           val(pair.get("combined_lb_h",0)*.45359237/3600.)])
        plans.append("    {"+",".join(values)+"},")
    cpp=["// SPDX-License-Identifier: GPL-3.0-or-later","// Generated by tools/body_feed.py via tools/aircraft.py. SI.",
         "constexpr BodyBay body_bays[]={",*rows,"};","constexpr BodyPlan body_plans[]={",*plans,"};"]
    return "\n".join(cpp)+"\n",out.getvalue()
