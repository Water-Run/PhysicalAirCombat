# SPDX-License-Identifier: GPL-3.0-or-later
"""Fit of every moving control surface against the structure it turns on.

    python tools/surface_fit.py [KEY..]            # table, every baked type
    python tools/surface_fit.py --csv FILE KEY..   # all stations, one row each
    python tools/surface_fit.py --check [KEY..]    # data/traits/surface_fit.json
    python tools/surface_fit.py --record [KEY..]   # lower its figures, never raise

Each surface is cut across its hinge line at five stations. In that plane the
neutral outline is turned to both stops of data/traits/surfaces.csv and held
against the fixed skins, spars and webs nearby:

  depth   thickness of the surface at its leading end, mm
  nose    how far the end swells ahead of its own shoulders, as a share of half
          the depth. 0 is a flat cut, 1 a half circle
  axis    distance of the hinge line from mid depth, mm, and how far the end
          reaches ahead of the hinge line, mm
  gap     slot in the upper and the lower skin at neutral, mm
  open    widest straight sight line through the slot, neutral and at the
          stops, mm
  bite    deepest overlap of the two outlines, neutral and over the whole
          travel, mm, and the fixed part that causes it

--check fails when a surface of a listed type overlaps its structure by more
than 2 mm or leaves a straight sight line wider than 3 mm. The list holds the
known exceptions with their figures and the part that causes them. A type that
is not listed is measured and reported only.

The wing bends the surface and its bearings together, so the cut is made on
the unbent wing. Angles come from the table, not from the bake.
"""
import argparse
import csv
import json
import math
from pathlib import Path
import sys

import numpy as np

ROOT=Path(__file__).resolve().parents[1]
BAKE=ROOT/"local/bake"
LIMITS=ROOT/"data/traits/surface_fit.json"
NAMES={"flap":"flap","aileron":"aileron","leading edge":"slat","rudder":"rudder",
       "stabilator":"stabilator","elevator":"stabilator","canard":"stabilator","elevon":"aileron",
       "airbrake":"airbrake","dorsal brake":"airbrake","roll spoiler":"spoiler","spoiler":"spoiler"}
STATIONS=(.1,.3,.5,.7,.9)
REACH=.6
# Fixed parts this near the hinge, in metres, are tested. The wing root of an
# airliner is 0.9 m deep.
AROUND=.9


def stops():
    table={}
    with open(ROOT/"data/traits/surfaces.csv",encoding="utf8") as source:
        for row in csv.DictReader(source):
            if row["unit"]=="deg" and row["value"]:
                value=row["value"].strip("[]").split(",")[0]
                table.setdefault(row["aircraft"],{})[row["system"]+"."+row["item"]]=float(value)
    return table


def angles(limits,kind):
    get=lambda k:limits.get(k,0.)
    if kind=="flap":return [get("flap.full_deflection")]+([-get("flap.full_deflection")] if "elevon.up_reference" in limits else [])
    if kind=="aileron":return [get("aileron.down"),-get("aileron.up")]
    if kind=="slat":return [get("slat.full_deflection")]
    if kind=="rudder":return [get("rudder.deflection"),-get("rudder.deflection")]
    if kind=="stabilator":return [get("stabilator.trailing_edge_down"),-get("stabilator.trailing_edge_up")]
    return []


def load(key):
    nodes=json.loads((BAKE/(key+".json")).read_text("utf8"))["nodes"]
    raw=(BAKE/(key+".bin")).read_bytes()
    movers={}
    for i,node in enumerate(nodes):
        kind=NAMES.get(node["name"])
        props=node.get("props") or {}
        if kind and ("axis" in props or "hinge" in props):movers[i]=kind
    solid,fixed,owner={i:[] for i in movers},[],[]
    for i,node in enumerate(nodes):
        if "mesh" not in node:continue
        vo,nv,io,ni=node["mesh"]
        points=np.frombuffer(raw,"<f4",nv*11,vo).reshape(nv,11)[:,:3]
        faces=np.frombuffer(raw,"<u4",ni,io).reshape(-1,3)
        matrix=np.asarray(node["absolute"],float).reshape(4,3)
        tri=(points@matrix[:3]+matrix[3])[faces]
        j=i
        while j>=0 and j not in movers:j=nodes[j]["parent"]
        if j>=0:solid[j].append(tri)
        elif node["part"]<13:
            fixed.append(tri);owner.append(np.full(len(tri),i))
    return nodes,movers,{i:np.concatenate(v) for i,v in solid.items() if v},np.concatenate(fixed),np.concatenate(owner)


def cut(tri,origin,axis,u,v):
    """Segments of a triangle soup in the plane through origin, as (n,2,2)."""
    height=(tri-origin)@axis
    above=height>0
    hit=np.flatnonzero(above.any(1)&~above.all(1))
    if not len(hit):return np.empty((0,2,2)),hit
    t,h=tri[hit],height[hit]
    a=above[hit]
    lone=np.where(a.sum(1)==1,a.argmax(1),(~a).argmax(1))
    row=np.arange(len(hit));ends=[]
    for step in (1,2):
        k=(lone+step)%3
        p,q=t[row,lone],t[row,k];hp,hq=h[row,lone],h[row,k]
        w=p+(q-p)*(hp/(hp-hq))[:,None]
        ends.append(np.stack([(w-origin)@u,(w-origin)@v],1))
    return np.stack(ends,1),hit


def cast(segments,start,ray):
    """Nearest hit of each ray on the segments, as a distance."""
    if not len(segments):return np.full(len(start),np.inf)
    a=segments[:,0];d=segments[:,1]-a
    cross=ray[0]*d[:,1]-ray[1]*d[:,0]
    safe=np.where(np.abs(cross)<1e-12,np.nan,cross)
    rel=a[None]-start[:,None]
    t=(rel[...,0]*d[:,1]-rel[...,1]*d[:,0])/safe
    s=(rel[...,0]*ray[1]-rel[...,1]*ray[0])/safe
    t=np.where((t>0)&(s>=-1e-6)&(s<=1+1e-6),t,np.inf)
    return np.nanmin(np.where(np.isnan(t),np.inf,t),axis=1)


def turned(segments,angle):
    c,s=math.cos(angle),math.sin(angle)
    return segments@np.array([[c,s],[-s,c]])


def sight(fixed,moving,reach):
    """Widest beam that passes the slot near the hinge, over all directions."""
    both=np.concatenate([fixed,moving]);best=0.
    offsets=np.arange(-reach,reach,.001)
    for tilt in np.radians(np.arange(-60,61,7.5)):
        ray=np.array([math.sin(tilt),-math.cos(tilt)])
        side=np.array([math.cos(tilt),math.sin(tilt)])
        clear=np.isinf(cast(both,offsets[:,None]*side-ray,ray))
        run=longest=0
        # A beam beside the whole section is not a slot. Count it only between
        # two blocked offsets.
        edges=np.flatnonzero(~clear)
        if len(edges)>1:
            inner=clear[edges[0]:edges[-1]+1]
            for v in inner:
                run=run+1 if v else 0
                longest=max(longest,run)
        best=max(best,longest*.001)
    return best


def crop(segments,owner,size):
    """The pieces of the segments within `size` of the hinge. Skin triangles of
    a large wing reach much further, and must not be dropped for it."""
    if not len(segments):return segments,owner
    a=segments[:,0];d=segments[:,1]-a
    with np.errstate(divide="ignore",invalid="ignore"):
        one=(-size-a)/d;two=(size-a)/d
    flat=np.abs(d)<1e-12;within=np.abs(a)<=size
    one=np.where(flat,np.where(within,-np.inf,np.inf),one);two=np.where(flat,np.where(within,np.inf,-np.inf),two)
    start=np.maximum(np.minimum(one,two).max(1),0.);stop=np.minimum(np.maximum(one,two).min(1),1.)
    start=np.where((flat&~within).any(1),2.,start)
    keep=stop>start
    a,d,start,stop=a[keep],d[keep],start[keep,None],stop[keep,None]
    return np.stack([a+d*start,a+d*stop],1),owner[keep]


def inside(segments,points):
    """Even-odd test against a closed outline, in two directions."""
    votes=[]
    for ray in (np.array([.0131,1.]),np.array([.0171,-1.])):
        a=segments[:,0];d=segments[:,1]-a
        cross=ray[0]*d[:,1]-ray[1]*d[:,0]
        safe=np.where(np.abs(cross)<1e-12,np.nan,cross)
        rel=a[None]-points[:,None]
        t=(rel[...,0]*d[:,1]-rel[...,1]*d[:,0])/safe
        s=(rel[...,0]*ray[1]-rel[...,1]*ray[0])/safe
        votes.append(((t>1e-7)&(s>=0)&(s<1)).sum(1)%2==1)
    return votes[0]&votes[1]


def bite(fixed,owner,moving,shaft):
    """How far fixed material reaches into the moving outline, and the node
    that does. The hinge pin itself, within `shaft` of the axis, belongs there."""
    if not len(fixed) or not len(moving):return 0.,-1
    keep=np.linalg.norm(fixed,axis=2).max(1)>shaft
    near,owner=fixed[keep],owner[keep]
    if not len(near):return 0.,-1
    # Nine points each, and one every 10 mm on a long segment.
    count=np.maximum(9,(np.linalg.norm(near[:,1]-near[:,0],axis=1)/.01).astype(int)+2)
    which=np.repeat(np.arange(len(near)),count)
    step=np.concatenate([np.linspace(0,1,c) for c in count])[:,None]
    points=near[which,0]+(near[which,1]-near[which,0])*step;owner=owner[which]
    clear=np.linalg.norm(points,axis=1)>shaft
    points,owner=points[clear],owner[clear]
    if not len(points):return 0.,-1
    hit=inside(moving,points)
    points,owner=points[hit],owner[hit]
    if not len(points):return 0.,-1
    a=moving[:,0];d=moving[:,1]-a;n=np.maximum((d**2).sum(1),1e-12)
    w=np.clip(((points[:,None]-a)*d).sum(-1)/n,0,1)
    gap=np.linalg.norm(points[:,None]-(a+w[...,None]*d),axis=-1).min(1)
    return float(gap.max()),int(owner[gap.argmax()])


def band(segments,sign,span):
    """Skin points on one face: chordwise places where the face has material."""
    grid=np.arange(-span,span,.0005)
    start=np.stack([grid,np.full(len(grid),sign*REACH)],1)
    hit=cast(segments,start,np.array([0.,-sign]))
    return grid,np.where(np.isinf(hit),np.nan,sign*(REACH-hit))


def chain(nodes,i):
    names=[]
    while i>=0:
        names.append(nodes[i]["name"]);i=nodes[i]["parent"]
    return [n for n in names if n]


def rib_point(ribs,x,u,side):
    rows=np.asarray(ribs,float)
    _,lead,trail,height,_=(np.interp(x,rows[:,0],rows[:,k]) for k in range(5))
    return np.array([side*x,height,lead+(trail-lead)*u])


def measure(key,plan,limits):
    nodes,movers,solid,fixed,owner=load(key)
    path=lambda i:" < ".join(n for n in chain(nodes,i)[:2] if n) if i>=0 else ""
    low,high=fixed.min(1),fixed.max(1)
    rows=[]
    for i,kind in movers.items():
        if i not in solid:continue
        node=nodes[i];tri=solid[i]
        local=None
        if "hinge" in node["props"]:
            # The shader turns these about the same chord fraction of every rib,
            # so the line bends with the planform.
            x=tri[...,0];side=1. if x.mean()>0 else -1.
            start,stop=np.abs(x).min(),np.abs(x).max()
            local=lambda x:rib_point(plan["ribs"],x,node["props"]["hinge"],side)
            origin,axis=local(start),(local(stop)-local(start))*side
        else:
            origin=np.asarray(node["absolute"][9:],float)
            axis=np.asarray(node["props"]["axis"],float)
            if node["parent"]>=0:axis=axis@np.asarray(nodes[node["parent"]]["absolute"],float).reshape(4,3)[:3]
        axis/=np.linalg.norm(axis)
        along=(tri.reshape(-1,3)-origin)@axis
        # The fairing of a flap track turns with the flap.
        name="flap fairing" if kind=="flap" and np.ptp(along)<1. and any(
            nodes[j]["name"]=="flap" and nodes[j]["part"]==node["part"] and np.ptp(solid[j][...,0])>1. for j in solid) else node["name"]
        bottom,top=along.min(),along.max()
        forward=kind=="slat"
        # A plane square to a swept hinge leaves a short panel near its ends.
        for share in STATIONS if top-bottom>1. else (.5,):
            if local:
                x=start+(stop-start)*share
                place=local(x);axis=(local(min(x+.02,stop))-local(max(x-.02,start)))*side
                axis/=np.linalg.norm(axis)
            else:place=origin+axis*(bottom+(top-bottom)*share)
            # Chordwise aft, whichever side of the hinge the surface lies on.
            aft=np.array([0.,0.,1.]);aft-=axis*(aft@axis);aft/=np.linalg.norm(aft)
            v=np.cross(aft,axis)
            if v[0 if kind=="rudder" else 1]<0:v=-v
            company=[solid[j] for j,other in movers.items() if other==kind and j!=i and j in solid and nodes[j]["part"]==node["part"]
                     and ("hinge" in nodes[j]["props"])==bool(local)]
            keep=((low-AROUND<place).all(1)&(high+AROUND>place).all(1))
            mine,_=cut(tri,place,axis,aft,v)
            base,hit=cut(fixed[keep],place,axis,aft,v)
            who=owner[keep][hit]
            if len(mine)<3:continue
            beside=cut(np.concatenate(company),place,axis,aft,v)[0] if company else mine[:0]
            if forward:mine,base,beside=mine*[-1,1],base*[-1,1],beside*[-1,1]
            grid,up=band(mine,1,.3);_,lo=band(mine,-1,.3)
            _,fu=band(base,1,.3);_,fl=band(base,-1,.3)
            depth=up-lo
            solidity=np.flatnonzero(~np.isnan(depth))
            if not len(solidity):continue
            first=grid[solidity[0]]
            # Full depth is reached within a short way of the leading end.
            shoulder=solidity[:max(3,int(.08/.0005))]
            thick=float(np.nanmax(depth[shoulder]))
            full=next((j for j in shoulder if depth[j]>.93*thick),None)
            if full is None:continue
            middle=float((up[full]+lo[full])*.5)
            nose=(grid[full]-first)/max(thick*.5,1e-6)
            def slot(skin,face,sign):
                # From the last fixed skin at the surface's own height to the
                # first moving skin, along this face.
                level=face[full]
                near=np.flatnonzero((~np.isnan(skin))&(np.abs(skin-level)<max(.006,.3*thick))&(grid<grid[full]))
                return float(grid[full]-grid[near[-1]]) if len(near) else float("nan")
            row=dict(type=key,surface=name,node=i,part=node["part"],station=share,x=place[0],y=place[1],z=place[2],kind=kind,
                     depth=thick*1000,nose=nose,offset=middle*1000,ahead=-first*1000,
                     gap_up=slot(fu,up,1)*1000,gap_low=slot(fl,lo,-1)*1000)
            # A beam through both slots passes the axis within half the depth.
            window=max(.02,.53*thick)
            close,who=crop(base,who,AROUND)
            row["open"]=row["open_stop"]=sight(close,np.concatenate([mine,beside]),window)*1000
            # The hinge pin, or the torque tube inside an all-moving tail.
            shaft=(.45 if first<-.1 else .3)*thick
            deep,at=bite(close,who,mine,shaft)
            row["bite"]=row["bite_stop"]=deep*1000;row["by"]=path(at)
            for angle in angles(limits.get(key,{}),kind):
                # Positive lowers the trailing edge, or the slat.
                for part in np.linspace(0,1,5)[1:]:
                    posed=turned(mine,-math.radians(angle*part))
                    if part==1:row["open_stop"]=max(row["open_stop"],sight(close,turned(np.concatenate([mine,beside]),-math.radians(angle)),window)*1000)
                    deep,at=bite(close,who,posed,shaft)
                    if deep*1000>row["bite_stop"]:row["bite_stop"]=deep*1000;row["by"]=path(at)
            rows.append(row)
    return rows


def table(rows):
    groups={}
    for r in rows:groups.setdefault((r["type"],r["surface"]),[]).append(r)
    print(f"{'type':14}{'surface':13}{'depth':>11}{'nose':>6}{'offset':>8}{'ahead':>7}{'gap up':>8}{'gap low':>8}"
          f"{'open':>6}{'stop':>6}{'bite':>6}{'stop':>6}  deepest")
    for (key,name),g in groups.items():
        m=lambda k,f=np.nanmedian:f([r[k] for r in g]) if not np.all(np.isnan([r[k] for r in g])) else float("nan")
        print(f"{key:14}{name:13}{m('depth',np.nanmin):5.0f}-{m('depth',np.nanmax):<5.0f}{m('nose'):6.2f}{m('offset'):8.1f}"
              f"{m('ahead'):7.1f}{m('gap_up'):8.1f}{m('gap_low'):8.1f}{m('open',np.nanmax):6.0f}{m('open_stop',np.nanmax):6.0f}"
              f"{m('bite',np.nanmax):6.1f}{m('bite_stop',np.nanmax):6.1f}  {max(g,key=lambda r:r['bite_stop'])['by']}")


def worst(rows):
    """Largest overlap and opening of every surface, both sides together."""
    out={}
    for r in rows:
        best=out.setdefault((r["type"],r["surface"]),{"bite":0.,"open":0.,"by":""})
        if r["bite_stop"]>best["bite"]:best["bite"],best["by"]=r["bite_stop"],r["by"]
        best["open"]=max(best["open"],r["open_stop"])
    return out


FREE={"bite":2.,"open":3.}


def check(rows):
    known=json.loads(LIMITS.read_text("utf8"));bad=0
    for (key,name),got in worst(rows).items():
        allowed=known.get(key,{}).get(name,{})
        for what,free in FREE.items():
            limit=max(free,allowed.get(what,0.))
            if got[what]>limit+.5:
                listed=key in known;bad+=listed
                print(f"{'FAIL' if listed else 'new '} {key} {name}: {what} {got[what]:.1f} mm, limit {limit:.1f}"
                      +(f", {got['by']}" if what=="bite" else ""))
    return bad


def record(rows):
    """Enter new types and lower the figures of listed ones."""
    known=json.loads(LIMITS.read_text("utf8")) if LIMITS.is_file() else {}
    fresh={r["type"] for r in rows}-set(known)
    for (key,name),got in worst(rows).items():
        surfaces=known.setdefault(key,{});old=surfaces.pop(name,{})
        entry={w:round(got[w] if key in fresh else min(got[w],old[w]),1) for w in FREE
               if got[w]>FREE[w] and (key in fresh or w in old)}
        if "bite" in entry:entry["by"]=got["by"]
        if entry:surfaces[name]=entry
    LIMITS.write_text(json.dumps(dict(sorted(known.items())),ensure_ascii=False,indent=1)+"\n","utf8")


if __name__=="__main__":
    cli=argparse.ArgumentParser(description=__doc__.splitlines()[0])
    cli.add_argument("types",nargs="*")
    cli.add_argument("--csv")
    cli.add_argument("--check",action="store_true")
    cli.add_argument("--record",action="store_true")
    args=cli.parse_args()
    limits=stops()
    fleet=json.loads((ROOT/"data/fleet.json").read_text("utf8"))
    keys=args.types or [k for k in fleet if (BAKE/(k+".json")).is_file()]
    rows=[r for k in keys for r in measure(k,fleet[k]["plan"],limits)]
    table(rows)
    if args.csv:
        with open(args.csv,"w",encoding="utf8",newline="") as out:
            sheet=csv.DictWriter(out,rows[0].keys());sheet.writeheader();sheet.writerows(rows)
    if args.record:record(rows)
    if args.check:
        bad=check(rows);print(bad,"faults");sys.exit(bad>0)
