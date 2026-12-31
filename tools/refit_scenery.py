# SPDX-License-Identifier: GPL-3.0-or-later
"""Fit the new regional spans without raising surveyed inner-city bridges twice.

Input is the newly baked archive with raw RR02 and the retained inner-city
bridge profiles. Re-run from that input, not from a previously fitted copy.
Geometry and corresponding ODbL masks always travel together.
"""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import struct
import tempfile

import numpy as np
import shards
from scipy.sparse.csgraph import connected_components

import metro_batches
from road_levels import (Crossing,_network,contact_windows,dump,fix_footings,
                         intervals,patch_roads,patch_supports,spans)
from road_pairs import rail_alignment
from road_corridors import offsets
from road_rivers import fit_rivers,wet_centres
from strait_pages import CITY


def read(path):
    return json.loads(path.read_text("utf8"))


def merge_rivers(city,raw,original,regional,changed,stage=None):
    """Re-index both sets of decks on the installed district boundaries.

    A re-extracted border district keeps its name but not its chord numbers.
    Never test the old route IDs against its replacement. Reconnect physical
    endpoints across the joins, and require every unpaired abutment to have
    exactly its original coordinates, including its pre-fit altitude.
    """
    def combine(name):
        keep={k:v for k,v in original[name].items() if k not in changed}
        if not set(regional[name]).issubset(changed):raise ValueError("Unexpected river sector")
        return {**keep,**regional[name]}
    routes=combine("routes")
    sections=[]
    surveyed=[]
    for key,ranges in routes.items():
        info=read(city/(key+".json"))
        lat,lon=info["origin"]
        shift,scale=offsets(lon,lat,*info["scale"])
        ids=np.concatenate([np.arange(first,first+count) for first,count in ranges])
        def centre(folder):
            boxes=spans(folder/(key+".spans"))[ids,:24].reshape(-1,2,4,3)
            axis=boxes[:,:,:2].mean(axis=2,dtype=float)
            axis[:,:,::2]=axis[:,:,::2]*scale+shift
            return axis
        current=centre(stage if stage and (stage/(key+'.spans')).is_file() else city)
        sections.append(current)
        surveyed.append(centre(raw) if key in changed else current)
    mid=np.concatenate(sections)
    old=np.concatenate(surveyed)
    stations,edges,degree,graph=_network(mid)
    runs,root=connected_components(graph,directed=False)
    tips=np.flatnonzero(degree==1)
    if degree.max()!=2 or len(tips)!=2*runs:
        raise ValueError("Ambiguous cross-district river join")
    at_ends=degree[edges]==1
    if not np.array_equal(mid[at_ends],old[at_ends]):
        raise ValueError("Changed a regional river abutment")
    fixed=np.rint(stations[tips]*1000.).astype("<i8")
    fixed=fixed[np.lexsort((fixed[:,1],fixed[:,2],fixed[:,0]))]
    wet=wet_centres(city,mid.mean(axis=1)[:,::2])
    crossing=np.bincount(root[edges[wet,0]],minlength=runs)>=2
    delta=mid[:,1]-mid[:,0]
    grade=np.abs(delta[:,1])/np.linalg.norm(delta[:,::2],axis=1)
    if not np.isfinite(grade).all() or grade.max()>.0821:
        raise ValueError("Unresolved deck grade")
    # The old fitting statistics apply to the previous input set, including
    # the districts that were replaced. Keep them separate from live data.
    def summary(item):
        return {k:v for k,v in item.items() if k not in ("districts","routes")}
    return {"runs":runs,"over_water":int(crossing.sum()),"chords":len(mid),
            "wet_chords":int(wet.sum()),"districts":combine("districts"),"routes":routes,
            "grade_after":np.round(np.quantile(grade,[.5,.95,1.]),5).tolist(),
            "ends_sha256":hashlib.sha256(fixed.tobytes()).hexdigest(),
            "previous_fit":summary(original),"regional_fit":summary(regional)}


def refit(city,indices):
    inventory=read(city/"districts.json")
    profile=read(city/"bridge-profiles.json")
    changed=set()
    for path in indices:
        changed.update(r["key"] for r in read(path))
    fresh=[r for r in inventory if r["key"] in changed]
    if len(fresh)!=len(changed) or not fresh:
        raise ValueError("Expected an explicit set of regenerated sectors")
    windows=profile["contact_checks"]["roads"]
    for key in changed:
        windows.pop(key,None)
    with tempfile.TemporaryDirectory(dir=city.parent) as folder:
        stage=Path(folder)
        profile["rail"]=rail_alignment(city,stage/"railways.rls",Crossing,_network)
        profile["contact_checks"]["rails"]=contact_windows(city,stage,[])["rails"]
        changes,rivers=fit_rivers(city,fresh,{},spans,_network,intervals,{})
        print("Regional bridge profiles",len(changes),"districts",rivers["chords"],"chords",flush=True)
        # No pier removal on these routes. The original order of ground
        # columns and facades remains valid for housing and rail clearance.
        walls=read(city/"rail-clearance.json")
        for key,(ids,dy,extra,free) in changes.items():
            if free.any() or extra.any():raise ValueError("Unexpected support removal")
            for ext in (".roads",".cells",".blocks"):
                name=key+ext
                shutil.copyfile(city/name,stage/name)
            rows=spans(city/(key+".spans"))
            old=rows[ids,:24].reshape(-1,2,4,3).copy()
            new=old.copy()
            new[:,:,:,1]+=dy[:,:,None]
            rows[ids,:24]=new.reshape(-1,24)
            (stage/(key+".spans")).write_bytes(struct.pack("<4sI",b"SP01",len(rows))+rows.tobytes())
            patch_roads(stage/(key+".roads"),old,new)
            if patch_supports(stage,key,old,new,free,walls):
                raise ValueError("Unexpected index change")
            windows[key]=intervals(ids)
        profile["footings"]=fix_footings(city,stage,inventory,set(changes))
        # Check against pre-fit coordinates before replacing any span file.
        profile["rivers"]=merge_rivers(city,city,profile["rivers"],rivers,changed,stage)
        for path in stage.iterdir():
            if path.is_file():shutil.copyfile(path,city/path.name)
    shards.settle(city)
    profile["districts"]=sorted(set(profile["districts"]).difference(changed).union(changes))
    dump(city/"bridge-profiles.json",profile)
    metro_batches.ROOT=city
    metro_batches.rebuild_far()
    f=profile["footings"]
    print("Supports inspected",f["inspected"],"extended",f["fixed"],"worst original gap",
          f["largest_gap_m"],"maximum bearing shift",f["max_top_change_m"],flush=True)


if __name__=="__main__":
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--city",type=Path,default=CITY)
    cli.add_argument("indices",type=Path,nargs="+")
    options=cli.parse_args()
    refit(options.city,options.indices)
