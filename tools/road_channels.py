# SPDX-License-Identifier: GPL-3.0-or-later
"""Model the continuous 35-span sea section between Xiang'an approaches.

Geographic control points: fitted to OpenStreetMap ways 1021369642 and
1021369643 (© OpenStreetMap contributors, ODbL), December 2026 extract.
The endpoints belong to the simulation's existing lane geometry. Neither
the station numbers nor the heights constitute coordinates for navigation.
"""
from __future__ import annotations

import numpy as np


# Two 150 m centre bays, 33 normal bays of 90 m. Follow the curved
# alignment in the eastern part instead of placing a straight chord
# across all three openings. Datum and elevation references in the docs.
ROUTE=np.array([
    (   0, 24.5536257, 118.1632462),
    (  90, 24.5541632, 118.1639068),
    ( 180, 24.5547127, 118.1645823),
    ( 270, 24.5552502, 118.1652430),
    ( 360, 24.5557997, 118.1659185),
    ( 450, 24.5563372, 118.1665791),
    ( 540, 24.5568868, 118.1672546),
    ( 630, 24.5574242, 118.1679153),
    ( 720, 24.5579738, 118.1685908),
    ( 810, 24.5585113, 118.1692515),
    ( 900, 24.5590618, 118.1699260),
    ( 990, 24.5596067, 118.1705791),
    (1080, 24.5601639, 118.1712469),
    (1170, 24.5607089, 118.1719000),
    (1260, 24.5612660, 118.1725678),
    (1350, 24.5618110, 118.1732210),
    (1500, 24.5627356, 118.1743291),
    (1650, 24.5636474, 118.1754230),
    (1740, 24.5641992, 118.1760963),
    (1830, 24.5647510, 118.1767694),
    (1920, 24.5652794, 118.1774389),
    (2010, 24.5658121, 118.1781307),
    (2100, 24.5663327, 118.1788078),
    (2190, 24.5668364, 118.1795252),
    (2280, 24.5673216, 118.1802584),
    (2370, 24.5677750, 118.1810158),
    (2460, 24.5681715, 118.1817889),
    (2550, 24.5685674, 118.1825852),
    (2640, 24.5689374, 118.1833739),
    (2730, 24.5692834, 118.1841982),
    (2820, 24.5696048, 118.1850339),
    (2910, 24.5698818, 118.1858895),
    (3000, 24.5701029, 118.1867431),
    (3090, 24.5702734, 118.1876313),
    (3180, 24.5704502, 118.1884980),
    (3270, 24.5706234, 118.1893864),
])


def frame(site):
    offsets=np.column_stack(((ROUTE[:,2]-site.lon)*site.metric[0],np.zeros(len(ROUTE)),
                             (site.lat-ROUTE[:,1])*site.metric[1]))
    return offsets@site.frame.T


def vertical(site,nodes,centre,live,lift,depth):
    trace=frame(site)
    x,z=trace[:,0],trace[:,2]
    if np.any(np.diff(x)<=0.):raise ValueError("Non-monotonic route")
    u=np.interp(nodes[:,0],x,ROUTE[:,0])
    offset=np.abs(nodes[:,2]-np.interp(nodes[:,0],x,z))
    on_lane=live&(offset<21.)&(nodes[:,0]>=x[0])&(nodes[:,0]<=x[-1])
    # Ease the tangent between clearance plateaux. Independent profiles
    # alone leave a trough between the west, main and east crossings.
    def ease(v):
        t=np.clip(v,0.,1.)
        return t*t*(3.-2.*t)
    target=30.3+12.*ease((u-685.)/701.)-17.5*ease((u-1614.)/971.)
    active=on_lane&(u>=685.)&(u<=2585.)
    lift[active]=np.maximum(lift[active],target[active]-nodes[active,1])
    depth[on_lane]=np.maximum(depth[on_lane],(3.5-.937)*ease(np.minimum(u,3270.-u)[on_lane]/200.))
    offset=np.abs(centre[:,2]-np.interp(centre[:,0],x,z))
    return (offset<21.)&(centre[:,0]>x[0]-8.)&(centre[:,0]<x[-1]+8.)


def section(shape,at,direction):
    # Match the actual elevated carriageways at this transverse section.
    # Work near the two original lanes, not the tangent of a distant pier.
    tangent=direction/np.linalg.norm(direction)
    side=np.array([-tangent[2],0.,tangent[0]])
    d=shape.centre-at
    along=d@tangent
    across=d@side
    candidates=np.flatnonzero((along[:,0]*along[:,1]<=0.)&
                              (np.max(np.abs(across),axis=1)<22.)&
                              (np.abs(along[:,0]-along[:,1])>1.e-3))
    if len(candidates)<2:raise ValueError((shape.key,at,"Open deck at pier"))
    f=along[candidates,0]/(along[candidates,0]-along[candidates,1])
    p=shape.sections[candidates]
    vertices=p[:,0]+(p[:,1]-p[:,0])*f[:,None,None]
    dx=(vertices[:,:2]-at)@side
    lo,hi=float(dx.min()),float(dx.max())
    if hi-lo<25. or hi-lo>45.:raise ValueError((lo,hi,"Inconsistent sea cross section"))
    c=at+side*(lo+hi)*.5
    c[1]=np.min(vertices[:,2:,1])
    return c,side,(hi-lo)*.5


def channel(shape):
    up=np.array([0.,1.,0.])
    trace=frame(shape.site)
    # Reuse the three existing cruising-distance batches. No per-pier
    # scene nodes or dynamic lights are introduced.
    first,last={"xiangan_west":(0,10),"xiangan":(10,23),"xiangan_east":(23,36)}[shape.key]
    prev=None
    for i in range(max(0,first-1),last):
        p,side,w=section(shape,trace[i],trace[min(i+1,35)]-trace[max(0,i-1)])
        if prev is not None:
            a,v,z=prev
            for sign in (-1.,1.):
                # A continuous underside fascia unites the two roads of
                # the divided carriageway. The top stays below the deck.
                start=a+sign*v*(z+.63)
                end=p+sign*side*(w+.63)
                shape.strut(start+up*.23,end+up*.23,1.52,.551,9)
                shape.line(start+up*.42,end+up*.42,.145,0)
        prev=p,side,w
        if i<first:continue
        main=15<=i<=17
        protected=main or 6<=i<=8 or 27<=i<=29
        width=5.5 if main else 4.5
        head=p-up*1.14
        shape.strut(head-side*(w+.64),head+side*(w+.64),6.41,2.49,0)
        for sign in (-1.,1.):
            centre=p+sign*side*(.54*w)
            anchor=centre.copy()
            anchor[1]=-1.29
            shape.strut(anchor,centre-up*1.96,width*1.33,width,0,.78)
            shape.strut(anchor-.41*up,anchor+2.32*up,width*2.14,width*1.77,0)
            if protected:
                shape.strut(anchor+up*1.64,anchor+up*2.71,width*2.35,width*1.92,10)
            shape.light(centre-up*2.34+side*sign*width*.76,.182,0)
            shape.reserve(centre[0],centre[2],width*2.25,width*2.15)
    shape.result["supports"]=list(range(first,last))
