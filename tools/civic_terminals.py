# SPDX-License-Identifier: GPL-3.0-or-later
"""Public passenger terminals and fitted aprons for the strait.

The plan input is an attributed snapshot of public OSM footprints. Pairs
are metres along and to the right of the named runway in the simulator.
The gables, screen walls, concourses, furniture and connecting pavement
are original visual estimates. Nothing here is an operational plan.
"""
import json
from math import ceil, cos, degrees, hypot, pi, sin, atan2

import numpy as np
import shapely as sp
from shapely.affinity import translate

import airfield_clearance as clearance

from civic_geometry import (
    Site, ROOT, PLAIN, STONE, SCREEN, CANOPY, GLASS, LOUVRE, PAVING, GRID,
    MARK, LAMP, ROOF, BEACON, WALL, TILE, rect, LAWN, LANE, scales
)
from civic_airports import APRON, SKYLIGHT, terminal, finger, garage
from airport_furniture import (
    apron_stand, canopy, curve, forecourt_access, hold, light_mast,
    line as paint_line, vehicle, link_access, hatched,
)


# A few small public halls lack a separate mapped terminal footprint.
# These are estimates from the public apron, not measured buildings.
FITTED = {
    "RCBS": (2390., -382., 218., 48., 13.7),
    "ZSLQ": (1640., 458., 226., 71., 18.6),
    "ZSYH": (944., -411., 106., 50., 12.3),
    "RORH": (400., -113., 42., 16., 6.3),
    "TZGA": (432., 128., 77., 26., 7.8),
    "XGLZ": (450., 128., 42., 14., 6.5),
}


def plans():
    text = (ROOT/"tools/airfield_plans.json").read_text("utf8")
    return json.loads(text)["strips"]


def plate(site, points, bottom, top, colour, style):
    """Use the same ruled roof facets for contact and drawing.

    A convex quadrilateral can go straight to the contact solver. For a
    triangle use three quadrilaterals meeting at its centroid, avoiding
    duplicate vertices and a zero-area side on the eight-corner solid.
    """
    high = [(x,top(x),z) for x,z in points]
    site.face(high,colour,style,up=True)
    if len(points)==4:
        site.solid([(x,bottom,z) for x,z in points],high)
        return
    a,b,c = points
    mid = [((p[0]+q[0])*.5,(p[1]+q[1])*.5) for p,q in ((a,b),(b,c),(c,a))]
    centre = ((a[0]+b[0]+c[0])/3.,(a[1]+b[1]+c[1])/3.)
    for i,p in enumerate(points):
        quad = [p,mid[i],centre,mid[i-1]]
        site.solid([(x,bottom,z) for x,z in quad],[(x,top(x),z) for x,z in quad])


def curtain(site, p, q, base, floor, top, detail):
    x,z = p
    a,b = q
    length = hypot(a-x,b-z)
    if length < .015:
        return
    site.face([(x,base,z),(x,top(x),z),(a,top(a),b),(a,base,b)],
              "7195a2",GLASS,uv=[(0.,base-floor),(0.,top(x)-floor),
                                  (length,top(a)-floor),(length,base-floor)])
    if length<2.:
        return
    with site.detail():
        if length>8.:
            site.beam((x,top(x)-.27,z),(a,top(a)-.27,b),.34,"d3ddda",CANOPY)
        if length<13. or not detail:
            return
        # Aluminium mullions and a lower stone sill, with a rhythm
        # independent of screen-space position and observer distance.
        steps = max(1,round(length/6.4))
        for i in range(steps):
            u,v = x+(a-x)*i/steps,z+(b-z)*i/steps
            cap = top(u)
            site.box(u,(floor+cap)*.5,v,.37,cap-floor,.37,"d2d3cc",PLAIN)
        site.beam((x,floor+.64,z),(a,floor+.64,b),.34,"b7b7ae",STONE)


def shell(site, shape, height, name, public_side, *, code, small=False, regional=False):
    """Extrude the actual passenger footprint, including recesses.

    The two LODs share the full silhouette and footprint. Windows, seating
    beneath the canopy and thin ribs are confined to the close version.
    """
    points = list(shape.exterior.coords)[:-1]
    samples = np.array([site.earth(x,z) for x,z in points])
    base = min(float(samples.min()),0.)-1.25
    floor = float(np.median(samples))+.22
    wall = max(float(samples.max())+height*.67,floor+height)
    x0,z0,x1,z1 = shape.bounds
    depth = max(x1-x0,1.)
    n = 4 if small else 8
    rise = min(height*.31,depth*.083,5.7)
    cuts = np.linspace(x0,x1,n+1)
    section = [wall+rise*(1.-(abs(i/n-.5)*2.)**(1.12 if regional else 2.))
               for i in range(n+1)]
    if regional:
        section[0] += .35*rise
        section[-1] += .35*rise

    # Cut the envelope along the roof ribs before drawing. A bend in the
    # top never leaves a triangular slit between a wall and the roof.
    edge = []
    for p,q in zip(points,points[1:]+points[:1]):
        edge.append(p)
        if abs(q[0]-p[0])>.001:
            for t in sorted((x-p[0])/(q[0]-p[0]) for x in cuts[1:-1]):
                if .00001<t<.99999:
                    edge.append((p[0]+(q[0]-p[0])*t,p[1]+(q[1]-p[1])*t))
    def roof(x):
        return float(np.interp(x,cuts,section))
    for p,q in zip(edge,edge[1:]+edge[:1]):
        curtain(site,p,q,base,floor,roof,len(points)<80)
    for i in range(n):
        slab = shape.intersection(sp.box(cuts[i],z0-1,cuts[i+1],z1+1))
        roof_glass = not small and i in (2,5) and depth>30.
        for part in sp.get_parts(slab):
            if not isinstance(part,sp.Polygon) or part.area<.005:
                continue
            if len(part.exterior.coords)==5 and part.convex_hull.area-part.area<.001:
                patches = [part]
            else:
                patches = sp.get_parts(sp.constrained_delaunay_triangles(part))
            for piece in patches:
                if piece.area<.001:
                    continue
                corners = list(sp.orient_polygons(piece).exterior.coords)[:-1]
                palette = "b56844" if regional and small else "d6dbd8"
                plate(site,corners,base,roof,"89acbc" if roof_glass else palette,
                      GLASS if roof_glass else SKYLIGHT)
    canopy(site,shape,wall+rise,code,public_side)
    # Seat the rain shelter along a real outward-facing straight segment.
    spans = []
    for p,q in zip(points,points[1:]+points[:1]):
        x,z = p
        a,b = q
        d = abs(b-z)
        if d<11. or abs(x-a)>.19*d:
            continue
        xx,zz = (x+a)*.5,(z+b)*.5
        if shape.intersects(sp.Point(xx+public_side*.75,zz)):
            continue
        spans.append((d,xx,zz,degrees(atan2(x-a,b-z))%180.))
    if not spans:
        return
    length,xx,zz,angle = max(spans)
    if angle>90.:angle-=180.
    span = min(length*.83,112.)
    with site.at(xx,0.,zz,angle):
        # The building itself is solid. The open arcade is separate:
        # the canopy has its own underside and a traversable gap below.
        depth = 4.1 if small else 9.8
        cap = floor+min(height*.58,7.1)
        side = public_side
        site.box(.46*depth*side,cap,0.,depth,.34,span,"d5dacc",CANOPY,
                 roof="c4cdce",roof_style=ROOF,solid=True,floor=True)
        steps = max(2,round(span/8.3))
        for j in range(steps+1):
            z = span*(j/steps-.5)
            x = .84*depth*side
            level = site.earth(x,z)
            if cap-level>.4:
                site.tube(x,level-.35,z,.184,cap-level+.37,"cdcac1",STONE,8,solid=True)
        if span>17.:
            site.sign(name,side*.32,wall-height*.196,0.,
                      min(height*.159,span/max(1,len(name))*.62),-90.*side,"f5e8ae")
        with site.detail():
            # A sheltered entrance, recessed runner and small benches.
            site.box(side*.2,floor+1.69,0.,.83,3.42,min(span*.56,9.),"486776",GLASS)
            for k in (-1,1):
                site.box(side*.63,floor+1.66,k*1.23,.15,3.18,2.31,"658693",GLASS)
                site.box(side*.78,floor+3.38,k*1.25,.32,.17,2.5,"ffda92",LAMP)
                if span>12.:
                    z=k*.363*span
                    y=site.earth(1.62*side,z)
                    site.box(side*1.62,y+.48,z,.59,.095,2.6,"816450",TILE)
                    site.box(side*1.35,y+.72,z,.074,.48,2.6,"ab8a69",TILE)
                    for i in (-1.,1.):
                        site.box(side*1.62,y+.21,z+i*1.03,.5,.51,.087,"697077",PLAIN)


def cab(site,x,z,small,hub=False):
    """A fitted airport observation cab with a solid shaft and glass crown."""
    y = site.earth(x,z)
    if y+site.base<=.1:
        return
    with site.at(x,y,z):
        h = 10.1 if small else (64.7 if hub else 31.3)
        radius = 1.56 if small else (5.8 if hub else 3.54)
        if hub:
            site.box(0.,3.2,0.,54.6,9.6,28.2,"88999e",GLASS,roof="d0d6d3",roof_style=ROOF,solid=True)
            site.box(0.,8.05,0.,55.9,.83,30.3,"abb8c1",CANOPY)
            for sign in (-1,1):
                site.box(0.,h*.45,sign*radius*.835,3.4,h*.91,2.9,"58747e",GLASS)
                site.box(0.,h-2.47,0.,radius*2.24,.45,radius*2.24,"f3d38f",SCREEN)
        site.clearance(0.,0.,radius*4.,radius*4.)
        site.tube(0.,-4.,0.,radius,h+4.,"d4d4c3",WALL,8,radius*.85,solid=True)
        site.tube(0.,h-1.7,0.,radius*.88,2.07,"bdc9c9",LOUVRE,8,radius*1.69,solid=True)
        site.tube(0.,h+.28,0.,radius*1.54,3.03,"4d7084",GLASS,8,radius*1.82,solid=True)
        site.tube(0.,h+3.26,0.,radius*1.96,.46,"cbd1c8",CANOPY,8)
        for i in (-1,1):
            site.box(i*.72,h+5.23,0.,.074,3.16,.074,"616767",PLAIN)
            site.box(i*.72,h+6.81,0.,.27,.31,.27,"ff4241",BEACON)


def public_recesses(site,shape,side,edge):
    """Join an inset terminal wall to the apron across its actual frontage.

    A bounding rectangle alone leaves the central bays of a U-shaped hall
    on grass. Sample an open transverse section, protecting the public side,
    steep cuts and water. Only fitted passenger-hall recesses are eligible.
    """
    from civic_streets import wet
    x0,z0,x1,z1=shape.bounds
    if x1-x0<52.:return []
    wide=max(abs(x0),abs(x1))
    count=max(4,ceil((z1-z0)/15.))
    rows=np.linspace(z0,z1,count+1)
    result=[]
    for a,b in zip(rows,rows[1:]):
        z=(a+b)*.5
        section=shape.intersection(sp.LineString([(0.,z),(side*(wide+5.),z)]))
        if section.is_empty:continue
        outer=abs(section.bounds[0 if side>0 else 2])
        if outer-edge<1. or outer-edge>470.:continue
        u=side*edge
        v=side*outer
        line=np.linspace(u,v,5)
        samples=np.asarray([site.point((x,0.,z)) for x in line])
        if wet(site,samples[:,0],samples[:,2]).any():continue
        terrain=[site.earth(x,z) for x in line]
        if min(terrain)+site.base<.43 or np.ptp(terrain)>5.2:continue
        tile=sp.box(min(u,v)-.381,a-.06,max(u,v)+.381,b+.06)
        result.append(tile)
    if not result:return []
    polygons=list(sp.get_parts(sp.union_all(result)))
    for part in polygons:
        ring=list(part.exterior.coords)[:-1]
        site.paint(ring,.066,"858883",APRON,20.)
        world=[site.point((x,0.,z)) for x,z in ring]
        site.mask.append(sp.Polygon([(x,z) for x,_,z in world]))
    return polygons


def taxi_route(site,points):
    """The public route from a remote passenger apron to the runway.

    Only the lane airliners use is drawn, along the centre line of the public
    map. Its width and markings are fitted."""
    way=[]
    for lat,lon in points:
        dx,dz=site.local(lat,lon)
        way.append((dx*site.cs+dz*site.sn,dz*site.cs-dx*site.sn))
    site.path(way,23.,.064,"777977",APRON)
    site.lane(way)
    site.path(way,.72,.19,"eeb655")
    for (x0,z0),(x1,z1) in zip(way,way[1:]):
        # Overlapping squares along the lane follow its bends.
        n=max(1,ceil(hypot(x1-x0,z1-z0)/18.))
        for k in range(n+1):
            site.clearance(x0+(x1-x0)*k/n,z0+(z1-z0)*k/n,31.,31.)


def forecourt(site,field,side,shape,*,network=True,route=()):
    """Place an apron only on the terminal side, outside the runway.

    Island strips have a stub from the actual terminal projection. Do not
    project the old ten-bay training apron over the edge of a small island.
    """
    x0,z0,x1,z1=shape.bounds
    frontage=min(abs(x0),abs(x1))
    width=z1-z0
    length=field["length"]
    shaxian=field["id"]=="ZSSM"
    offset=field["width"]*.5
    small=length<1800 or frontage<153.
    span=min(max(width*1.14,46.),length*.68)
    near,away=-z1,-z0
    if near<0. or away>length:
        # A hall that reaches past the end of the strip keeps its apron in
        # front of it. The apron then runs on to the end of the taxiway.
        reach=min(93.,max(61.,length*.035))+22.
        middle=(near+away)*.5
        low=max(middle-span*.5,near-8.) if near<0. else min(middle-span*.5,length-reach)
        high=min(middle+span*.5,away+8.) if away>length else max(middle+span*.5,reach)
        center,span=(low+high)*.5,high-low
    else:
        center=min(max(-(z0+z1)*.5,span*.5+8.),length-span*.5-8.)
    end=frontage-3.
    lane=min(126.,frontage*.51)
    begin=max(offset+8.,lane-9.5) if not small else max(offset+8.,end-71.)
    if shaxian:
        # The public aprons follow ways 432047732 and 1068908829.
        # Keep the single perpendicular link, not an invented parallel lane.
        center=1525.
        span=606.
        begin=211.
    if end-begin<9.:
        return
    # An uncharted remote hall may sit across an urban block. Bound the
    # estimate there to its immediate apron, not a fictitious long taxiway.
    isolated=frontage>980.
    if isolated:
        begin=end-93.
        for points in route:
            taxi_route(site,points)
    d=end-begin
    site.paving(side*(begin+end)*.5,-center,d,span,.071,"858881",APRON,27.)
    site.clearance(side*(begin+end)*.5,-center,d+4.,span+3.)
    if shaxian:
        exits=[1595.]
        lane=231.
        site.lane([(side*lane,-center-(span-29.)*.5),(side*lane,-center+(span-29.)*.5)],stand=True)
        paint_line(site,side*lane,-center,.74,span-29.)
        for k in range(8):
            z=-1245.-41.*k
            apron_stand(site,341.,z,1,107.,slot=k)
            paint_line(site,265.,z,68.,.73)
            hatched(site,363.,z,11.4,6.)
            if k%3==1:vehicle(site,363.,z+7.,90.,coach=True)
        for end_turn in (-1.,1.):
            curve(site,lane-13.,-1595.+13.*end_turn,13.,-pi*.5*end_turn,0.)
        # The equipment lane is separate from the passenger boarding loop.
        site.paving(366.,-1392.,16.,332.,.089,"707975",APRON,15.)
        for k in range(23):
            paint_line(site,366.,-1230.-14.*k,.53,7.25,"f3e6bc")
        for j in range(4):
            light_mast(site,346.,-1257.-83.*j,13.7)
    elif not small and not isolated and network:
        station=min(93.,max(61.,length*.035))
        turn=length-2.*station
        site.paving(side*lane,-length*.5,18.,turn+18.,.059,"777977",APRON,29.)
        site.clearance(side*lane,-length*.5,25.,turn+22.)
        exits=[station+i*turn*.25 for i in range(5)]
        paint_line(site,side*lane,-length*.5,.72,turn)
        site.lane([(side*lane,-station),(side*lane,station-length)])
        for offset_m in (-7.74,7.74):
            paint_line(site,side*lane+offset_m,-length*.5,.38,turn,"c9ab72")
    elif not network:
        exits=[]
    elif not isolated:
        exits=[center]
        lane=begin+min(d*.5,9.)
    else:
        exits=[]
    for along in exits:
        depth=11.4 if small else 17.7
        cross=(offset+lane)*.5*side
        site.paving(cross,-along,lane-offset+.17,depth,.076,"82837f",APRON,21.)
        site.clearance(cross,-along,lane-offset+.24,depth+2.)
        paint_line(site,cross,-along,lane-offset,.78)
        site.lane([(side*offset,-along),(side*lane,-along)])
        if lane-offset>=32.:
            # A lane that the public outline leaves closer than the standard
            # has its holding line as far out as it can be.
            hold(site,side*max(offset+18.,min(clearance.hold(field),lane-14.)),-along,depth-1.8,side)
            for direction in (-1.,1.):
                paint_line(site,cross,-along+direction*(depth*.5-1.3),lane-offset,.44,"dfc778")
            if not shaxian and not small and network:
                r=13.
                if along>station+1.:
                    curve(site,side*(lane-r),-along+r,r,-pi*.5,0. if side>0 else -pi)
                if along<length-station-1.:
                    curve(site,side*(lane-r),-along-r,r,pi*.5,0. if side>0 else pi)
        else:
            paint_line(site,side*(offset+8.),-along,.7,depth-1.2,"f4de85")
    # Use the first visible edge of the actual polygon. This works for
    # narrow fingers as well as deep L-shaped halls.
    slots=max(1,round(width/(27. if small else 43.)))
    distance_end=end-begin
    if not small:
        spine=231. if shaxian else begin+24.
        if not shaxian:
            paint_line(site,side*spine,-center,.81,span*.96)
            site.lane([(side*spine,-center-span*.48),(side*spine,-center+span*.48)],stand=True)
            if not isolated:
                for k in (-1.,1.):
                    pos=center+k*span*.43
                    if lane<spine:
                        paint_line(site,side*(lane+spine)*.5,-pos,spine-lane,.81)
                        site.lane([(side*lane,-pos),(side*spine,-pos)])
        for edge in (-1.,1.):
            paint_line(site,side*(begin+end)*.5,-center+edge*(span*.5-5.),d*.96,.83,"ece9db")
    # The point samples above the terminal must use the same ground
    # polygon as the furniture, not an independent protruding rectangle.
    recesses=public_recesses(site,shape,side,end) if field["id"] in (
        "ZSCN","ZGOW","ZSWZ","ZSGZ","ZGHZ","RCKH","RCSS","ROIG","ZGGG","ZGSD","ZGHA","VMMC") else []
    for k in range(slots):
        z=z0+width*(k+.5)/slots
        span_section=sp.LineString([(0.,z),(side*3200.,z)]).intersection(shape)
        if span_section.is_empty:continue
        u=span_section.bounds[0 if side>0. else 2]
        # A folded facade may be set back behind a deep apron edge.
        # Carry the apron all the way to the actual door instead of
        # starting a boarding gallery over a grass strip.
        setback=abs(u)-end
        deep=setback>54.
        if deep and not any(part.buffer(4.).covers(sp.Point(u,z)) for part in recesses):continue
        if setback>.42 and not deep:
            bay=min(51.,width/slots+.21)
            site.paving(side*(end+setback*.5),z,setback+.64,bay,.069,"858881",APRON,17.)
            site.clearance(side*(end+setback*.5),z,setback+.64,bay)
        bridge=not small and distance_end>72. and width>85. and height_ok(site,u,z,side)
        inner=abs(u)-begin-5.
        apron_stand(site,u,z,side,min(inner,distance_end),jetway=bridge,slot=k)
        if not small and not isolated:
            finish=abs(u)-min(inner,distance_end,(83. if bridge else 42.))
            if finish>spine:
                paint_line(site,side*(finish+spine)*.5,z,finish-spine+.24,.74)
                if finish>spine+18.:
                    r=13.2
                    if side>0:curve(site,spine+r,z-r,r,pi*.5,pi)
                    else:curve(site,-spine-r,z+r,r,-pi*.5,0.)
        if k%3==0 and not small:
            light_mast(site,u-side*5.1,z+16.8,14.8)
    if d>92. and span>116.:
        for j in range(3):
            vehicle(site,side*(end-57.-j*6.7),-center+span*.47,90.,coach=j==1,
                    paint="f0ebe1" if j!=1 else "618bb1")


def height_ok(site,x,z,side):
    return abs(site.earth(x,z)-site.earth(x-side*21.,z))<2.81


def xiangan(field):
    """Original four-wing interpretation of the published terminal massing."""
    site=Site("xiangan_terminals","厦门翔安国际机场航站区",field["lat"],field["lon"],
              base=field["alt"],source=[522140037,1157088819],near=2850.,far=22400.)
    site.letter=clearance.letter(field)
    with site.at(angle=field["heading"]):
        # Positive local X points towards the south runway. The elevated
        # arrivals curb is on the west of the main concourse.
        site.clearance(1129.,-1645.,1368.,1570.)
        site.paving(1129.,-1645.,1404.,1586.,.04,"888e8b",APRON,27.)
        for xx in (482.,1776.):
            paint_line(site,xx,-1645.,.96,1522.)
            site.lane([(xx,-884.),(xx,-2406.)],stand=True)
            for edge in (-1,1):
                paint_line(site,xx+edge*19.,-1645.,.68,1522.,"d9d8ca")
        for u in (916.,1645.,2330.):
            for k in (-1.,1.):
                paint_line(site,1129.+k*616.,-u,155.,.84)
        site.paving(1129.,-1020.,542.,782.,.28,"677b50",LAWN,24.)
        site.paving(1129.,-2080.,356.,527.,.26,"687852",LAWN,24.)
        for side in (-1.,1.):
            x=1129.+side*277.
            site.paving(x,-1070.,26.,639.,.34,"636971",LANE,14.)
            site.paving(1129.+side*149.,-1414.,198.,29.,.35,"626869",LANE,14.)
            for z in (-813.,-952.,-1170.,-1295.,-1385.):
                light_mast(site,x+side*13.,z,10.7)
            for j in range(8):
                vehicle(site,x-4.,-904.-j*69.,90.,coach=j%3==0,
                        paint="eae2cf" if j%2==0 else "71889b")
            for k in range(7):
                d=809.+k*236.
                light_mast(site,1129.+side*606.,-d,17.2)
                vehicle(site,1129.+side*603.,-d+12.,90.,coach=True)

        for side in (-1,1):
            x=1129.+side*716.
            site.paving(x,-1650.,184.,1760.,.038,"939b95",APRON,28.)
        with site.at(1129.,0.,-1595.,90.):
            # Three overlapping gables with upswept tips, expressed as
            # folded panels above the central passenger hall.
            terminal(site,0.,0.,205.,404.,25.1,6,"厦门翔安国际机场",shape="swallow")
            for j in range(3):
                span=216.-j*59.
                reach=429.-j*31.
                eave=37.3+j*4.3
                for sign in (-1.,1.):
                    for k in range(14):
                        def tip(t,x):
                            return (x,eave+4.81*abs(t)**5-abs(x)*.052,reach*t*.5)
                        a,b=k/7.-1.,(k+1)/7.-1.
                        high=[tip(a,0.),tip(b,0.),tip(b,sign*span*.5),tip(a,sign*span*.5)]
                        low=[(x,y-.44,z) for x,y,z in high]
                        site.loft(low,high,"a7bac1",CANOPY,roof="d2dce1",roof_style=SKYLIGHT,solid=True)
                        with site.detail():
                            site.beam(high[2],high[3],.32,"c1ab77",SCREEN)
                site.box(0.,eave-4.,0.,span*.64,7.81,reach*.91,"7b9ba4",LOUVRE,solid=True)
        for sign in (-1,1):
            x=1129.+sign*182.
            for along in (-1,1):
                root=(x,-1595.+along*65.)
                elbow=(1129.+sign*392.,-1595.+along*249.)
                wing=(1129.+sign*519.,-1595.+along*683.)
                # Outward faces look towards the outer apron. The
                # opposite side faces the parking decks and entrance.
                finger(site,root,elbow,43.,4,-sign*along,height=15.2)
                finger(site,elbow,wing,40.,8,-sign*along,height=14.3)
        garage(site,967.,-1240.,184.,213.,13.8)
        garage(site,1291.,-1240.,184.,213.,13.8)
        site.paving(1129.,-1150.,37.,847.,.41,"606467",LANE,17.)
        # Curb-side passenger bypass, waiting island and canopy. Maintain
        # enough room for the public vehicle loop in front of the hall.
        site.paving(1129.,-1432.,490.,21.,.473,"5a666a",LANE,12.)
        site.paving(1129.,-1462.,406.,13.,.475,"646b70",LANE,12.)
        for side in (-1.,1.):
            x=1129.+side*198.
            site.paving(x,-1448.,14.,43.,.477,"676b70",LANE,13.)
            site.paving(1129.+side*59.,-1246.,9.,273.,.464,"64696a",LANE,18.)
            # Seen from the forecourt, every deck connects to the same
            # through route. Break the turf with pedestrian walks that
            # reach the stair cores at both ends of the upper deck.
            site.paving(1129.+side*107.,-1361.,79.,4.3,.28,"b5ac92",PAVING,9.)
            site.paving(1129.+side*83.,-1347.,8.,27.,.46,"75816b",PAVING,11.)
            for u in (1166.,1305.):
                site.paving(1129.+side*65.,-u,16.,8.,.465,"666e6d",LANE,9.)
                site.paving(1129.+side*264.,-u,23.,8.,.465,"666e6d",LANE,9.)
            for j in range(7):
                y=-1129.-j*37.
                light_mast(site,1129.+side*50.,y,7.6)
                if j%2==1:
                    vehicle(site,1129.+side*58.,y+7.,90.,paint=("778c91","af7654","e6dfcc")[j//2])
            for j in range(7):
                xx=1129.+side*(19.5+j*25.6)
                if j!=3:
                    vehicle(site,xx,-1463.,180. if side<0. else 0.,coach=(j%4)==1,
                            paint=["dfcb9b","427793","d6d9d4","4c5a64"][j%4])
                site.box(xx,3.85,-1478.,.624,7.92,.624,"bcc4c2",STONE,solid=True)
                site.box(xx,7.99,-1478.,25.7,.461,15.9,"b4c4c9",CANOPY,
                         roof="d1d5d4",roof_style=SKYLIGHT,solid=True,floor=True)
        site.paving(1129.,-1150.,4.7,763.,.47,"62814d",LAWN,16.)
        for side in (-1,1):
            for u in (882.,1111.,1381.):
                site.paving(1129.+side*138.,-u,281.,13.6,.49,"6e736f",LANE,17.)
            for i in range(7):
                vehicle(site,1129.+side*11.,-787.-i*92.,90.,coach=i%3==0)
                light_mast(site,1129.+side*18.,-824.-i*92.,12.2)
        with site.at(1129.,0.,-735.,90.):
            link_access(site,0.,0.,460.)
        cab(site,1129.,-2093.,False,True)
        site.paving(1129.,-2093.,116.,85.,.4,"969994",PAVING,18.)
        site.paving(1129.,-1915.,13.,355.,.4,"696e6c",LANE,15.)
        for x in (116.,2142.):
            shift=0. if x<1000. else 457.
            end=3800. if x<1000. else 3600.
            site.paving(x,shift-end*.5,22.,end-288.,.055,"797b7a",APRON,25.)
            paint_line(site,x,shift-end*.5,.89,end-288.)
            site.lane([(x,shift-144.),(x,shift-end+144.)])
            for i in range(5):
                u=148.+(end-296.)*.25*i
                start=23. if x<1000. else 2235.
                site.paving(.5*(start+x),shift-u,abs(start-x),21.,.056,"818281",APRON,25.)
                paint_line(site,.5*(start+x),shift-u,abs(start-x),.84)
                site.lane([(start,shift-u),(x,shift-u)])
                way=1 if x<1000. else -1
                hold(site,(0. if way>0 else 2258.)+way*clearance.hold(field),shift-u,17.5,way)
            for i in (-1,1):
                other=1129.+(-1. if x<1000. else 1.)*716.
                site.paving((x+other)*.5,-1650.+i*724.,abs(x-other),24.,.057,"818281",APRON,25.)
                paint_line(site,(x+other)*.5,-1650.+i*724.,abs(x-other),.97)
                site.lane([(x,-1650.+i*724.),(other,-1650.+i*724.)])
    return site


def strip_index():
    """Preselect districts intersecting a runway or an approach corridor."""
    from civic_geometry import CITY
    fields=json.loads((ROOT/"data/airfields.json").read_text("utf8"))
    districts=json.loads((CITY/"districts.json").read_text("utf8"))
    which={}
    for item in districts:
        e,n=scales(item["lat"])
        for f in fields:
            reach=f["length"]+3250.
            if (abs(f["lon"]-item["lon"])*e<item["width"]*.5+reach
                    and abs(f["lat"]-item["lat"])*n<item["height"]*.5+reach):
                which.setdefault(item["key"],[]).append(f)
    return which


def runway_exclusions(rows,lon,lat,east,north,fields):
    """Route corrections into the shared visual and contact exclusion.

    Keep measured structures where possible, and only replace a mapped
    neighbour if its box actually intersects the modelled pavement and its
    shoulder. Synthetic infill keeps off the whole strip, the safety areas
    at its ends and the height envelope of the approach.
    """
    removed=set()
    if not fields or not len(rows):return removed
    x,z,base,w,h,d,yaw,_,_,kind=rows.T
    for field in fields:
        forward,right=clearance.local(field,x,z,lat,lon,east,north)
        cross=np.abs(right)
        outside=np.maximum(-forward,forward-field["length"])
        radius=np.hypot(w,d)*.5
        pavement=(cross<field["width"]*.5+19.+radius)&(outside<51.+radius)
        # The corridor widens from the end of the runway. Beside the runway
        # it keeps its first width.
        ahead=np.maximum(0.,outside)
        corridor=(cross<82.+.07*ahead+radius)&(ahead<3000.)
        high=corridor&(base+h+1.>field["alt"]+.04*(ahead-radius))
        estimated=(kind==1)&(high|clearance.within(field,forward,right,radius))
        removed.update(int(i) for i in np.flatnonzero(estimated|((kind<=1)&pavement)))
    return removed


def seen_from(site,field,other,hall):
    """The outline of a hall that is listed with another strip, in the frame of this site."""
    east,north=scales(other["lat"])
    a=other["heading"]*pi/180.
    ring=[]
    for u,v in np.array(hall["footprint"]).reshape(-1,2):
        dx,dz=site.local(other["lat"]+(u*cos(a)-v*sin(a))/north,other["lon"]+(u*sin(a)+v*cos(a))/east)
        ring.append((dx*site.cs+dz*site.sn,dz*site.cs-dx*site.sn))
    return sp.Polygon(ring)


def end_to_end(shape,front):
    """Whether a hall joined to the front one continues it along the strip.

    The apron of the front hall ends with that hall. One beside it, in the
    other direction, already stands behind the same apron."""
    z0,z1=shape.bounds[1],shape.bounds[3]
    shared=min(z1,front.bounds[3])-max(z0,front.bounds[1])
    return shared<.25*(z1-z0)


def far_side(field,info,fields,table):
    """The apron on the other face of halls that stand between two strips."""
    site=Site("terminal_%s_%s"%(field["id"].lower(),field["end"].lower()),field["name"]+"机场站坪",
              field["lat"],field["lon"],base=field["alt"],near=1980.,far=17200.)
    site.letter=clearance.served([f for f in fields if f["id"]==field["id"]])
    with site.at(angle=field["heading"]):
        halls=[seen_from(site,field,f,h) for f in fields if f["id"]==field["id"]
               for h in table[f["id"]+"-"+f["end"]].get("halls",[]) if h["osm"] in info["fronts"]]
        for k,poly in enumerate(sorted(halls,key=lambda p:min(abs(p.bounds[0]),abs(p.bounds[2])))):
            forecourt(site,field,info["side"],poly,network=k==0)
        join(site,field,info,fields)
    return site


def join(site,field,info,fields):
    from service_fields import link
    for end in info.get("links",()):
        link(site,field,next(f for f in fields if f["id"]==field["id"] and f["end"]==end))


def public_terminals():
    fields=json.loads((ROOT/"data/airfields.json").read_text("utf8"))
    table=plans()
    entries=[]
    for field in fields:
        code=field["id"]
        key=code+"-"+field["end"]
        info=table[key]
        if code=="XMAA" and field["end"]=="07":
            entries.append(xiangan(field))
            continue
        halls=info.get("halls",[])
        # "fitted": a strip without a public terminal. "ramp": a civil field whose building stands apart.
        if "fitted" in info or "ramp" in info:
            from service_fields import service
            site=service(field,info,[f for f in fields if f["id"]==code and f is not field],cab)
            with site.at(angle=field["heading"]):
                # A mapped building away from the strip keeps its place without an apron.
                for h in halls:
                    poly=sp.Polygon(np.array(h["footprint"]).reshape(-1,2)[:,[1,0]]*np.array([1.,-1.]))
                    site.mask.append(sp.Polygon([site.point((x,0.,z))[::2] for x,z in list(poly.exterior.coords)[:-1]]).buffer(2.,join_style="mitre"))
                    shell(site,poly,h["height"],field["name"]+"机场",info["side"],code=code,small=True,regional=False)
            entries.append(site)
            continue
        if "fronts" in info:
            entries.append(far_side(field,info,fields,table))
            continue
        if not halls and code not in FITTED:
            continue
        side=info["side"]
        name="terminal_"+code.lower()
        if any(s.key==name for s in entries):
            name+="_"+field["end"].lower()
        site=Site(name,field["name"]+"机场航站区",
                  field["lat"],field["lon"],base=field["alt"],near=1980.,far=17200.,
                  source=[int(h["osm"][1:]) for h in halls])
        site.letter=clearance.served([f for f in fields if f["id"]==code])
        small=field["length"]<1800
        with site.at(angle=field["heading"]):
            if halls:
                outlines=[(sp.Polygon(np.array(h["footprint"]).reshape(-1,2)[:,[1,0]]*
                                      np.array([1.,-1.])),h["height"]) for h in halls]
            else:
                u,x,w,d,height=FITTED[code]
                outlines=[(sp.box(x-d*.5,-u-w*.5,x+d*.5,-u+w*.5),height)]
            for poly,h in outlines:
                if not poly.is_valid or poly.area<2.:
                    raise ValueError("Invalid terminal footprint "+key)
                pad=sp.Polygon([(site.point((x,0.,z))[0],site.point((x,0.,z))[2])
                                for x,z in list(poly.exterior.coords)[:-1]])
                site.mask.append(pad.buffer(2.,join_style="mitre"))
                name=field["name"]+"机场"
                if code.startswith("RC"):name=field["name"]+"航空站"
                if code.startswith("RO"):name=field["name"]+"空港"
                shell(site,poly,h,name,side,code=code,small=small,regional=code in ("ZSSM","ZSQZ","RCLY","RCCM"))
            # A hall behind another one, or with its other face to the next strip, has no apron here.
            shown=[a[0] for a,h in zip(outlines,halls or [{"osm":""}]) if h["osm"] in info.get("aprons",[h["osm"]])]
            front=min(shown,key=lambda p:min(abs(p.bounds[0]),abs(p.bounds[2])))
            if code in ("ZGSZ","VHHH"):
                from terminal_hubs import complex_apron
                complex_apron(site,field,fields,outlines,cab)
                entries.append(site)
                continue
            if code=="RCTP":
                # The concourses face opposite parallel strips. Evaluate
                # each side in its own runway frame; the shared courtyards
                # and passenger galleries belong to the central complex.
                second=next(f for f in fields if f["id"]==code and f["end"]=="05R")
                wings=sorted([poly for poly,_ in outlines if poly.bounds[3]-poly.bounds[1]>390.],
                             key=lambda geom:geom.centroid.y)
                for i,poly in enumerate([g for g in wings if g.centroid.x<700.]):
                    forecourt(site,field,1,poly,network=i==0)
                with site.at(1504.,0.,303.):
                    for i,poly in enumerate([g for g in wings if g.centroid.x>=700.]):
                        forecourt(site,second,-1,translate(poly,-1504.,-303.),network=i==0)
                site.paving(701.,-1805.,349.,1770.,.061,"979d94",PAVING,29.)
                for z in (-1545.,-2242.):
                    site.paving(703.,z+96.,341.,18.,.17,"61686f",LANE,16.)
                    with site.at(701.,site.earth(701.,z),z):
                        for sign in (1.,-1.):
                            site.box(sign*119.,3.,0.,63.,13.,39.,"7e939a",GLASS,
                                     roof="d4dbdb",roof_style=CANOPY,solid=True)
                            site.box(sign*134.,11.,0.,38.,4.1,25.,"9aabaa",GRID,solid=True)
                for x in (633.,769.):
                    garage(site,x,-1912.,112.,168.,14.3)
                site.paving(701.,-1898.,16.,673.,.29,"666b69",LANE,18.)
            else:
                forecourt(site,field,side,front,route=info.get("taxi",{}).get("lines",()))
                join(site,field,info,fields)
                if not info.get("access",True):
                    pass
                elif len(outlines)==1:
                    forecourt_access(site,front,side,small)
                if len(outlines)>1:
                    for poly in shown:
                        if poly is not front and (poly.distance(front)>16. or end_to_end(poly,front)):
                            forecourt(site,field,side,poly,network=False)
                    if len(outlines)<=3 and info.get("access",True):
                        forecourt_access(site,max(outlines,key=lambda a:a[0].area)[0],side,small)
            x0,z0,x1,z1=front.bounds
            x,z=clearance.beside(field,(x0+x1)*.5,3.1 if small else 7.),z0-21.
            if (z>-field["length"]+5. and abs(x)>field["width"]*.5+36. and
                    all(a[0].distance(sp.Point(x,z))>13. for a in outlines)):
                cab(site,x,z,small)
        entries.append(site)
    return entries
