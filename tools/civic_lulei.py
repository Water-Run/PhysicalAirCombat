# SPDX-License-Identifier: GPL-3.0-or-later
"""Lu Lei and the western forecourt of Fuzhou South.

Measured parcels, individual footprints and river banks in lulei.json
derive from OpenStreetMap contributors, ODbL 1.0. Only the heights not
supplied on those ways, finishes and inside-lot details are fitted.
"""
import json
from pathlib import Path
from random import Random

import shapely as sp

from civic_geometry import (Site, band, WALL, STONE, SCREEN, RESIDENCE,
                            WINDOW, GLASS, ROOF, GRID, LOUVRE, LAWN, PAVING,
                            COURT, MARK, WATER)
from civic_gulou import solid_floor
from civic_streets import local_obstacles, clip_streets, clear_water

PLANS=Path(__file__).with_name("lulei.json")
# The larger polygons carrying named towers in the source are podiums.
PLINTHS={1250207244,1251197025,1256785800,1250362590,1249507981,1249507991}
XING={1249067174,1249067175,1247693395}
TIANMA={1247693394,1247693446,1249507953}
DADUHUI={1247693441,1247693444,1247693445,1249067176}
MALL=1247693447


def storeys(way,part,area):
    # Some OSM building:levels values in this block literally say "17栋".
    # A block number is not a storey count.
    raw=part.get("building:levels","")
    if raw.isdecimal() and 1<=int(raw)<=48:return int(raw)
    k=part["way"]
    if k in PLINTHS:return 2
    if way==1247693392:return 5 if area>1800 else 3
    if way in XING:
        if not part.get("name"):return 2
        if way==1249067175 and part.get("name")=="B3":return 8
        if way==1247693395:return 11 if k%2 else 15
        return 21 if area<700 else 25
    if way in TIANMA:return 19 if area>600 else 15
    if way==MALL:return 5 if area>=1500 else 15
    if way in DADUHUI:return 19+(k%3) if area>340 else 13
    return 18+(k%3) if area>380 else 15


def mass(s,way,part,poly,levels,podium):
    """Retain notched plans and openings. Upper towers and podiums share
    a seam; subtract the shaft before meshing the podium's flat roof.
    """
    pts=list(poly.exterior.coords)[:-1]
    if len(pts)<3:return
    low=min(s.earth(x,z) for x,z in pts)-1.21
    origin=s.earth(*poly.representative_point().coords[0])
    retail=way==MALL or podium
    school=way==1247693392
    bay=3.86 if retail else (3.71 if school else 3.17)
    high=origin+bay*levels
    if high<=low+.51:return
    if retail:
        paint,mode,band_color="b6ada1",35,"a3a19a"
    elif school:
        paint,mode,band_color="d9c3a3",WINDOW,"a35c43"
    elif way in TIANMA:
        paint,mode,band_color="dacaba",RESIDENCE,"ae7956"
    elif way in DADUHUI:
        paint,mode,band_color="d0d3cf",RESIDENCE,"6d7778"
    elif way in XING:
        paint,mode,band_color="d3d7d8",RESIDENCE,"6b7d8d"
    else:
        paint,mode,band_color="ddd5bd",RESIDENCE,"987358"
    roof="a8a4a2" if not school else "ba7459"
    for ring in [poly.exterior,*poly.interiors]:
        wall=list(ring.coords)[:-1]
        s.join(band(wall,low),band(wall,high),paint,mode)
        s.join(band(wall,high-.64),band(wall,high+.26),band_color,WALL)
    triangles=sp.get_parts(sp.constrained_delaunay_triangles(poly))
    for tri in triangles:
        q=list(tri.exterior.coords)[:-1]
        s.face(band(q,low),"7e796e",STONE)
        s.face(band(q,high),roof,ROOF,up=True)
    # A convex four-sided footprint maps to one simulator hexahedron.
    if len(pts)==4 and abs(poly.area-poly.convex_hull.area)<.001:
        s.solid(band(pts,low),band(pts,high))
    else:
        solid_floor(s,poly,low,high)
    with s.detail():
        if retail:
            lines=range(1,levels,1 if levels<=5 else 3)
        else:lines=range(3,levels,5)
        skirt=poly.buffer(.143,join_style="mitre",mitre_limit=1.27)
        for g in sp.get_parts(skirt):
            if not isinstance(g,sp.Polygon):continue
            outer=list(g.exterior.coords)[:-1]
            for k in lines:
                y=origin+bay*k
                s.join(band(outer,y-.264),band(outer,y+.11),band_color,WALL)
            if retail:s.join(band(outer,high-.82),band(outer,high-.46),"ffd8a2",SCREEN)
        if not retail and levels>=8:
            # End cores and vertical trims follow long measured edges. No
            # balcony projects into an adjoining parcel.
            for a,b in zip(pts,pts[1:]+pts[:1]):
                x,z=a
                dx,dz=b[0]-x,b[1]-z
                length=(dx*dx+dz*dz)**.5
                if length<12.:continue
                for scale in (.15,.85):
                    u=x+dx*scale
                    v=z+dz*scale
                    s.box(u,(low+high)*.5,v,.62,high-low,.55,band_color,WALL)
        centre=poly.representative_point()
        u,v=centre.x,centre.y
        if poly.contains(sp.box(u-3.27,v-2.19,u+3.27,v+2.19)):
            s.box(u,high+1.12,v,6.12,2.3,4.17,"929597",LOUVRE,
                  roof="b7bcbe",solid=True)
        if way==MALL and levels<=6:
            for panel in sp.get_parts(poly.buffer(-4.7)):
                if panel.area<130:continue
                p=panel.representative_point()
                if panel.contains(sp.box(p.x-6,p.y-4,p.x+6,p.y+4)):
                    s.box(p.x,high+.43,p.y,11.4,1.14,7.4,"638494",GLASS,roof_style=GRID)


def works(s,boundary,roads):
    """The two hospital construction parcels have no mapped ward plans.
    Show fenced excavations and low retaining works at the documented stage.
    """
    s.pavement.append((.087,boundary,"bc9d76",COURT,11.,s.layers))
    centre=boundary.buffer(-11.,join_style="mitre").difference(roads)
    for block in sp.get_parts(centre):
        if not isinstance(block,sp.Polygon) or block.area<160.:continue
        s.pavement.append((.093,block,"917965",COURT,12.,s.layers))
        inner=block.buffer(-6.)
        for q in sp.get_parts(inner):
            if q.area>50:s.pavement.append((.096,q,"958e82",COURT,12.,s.layers))
        # Thin perimeter panels and the repeated concrete grid are visual.
        # The existing terrain is not excavated in the contact solver.
        with s.detail():
            pts=list(block.exterior.coords)
            for a,b in zip(pts,pts[1:]):
                f,g=s.earth(*a),s.earth(*b)
                s.face([(a[0],f-.8,a[1]),(a[0],f+1.47,a[1]),
                        (b[0],g+1.47,b[1]),(b[0],g-.8,b[1])],"73979f",WALL)
            x0,z0,x1,z1=inner.bounds
            if inner.area<45.:continue
            for k in range(1,int((x1-x0)/14.)):
                x=x0+k*14.
                for row in sp.get_parts(inner.intersection(sp.LineString([(x,z0),(x,z1)]))):
                    if row.length>3.:
                        a,b=row.coords[0],row.coords[-1]
                        s.path([a,b],.76,.131,"b8b1a0",MARK)
            for k in range(1,int((z1-z0)/14.)):
                z=z0+k*14.
                for row in sp.get_parts(inner.intersection(sp.LineString([(x0,z),(x1,z)]))):
                    if row.length>3.:s.path([row.coords[0],row.coords[-1]],.76,.132,"bbb6a8",MARK)


def lulei(banyan):
    plan=json.loads(PLANS.read_text("utf8"))
    s=Site("lulei","胪雷新城、阳光城大都会、星璟原与天马佳园",
           plan["lat"],plan["lon"],near=2240.,far=12200.)
    roads,_=local_obstacles(s.lat,s.lon,1630)
    # The mapped 129 m transportation building coincides with the
    # subterranean Lulei metro platform. Keep just the station entrances
    # at grade, avoiding a bogus 45 m slab across the riverside road.
    s.sources.extend([1056598191,1056598190,9157637262])
    s.clearance(-288.,-116.,132.,44.)
    for ident,x,z in [(9708933819,-352.,-76.),(9708933824,-214.,-85.),
                      (9708933825,-328.,-191.),(9708933826,-227.,-201.)]:
        s.sources.append(ident)
        for dx in (0.,-3.,3.,-6.,6.):
            if roads.intersects(sp.box(x+dx-5.7,z-2.4,x+dx+5.7,z+2.4)):continue
            with s.at(x+dx,s.earth(x+dx,z),z,-4.):
                s.clearance(0.,0.,12.6,5.8)
                s.box(0.,.67,0.,10.83,4.26,4.28,"75929a",GLASS,roof="b4c5ce",solid=True)
                s.box(0.,2.88,0.,11.6,.46,4.83,"94a9b6",ROOF)
            break
    rivers=[]
    for record in plan["rivers"]:
        g=sp.Polygon(record["vertices"])
        if not g.is_valid:g=sp.make_valid(g)
        rivers.append(g)
        s.sources.append(record["way"])
    # Adjacent OSM water polygons share edges. Fit the bank to the
    # continuous reach, with no artificial berm across a way boundary.
    channel=sp.union_all(rivers,grid_size=.01)
    s.channel=channel
    if len(sp.get_parts(channel.buffer(.04)))!=1:
        raise ValueError("Gap between neighbouring Lu Lei channel outlines")
    for q in sp.get_parts(channel):
        if isinstance(q,sp.Polygon):
            s.mask.append(q)
            s.pavement.append((.183,q,"405748",WATER,5.5,s.layers))
    # Narrow stone toe and irregular riparian planting replace a uniformly
    # coloured lawn. Keep the mapped water edge, paths and foundations free.
    adjoining=sp.union_all([sp.Polygon(p["vertices"]).buffer(0) for p in plan["parcels"]])
    toe=channel.buffer(1.09,quad_segs=2).difference(channel)
    for q in sp.get_parts(toe):
        if q.area>.08:s.pavement.append((.089,q,"726e5d",PAVING,7.,s.layers))
    bank_rng=Random(1236053413)
    dry=channel.buffer(2.8,quad_segs=2)
    keep=roads.buffer(2.9,quad_segs=2)
    for ring in sp.get_parts(channel.buffer(5.2,quad_segs=2).boundary):
        t=bank_rng.uniform(1.,8.)
        while t<ring.length:
            t+=bank_rng.uniform(5.,11.)
            point=ring.interpolate(t)
            if keep.intersects(point) or adjoining.intersects(point) or dry.contains(point):continue
            if bank_rng.random()<.21:continue
            scale=bank_rng.uniform(.73,1.44)
            banyan(s,point.x,point.y,scale,bank_rng.randrange(1000000))
    # Let the actual grassland and urban surface show between crowns.
    # Circular ground decals remain visible where a tree is culled.
    rng=Random(1247693393)
    for parcel in plan["parcels"]:
        key=parcel["way"]
        s.sources.append(key)
        area=sp.Polygon(parcel["vertices"])
        if not area.is_valid:area=sp.make_valid(area)
        s.mask.append(area)
        if parcel["use"]=="construction":
            works(s,area,roads)
            continue
        s.pavement.append((.031,area,"aeae9c",COURT,15.,s.layers))
        plots=[]
        for feature in parcel["parts"]:
            raw=sp.Polygon(feature["vertices"])
            if not raw.is_valid:raw=sp.make_valid(raw)
            shape=raw.difference(roads).difference(channel)
            if shape.is_empty:raise ValueError("Lost mapped footprint "+str(feature["way"]))
            s.sources.append(feature["way"])
            plots.append((feature,shape,storeys(key,feature,raw.area)))
        for item,g,levels in plots:
            base=item["way"] in PLINTHS
            if base:
                towers=[q for record,q,_ in plots if record["way"] not in PLINTHS]
                g=g.difference(sp.union_all(towers))
            for poly in sp.get_parts(g):
                if not isinstance(poly,sp.Polygon) or poly.area<.14:continue
                mass(s,key,item,sp.orient_polygons(poly),levels,base)
        # Render a narrow garden setback and interior walks, following
        # actual building edges, not a single bounding rectangle.
        if plots:
            inner=area.buffer(-4.86).difference(sp.union_all([v for _,v,_ in plots]).buffer(3.25))
            for q in sp.get_parts(inner):
                if q.area<24.:continue
                s.pavement.append((.039,q,"6e8051",LAWN,15.,s.layers))
            x0,z0,x1,z1=area.bounds
            for j in range(round(area.area/343.)):
                x,z=rng.uniform(x0,x1),rng.uniform(z0,z1)
                if sp.contains_xy(inner,x,z):banyan(s,x,z,rng.uniform(.81,1.42),j+key)
    clear_water(s,margin=6.)
    clip_streets(s,1630)
    return s
