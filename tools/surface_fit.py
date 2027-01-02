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

The five stations miss a track fairing, and the ends of a panel lean aside when
it turns about a swept hinge. So the panels that the wing shader turns are also
posed vertex by vertex with its formula, at five angles, and cut every 40 mm:
against the structure and against the panels beside them.

--check fails when a surface of a listed type overlaps its structure by more
than 2 mm or leaves a straight sight line wider than 3 mm. The list holds the
known exceptions with their figures and the part that causes them. A type that
is not listed is measured and reported only. It also fails when a panel of the
wing is drawn over another span than the one the forces act on.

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
# A panel may stop this short of its station, for the gaps at its ends, metres.
ENDS=.035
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


def to_mesh(points,tri):
    """Distance of each point from the nearest triangle."""
    a=tri[:,0];ab=tri[:,1]-a;ac=tri[:,2]-a
    n=np.cross(ab,ac);size=np.maximum((n*n).sum(1),1e-18)
    out=np.full(len(points),np.inf)
    for k,p in enumerate(points):
        ap=p-a
        v=(np.cross(ap,ac)*n).sum(1)/size;w=(np.cross(ab,ap)*n).sum(1)/size
        on=(v>=0)&(w>=0)&(v+w<=1)
        flat=np.where(on,np.abs((ap*n).sum(1))/np.sqrt(size),np.inf)
        best=flat.min()
        for start,edge in ((a,ab),(a,ac),(tri[:,1],tri[:,2]-tri[:,1])):
            s=np.clip(((p-start)*edge).sum(1)/np.maximum((edge*edge).sum(1),1e-18),0,1)
            best=min(best,float(np.linalg.norm(p-start-edge*s[:,None],axis=1).min()))
        out[k]=best
    return out


def bite(fixed,owner,moving,shaft,mesh=None):
    """How far fixed material reaches into the moving outline, and the node
    that does. The hinge pin itself, within `shaft` of the axis, belongs there.
    With `mesh`, a pair (place() of section points, triangles), the depth is that
    under the nearest face of the body, its end faces included."""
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
    if mesh and len(mesh[1]) and gap.max()>.002:
        # Only points that could still be the deepest need the long way.
        deep=np.argsort(-gap)[:120];gap[np.argsort(-gap)[120:]]=0.
        gap[deep]=np.minimum(gap[deep],to_mesh(mesh[0](points[deep]),mesh[1]))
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


def posed(tri,plan,hinge,angle,track=(1.,0.)):
    """carry() of native/shaders/skin.gdshader on the unbent wing. Positive
    lowers the trailing edge."""
    p=tri.reshape(-1,3);x=np.abs(p[:,0]);side=np.sign(p[:,0])
    rows=np.asarray(plan["ribs"],float)[:,:4]
    x=np.clip(x,rows[0,0],rows[-1,0])
    r=np.clip(np.searchsorted(rows[:,0],x),1,len(rows)-1);q,s=rows[r-1],rows[r]
    slope=(s[:,1:]-q[:,1:])/np.maximum(1e-4,(s[:,0]-q[:,0]))[:,None]
    rib=q[:,1:]+slope*(x-q[:,0])[:,None]
    chord=np.maximum(.005,rib[:,1]-rib[:,0])
    pivot=np.stack([p[:,0],rib[:,2],rib[:,0]+hinge*chord],1)
    axis=np.stack([np.ones(len(p)),side*slope[:,2],side*(slope[:,0]+hinge*(slope[:,1]-slope[:,0]))],1)
    axis/=np.linalg.norm(axis,axis=1,keepdims=True)
    arm=p-pivot;c,w=math.cos(angle*track[0]),math.sin(angle*track[0])
    out=pivot+arm*c+np.cross(axis,arm)*w+axis*(axis*arm).sum(1,keepdims=True)*(1-c)
    out[:,2]+=math.sin(angle)*chord*track[1]
    return out.reshape(tri.shape)


PITCH=.04


def sweep(key,plan,limits):
    """Deepest overlap of every panel that the wing shader turns, and its cause."""
    nodes,movers,solid,fixed,owner=load(key)
    path=lambda i:" < ".join(n for n in chain(nodes,i)[:2] if n) if i>=0 else ""
    mine={i:k for i,k in movers.items() if i in solid and "hinge" in nodes[i]["props"]}
    low,high=fixed[...,0].min(1),fixed[...,0].max(1)
    reach={i:(float(solid[i][...,0].min()),float(solid[i][...,0].max())) for i in mine}
    def track(i):
        slot=plan.get("double_slot")
        if not slot or mine[i]!="flap":return 1.,0.
        return (slot["vane_ratio"],slot["vane_track"]) if nodes[i]["props"].get("slot")==1 else (1.,slot["main_track"])
    def pose(i,angle):
        return posed(solid[i],plan,nodes[i]["props"]["hinge"],math.radians(-angle if mine[i]=="slat" else angle),track(i))
    steps={i:sorted({0.}|{a*s for a in angles(limits.get(key,{}),k) for s in (.25,.5,.75,1.)}) for i,k in mine.items()}
    poses={i:{a:pose(i,a) for a in steps[i]} for i in mine}
    rows=[]
    for i,kind in mine.items():
        side=1. if sum(reach[i])>0 else -1.
        spot=lambda x:rib_point(plan["ribs"],x,nodes[i]["props"]["hinge"],side)
        a,b=sorted(abs(v) for v in reach[i])
        near=[j for j in mine if j!=i and reach[j][0]<reach[i][1]+.5 and reach[j][1]>reach[i][0]-.5]
        def frame(x):
            axis=(spot(x+.02)-spot(x-.02))*side;axis/=np.linalg.norm(axis)
            aft=np.array([0.,0.,1.]);aft-=axis*(aft@axis);aft/=np.linalg.norm(aft)
            v=np.cross(aft,axis)
            return axis,aft,-v if v[1]<0 else v,spot(x)
        first,last=plan["ribs"][0][0]+.021,plan["ribs"][-1][0]-.021
        best={};rest={}
        # The turning half of a track fairing or a flap arm is bolted to its flap
        # and goes round with it: only what the turn adds counts. Some are thin.
        for j in near:
            c,d=sorted(abs(v) for v in reach[j])
            if mine[j]!=kind or min(b-a,d-c)>1.:continue
            for x in np.arange(max(first,a-.1,c-.1),min(last,b+.1,d+.1),.012):
                axis,aft,v,place=frame(x)
                moving,line=(cut(poses[k][0.],place,axis,aft,v)[0] for k in (i,j))
                if len(moving)>2 and len(line):
                    body=(lambda q:place+q[:,:1]*aft+q[:,1:]*v,solid[i][(solid[i][...,0].min(1)<side*x+.3)&(solid[i][...,0].max(1)>side*x-.3)])
                    rest[j]=max(rest.get(j,0.),bite(line,np.full(len(line),j),moving,.02,body)[0])
        # A plane square to a swept hinge leaves the panel well past its ends.
        for x in np.arange(max(first,a-.4),min(last,b+.4),PITCH):
            axis,aft,v,place=frame(x)
            keep=(low<side*x+AROUND)&(high>side*x-AROUND)
            base,hit=cut(fixed[keep],place,axis,aft,v);base,who=crop(base,owner[keep][hit],AROUND)
            others={}
            for angle,tri in poses[i].items():
                moving,_=cut(tri,place,axis,aft,v)
                if len(moving)<3:continue
                close=tri[(tri[...,0].min(1)<side*x+.3)&(tri[...,0].max(1)>side*x-.3)]
                body=(lambda q:place+q[:,:1]*aft+q[:,1:]*v,close)
                trials=[(base,who)]
                for j in near:
                    for other in ([angle] if mine[j]==kind else [0.,min(steps[j]),max(steps[j])]):
                        if other not in poses[j]:continue
                        if (j,other) not in others:others[j,other]=cut(poses[j][other],place,axis,aft,v)[0]
                        line=others[j,other]
                        if len(line):trials.append((line,np.full(len(line),j)))
                for lines,names in trials:
                    deep,at=bite(lines,names,moving,.02,body)
                    if at in mine and mine[at]==kind and not angle:rest[at]=max(deep,rest.get(at,0.))
                    if deep>best.get(at,(0.,))[0]:best[at]=(deep,x,angle)
        name="flap fairing" if kind=="flap" and b-a<1. and any(
            nodes[j]["name"]=="flap" and nodes[j]["part"]==nodes[i]["part"] and reach[j][1]-reach[j][0]>1. for j in mine) else nodes[i]["name"]
        for at,(deep,x,angle) in best.items():
            deep=max(0.,deep-rest.get(at,0.))
            rows.append(dict(type=key,surface=name,node=i,x=side*x,angle=angle,bite=deep*1000,by=path(at)))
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


def worst(rows,swept=()):
    """Largest overlap and opening of every surface, both sides together."""
    out={}
    for r in rows:
        best=out.setdefault((r["type"],r["surface"]),{"bite":0.,"open":0.,"by":""})
        if r["bite_stop"]>best["bite"]:best["bite"],best["by"]=r["bite_stop"],r["by"]
        best["open"]=max(best["open"],r["open_stop"])
    for r in swept:
        best=out.setdefault((r["type"],r["surface"]),{"bite":0.,"open":0.,"by":""})
        if r["bite"]>best["bite"]:best["bite"],best["by"]=r["bite"],r["by"]
    return out


FREE={"bite":2.,"open":3.}


def ends(key,profile):
    """Where the drawn panels of a wing begin and end, and where the forces,
    the contact hull and the wreck take them from. Metres from the centreline."""
    plan,half=profile["plan"],profile["span_m"]*.5
    root,seam,tip=plan["ribs"][0][0],plan["ribs"][plan["division"]][0],plan["ribs"][-1][0]
    nose=json.loads((ROOT/"data/high-lift.json").read_text("utf8"))["types"].get(key,{}).get("nose")
    rolls=json.loads((ROOT/"data/ailerons.json").read_text("utf8"))["types"].get(key,{}).get("segments",[])
    spans=[s["span"] for s in rolls if "span" in s]
    wanted={"flap":(plan.get("flap_start_m") or root,plan.get("flap_end_m") or seam),
            "aileron":(min(s[0] for s in spans),max(s[1] for s in spans)) if spans else
                      (plan.get("aileron_start_m") or seam,plan.get("aileron_end_m") or tip)}
    if nose:wanted["leading edge"]=(plan.get("slat_start_m") or root,nose["to"]*half if "to" in nose else tip)
    nodes,movers,solid,_,_=load(key)
    drawn={}
    for i in movers:
        name=nodes[i]["name"]
        if name not in wanted or i not in solid or "hinge" not in nodes[i]["props"]:continue
        x=solid[i][...,0]
        if x.mean()<0:continue
        a,b=drawn.get(name,(np.inf,-np.inf));drawn[name]=(min(a,float(x.min())),max(b,float(x.max())))
    return [dict(type=key,surface=name,drawn=drawn[name],core=wanted[name]) for name in drawn]


def check(rows,swept,spans=()):
    known=json.loads(LIMITS.read_text("utf8"));bad=0
    for r in spans:
        allowed=known.get(r["type"],{}).get(r["surface"],{}).get("ends",[0.,0.])
        for which,a,b,free in zip(("inner","outer"),r["drawn"],r["core"],allowed):
            if abs(a-b)>max(ENDS,free+.005):
                bad+=1;print(f"FAIL {r['type']} {r['surface']}: {which} end drawn at {a:.3f} m, forces end at {b:.3f} m")
    for (key,name),got in worst(rows,swept).items():
        allowed=known.get(key,{}).get(name,{})
        for what,free in FREE.items():
            limit=max(free,allowed.get(what,0.))
            if got[what]>limit+.5:
                listed=key in known;bad+=listed
                print(f"{'FAIL' if listed else 'new '} {key} {name}: {what} {got[what]:.1f} mm, limit {limit:.1f}"
                      +(f", {got['by']}" if what=="bite" else ""))
    return bad


def record(rows,swept):
    """Enter new types and lower the figures of listed ones."""
    known=json.loads(LIMITS.read_text("utf8")) if LIMITS.is_file() else {}
    fresh={r["type"] for r in rows}-set(known)
    for (key,name),got in worst(rows,swept).items():
        surfaces=known.setdefault(key,{});old=surfaces.pop(name,{})
        entry={w:round(got[w] if key in fresh else min(got[w],old[w]),1) for w in FREE
               if got[w]>FREE[w] and (key in fresh or w in old)}
        if "bite" in entry:entry["by"]=got["by"]
        if "ends" in old:entry["ends"]=old["ends"]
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
    swept=[r for k in keys for r in sweep(k,fleet[k]["plan"],limits)]
    for r in sorted(swept,key=lambda r:(r["type"],-r["bite"])):
        if r["bite"]>FREE["bite"]:
            print(f"  {r['type']:13} {r['surface']:12} node {r['node']:<4} {r['bite']:6.1f} mm at x {r['x']:6.2f}, {r['angle']:5.1f} deg  {r['by']}")
    if args.csv:
        with open(args.csv,"w",encoding="utf8",newline="") as out:
            sheet=csv.DictWriter(out,rows[0].keys());sheet.writeheader();sheet.writerows(rows)
    if args.record:record(rows,swept)
    if args.check:
        bad=check(rows,swept,[r for k in keys for r in ends(k,fleet[k])]);print(bad,"faults");sys.exit(bad>0)
