# SPDX-License-Identifier: GPL-3.0-or-later
"""Tie a surveyed bridge ramp to the carriageway containing its OSM node.

Elevated roads are sampled at unequal stations. A branch's OSM endpoint
can lie between two samples of its parent. Use a directed, connected chain
and project onto the parent's actual segment. Never snap to a nearby road
on XY distance alone: the support roads underneath remain independent.
"""
from __future__ import annotations

import numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import dijkstra
from scipy.spatial import cKDTree


def directed(centres,first,last):
    """Get a contiguous directed strip by its surveyed terminal positions."""
    flat=centres[:,:,[0,2]].reshape(-1,2)
    k0,k1=np.asarray(first),np.asarray(last)
    loc=np.flatnonzero(np.linalg.norm(flat-.5*(k0+k1),axis=1)<np.linalg.norm(k0-k1)+270.)
    group=np.unique(loc//2)
    pts=centres[group][:,:,[0,2]]
    # Interior stations on one road share the same sampled centre.
    node,rev=np.unique(np.round(pts.reshape(-1,2),3),axis=0,return_inverse=True)
    dist,ends=cKDTree(node).query([first,last])
    if np.max(dist)>.04:raise ValueError(("Unmatched bridge terminal",first,last,dist))
    ids=rev.reshape(-1,2)
    length=np.linalg.norm(pts[:,1]-pts[:,0],axis=1)
    graph=coo_matrix((length,tuple(ids.T)),shape=(len(node),len(node))).tocsr()
    cost,previous=dijkstra(graph,directed=True,indices=int(ends[0]),return_predecessors=True)
    if not np.isfinite(cost[ends[1]]):raise ValueError(("Disconnected ramp",first,last))
    result=[]
    current=int(ends[1])
    while current!=ends[0]:
        parent=previous[current]
        candidates=group[(ids[:,0]==parent)&(ids[:,1]==current)]
        if len(candidates)!=1:raise ValueError(("Ambiguous ramp",candidates))
        result.append(candidates[0])
        current=parent
    return np.array(result[::-1],dtype=np.int32)


def closest(xz,parent):
    """Fraction on a measured strip, including projection between samples."""
    step=parent[:,1,::2]-parent[:,0,::2]
    rel=xz[:,None,:]-parent[None,:,0,::2]
    denom=np.sum(step*step,axis=1)
    t=np.clip(np.sum(rel*step[None,:,:],axis=2)/np.maximum(.001,denom),0.,1.)
    error=np.linalg.norm(rel-t[:,:,None]*step[None,:,:],axis=2)
    i=np.argmin(error,axis=1)
    sf=t[np.arange(len(xz)),i]
    y=parent[i,0,1]+sf*(parent[i,1,1]-parent[i,0,1])
    return i,error[np.arange(len(xz)),i],y


def ramp(plates,chain,parent,reverse=False):
    """Open the merging parapet and ease from the joined deck to the bank."""
    link=chain[::-1] if reverse else chain
    orientation=-1 if reverse else 1
    centres=plates[:,:,:2].mean(axis=2)
    row=centres[link,::orientation]
    c=np.vstack([row[:,0],row[-1,1]])
    station=np.r_[0.,np.cumsum(np.linalg.norm(np.diff(c[:,::2],axis=0),axis=1))]
    street=centres[parent]
    closest_id,distance,elevation=closest(c[:,::2],street)
    width=np.linalg.norm(plates[parent][:,0,1,::2]-plates[parent][:,0,0,::2],axis=1)
    ramp_width=np.linalg.norm(plates[chain[0],0,1,::2]-plates[chain[0],0,0,::2])
    overlap=.5*(width[closest_id]+ramp_width)-distance
    end=np.flatnonzero(overlap<-.27)
    if not len(end) or end[0]<1:raise ValueError("No bridge tie-in at surveyed terminal")
    last=int(end[0])
    # The two road faces overlap through the merge. Keep their elevations
    # together up to the nose of the splitter, taper the slab depth there.
    h=elevation.copy()
    start=station[last]
    finish=station[-1]
    rise=c[-1,1]-h[last]
    s=np.clip((station-start)/max(1.,finish-start),0.,1.)
    shape=s*(.81+s*(.57-.38*s))
    h[last:]=h[last]+rise*shape[last:]
    h[-1]=c[-1,1]
    top=h
    depth=plates[link][:,::orientation,0,1]-plates[link][:,::orientation,2,1]
    thickness=np.minimum(1.,(1.-s)*3.)*.98
    desired=plates[link,::orientation].copy()
    for j in [0,1]:
        section=slice(j,len(row)+j)
        desired[:,j,:2,1]=top[section,None]
        desired[:,j,2:,1]=(top[section]-np.maximum(depth[:,j],thickness[section]))[:,None]
    plates[link]=desired[:,::orientation]
    fixed=int(link[-1])
    if abs(plates[fixed,1 if not reverse else 0,0,1]-c[-1,1])>.0001:
        raise ValueError("Moved a bank connection")
    unlock=parent[closest_id[:last+1]]
    before=float(abs(c[0,1]-elevation[0]))
    report={"length":round(float(finish),3),"before_gap":round(before,3),
            "after_gap":round(abs(float(h[0]-elevation[0])),6),
            "slope":round(float(np.max(np.abs(np.diff(h))/np.diff(station))),6),
            "opening":round(float(start),3)}
    return np.r_[link[:last],unlock],report
