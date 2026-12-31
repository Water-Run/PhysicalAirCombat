# SPDX-License-Identifier: GPL-3.0-or-later
"""Keep the upper road clear of the rendered lower tracks on shared bridges.

Match the post-clearance mesh to the actual elevated railway chords in RR02.
Do not move the rail datum, propagate a height across a grade separation,
or put an extra roadway into an underground or split section.
"""
from __future__ import annotations

import struct
import json
from pathlib import Path
import sys
import numpy as np
import shards
from scipy.spatial import cKDTree
from scipy.sparse.csgraph import dijkstra


PAIR_AXES = [
    # key, reference, bearing, half search window, deck width, rise target.
    ("pingtan", 25.6695,119.6462,144.,9850.,8.50, 13.5),
    ("daoqingzhou",25.967,119.4276,132.,3350.,8., 9.5),
]


def rail_page(city, lat, lon, metric, rotation, reach):
    rows=[]
    with shards.stream(city,"railways.rls") as f:
        tag,n=struct.unpack("<4sI",f.read(8))
        if tag!=b"RR02":raise ValueError("Missing RR02")
        for _ in range(n):
            x,z,flags,k=struct.unpack("<iiII",f.read(16))
            if (flags&7)!=1:
                f.seek(64*k,1)
                continue
            data=np.fromfile(f,"<f4",16*k).reshape(-1,16).astype(float)
            x0=(x+.5)*4000.
            z0=(z+.5)*4000.
            a=data[:,[3,7,11]]
            a[:,0]+=x0
            a[:,2]+=z0
            b=a+data[:,[2,6,10]]
            chords=np.stack((a,b),axis=1)
            chords[:,:,0]=((119.-lon)+chords[:,:,0]/100120.)*metric[0]
            chords[:,:,2]=((lat-26.)+chords[:,:,2]/110790.)*metric[1]
            chords=chords@rotation.T
            take=np.max(np.abs(chords.mean(axis=1)[:,::2]),axis=1)<reach+128.
            if take.any():rows.append(chords[take])
    return np.concatenate(rows)


def match_rail(rails, line, spacing=17.5):
    """Closest point along a rail chord, not nearest stored vertex.

    Test both ends and the midpoint. Keep the higher track where two
    parallel centre lines pass under the same upper carriageway.
    """
    centre=rails.mean(axis=1)
    direction=rails[:,1]-rails[:,0]
    axis=direction[:,::2]
    length2=(axis*axis).sum(axis=1)
    a=line[:,0]
    b=line[:,1]
    shape=np.stack((a,(a+b)*.5,b),axis=1)
    change=(b-a)[:,::2]
    normal=change/np.maximum(.001,np.linalg.norm(change,axis=1))[:,None]
    points=shape[:,:,::2].reshape(-1,2)
    index=cKDTree(centre[:,::2])
    _, ids=index.query(points,k=min(9,len(centre)))
    offset=points[:,None]-centre[ids][:,:,::2]
    tangent=axis[ids]
    projections=(offset*tangent).sum(axis=2)/np.maximum(1.e-6,length2[ids])
    parallel=np.abs((tangent*np.repeat(normal,3,axis=0)[:,None]).sum(axis=2))
    t=np.clip(projections,-.5,.5)
    dist=np.linalg.norm(offset-t[:,:,None]*tangent,axis=2)
    valid=(dist<spacing)&(parallel>.962*np.sqrt(length2[ids]))
    # The projection must land close to the chord, not merely at a
    # nearby rail end whose height belongs to another deck station.
    valid&=(np.abs(projections)-.5)*np.sqrt(length2[ids])<2.
    min_dist=np.where(valid,dist,np.inf).min(axis=1)
    valid&=dist<=min_dist[:,None]+5.7
    floor=centre[ids,1]+t*direction[ids,1]
    level=np.where(valid,floor,-np.inf).max(axis=1).reshape(-1,3)
    return level,min_dist.reshape(-1,3)


def find_pairs(city, site, width, rise, collect, rail_city=None):
    chunks=list(collect(city,site))
    original=np.vstack([row for _,_,row in chunks])
    mid=original[:,:,:2].mean(axis=2)
    candidate=np.flatnonzero(np.abs(np.linalg.norm(original[:,0,1]-original[:,0,0],axis=1)-width)<.14)
    rails=rail_page(rail_city or city,site.lat,site.lon,site.metric,site.frame,site.reach)
    level,distance=match_rail(rails,mid[candidate])
    ok=np.isfinite(level).all(axis=1)
    candidate=candidate[ok]
    level=level[ok]
    return chunks,original,mid,candidate,level,distance[ok]


def paired_adjustments(city:Path,site,width,rise,collect,network,rail_city=None):
    chunks,original,mid,ids,rail,distance=find_pairs(city,site,width,rise,collect,rail_city)
    nodes,edges,degree,graph=network(mid)
    # Minimum required rise over rail beds. A mast and transverse arm
    # already occupy part of this height. Do not charge their height
    # twice. Target separation is a scene estimate, not a design value.
    h=mid[ids,:,1]
    endpoints=edges[ids]
    demands=rail[:,[0,2]]+rise-h
    middle=rail[:,1]+rise-h.mean(axis=1)
    excess=np.maximum(0.,middle-demands.mean(axis=1))
    demands+=excess[:,None]
    lift=np.zeros(len(nodes))
    np.maximum.at(lift,endpoints.ravel(),demands.ravel())
    requested=lift.copy()
    # Build the shallowest longitudinal envelope that remains above
    # the rail. A super-source measures slant-limited height in each
    # branch, without coupling unrelated flyovers at a crossing.
    from scipy.sparse import coo_matrix
    n=len(nodes)
    raw=graph.tocoo()
    def through(source,cost,limit):
        q=np.full(len(source),n)
        weights=np.r_[raw.data*limit,cost]
        control=coo_matrix((weights,(np.r_[raw.row,q],np.r_[raw.col,source])),shape=(n+1,n+1)).tocsr()
        return dijkstra(control,directed=False,indices=n)[:n]
    terminal=np.flatnonzero(degree==1)
    active=np.flatnonzero(lift>.001)
    needed=nodes[active,1]+requested[active]
    def cap(grade):
        return through(terminal,nodes[terminal,1]+500.,grade)-500.
    # Use a tighter fit on the long open-water section. If a shore
    # transition is short, admit only enough extra grade to keep the
    # original tie-in height while clearing the lower deck.
    low,high=.034,.09
    if np.any(cap(low)[active]<needed-.0001):
        for _ in range(16):
            trial=(low+high)*.5
            if np.any(cap(trial)[active]<needed):low=trial
            else:high=trial
        limit=high
    else:limit=low
    ceiling=cap(limit)
    desired=500.-through(active,500.-needed,limit)
    lift=np.maximum(0.,np.minimum(ceiling,desired)-nodes[:,1])
    height=lift[edges]
    changed=np.max(height,axis=1)>1.e-6
    # Provide the same rise to all surfaces. Track supports remain
    # registered at their original terrain footprint.
    result={}
    start=0
    for key,indices,rows in chunks:
        section=slice(start,start+len(indices))
        mask=changed[section]
        if mask.any():
            q=height[section][mask]
            result[key]=(indices[mask],q,np.zeros_like(q),np.zeros(len(q),bool))
        start+=len(rows)
    def clearances(elevation):
        data=np.column_stack((elevation[:,0],elevation.mean(axis=1),elevation[:,1]))
        return np.min(data-rail,axis=1)
    after=clearances(h+lift[endpoints])
    old_rails=rail_page(city,site.lat,site.lon,site.metric,site.frame,site.reach)
    previous,_=match_rail(old_rails,mid[ids])
    raw=np.min(np.column_stack((h[:,0],h.mean(axis=1),h[:,1]))-previous,axis=1)
    short=after<rise-.01
    length=np.linalg.norm(np.diff(mid[ids,:,::2],axis=1),axis=2).ravel()
    def rates(z):
        gradient=np.abs(np.diff(z,axis=1).ravel())/np.maximum(.01,length)
        return np.round(np.quantile(gradient,[.5,.95,1.]),5).tolist()
    summary={"key":site.key,"candidate":len(ids),"changed":int(changed.sum()),
             "max_increment_m":round(float(lift.max()),3),"target_rise_m":rise,
             "bound":limit,"road_before":rates(h),"road_after":rates(h+lift[endpoints]),"clipped":int(np.count_nonzero(requested-lift>.01)),
             "short":int(short.sum()),
             "initial":np.round(np.quantile(raw,[0,.05,.50,.95,1.]),3).tolist(),
             "final":np.round(np.quantile(after,[0,.05,.50,.95,1.]),3).tolist()}
    if short.any():
        gap=mid[ids].mean(axis=1)[short]
        summary["trim"]=np.round([gap.min(axis=0),gap.max(axis=0)],3).tolist()
    return result,summary


def paired_network(city,definition,collect,network,rail_city=None):
    for key,lat,lon,bearing,radius,width,rise in PAIR_AXES:
        site=definition(key,key,lat,lon,bearing,(-radius,radius),(-1.,1.),0.,0.,0.,radius)
        yield paired_adjustments(city,site,width,rise,collect,network,rail_city)



def _spatial(rows, x, z):
    a=rows[:,[3,7,11]].astype(float)
    a[:,0]+=(x+.5)*4000.
    a[:,2]+=(z+.5)*4000.
    b=a+rows[:,[2,6,10]]
    return np.stack((a,b),axis=1)


def _in_zone(chords,site):
    q=chords.copy()
    q[:,:,0]=((119.-site.lon)+chords[:,:,0]/100120.)*site.metric[0]
    q[:,:,2]=((site.lat-26.)+chords[:,:,2]/110790.)*site.metric[1]
    return q@site.frame.T


def _rail_envelope(heights, floor, d, bound):
    # Smooth upper envelope of all measured rail/terrain stations. Use
    # rounded crests and keep both tie-in elevations. At a steep shore
    # approach a retained ground point always takes precedence.
    ds=d[:,None]-d[None,:]
    radius=62.
    separation=np.sqrt(ds**2+radius**2)-radius
    desired=np.max(heights[None,:]-bound*separation,axis=1)
    # A smooth conjunction of neighbouring envelopes avoids alternating
    # peaks on two adjacent pixels of the reference elevation grid.
    kernel=np.exp(-.5*(ds/45.)**2)
    smooth=kernel@desired/kernel.sum(axis=1)
    lower=np.maximum(heights,smooth)
    # At a ramp the original synthetic rise used the full viaduct
    # height after only a few cells. Permit the transition to start
    # earlier while retaining the actual terrain and the portal anchors.
    ramp=np.minimum(2.76,.22+.032*np.minimum(d,d[-1]-d))
    admissible=np.minimum(heights,floor+ramp)
    admissible[[0,-1]]=heights[[0,-1]]
    # At a constrained end a retained hill may require a steeper tie-in.
    # Use the smallest grade that reaches every obstacle, not a clip that
    # would pass the entire height mismatch to the nearest short chord.
    left=max(bound,float(np.max((admissible[1:]-heights[0])/d[1:])))
    right=max(bound,float(np.max((admissible[:-1]-heights[-1])/(d[-1]-d[:-1]))))
    cap=np.minimum(heights[0]+left*d,heights[-1]+right*(d[-1]-d))
    return np.maximum(admissible,np.minimum(lower,cap))


def rail_channel(groups,site_type):
    """Match the two railway tracks to the adjacent Xinglin road opening.

    The smaller railway soffit and widths are independent of the road
    dimensions. Preserve original support IDs and both ends of every run.
    """
    from road_rivers import terrain
    from road_corridors import GRID
    site=site_type("xinglin_tracks","杏林公铁大桥",24.560251,118.08358,115.14,
                   (-55.,55.),(-50.,50.),11.717,1.09,12.,500.)
    centre=np.array([(site.lon-119.)*GRID[0],(26.-site.lat)*GRID[1]])
    def mask(points):
        return (np.abs(points[:,0])<=391.)&(points[:,2]>-34.)&(points[:,2]<-12.)
    def vertical(x):
        # Cosine ramps on either side of the paired openings. The old
        # viaduct had a single 9.62 m railway plane throughout this reach.
        t=np.clip((np.abs(x)-71.)/260.,0.,1.)
        return (site.soffit+site.depth-9.62)*(.5+.5*np.cos(np.pi*t))
    active=[]
    other=[]
    for kind,x,z,rows in groups:
        if np.linalg.norm(centre-4000.*np.array([x+.5,z+.5]))>3900.:continue
        points=_in_zone(_spatial(rows,x,z),site)
        if kind!=1:
            other.append((kind,rows,points[:,0]))
            continue
        ids=np.flatnonzero(mask(points.mean(axis=1)))
        if not len(ids):continue
        q=points[ids].copy()
        if np.abs(q[:,:,1]-9.62).max()>.002:raise ValueError("Review rail datum at Xinglin")
        rise=vertical(q[:,:,0])
        rows[ids,7]+=rise[:,0]
        rows[ids,6]+=rise[:,1]-rise[:,0]
        rows[ids,12]+=rise[:,0]
        rows[ids,13]=np.copysign(np.abs(rows[ids,13])+rise[:,1],rows[ids,13])
        q[:,:,1]+=rise
        active.append(q)
    lines=np.concatenate(active)
    bounds=lines.mean(axis=1)[:,2]
    moved=0
    posts=0
    piers=0
    # Keep a separate pier line under each rail. Re-station the original
    # uprights either side of the fairway and transfer their heads to the
    # new sloping soffit. Cross-check the alignment, not just the count.
    for kind,rows,foot in other:
        ids=np.flatnonzero(mask(foot))
        if not len(ids):continue
        if kind==3:
            rows[ids,7]+=vertical(foot[ids,0])
            posts+=len(ids)
            continue
        for i in ids:
            if np.hypot(rows[i,0],rows[i,8])<=1.:continue
            x,y,z=foot[i]
            if abs(x)>331.:continue
            track=lines[(bounds< -21.4)==(z< -21.4)]
            ordered=track.reshape(-1,3)
            ordered=ordered[np.argsort(ordered[:,0])]
            if -61.<x<105.:
                # Columns originally spaced ~36 m apart are too close for
                # the 36.6 m clear width once their own diameter is included.
                target=np.array([-55.,0.,55.,81.,106.])
                nominal=np.array([-50.,-14.,22.,59.,95.])
                nearest=np.argmin(abs(nominal-x))
                if abs(nominal[nearest]-x)>2.:raise ValueError("Rail pier changed")
                x=float(target[nearest])
                z=np.interp(x,ordered[:,0],ordered[:,2])
                new=np.array([x,y,z])
                shift=((new-foot[i])@site.frame)[::2]*GRID/site.metric
                chart=centre+(new@site.frame)[::2]*GRID/site.metric
                if terrain(chart[None,:])[0]>.001:raise ValueError("New dry rail pier")
                rows[i,[3,11]]+=shift
                moved+=1
            target=np.interp(x,ordered[:,0],ordered[:,1])
            rows[i,5]=target-site.depth-y
            piers+=1
    if moved!=10 or piers<20 or posts<6:raise ValueError(("Incomplete Xinglin fixtures",moved,piers,posts))
    run=np.linalg.norm(lines[:,1,::2]-lines[:,0,::2],axis=1)
    grade=np.abs(lines[:,1,1]-lines[:,0,1])/np.maximum(run,.001)
    return {"key":site.key,"segments":len(lines),"piers":piers,"repositioned":moved,
            "posts":posts,"soffit_m":site.soffit,"grade_max":round(float(grade.max()),5)}


def rail_alignment(city:Path,target:Path,site_type,network):
    """Update the chord, clearance, pier head and catenary base as one."""
    raw=bytearray(shards.read(city,"railways.rls"))
    tag,pages=struct.unpack_from("<4sI",raw)
    if tag!=b"RR02":raise ValueError("Need RR02")
    pos=8
    groups=[]
    for i in range(pages):
        x,z,flags,n=struct.unpack_from("<iiII",raw,pos)
        pos+=16
        kind=flags&7
        if 1<=kind<=3:
            rows=np.frombuffer(raw,dtype="<f4",count=16*n,offset=pos).reshape(-1,16)
            groups.append((kind,x,z,rows))
        pos+=64*n
    if pos!=len(raw):raise ValueError("Track table boundary")
    results=[]
    for key,lat,lon,heading,radius,w,spacing in PAIR_AXES:
        site=site_type(key,key,lat,lon,heading,(-radius,radius),(-1.,1.),0.,0.,0.,radius)
        chunks,tracks,other=[],[],[]
        for kind,x,z,rows in groups:
            if abs((x+.5)*4000.-(lon-119.)*100120.)>radius+3400.:continue
            if abs((z+.5)*4000.-(26.-lat)*110790.)>radius+3400.:continue
            endpoints=_in_zone(_spatial(rows,x,z),site)
            if kind!=1:
                other.append((kind,rows,endpoints[:,0]))
                continue
            mask=np.max(np.abs(endpoints.mean(axis=1)[:,::2]),axis=1)<radius+128.
            if not mask.any():continue
            chunks.append((rows,np.flatnonzero(mask)))
            tracks.append(endpoints[mask])
        chords=np.vstack(tracks)
        nodes,edges,degree,graph=network(chords)
        from scipy.sparse.csgraph import connected_components
        n,labels=connected_components(graph,directed=False)
        delta=np.zeros(len(nodes))
        terrain=np.full(len(nodes),-np.inf)
        floor=np.vstack([np.abs(x[ids,12:14]) for x,ids in chunks])
        np.maximum.at(terrain,edges.ravel(),(chords[:,:,1]-floor).ravel())
        if not np.all(np.isfinite(terrain)):raise ValueError("Unobserved track endpoint")
        chosen=np.zeros(len(nodes),bool)
        slope_limit=.022 if key=="pingtan" else .034
        for i in range(n):
            group=np.flatnonzero(labels==i)
            # The two elevated through tracks cross the whole waterbody.
            # Do not include stations, piers under a turnout or local spurs.
            if len(group)<40:continue
            terminals=group[degree[group]==1]
            if len(terminals)!=2 or np.any(degree[group]>2):
                raise ValueError(f"Unexpected rail branch at {key}")
            arc=dijkstra(graph,directed=False,indices=terminals[0])
            if arc[group].max() < (12000. if key=="pingtan" else 4100.):continue
            ordered=group[np.argsort(arc[group])]
            h=nodes[ordered,1]
            fitted=_rail_envelope(h,terrain[ordered],arc[ordered],slope_limit)
            delta[ordered]=fitted-h
            chosen[group]=True
        if not chosen.any():raise ValueError(f"Missing paired track at {key}")
        active=chosen[edges].all(axis=1)
        inc=delta[edges]
        updated=chords.copy()
        updated[:,:,1]+=inc
        length=np.linalg.norm(chords[:,1,::2]-chords[:,0,::2],axis=1)
        old_grade=np.abs((chords[:,1,1]-chords[:,0,1])/length)
        new_grade=np.abs((updated[:,1,1]-updated[:,0,1])/length)
        pivot=0
        for rows,index in chunks:
            counts=len(index)
            patch=inc[pivot:pivot+counts]
            rows[index,7]+=patch[:,0]
            rows[index,6]+=patch[:,1]-patch[:,0]
            rows[index,12]+=patch[:,0]
            rows[index,13]=np.copysign(np.abs(rows[index,13])+patch[:,1],rows[index,13])
            pivot+=counts
        pier=0
        posts=0
        tree=cKDTree(nodes)
        for kind,rows,foot in other:
            positions=foot.copy()
            if kind==2:
                positions[:,1]+=rows[:,5]+1.09
                max_distance=.032
            else:
                max_distance=5.
            dist,index=tree.query(positions)
            mask=(dist<=max_distance)&chosen[index]&(np.abs(delta[index])>.0001)
            if kind==2:
                rows[mask,5]+=delta[index[mask]]
                pier+=int(mask.sum())
            else:
                rows[mask,7]+=delta[index[mask]]
                posts+=int(mask.sum())
        before=np.round(np.quantile(old_grade[active],[.5,.95,1.]),5)
        after=np.round(np.quantile(new_grade[active],[.5,.95,1.]),5)
        results.append({"key":key,"segments":int(active.sum()),"lifted":int((inc.max(axis=1)>1.e-5).sum()),
            "grade_before":before.tolist(),"grade_after":after.tolist(),"posts":posts,"piers":pier,
            "largest_lift":round(float(delta.max()),3),"lowest_change":round(float(delta.min()),3)})
    results.append(rail_channel(groups,site_type))
    target.write_bytes(raw)
    return results


if __name__=="__main__":
    from road_levels import CITY, Crossing, nearby, _network
    src=Path(sys.argv[1]) if len(sys.argv)>1 else CITY
    if len(sys.argv)>2:
        Path(sys.argv[2]).parent.mkdir(parents=True,exist_ok=True)
        for result in rail_alignment(src,Path(sys.argv[2]),Crossing,_network):
            print("Rail",json.dumps(result))
    for changes,stats in paired_network(src,Crossing,nearby,_network,Path(sys.argv[2]).parent if len(sys.argv)>2 else None):
        print("Districts",sorted(changes),flush=True)
        print(json.dumps(stats),flush=True)
