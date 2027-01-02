# SPDX-License-Identifier: GPL-3.0-or-later
"""Hydraulic compartments of one wing, reflected by the simulation.

Keep the load-bearing wet panels and the three flight-model fuel accounts.
A panel may span several spars. Split its *existing* enclosed volume among
the resulting hydraulic cells. All geometry is expressed in metres.
"""
from __future__ import annotations

import csv
import io
import json
import math
from pathlib import Path

import fuel_tanks as ft

DATA = Path(__file__).resolve().parents[1]/"data"
REFERENCE = json.loads((DATA/"wing-feed.json").read_text("utf8"))
CONFIG = REFERENCE["aircraft"]


def intervals(lo,hi,breaks):
    marks = [lo]
    for v in sorted(breaks):
        if marks[-1]+.0005 < v < hi-.0005:
            marks.append(v)
    return list(zip(marks,marks[1:]+[hi]))


def station(ribs,box,ratio):
    """Volume coordinate. Taper and sweep make the span fraction different."""
    total = ft.bay_volume(ribs,box)
    lo,hi = box["inner_m"],box["outer_m"]
    if not 0. < ratio < 1.:
        raise ValueError("feed region outside fuel envelope")
    return ft.solve(lambda x: ft.bay_volume(ribs,dict(box,outer_m=x)),ratio*total,lo,hi,"feed region")


def reservoirs(spec,layout,config):
    # A published feed tank is a bank of cells, not a single collision
    # box. Keep surge provisions separate from the bank's usable capacity.
    wing=layout["wing"]
    if "feed_boxes" in config:
        return config["feed_boxes"]
    if "rib_checks" in config:
        box=wing[0]
        left=box["inner_m"]
        return [[left,left+config["rib_pitch_m"],box["front"],box["back"]]]
    gallons=config.get("feed_usable_us_gal",config.get("feed_ground_us_gal"))
    if "feed_usable_l" not in config and not gallons:
        return []
    if len(wing)!=1:
        raise ValueError("a measured tank must have one continuous wing envelope")
    ribs=spec["plan"]["ribs"]
    box=wing[0]
    litres=spec["fuel_capacity_kg"]*layout["tanks"][1]["share"]*1000./ft.DENSITY
    amounts=config.get("feed_usable_l") or [v*3.785411784 for v in gallons]
    out=[]
    for i,quantity in enumerate(amounts):
        # Centre each feed region on the engine's volume station. The
        # inboard and outer regions may not overlap. Their exact span
        # limits are fitted, not dimensions published in the TCDS.
        at=spec["engines"][2*i+1]["point"][1]
        vol=ft.bay_volume(ribs,dict(box,outer_m=at))/ft.bay_volume(ribs,box)
        length=quantity/litres
        front=max(0.,min(1.-length,vol-.5*length))
        lo=station(ribs,box,front) if front>0. else box["inner_m"]
        hi=station(ribs,box,front+length) if front+length<1. else box["outer_m"]
        if out and out[-1][1]>=lo:
            raise ValueError("overlapping feed regions")
        out.append((lo,hi,box["front"],box["back"]))
    return out


def divide(ribs,bay,panel,meta,xcuts,spars):
    """Integrate each web interval. Use the parent panel's measured volume.

    The local prism shears with the mean height and sweep of the wing.
    This keeps the lateral head of a swept cell when acceleration is
    longitudinal. The centroid of a measured parent remains exact.
    """
    inner,outer,front,back = (meta[x] for x in ("inner","outer","front","back"))
    if meta["style"]!="rib":
        # Moving flap or fixed pod is an existing independent enclosure.
        c=meta["center"]
        h=meta["equivalent"]
        return [dict(panel=panel,bay=-1,lo=inner,hi=outer,a=front,b=back,
                     center=c,half=h,dy=0.,dz=0.,volume=meta["volume"],remote=True)]
    cells=[]
    for lo,hi in intervals(inner,outer,xcuts):
        for a,b in intervals(front,back,spars):
            depth=bay["depth_fraction"]*ft.fullness(a,b)/ft.fullness(bay["front"],bay["back"])
            v=ft.bay_volume(ribs,dict(inner_m=lo,outer_m=hi,front=a,back=b,depth_fraction=depth))
            left,mid,right=[ft.between(ribs,s) for s in (lo,(lo+hi)*.5,hi)]
            chord=mid[2]-mid[1]
            q=(a+b)*.5
            z=lambda p:p[1]+q*(p[2]-p[1])
            cells.append(dict(panel=panel,bay=meta["bay"],lo=lo,hi=hi,a=a,b=b,volume=v,
                              center=[mid[0],mid[3],z(mid)],
                              half=[.5*(hi-lo),v/(2.*(hi-lo)*(b-a)*chord),.5*(b-a)*chord],
                              dy=(right[3]-left[3])/(hi-lo),dz=(z(right)-z(left))/(hi-lo),
                              remote=False))
    scale=meta["volume"]/sum(c["volume"] for c in cells)
    for c in cells:
        c["volume"]*=scale
        c["half"][1]*=scale
    return cells


# Match span_at(), the material rows and the chord subdivision used by
# src/sections.cpp. These are model stations, not measured rib drawings.
RINGS=5
ROWS=RINGS*5
COLUMNS=12

def modules(plan):
    ribs=plan["ribs"]
    x=ribs[plan["division"]][0]
    return [(ribs[0][0],x),(x,ribs[-1][0])]

def material_bay(plan,c,px,pz):
    # Only the footprint containing the installation can act as a well.
    # A long tapered panel is not in itself a surge tank.
    x=px+c["center"][0]
    lo,hi=next((a,b) for a,b in modules(plan) if a<=x<=b)
    pitch=(hi-lo)/ROWS
    root=lo+min(ROWS-1,int((x-lo)/pitch))*pitch-c["center"][0]
    q=c["a"]+.5*(1.+pz/c["half"][2])*(c["b"]-c["a"])
    col=int(q*COLUMNS)
    def chord(i):
        return c["half"][2]*(2.*(i/COLUMNS-c["a"])/(c["b"]-c["a"])-1.)
    return root,root+pitch,chord(col),chord(col+1)

def cells_for(spec,layout,config,regions):
    plan=spec["plan"]
    ribs=plan["ribs"]
    cuts=[r[0] for r in ribs]+config.get("ribs_m",[])+[v for row in regions for v in row[:2]]
    boxes=layout["wing"]
    # On drawn aircraft the rib spacing and service openings have been
    # measured already, including the root/outer structural break.
    panels=[(i,p) for i,p in enumerate(layout["panels"]) if p["circuit"]==0]
    if not panels and "ports" not in config and not regions:
        # In a parametric model the planform stations are only the
        # corners of the taper. Use the actual material rings of the
        # inner and outer load paths as intermediate hydraulic stations.
        for lo,hi in modules(plan):
            cuts.extend(lo+(hi-lo)*k/RINGS for k in range(1,RINGS))
    if not panels:
        for i,b in enumerate(boxes):
            panels.append((-1,dict(bay=i,inner=b["inner_m"],outer=b["outer_m"],
                                    front=b["front"],back=b["back"],volume=ft.bay_volume(ribs,b),
                                    style="rib",name="")))
    out=[]
    for index,p in panels:
        lo,hi=p["inner"],p["outer"]
        extra=[]
        if "rib_pitch_m" in config:
            pitch=config["rib_pitch_m"]
            extra=[lo+pitch*i for i in range(1,math.ceil((hi-lo)/pitch)) if lo+pitch*i<hi-.05]
        # The modelled flanges take precedence over the two effective
        # web rows of Structure::sections (j=3,7 of 12 chord stations).
        structure=config.get("model_spars",{})
        web=structure.get("at",[3.5/COLUMNS,7.5/COLUMNS])
        if p.get("part")==6:web=structure.get("outer",web)
        spars=config.get("spars",web)+[v for row in regions for v in row[2:]]
        cells=divide(ribs,boxes[p["bay"]],index,p,extra+(cuts if index<0 else []),spars)
        for c in cells:
            c["aux"]=p["name"] in config.get("outer",[])
            c["bank"]=next((i for i,(x0,x1,a,b) in enumerate(regions) if x0<c["center"][0]<x1 and
                            a<.5*(c["a"]+c["b"])<b),-1)
            if p["name"] in config.get("mains",[]):c["bank"]=config["mains"].index(p["name"])
        out.extend(cells)
    return out


def inlet_positions(spec,layout,config,regions,cells):
    ribs=spec["plan"]["ribs"]
    if "ports" in config:
        ports=config["ports"]
    elif regions:
        ports=[(spec["engines"][2*i+1]["point"][1],.376) for i in range(len(regions))]
    else:
        _,(x,_,z),(dx,_,dz)=layout["pumps"][1]
        # Same installed strainer line as equipment_mounts.mount().
        x-=.53*dx
        _,lead,trail,*_=ft.between(ribs,x)
        ports=[(x,(z+.018*dz-lead)/(trail-lead))]
        if config.get("fore_aft"):
            # Use the first and last intersected web intervals at the
            # actual strainer line. Do not double the volume of one well.
            lo,hi=(z-dz-lead)/(trail-lead),(z+dz-lead)/(trail-lead)
            spans=sorted((max(lo,c["a"]),min(hi,c["b"])) for c in cells
                         if not c["remote"] and not c["aux"] and c["lo"]<=x<=c["hi"]
                         and min(c["b"],hi)-max(c["a"],lo)>.001)
            if len(spans)<2:raise ValueError("separate boost pumps need distinct wet sections")
            ports=[(x,sum(interval)*.5) for interval in (spans[0],spans[-1])]
    chosen=[]
    # Main tanks that share no liquid may carry several pumps each.
    owners=config.get("port_mains") or ([min(i,len(regions)-1) for i in range(len(ports))] if regions else [None]*len(ports))
    for (x,q),owner in zip(ports,owners,strict=True):
        match=[j for j,c in enumerate(cells) if not c["remote"] and not c["aux"] and
               c["lo"]<=x<=c["hi"] and c["a"]<=q<=c["b"] and owner in (None,c["bank"])]
        if not match:
            raise ValueError(f"pickup {(x,q)} outside the main wet box")
        j=match[0]
        c=cells[j]
        if j in [v["cell"] for v in chosen]:
            raise ValueError("separate supply tanks share one compartment")
        hx,hy,hz=c["half"]
        # The screen sits above the lower panel. Only the wetted fraction
        # of its slots is open to the boost pump.
        clearance=min(.004,.06*hy)
        radius=min(.009,.10*hy,.15*hx,.15*hz)
        pos=[x-c["center"][0],-hy+clearance+radius,2.*hz*((q-c["a"])/(c["b"]-c["a"])-.5)]
        chosen.append(dict(cell=j,point=pos,radius=radius,engines=0))
    # An engine pair occupies consecutive left/right indices. Supplemental
    # jet engines may share a main manifold with a piston installation.
    for pair in range((spec["engine_count"]+1)//2):
        chosen[min(pair,len(chosen)-1)]["engines"]|=1<<pair
    for pump,mask in zip(chosen,config.get("engine_masks",[])):pump["engines"]=mask
    if config.get("fore_aft"):
        if len(chosen)!=2 or spec["engine_count"]!=2:raise ValueError("main pump pairing")
        for t in chosen:t["engines"]=1
    return chosen


def seat(layout,cells,ports,plan):
    """Intersect the fitted installation with its own swept rib interval.

    The riser starts on the lower wall. Its X/Z footprint must remain
    inside the installation as well as the hydraulic cell. The box is
    subtracted from the cell in both the volume and liquid-head sums.
    """
    _,(x,_,z),(dx,dy,dz)=layout["pumps"][1]
    for tap in ports:
        owner=tap["cell"]
        c=cells[owner]
        hx,hy,hz=c["half"]
        cx,cy,cz=c["center"]
        x0,x1=max(-hx,x-dx-cx),min(hx,x+dx-cx)
        px,_,pz=tap["point"]
        if not layout["panels"]:
            left,right,front,rear=material_bay(plan,c,px,pz)
            x0,x1=max(x0,left),min(x1,right)
            z0,z1=max(-hz,front),min(hz,rear)
        else:z0,z1=-hz,hz
        slopes=[c["dz"]*v for v in (x0,x1)]
        z0,z1=max(z0,z-dz-cz-min(slopes)),min(z1,z+dz-cz-max(slopes))
        if not x0<=px<=x1 or not z0<=pz<=z1:
            raise ValueError("installed suction line outside cutoff ribs")
        xmid,zmid=.5*(x0+x1),.5*(z0+z1)
        height=min(dy,hy)
        half=[.5*(x1-x0),height,.5*(z1-z0)]
        volume=8.*math.prod(half)
        if not 0.<volume<c["volume"]:
            raise ValueError("invalid surge box displacement")
        center=[cx+xmid,cy+c["dy"]*xmid-hy+height,cz+c["dz"]*xmid+zmid]
        c["volume"]-=volume
        c["recess"]=len(cells)
        cells.append(dict(c,half=half,center=center,volume=volume,remote=True,recess=-1,host=owner))
        tap["cell"]=c["recess"]
        tap["radius"]=min(tap["radius"],min(half)*.15)
        # Seat the entire circular strainer inside the well. A nominal
        # centre on a material boundary is moved inward by its clearance.
        radius=tap["radius"]
        def inset(v,h):return min(h-radius,max(radius-h,v))
        tap["point"]=[inset(px-xmid,half[0]),-height+min(.004,.06*height)+radius,inset(pz-zmid,half[2])]


def joint(a,b):
    """Return signed coordinates of the opening in the two local prisms."""
    if a["remote"] or b["remote"]:
        return None
    for side in (1,-1):
        a1,a2=(a,b) if side>0 else (b,a)
        low=max(a1["a"],a2["a"])
        high=min(a1["b"],a2["b"])
        if abs(a1["hi"]-a2["lo"])<.004 and high-low>.002:
            q=(low+high)*.5
            ports=[(sign*c["half"][0],c["half"][2]*(2.*(q-c["a"])/(c["b"]-c["a"])-1.))
                   for c,sign in ((a1,1),(a2,-1))]
            width=min(2.*c["half"][2]*(high-low)/(c["b"]-c["a"]) for c in (a,b))
            return (*ports[::side],width)
        left=max(a1["lo"],a2["lo"])
        right=min(a1["hi"],a2["hi"])
        if abs(a1["b"]-a2["a"])<.004 and right-left>.01:
            x=(left+right)*.5
            ports=[(x-c["center"][0],sign*c["half"][2]) for c,sign in ((a1,1),(a2,-1))]
            return (*ports[::side],right-left)
    return None


def bottom(c):
    """Lowest height of the lower skin, at the end to which the bay droops."""
    return c["center"][1]-c["half"][1]-abs(c["dy"])*c["half"][0]


def sump(c,end=0):
    """Station and chord fraction of that corner, one tenth of the bay inside it."""
    if c["remote"]:return None
    side=end or (-1. if c["dy"]>0. else 1.)
    return c["center"][0]+.9*side*c["half"][0],.5*(c["a"]+c["b"])


def gallery(cells,station):
    x,q=station
    return next(i for i,c in enumerate(cells) if not c["remote"] and c["bank"]<0 and
                c["lo"]<x<c["hi"] and c["a"]<q<c["b"])


def plumbing(cells,pumps,config):
    # Each receiver is fed through non-return flaps. Ordinary lightening
    # holes communicate in both directions. The inlet cell itself is the
    # captured volume; it is not added a second time to the parent tank.
    receivers={q["cell"] for q in pumps}
    lines=[]
    neighbours=[set() for _ in cells]
    def connect(i,j,mode,pair=None,intake=None,branches=1):
        a,b=cells[i],cells[j]
        end1,end2,width=pair or ((0.,0.),(0.,0.),.22)
        if intake:
            x,q=intake
            end1=(x-a["center"][0],a["half"][2]*(2.*(q-a["a"])/(a["b"]-a["a"])-1.))
            # The mouth stands against the end rib, one tenth of the bay or
            # its own width inside it.
            mouth=min(.022,.3*a["half"][0],.3*a["half"][2])
            edge=a["half"][0]-1.1*mouth
            if abs(end1[0])>edge:end1=(math.copysign(edge,end1[0]),end1[1])
            width=min(width,mouth/.22)
        r=min(.038,width*.22,.315*min(a["half"][1],b["half"][1]))
        if mode in ("pump","valve","scavenge","motive"):r=min(.022,r)/math.sqrt(branches)
        if mode=="pump":
            mode="flap" if "pack" in config and a["bay"]<0 else config.get("transfer","pump")
        def floor(p,c):
            return c["center"][1]+c["dy"]*p[0]-c["half"][1]
        y1,y2=floor(end1,a),floor(end2,b)
        def point(p,c,y):
            height=max(y1,y2)-y if pair else 0.
            return [p[0],-c["half"][1]+height+1.05*r,p[1]]
        if pair:
            avail=min(y+2.*c["half"][1] for c,y in ((a,y1),(b,y2)))-max(y1,y2)
            if avail<.002:return
            r=min(r,avail*.39)
        lines.append((i,j,mode,point(end1,a,y1),point(end2,b,y2),r))
        neighbours[i].add(j)
        if mode=="hole":neighbours[j].add(i)

    def protected(i):
        return i in receivers and not {"rib_checks","pack","mains"}&config.keys()
    for i,a in enumerate(cells):
        if "host" in a:
            j=a["host"]
            b=cells[j]
            x=a["center"][0]-b["center"][0]
            z=a["center"][2]-b["center"][2]-b["dz"]*x
            # Bottom flaps in the forward and aft walls of the box.
            for end in (-a["half"][2],a["half"][2]):
                connect(j,i,"check",((x,z+end),(0.,end),2.*a["half"][0]))
            continue
        for j,b in enumerate(cells[:i]):
            if a["aux"]!=b["aux"]:continue
            if a["bank"]!=b["bank"]:
                if "pack" not in config:continue
                # The outer compartment is downstream of the non-return
                # baffle. It cannot drain backwards into either main bay.
                src,dst=(i,j) if a["bank"]<0 else (j,i)
                face=joint(cells[src],cells[dst])
                if face:connect(src,dst,"check",face)
                continue
            face=joint(a,b)
            if face is None:continue
            if protected(i) and protected(j):continue
            if protected(i):connect(j,i,"check",(face[1],face[0],face[2]))
            else:connect(i,j,"check" if protected(j) else "hole",face)
    if "rib_checks" in config:
        # Low openings spaced along the common rib. The partition count
        # and the number of check valves need not coincide.
        rib=max(c["hi"] for c in cells if c["bank"]==0)
        front=min(c["a"] for c in cells if c["bank"]==0)
        back=max(c["b"] for c in cells if c["bank"]==0)
        for k in range(config["rib_checks"]):
            q=front+(back-front)*(k+.5)/config["rib_checks"]
            def at(edge):
                return next(j for j,c in enumerate(cells) if c[edge]==rib and c["a"]<=q<c["b"])
            i,j=at("lo"),at("hi")
            def point(c,sign):
                return (sign*c["half"][0],c["half"][2]*(2.*(q-c["a"])/(c["b"]-c["a"])-1.))
            connect(i,j,"check",(point(cells[i],-1),point(cells[j],1),.25))
    # Separate mains, flaps, and cells beyond a stowed leg have lines
    # through the service gallery. No orifice crosses a dry wheel well.
    def distance(i,j):
        return math.dist(cells[i]["center"],cells[j]["center"])
    reached=receivers.copy()
    while len(reached)<len(cells):
        more={i for i,n in enumerate(neighbours) if n&reached}
        if not more-reached:
            i,j=min(((i,j) for i in range(len(cells)) if i not in reached for j in receivers),
                    key=lambda ij:(distance(*ij),ij))
            if "pack" in config:
                # The flap empties into a main. A small isolated inboard
                # lobe uses the nearest main gallery, not a third DC pump.
                i,j=min(((a,b) for a in range(len(cells)) if a not in reached for b in reached
                          if cells[b]["bank"]<0 and not cells[b]["remote"]),
                         key=lambda ij:(distance(*ij),ij))
                if cells[i]["bay"]<0:connect(i,gallery(cells,config["pack"]["main_inlet"]),"pump")
                else:connect(i,j,"hole")
                reached.add(i)
                continue
            # The line starts in the sump of the tank it drains, not in the
            # bay that happens to lie next to the receiver.
            tank={i}
            while grown:={b for a in tank for b in neighbours[a]}|{b for b,n in enumerate(neighbours) if n&tank}:
                if grown<=tank:break
                tank|=grown
            low=min(tank,key=lambda k:(bottom(cells[k]),k))
            mode="valve" if cells[i]["aux"] else "pump"
            # An auxiliary manifold has a valve to every main tank it can feed.
            served=[j]
            if cells[i]["aux"] and "mains" in config:
                served=[min((q for q in receivers if cells[q]["bank"]==b),key=lambda q:distance(low,q))
                        for b in range(len(config["mains"]))]
            for q in served:connect(low,q,mode,intake=sump(cells[low]),branches=len(served))
            if cells[i]["aux"] and config.get("branch_pumps",1)>1 and len(tank)>1:
                # The plan shows a second pump. Put it at the other end.
                ends=[k for k in tank if abs(cells[k]["center"][0]-cells[low]["center"][0])>
                      .8*max(abs(cells[q]["center"][0]-cells[low]["center"][0]) for q in tank)]
                other=min(ends,key=lambda k:(bottom(cells[k]),k))
                for q in served:connect(other,q,mode,branches=len(served),
                                        intake=sump(cells[other],math.copysign(1.,cells[other]["center"][0]-cells[low]["center"][0])))
            reached|=tank
        reached|=more
    if "pack" in config:
        # A separate DC transfer pickup in the leading edge and in the
        # centre compartment. The pneumatic flap line is above.
        receiver=pumps[0]["cell"]
        for station in config["pack"]["transfer_inlets"]:
            connect(gallery(cells,station),receiver,"pump",intake=station)
    elif "transfer" in config:
        # A low scavenge pickup in the donor row, in addition to passive
        # flappers around the receiver. Normal operation needs pump power.
        for j in sorted(receivers):
            other=[i for i,c in enumerate(cells) if i not in receivers and
                   c["bank"]==-1 and not c["aux"] and not c["remote"]]
            if other:
                i=min(other,key=lambda i:(cells[i]["center"][1]-cells[i]["half"][1],distance(i,j)))
                if j not in neighbours[i]:connect(i,j,"pump")
    if "pack" not in config:
        # Where the lower skin falls below the strainer of the installed pump,
        # a scavenge pickup at the lowest corner returns that liquid to the bay
        # of the pump. It stops with that pump, or with the accessory drives of
        # the engines where a manual names their pump as the source of motive
        # fuel. "scavenge" in wing-feed.json holds the types with a source. For
        # the rest the pickup is assumed. Its place
        # is fitted, its flow is at most the rating of the engines on that pump.
        for group in tanks(cells,lines):
            low=min(group,key=lambda k:(bottom(cells[k]),k))
            served={}
            for q in pumps:
                if q["cell"] in group:served.setdefault(q["engines"],[]).append(q)
            for taps in served.values():
                if any(low in (q["cell"],cells[q["cell"]].get("host")) for q in taps):continue
                strainer=min(cells[q["cell"]]["center"][1]+q["point"][1]-q["radius"] for q in taps)
                if bottom(cells[low])>=strainer:continue
                near=min(taps,key=lambda q:distance(low,q["cell"]))
                connect(low,near["cell"],config["scavenge_drive"],intake=sump(cells[low]))
    return lines


def tanks(cells,lines):
    """Bays that share liquid through holes and flaps."""
    owner=list(range(len(cells)))
    def root(i):
        while owner[i]!=i:i=owner[i]
        return i
    for i,j,mode,*_ in lines:
        if mode in ("hole","check"):owner[root(i)]=root(j)
    groups={}
    for i in range(len(cells)):groups.setdefault(root(i),set()).add(i)
    return list(groups.values())


def network(key,spec,layout):
    if not layout["wing"]:return None
    config=dict(CONFIG.get(key,{}))
    config["model_spars"]=REFERENCE["model_spars"].get(key,{})
    config["scavenge_drive"]=REFERENCE["scavenge"].get(key,{}).get("drive","scavenge")
    config["outer"]=ft.wing_cells.plans().get(key,{}).get("wing_branch",{}).get("names",[])
    regions=reservoirs(spec,layout,config)
    cells=cells_for(spec,layout,config,regions)
    pumps=inlet_positions(spec,layout,config,regions,cells)
    # Retain explicit service compartments where the plans have them.
    # Otherwise intersect the measured pump installation with its bay.
    if "mains" not in config and ((layout["panels"] and not regions) or not ("ports" in config or regions)):
        seat(layout,cells,pumps,spec["plan"])
    links=plumbing(cells,pumps,config)
    volume=sum(c["volume"] for c in cells)
    if not math.isclose(volume,layout["volume"][1],rel_tol=1.e-7):
        raise ValueError("wing volume changed during partitioning")
    return cells,links,pumps


def generate(fleet,layouts,val):
    # The native build embeds the same stations and bores that produced
    # the measured volumes. This path has no third-party dependencies.
    boxes,pipes,ports,plans=[],[],[],[]
    report=io.StringIO()
    csvout=csv.writer(report,lineterminator="\n")
    csvout.writerow(["aircraft","cells_per_wing","holes","checks","pumped","pump_cell_litres","feed_zone_equivalent_litres",
                   "collector_geometry","feed_volume_basis","basis","reference","scavenge","scavenge_basis"])
    vec=lambda v:"{"+",".join(map(val,v))+"}"
    for key,layout in layouts.items():
        try:
            net=network(key,fleet[key],layout)
        except (ValueError,AssertionError) as e:
            raise ValueError(f"{key}: {e}") from e
        if not net:
            csvout.writerow([key,0,0,0,0,"","","","","no wing fuel","",0,""])
            continue
        cells,links,pumps=net
        where=[len(boxes),len(cells),len(pipes),len(links),len(ports),len(pumps)]
        details=CONFIG.get(key,{})
        if pack:=details.get("pack"):
            j=gallery(cells,pack["main_inlet"])
            where.extend([j,val(sum(pack["open_range_lb"])*.5*.45359237),
                          val(pack["pack_psi"]*6894.757293),val(pack["flap_psi"]*6894.757293)])
        plans.append(f'    {{"{key}", '+", ".join(map(str,where))+"},")
        for c in cells:
            fields=[vec(c["center"]),vec(c["half"]),val(c["dy"]),val(c["dz"]),val(c["volume"]),
                    str(c["bay"]),str(c["panel"]),str(c["bank"]),str(c["aux"]).lower()]
            if c.get("recess",-1)>=0 or "host" in c:
                fields.extend([str(c.get("recess",-1)),str(c.get("host",-1))])
            boxes.append('    {'+",".join(fields)+"},")
        for i,j,mode,a,b,r in links:
            pipes.append(f'    {{{i},{j},WingValve::{mode},{vec(a)},{vec(b)},{val(r)}}},')
        for q in pumps:
            fields=[str(q["cell"]),vec(q["point"]),val(q["radius"]),str(q["engines"])]
            if details.get("opposed"):fields.append("true")
            ports.append('    {'+",".join(fields)+"},")
        modes=[r[2] for r in links]
        banks=sorted({c["bank"] for c in cells if c["bank"]>=0})
        usable=fleet[key]["fuel_capacity_kg"]*layout["tanks"][1]["share"]*1000./ft.DENSITY
        by_bank=[usable*sum(c["volume"] for c in cells if c["bank"]==i)/layout["volume"][1] for i in banks]
        basis=REFERENCE["model_spars"].get(key,{}).get("drawing")
        if not basis:basis="wing-feed.json" if key in CONFIG else "model wing stations and structural web rows"
        method="fitted wet compartment"
        if all("host" in cells[t["cell"]] for t in pumps):
            method="installed pump and "+("wet panel" if layout["panels"] else "material grid")
        measure=""
        if "feed_usable_l" in details:measure="published usable litres"
        elif "feed_usable_us_gal" in details:measure="published usable quantity converted from US gal"
        elif "feed_ground_us_gal" in details:measure="ground quantity converted from US gal"
        elif "mains" in details:measure="tank-plans.json"
        elif banks:measure="model volume fit"
        reference=details.get("capacity_source",details.get("source",""))
        powered=sum(modes.count(m) for m in ("pump","valve","electric","ejector","flap","scavenge","motive"))
        csvout.writerow([key,len(cells),modes.count("hole"),modes.count("check"),powered,
                         " / ".join(f'{1000*cells[q["cell"]]["volume"]:.3f}' for q in pumps),
                         " / ".join(f"{v:.3f}" for v in by_bank),
                         method,measure,basis,reference,modes.count("scavenge")+modes.count("motive"),
                         "" if not {"scavenge","motive"}&set(modes) else "documented" if key in REFERENCE["scavenge"] else "assumed"])
    out=["// SPDX-License-Identifier: GPL-3.0-or-later","// Generated by tools/wing_feed.py via tools/aircraft.py. Right wing, SI units."]
    for header,items in [("WingPocket pockets",boxes),("WingPassage passages",pipes),("WingPickup pickups",ports),("WingPlan plans",plans)]:
        out += ["constexpr "+header+"[] = {",*items,"};"]
    return "\n".join(out)+"\n",report.getvalue()
