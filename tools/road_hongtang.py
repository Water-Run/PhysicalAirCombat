# SPDX-License-Identifier: GPL-3.0-or-later
"""Hongtang crossing in the local frame of its two mapped carriageways.

Inputs are the installed BL01/SP01/WL01 survey, plus OSM ways 50477856,
637730458. Re-cook the distance and collision copies together. The length
of both access roads is retained; only the paired water section is widened.
See docs/strait-bridge-survey.md for the measured and fitted dimensions.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import shutil
import struct

import numpy as np
import shards
from scipy.spatial import cKDTree

from road_levels import Crossing, far_points, json_at, patch_roads, rebuild_far, spans
from strait_pages import CITY


# © OpenStreetMap contributors. Coordinates in longitudinal order.
WAYS=(
    ((119.2118465,26.0743527),(119.2220214,26.0767727),(119.2250088,26.0774053),
     (119.2262164,26.0776791),(119.2286201,26.0782296)),
    ((119.2118052,26.0744902),(119.2220124,26.0768310),(119.2254691,26.0776339),
     (119.2269723,26.0779830),(119.2286253,26.0783794)),
)
SITE=Crossing("hongtang","洪塘大桥",26.07732,119.22442,75.71,
              (-291.,109.),(-241.,59.),18.8,2.65,23.75,1700.)
TOWER=-91.
CARRIAGEWAY=16.75
HALF=23.75
MEDIAN=.035
CODE="fuzhou"


def projected(rows):
    local=(np.asarray(rows)-[SITE.lon,SITE.lat])*SITE.metric*[1.,-1.]
    return local @ SITE.frame[::2,::2].T


AXES=[projected(points) for points in WAYS]


def axis(station):
    return .5*sum(np.interp(station,q[:,0],q[:,1]) for q in AXES)


def smooth(x,a,b):
    u=np.clip((x-a)/(b-a),0.,1.)
    return u*u*(3.-2.*u)


def gain(x):
    return smooth(x,-1250.,-1020.)*(1.-smooth(x,109.,213.))


# Endpoints shared with the main deck, in OSM travel order. The middle
# branch shares way 941120676's intermediate node.
RAMP_WAYS={
    941120676:((119.2262164,26.0776791),(119.2275959,26.0753198)),
    941120678:((119.2277025,26.0799131),(119.2254691,26.0776339)),
    1417172716:((119.2267713,26.0776658),(119.2282958,26.0780474)),
}


def branches(data):
    from bridge_links import directed
    origins=data[:,:,:2].mean(axis=2)
    return [directed(origins,*projected(geo)) for geo in RAMP_WAYS.values()]


def join(city,info,raw,select,source,changed):
    from bridge_links import ramp
    plates=source.copy()
    plates[select]=SITE.local(info,changed)
    links=branches(plates)
    sign=plates[:,1,0,0]>plates[:,0,0,0]
    parents=[np.flatnonzero(select&sign),np.flatnonzero(select&~sign),links[0]]
    open_ids=[];measure={}
    for way,chain,parent,reverse in zip(RAMP_WAYS,links,parents,(False,True,False)):
        opened,report=ramp(plates,chain,parent,reverse)
        open_ids.extend(opened)
        measure[str(way)]=report
    active=np.unique(np.concatenate(links))
    before=raw[active,:24].reshape(-1,2,4,3).copy()
    after=convert(plates[active],info)
    after[:,:,:,[0,2]]=before[:,:,:,[0,2]]
    # Rebuild the openings only inside the shared junction. Both the
    # render pass and the collision hull remove the parapet here.
    raw[open_ids,24]=0.
    raw[active,:24]=after.reshape(-1,24)
    return before,after,np.array(open_ids),active,measure


def branch_columns(city):
    raw=spans(city/(CODE+".spans"))
    info=json_at(city/(CODE+".json"))
    plates=SITE.local(info,raw[:,:24].reshape(-1,2,4,3))
    chains=branches(plates)
    ids=np.concatenate(chains)
    centers=plates[ids,:,:2].mean(axis=(1,2))
    rows=np.fromfile(city/(CODE+".blocks"),dtype="<f4",offset=40).reshape(-1,10)
    sel=np.flatnonzero((rows[:,9]==3.)&(rows[:,7]==5.))
    local=SITE.local(info,rows[sel][:,[0,2,1]])
    dist,ref=cKDTree(centers[:,::2]).query(local[:,::2])
    mask=dist<.025
    supports=[]
    for row,k in zip(sel[mask],ref[mask]):
        if not np.isclose(rows[row,8],.57,atol=.001):continue
        p=plates[ids[k]]
        x,_,z=centers[k]
        bottom=float(p[:,2:,1].mean())
        a,b=p.mean(axis=0)[2:]
        # Blank the legacy head where it was touching a branch end, even
        # if there is no room for a replacement bearing under the ramp.
        if raw[ids[k],24]<=.01 or bottom-rows[row,2]<1.8:continue
        supports.append(([x,float(rows[row,2]),z],[x,bottom-.525,z],a,b))
    return sel[mask].tolist(),supports


def records(city):
    # A changed OSM extract may alter the number or order of spans.
    # Match both axes and source directions, never a hardcoded row number.
    info=json_at(city/(CODE+".json"))
    raw=spans(city/(CODE+".spans"))
    data=SITE.local(info,raw[:,:24].reshape(-1,2,4,3))
    centre=data[:,:,:2].mean(axis=2)
    x,_,z=centre.mean(axis=1).T
    along=np.diff(centre[:,:,0],axis=1)[:,0]
    across=np.diff(centre[:,:,2],axis=1)[:,0]
    take=np.zeros(len(raw),bool)
    for sign,q in zip((1.,-1.),AXES):
        margin=np.abs(z-np.interp(x,q[:,0],q[:,1]))
        use=(x>=q[0,0])&(x<=q[-1,0])&(sign*along>3.5*np.abs(across))&(margin<.6)
        # Check the endpoints as well as the centroid. Flaring ramps
        # under the main deck are separate physical structures.
        edge=centre[:,:,2]-np.interp(centre[:,:,0],q[:,0],q[:,1])
        use &= np.max(np.abs(edge),axis=1)<.75
        stations=centre[use,:,0]
        if not len(stations) or stations.min()>-1290. or stations.max()<426.:
            raise ValueError("Re-register Hongtang paths after a municipal map update")
        if np.max(np.diff(np.sort(stations.ravel())))>21.:
            raise ValueError("Gap in the paired source paths")
        take|=use
    return info,raw,take,data


def convert(local,info):
    lat,lon=info["origin"]
    coords=local@SITE.frame
    coords[...,::2]=(coords[...,::2]/SITE.metric-[lon-SITE.lon,SITE.lat-lat])*info["scale"]
    return coords.astype("<f4")


def fit(plates):
    # Preserve original junctions. The two decks have different samples,
    # so project each edge to the same station profile independently.
    out=plates.copy()
    centre=plates[:,:,:2].mean(axis=2)
    x=centre[:,:,0]
    sign=np.sign(x[:,1]-x[:,0])[:,None,None]
    k=gain(x)
    target=18.71+3.16*np.exp(-((x-TOWER)/421.)**2)
    depth=1.79+.93*(1.-smooth(np.abs(x-TOWER),180.,228.))
    side=axis(x)[:,:,None]+sign*np.array([MEDIAN,CARRIAGEWAY,MEDIAN,CARRIAGEWAY])
    # The western bank used to climb 7% at the first deck seams.
    # Keep the terminal and ease to the long viaduct on a fitted cubic.
    western=np.clip((x+1300.)/268.,0.,1.)
    approach=12.09+(18.72-12.09)*western**2*(3.-2.*western)
    approach+=.039*268.*western*(1.-western)**2
    y=np.where(x<-1032.,approach,target)
    weight=smooth(x,-1298.,-1273.)*(1.-smooth(x,109.,213.))
    below=plates[:,:,0,1]-plates[:,:,2,1]
    thickness=below+(depth-below)*smooth(x,-1272.,-1174.)
    out[:,:,0:2,1]+=weight[:,:,None]*(y[:,:,None]-out[:,:,0:2,1])
    out[:,:,2:4,1]+=weight[:,:,None]*((y-thickness)[:,:,None]-out[:,:,2:4,1])
    out[:,:,:,0]+=k[:,:,None]*(x[:,:,None]-out[:,:,:,0])
    out[:,:,:,2]+=k[:,:,None]*(side-out[:,:,:,2])
    return out,weight


def site_supports(city):
    # Keep source indices unchanged for rail and tunnel replacements.
    # Old piers are omitted in both native drawing and scenery contacts.
    src=city/(CODE+".blocks")
    with src.open("rb") as fp:
        tag,n,*_=struct.unpack("<4sI4d",fp.read(40))
        raw=np.fromfile(fp,dtype="<f4").reshape(-1,10)
    if tag!=b"BL01" or n!=len(raw):raise ValueError(src)
    info=json_at(city/(CODE+".json"))
    p=SITE.local(info,raw[:,[0,2,1]])
    x,y,z=p.T
    distance=np.minimum.reduce([np.abs(z-np.interp(x,q[:,0],q[:,1])) for q in AXES])
    both=np.isclose(raw[:,8],.57,atol=.001)|np.isclose(raw[:,8],.63,atol=.001)
    mask=(raw[:,9]==3.)&(raw[:,7]==5.)&both&(distance<.32)&(x>-1280.)&(x<213.)
    ids=np.flatnonzero(mask)
    centres,multiplicity=np.unique(p[mask,::2],axis=0,return_counts=True)
    if len(centres)<60 or not np.all(multiplicity==2):raise ValueError("Review the original bearings")
    return {CODE:dict(count=int(n),skip=ids.tolist())}


def cook(city:Path,dest:Path):
    if city.resolve()==dest.resolve():raise ValueError("Choose a staging directory")
    info,raw,select,source=records(city)
    old=raw[select,:24].reshape(-1,2,4,3).copy()
    new,k=fit(source[select])
    changed=convert(new,info)
    changed[k==0.]=old[k==0.]
    target_ids=np.flatnonzero(select)
    raw[target_ids,:24]=changed.reshape(-1,24)
    ramp_before,ramp_after,opened,ramps,measure=join(city,info,raw,select,source,changed)
    print(measure)
    dest.mkdir(parents=True,exist_ok=True)
    (dest/(CODE+".spans")).write_bytes(struct.pack("<4sI",b"SP01",len(raw))+raw.tobytes())
    shutil.copyfile(city/(CODE+".roads"),dest/(CODE+".roads"))
    (dest/"bridges.batches").write_bytes(shards.read(city,"bridges.batches"))
    patch_roads(dest/(CODE+".roads"),old,changed,lanes=4,openings=np.isin(target_ids,opened))
    patch_roads(dest/(CODE+".roads"),ramp_before,ramp_after,openings=np.isin(ramps,opened))
    rebuild_far(dest,[far_points(old,info),far_points(ramp_before,info)],
                [far_points(changed,info),far_points(ramp_after,info)],lateral=True)
    print("Hongtang registered",len(old),"spans; adjusted",int(np.any(k>0.,axis=1).sum()))

def route(city):
    """Return the adjusted, unbroken decks in each travel direction."""
    info=json_at(city/(CODE+".json"))
    raw=spans(city/(CODE+".spans"))
    rows=SITE.local(info,raw[:,:24].reshape(-1,2,4,3))
    c=rows[:,:,:2].mean(axis=2)
    direction=np.sign(c[:,1,0]-c[:,0,0])
    selected=[]
    for sign,q in zip((1.,-1.),AXES):
        t=c[:,:,0]
        source=np.interp(t,q[:,0],q[:,1])
        target=axis(t)+sign*(CARRIAGEWAY+MEDIAN)*.5
        curve=source+gain(t)*(target-source)
        hit=(direction==sign)&(t.min(axis=1)>=q[0,0]-.04)&(t.max(axis=1)<=q[-1,0]+.04)
        hit&=np.all(np.abs(c[:,:,2]-curve)<.21,axis=1)
        path=rows[hit]
        if not len(path):raise ValueError("Hongtang has not been profiled")
        path=path[np.argsort(path[:,:,0,0].mean(axis=1))]
        if sign<0:path=path[:,::-1]
        section=path[:,:,:2].mean(axis=2)
        error=np.linalg.norm(section[1:,0]-section[:-1,1],axis=1)
        if np.max(error,initial=0.)>.024:raise ValueError(("Broken ramp seam",float(error.max())))
        selected.append((sign,path))
    return selected


def crossing(city,structure):
    """H-frame, self-anchoring cable pair and 50 + 150 + 150 + 50 m span."""
    from civic_geometry import surface
    b=structure(city,SITE,with_deck=False)
    b.result["retired"]=site_supports(city)
    extra,supports=branch_columns(city)
    retired=b.result["retired"][CODE]
    retired["skip"]=sorted(set(retired["skip"]).union(extra))
    for foot,bearing,u,v in supports:
        b.strut(foot,bearing,1.362,1.94,13)
        b.strut(np.array(u)-[0.,.34,0.],np.array(v)-[0.,.34,0.],1.982,.764,13)
    b.result["source"]=[50477856,637730458,*RAMP_WAYS]
    b.result["system"]="self-anchored suspension"
    paths=route(city)
    b.sections=np.concatenate([rows for _,rows in paths])
    b.centre=b.sections[:,:,:2].mean(axis=2)

    def width(x):
        return b.cut(x)[2]+(HALF-CARRIAGEWAY)*gain(x)

    def underside(x):
        a,z=b.centre[:,0,0],b.centre[:,1,0]
        ids=np.flatnonzero((a<=x)&(x<=z))
        if not len(ids):raise ValueError(("Outside carriageway",x))
        t=(x-a[ids])/(z[ids]-a[ids])
        levels=b.sections[ids,:,2:4,1].mean(axis=2)
        return float(np.min(levels[:,0]+t*(levels[:,1]-levels[:,0])))

    def transverse(x,y,half,dx,dy,tone=13):
        z=axis(x)
        b.strut([x,y,z-half],[x,y,z+half],dx,dy,tone)

    # A separate walk and cycle deck sits outside each carriageway. Its
    # inner edge follows every mapped end section, even through the tapers.
    for sign,path in paths:
        for plate in path:
            edge=plate[:,1,:]
            heights=edge[:,1]+.115
            start=115. if sign>0 else 76.
            extra=(HALF-CARRIAGEWAY)*gain(edge[:,0])*(1.-smooth(edge[:,0],start,start+47.))
            if max(extra)<.12:continue
            hull=[]
            rail=[]
            for j,(x,y,z) in enumerate(edge):
                outward=z+sign*max(.11,extra[j])
                for level in [heights[j]-.893,heights[j]]:
                    # Both carriageways run towards increasing station in
                    # this frame. Keep the lateral axis right handed on
                    # either side, including the tapered end panels.
                    for side in sorted((z-sign*.018,outward),reverse=True):
                        hull.append(b.xyz([x,level,side]))
                rail.append(np.array([x,heights[j],outward]))
            b.result["hulls"].append(hull)
            b.result["paint"].append(16)
            for dy,diameter in [(-.69,.25),(.396,.068),(1.09,.113)]:
                b.line(rail[0]+[0.,dy,0.],rail[1]+[0.,dy,0.],diameter,0)
            for u in (0.,.33,.67):
                foot=rail[0]*(1-u)+rail[1]*u
                b.line(foot,foot+[0.,1.09,0.],.12,0)
            # Transverse brackets for the projecting pedestrian deck.
            tip=.58*rail[0]+.42*rail[1]
            web=plate[:,3].mean(axis=0)
            b.line(web,tip-[0.,.73,0.],.419,0)

    # River foundations connect the underside to the local bed. The two
    # 150 m openings remain clear of intermediate generic support blocks.
    def pier(x,head,anchor=False):
        mid,_,_=b.cut(x)
        bottom=underside(x)+.103
        ledge=width(x)*.88
        transverse(x,bottom-.85,ledge,head,1.91,13)
        for side in [-1.,1.]:
            z=mid+side*ledge*.559
            dx,_,dz=np.array([x,0.,z])@SITE.frame
            h=surface(SITE.lat-dz/SITE.metric[1],SITE.lon+dx/SITE.metric[0])
            base=min(bottom-3.6,max(-2.,h-.93))
            b.strut([x,base-1.61,z],[x,bottom-2.89,z],head*.69,head*.85,13)
            b.strut([x,bottom-3.12,z],[x,bottom-1.65,z],head*.69,head*.85,13,1.47)
            if anchor:
                b.strut([x,base-1.73,z],[x,base+1.52,z],head*1.68,head*1.79,15)
                b.strut([x,base+1.52,z],[x,base+1.99,z],head*1.48,head*1.63,13)

    for x in np.linspace(-1252.,TOWER-240.,24):pier(float(x),3.66)
    for distance in (-200.,-150.,150.,200.):pier(TOWER+distance,5.89,True)
    pier(TOWER+240.,4.07)
    # Next to the ring-road underpass the original ramp columns remain.
    # Do not span the slip lanes with the full-width approach crossbeam.

    mid=float(axis(TOWER))
    level=underside(TOWER)
    cap=72.84
    transverse(TOWER,level-1.58,25.,6.41,3.49,13)
    transverse(TOWER,cap-6.55,23.,4.,5.5,13)
    for sign in (-1.,1.):
        z=mid+sign*25.06
        b.strut([TOWER,-1.3,z],[TOWER,2.16,z],11.46,12.21,13)
        b.strut([TOWER,2.16,z],[TOWER,level,z],7.31,6.59,13,.76)
        b.strut([TOWER,level-.52,z],[TOWER,cap,z],5.59,5.14,13,.759)
        b.strut([TOWER,cap-.42,z],[TOWER,cap+1.16,z],4.61,5.04,14)
        b.beacon([TOWER,cap+1.42,z])
        # Photographic fit of the cable curve and hanger count, not an
        # engineering specification. Every first/last hanger hits a walk.
        for lateral in (-1.,1.):
            def cable(ds):
                x=TOWER+lateral*ds
                t=ds/200.
                side=mid+sign*25.06
                end_z=axis(TOWER+lateral*200.)+sign*21.64
                low=b.cut(TOWER+lateral*200.)[1]+1.64
                y=low+(cap+.73-low)*(1.-t)**2
                return np.array([x,y,side+t*(end_z-side)])
            poly=[cable(a) for a in np.linspace(0.,200.,49)]
            for a,c in zip(poly,poly[1:]):b.line(a,c,.558,1)
            for ds in np.linspace(12.5,175.,14):
                x=TOWER+lateral*ds
                y=b.cut(x)[1]+.186
                offset=axis(x)+sign*22.88
                top=cable(ds)
                b.line(top,[x,y,offset],.132,0)
                b.line(top-[.36,0.,0.],top+[.36,0.,0.],.762,0)
            x=TOWER+lateral*200.
            y=b.cut(x)[1]+.102
            z2=axis(x)+sign*21.67
            b.strut([x,y,z2],[x,y+2.57,z2],2.69,5.76,13,.836)

    tags=[]
    for sign in (-1.,1.):
        pos=b.xyz([TOWER+2.082*sign,cap-6.52,mid])
        direction=b.xyz([sign,0.,0.])
        tags.append({"text":"洪　塘　大　桥","p":pos,"axis":direction,"h":3.39})
    b.result["labels"]=tags
    # Stop kerb furniture before the walk tapers into the ramp nose.
    for x in np.arange(-1047.,74.,32.):
        m,y,_=b.cut(x)
        for side in (-1.,1.):
            b.light([x,y+1.12,m+side*width(x)],.182,0)
            pole=m+side*(width(x)-2.13)
            b.line([x,y+.108,pole],[x,y+8.86,pole],.185,0)
            b.line([x,y+8.73,pole],[x,y+9.04,pole-side*2.61],.126,0)
            b.light([x,y+8.94,pole-side*2.5],.367,0)
    return b.result

def retire(city,zones):
    path=city/"bridge-markers.json"
    if not path.is_file():return
    for item in json_at(path)["sites"]:
        for key,mask in item.get("retired",{}).items():
            if not item["hulls"]:raise ValueError("Bridge replacement has no physical supports")
            zone=zones.setdefault(key,{"count":mask["count"],"skip":[],"walls":{}})
            idx=mask["skip"]
            rows=np.memmap(city/(key+".blocks"),dtype="<f4",offset=40,mode="r").reshape(-1,10)
            if len(rows)!=zone["count"] or mask["count"]!=len(rows):raise ValueError("Stale bridge mask")
            if not idx or idx!=sorted(set(idx)) or idx[0]<0 or idx[-1]>=len(rows):
                raise ValueError("Invalid support IDs")
            if not np.all((rows[idx,9]==3.)&(rows[idx,7]==5.)):raise ValueError("Not a bridge pier")
            zone["skip"]=sorted(set(zone["skip"]).union(idx))

def audit_joins(city):
    from bridge_links import closest
    raw=spans(city/(CODE+".spans"))
    plates=SITE.local(json_at(city/(CODE+".json")),raw[:,:24].reshape(-1,2,4,3))
    centres=plates[:,:,:2].mean(axis=2)
    paths=route(city)
    ids=branches(plates)
    main=[road[:,:,:2].mean(axis=2) for _,road in paths]
    trunk=main+[centres[ids[0]]]
    stats={}
    for way,chain,parent,reverse in zip(RAMP_WAYS,ids,trunk,(False,True,False)):
        nodes=centres[chain]
        endpoint=nodes[-1,1] if reverse else nodes[0,0]
        idx,xz,y=closest(endpoint[None,::2],parent)
        gap=abs(float(endpoint[1]-y[0]))
        ds=np.diff(nodes[:,:,::2],axis=1)[:,0]
        slope=np.abs(np.diff(nodes[:,:,1],axis=1)[:,0])/np.linalg.norm(ds,axis=1)
        seam=np.linalg.norm(nodes[1:,0]-nodes[:-1,1],axis=1)
        at=chain[-1 if reverse else 0]
        if gap>.002 or max(slope)>.055 or max(seam)>.024 or raw[at,24]>.001:
            raise ValueError(("Broken approach",way,gap,float(max(slope)),float(max(seam))))
        stats[str(way)]={"ramp_panels":len(chain),"gap_m":round(gap,6),
                         "max_grade":round(float(max(slope)),6),
                         "centerline_offset_m":round(float(xz[0]),3),
                         "open_parapet_spans":int(np.sum(raw[chain,24]<.001))}
    return stats


def checks(city):
    """Audit all changed deck strips independently from the rendering camera."""
    from civic_geometry import surface
    rows=route(city)
    all_paths=np.concatenate([p for _,p in rows])
    lo=[]; across=[]; abut=[]; seam=[]
    grades=[]
    for sign,p in rows:
        c=p[:,:,:2].mean(axis=2)
        run=np.linalg.norm(np.diff(c[:,:,::2],axis=1),axis=2)[:,0]
        grade=np.abs(np.diff(c[:,:,1],axis=1)[:,0])/run
        x=c[:,:,0].mean(axis=1)
        grades.append(grade[(x>-1252.)&(x<208.)])
        seam.extend(np.linalg.norm(c[:-1,1]-c[1:,0],axis=1).tolist())
        zone=np.abs(x-TOWER)<195.
        sides=p[zone,:,1,2]-axis(c[zone,:,0])
        across.extend((sign*sides+(HALF-CARRIAGEWAY)).ravel().tolist())
        for corners in p[(x>-1200.)&(x<166.)]:
            for t in (.0,.5,1.):
                a=(1.-t)*corners[0]+t*corners[1]
                for edge in a[2:]:
                    u,y,v=edge@SITE.frame
                    ground=surface(SITE.lat-v/SITE.metric[1],SITE.lon+u/SITE.metric[0])
                    lo.append(float(y-ground))
        centre=c[np.abs(x-TOWER)<149.]
        abut.extend(centre[:,:,1].ravel().tolist())
    result={
        "way_ids":[50477856,637730458],
        "approaches":audit_joins(city),
        "registered_spans":len(all_paths),
        "travel_directions":[len(p) for _,p in rows],
        "retired_columns":len(site_supports(city)[CODE]["skip"])//2,
        "retired_ramp_columns":len(branch_columns(city)[0])//2,
        "widest_join_error_m":round(max(seam),6),
        "span_envelope_m":[round(min(across)*2.,3),round(max(across)*2.,3)],
        "max_adjusted_grade":round(float(np.max(np.concatenate(grades))),6),
        "main_pavement_m":[round(min(abut),3),round(max(abut),3)],
        "minimum_suspended_clearance_m":round(min(lo),3),
        "tower_frame_m":[-200.,-150.,0.,150.,200.],
    }
    if min(lo)<=.15 or max(seam)>.024 or min(across)<HALF-.036 or max(across)>HALF+.036:
        raise ValueError(result)
    return result


def write(city:Path,packet):
    for name,data in packet.items():
        (city/name).write_text(json.dumps(data,ensure_ascii=False,sort_keys=name=="landmarks.json",
            separators=(",",":"),allow_nan=False)+"\n",encoding="utf8",newline="\n")


def stage(source:Path,dest:Path):
    """A fitted copy of an installed survey. The original remains intact."""
    if (source/"hongtang.json").is_file():raise ValueError("Use the transport archive before the Hongtang fit")
    if not (dest/"districts.json").is_file():raise ValueError("Supply a complete staged city directory")
    cook(source,dest)
    from road_bridges import Structure
    obj=crossing(dest,Structure)
    bridges=json_at(source/"bridge-markers.json")
    if any(item["key"]==SITE.key for item in bridges["sites"]):raise ValueError("Already present")
    bridges["sites"].append(obj)
    info=checks(dest)
    write(dest,{"bridge-markers.json":bridges,"hongtang.json":{"format":1,"survey":info}})
    manifest=json_at(source/"landmarks.json")
    retire(dest,manifest["zones"])
    write(dest,{"landmarks.json":manifest})
    print(info)


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--city",type=Path,default=CITY)
    parser.add_argument("--output",type=Path)
    parser.add_argument("--check",action="store_true")
    opt=parser.parse_args()
    if opt.check:
        from road_bridges import Structure
        report=checks(opt.city)
        if json_at(opt.city/"hongtang.json").get("survey")!=report:raise ValueError("Stale survey")
        sections=json_at(opt.city/"bridge-markers.json")["sites"]
        stored=next(o for o in sections if o["key"]==SITE.key)
        if stored!=crossing(opt.city,Structure):raise ValueError("Stale bridge members")
        print(report)
    elif opt.output is None:parser.error("Use --output with a complete private copy of the city folder")
    else:stage(opt.city,opt.output)
