# SPDX-License-Identifier: GPL-3.0-or-later
"""Plot a measured airframe silhouette and folding paths in the same frame.

Use the installed geometry and the actual, time-ordered stand traces. The
profile never reads third-party pictures. Optional public sketch stations
use one common scale, with no independent chord or height correction.
"""
import argparse
from html import escape
import json
from pathlib import Path

import numpy as np
from exterior_check import Exterior, ROOT, require
from orthographic import project


def stations(fixture,name,nose):
    """Register the public three-view's pixel stations to the body axes."""
    view=fixture[name]
    scale=fixture["source_px_per_m"]
    require(scale>0,"reference grid")
    data=np.asarray(view["trace"],float)
    require(data.ndim==2 and data.shape[1]==2 and len(data)>2 and
            np.all(data>=0.) and np.all(data<=fixture["preview_px"]),"reference stations")
    z=nose+float(fixture.get("nose_offset_m",0.))
    u,v=((data-view["origin_px"])/scale).T
    if name=="side":return [np.column_stack((z+u,-v))]
    if name=="plan":return [np.column_stack((z+v,sign*u)) for sign in (-1,1)]
    require(name=="front","unknown survey")
    return [np.column_stack((sign*u,-v)) for sign in (-1,1)]


def edge_miss(plane,points,ppm):
    """Nearest silhouette-edge distance at each surveyed point, in metres."""
    occupied=np.zeros((plane["height"],plane["width"]),bool)
    for i,intervals in enumerate(plane["lines"]):
        for a,b in zip(intervals[::2],intervals[1::2]):occupied[i,a:b]=True
    # Include horizontal edges. Endpoints of the scan lines alone would
    # count a wide straight roof as empty between the two side edges.
    along_y=np.argwhere(np.diff(occupied.astype(int),axis=0,prepend=0,append=0))
    along_x=np.argwhere(np.diff(occupied.astype(int),axis=1,prepend=0,append=0))
    require(len(along_y)>0 and len(along_x)>0,"empty footprint")
    edges=np.concatenate((along_y+[0,.5],along_x+[.5,0]))[:,::-1]
    return np.array([np.sqrt(((edges-point)**2).sum(axis=1).min())/ppm for point in points])


def render(key):
    require(key in ("Trident-1E","Tu-154","H-6N"),"unsupported wheel and span geometry")
    model=Exterior(ROOT,key,phase="clean")
    fixture=ROOT/"tools/route_outlines"/(key+".json")
    reference=json.loads(fixture.read_text("utf8")) if fixture.is_file() else None
    meta=json.loads((ROOT/"data/fleet.json").read_text("utf8"))[key]
    source=ROOT/"build/pictures/motion"/(key+"-sweep.jsonl")
    rows=[json.loads(line) for line in source.open(encoding="utf8")]
    require(len(rows)>1000 and max(rows[0]["legs"]+rows[-1]["legs"])<.01 and
            max(min(q["legs"]) for q in rows)>.99,"incomplete gear travel")
    require(all(b["tick"]==a["tick"]+1 for a,b in zip(rows,rows[1:])),"missing sweep ticks")
    width,length=meta["span_m"],meta["length_m"]
    nose=meta["nose_m"]
    ppm=int(1290/(length+1.5))
    z0,z1=min(nose,float(model.lo[2]))-.75,max(nose+length,float(model.hi[2]))+.75
    front=.5*width+.75
    low=min(-meta["contact_m"][0]-.3,model.lo[1]-.16)
    high=model.hi[1]+.55
    paper_w=1460
    h=round(ppm*(high-low))
    span=round(ppm*(2*front))
    top_y=170+h
    front_y=top_y+60+span
    path_y=front_y+h+131
    scale=130.
    path_height=round(scale*(meta["contact_m"][0]+.45))
    paper_h=path_y+path_height+85
    ink,light,grid,body,hot="#153650","#63788b","#dae4e9","#497d9d","#e66532"
    commands=[f'<svg xmlns="http://www.w3.org/2000/svg" width="{paper_w}" height="{paper_h}">',
              '<rect width="100%" height="100%" fill="#fcfdfd"/>',
              '<g font-family="Arial,sans-serif">']
    def text(x,y,s,size=19,col=ink):
        commands.append(f'<text x="{x}" y="{y}" font-size="{size}" fill="{col}">{escape(s)}</text>')
    def line(points,colour=grid,stroke=1):
        xy=" ".join(f"{x:.2f},{y:.2f}" for x,y in points)
        commands.append(f'<polyline points="{xy}" stroke="{colour}" stroke-width="{stroke}" fill="none"/>')
    def lattice(x,y,w,h,step):
        for p in np.arange(x,x+w+.5,step):line([(p,y),(p,y+h)])
        for p in np.arange(y,y+h+.5,step):line([(x,p),(x+w,p)])
    def silhouette(title,y,axis,across,up,bounds):
        plane=project(model,axis,across,up,bounds,ppm)
        w,h=plane["width"],plane["height"]
        x=(paper_w-w)//2
        text(63,y-12,title,18,light)
        lattice(x,y,w,h,ppm)
        sections=[]
        for i,row in enumerate(plane["lines"]):
            for a,b in zip(row[::2],row[1::2]):
                sections.append(f'M{x+a} {y+i}h{b-a}')
        commands.append(f'<path stroke="{body}" stroke-width="1.2" d="{"".join(sections)}"/>')
        if reference:
            groups=stations(reference,title.lower(),nose)
            distances=[]
            for group in groups:
                local=(group-np.array([bounds[0],bounds[3]]))*[ppm,-ppm]
                distances.extend(edge_miss(plane,local,ppm))
                line(local+[x,y],hot,2)
                for u,v in local:
                    commands.append(f'<circle cx="{x+u:.2f}" cy="{y+v:.2f}" r="2.1" fill="{hot}"/>')
            value=f"{len(distances)} sampled edge distances   /   median {np.median(distances):.2f} m   /   max {max(distances):.2f} m"
            text(548,y-12,value,17,light)
            print(title,value)
    text(62,44,meta["name"],30)
    station_label="body excluding probe" if key=="H-6N" else "overall"
    text(64,76,f"Retracted  /  {length:.2f} m {station_label}  /  {width:.2f} m span  /  1 m grid",20,light)
    if reference:
        text(766,43,reference["source"],17,hot)
        text(766,72,f"Orange trace, {1./reference['source_px_per_m']:.2f} m per source pixel. No local stretching.",17,light)
    silhouette("Side",120,0,2,1,[z0,low,z1,high])
    silhouette("Plan",top_y,1,2,0,[z0,-front,z1,front])
    silhouette("Front",front_y,2,0,1,[-front,low,front,high])
    text(63,path_y-68,"Wheel centres and lower skin     /     +x starboard, +z aft",25)
    text(63,path_y-39,"Half-metre grid     /     Orange, teal and purple follow each axle from extension to stowage.",18,light)
    reverse=int(np.argmax([min(row["legs"]) for row in rows]))
    for leg in range(3):
        indices=[i for i,n in enumerate(model.nodes) if n["part"]==13+leg and n["name"]=="wheel"]
        require(len(indices)>0,"missing wheel spin centre")
        group_x=66+leg*458
        positions=[np.array([r["matrices"][str(i)][9:] for r in rows[:reverse+1]][::-1]) for i in indices]
        axis=2 if np.ptp(positions[0][:,2])>np.ptp(positions[0][:,0]) else 0
        other=2-axis
        lo=min(q[:,axis].min() for q in positions)
        hi=max(q[:,axis].max() for q in positions)
        w=425
        s=min(scale,w/(hi-lo+1.04))
        x0=.5*(lo+hi)-w/(2.*s)
        lattice(group_x,path_y,w,path_height,.5*s)
        def xy(x,y):
            return group_x+s*(x-x0),path_y+scale*.2-s*y
        pos=positions[0]
        x=np.linspace(x0,x0+w/s,440)
        probe=np.empty((len(x),3))
        probe[:,axis]=x
        probe[:,other]=pos[-1,other]
        probe[:,1]=low-2.
        ids,xyz=model.cast(probe,[0,1,0])
        line([xy(v[axis],v[1]) for i,v in zip(ids,xyz) if i>=0],body,2)
        for p,colour in zip(positions,(hot,"#008a85","#8055ab")):
            line([xy(v[axis],v[1]) for v in p[::3]],colour,3)
            for point in p[[0,-1]]:
                u,v=xy(point[axis],point[1])
                commands.append(f'<circle cx="{u:.2f}" cy="{v:.2f}" r="5" fill="{colour}"/>')
        text(group_x,path_y-10,["Nose","Port main","Starboard main"][leg])
        text(group_x,path_y+path_height+28,f"Axle 1    {'xyz'[axis]} {pos[0,axis]:+.3f} to {pos[-1,axis]:+.3f} m",19)
        text(group_x,path_y+path_height+54,f"Stowed section at {'xyz'[other]} = {pos[-1,other]:+.3f} m",17,light)
    return "\n".join([*commands,"</g></svg>"])+"\n"


if __name__=="__main__":
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("key")
    cli.add_argument("--out",type=Path,required=True)
    args=cli.parse_args()
    if args.out.suffix.lower()!=".svg":cli.error("--out requires .svg")
    args.out.parent.mkdir(parents=True,exist_ok=True)
    args.out.write_text(render(args.key),encoding="utf8",newline="\n")
    print(args.out)
