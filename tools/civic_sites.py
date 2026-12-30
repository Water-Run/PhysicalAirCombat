# SPDX-License-Identifier: GPL-3.0-or-later
"""Parametric landmarks of the Fuzhou–Xiamen corridor.

WGS84 anchors reflect local OpenStreetMap geometry (IDs carried in the
cooked catalogue). Source notes and fitted dimensions in docs/landmarks29.md.
"""
from math import cos, sin, pi, tau
from civic_heritage import park, square
from civic_transit import fuzhou_station
from civic_railheads import regional_stations
from civic_campus import campus
from civic_airports import airports
from civic_oldtown import oldtowns
from civic_gulou import gulou, neighbours, DATUM
from civic_streets import clip_streets, clear_water
from civic_lakeside import lake, grove_tree
from civic_gulangyu import gulangyu
from civic_pagodas import monuments
from civic_egret import egret
from civic_lulei import lulei
from civic_estates import communities
from civic_culture import convention, culture, provincial_library
from civic_stadium import stadium, north_venues, sports_ground
from civic_skyline import skyline
from random import Random

from civic_geometry import Site, loop, band, ring, PLAIN, TILE, SCREEN, LAMP, TREE, PAVING, STONE, WALL


def banyan(s,x,z,scale,seed=0):
    # Defer until all sites, corridors and structural clearances are known.
    u,_,v=s.point((x,0.,z))
    s.trees.append((u,v,scale,seed))


def tree(s,x,z,scale,seed):
    if s.key in ("west_lake","gulou_housing","gulou_riverside","gulou_yijin","luoxing","kaiyuan",
                 "zhenhai","lulei","shenzhen_lianhua","shenzhen_centre"):
        return grove_tree(s,x,z,scale,seed)
    y=s.earth(x,z)
    h=4.35*scale
    r=3.16*scale
    palette=("3f6836","335b32","637a40","456134","5b7332","66824a")
    random=Random(seed*13+127)
    base=palette[seed%len(palette)]
    with s.at(x,y,z,seed*47.):
        with s.detail(False):
            points=[(dx,h*(1.03+.13*random.random()),dz)
                    for dx,dz in loop(r*1.04,r*.93,7)]
            for j in range(7):
                s.face([points[j],(0,h*1.52,0),points[(j+1)%7]],base,TREE,smooth=(0.,h,0.))
                s.face([points[j],points[(j+1)%7],(.03,h*.44,.07)],"384932",TREE,smooth=(0.,h,0.))
        with s.detail():
            lean=random.uniform(-.18,.18)*scale
            trunk=(lean,h*.65,-lean*.37)
            s.beam((0.,-1.11,0.),trunk,.295*scale,"635745",PLAIN,6)
            for k in range(5):
                a=tau*k/4.+random.uniform(-.3,.3)
                ex=cos(a)*r*(.39+.29*random.random()) if k else lean
                ez=sin(a)*r*(.43+.20*random.random()) if k else .0
                ey=h*(.86+.387*random.random()) if k else 1.314*h
                shade=palette[(seed*7+3*k+k//2)%len(palette)]
                rad=r*(.48+.225*random.random()) if k else .697*r
                joint=(ex*.75,h*.805,ez*.77)
                s.beam(trunk,joint,.137*scale,"5e543b",PLAIN,4)
                s.beam(joint,(ex+.24*rad,ey,ez+.144*rad),.098*scale,"66563a",PLAIN,3)
                if k%2==0:
                    s.beam(joint,(ex-.31*rad,ey-.15*rad,ez-.154*rad),.103*scale,"685740",PLAIN,3)
                # Lobes use an irregular shoulder and a second roll near
                # the crown. Vertex normals are radial to each clump.
                count=6
                def section(size,hgt,offset):
                    return [(ex+dx*random.uniform(.78,1.19),
                             ey+(hgt+random.uniform(-.17,.17))*rad,
                             ez+dz*random.uniform(.83,1.09))
                            for dx,dz in loop(rad*size,rad*size*.873,count,offset)]
                lower=section(.895,-.19,.07)
                upper=section(.691,.415,.284)
                for j in range(count):
                    nxt=(j+1)%count
                    mid=(ex,ey,ez)
                    s.face([lower[j],upper[j],upper[nxt],lower[nxt]],shade,TREE,smooth=mid)
                    s.face([upper[j],(ex+.117*rad,ey+.784*rad,ez-.171*rad),upper[nxt]],shade,TREE,smooth=mid)
                    s.face([lower[j],lower[nxt],(ex,ey-.664*rad,ez)],"3b542c",TREE,smooth=mid)


def path_lamp(s,x,z,height=5.,angle=0.):
    y=s.earth(x,z)
    with s.detail(),s.at(x,y,z,angle):
        s.tube(0,-.6,0,.112,height+.6,"4a4d4e",PLAIN,6,.081)
        s.beam((0,height,0),(.75,height+.45,0),.052,"a9aaa5")
        s.box(.9,height+.43,0,.48,.092,.227,"f5c086",LAMP)
        # An emissive fixture above the street. Ground bloom follows
        # the shared city lighting pass, without a baked day-time decal.
        s.box(.91,height+.375,0,.394,.043,.187,"edc384",SCREEN)


def pagoda(key,title,lat,lon,height,radius,shaft,edge,style,source):
    s=Site(key,title,lat,lon,source=source,near=1590.,far=15600.)
    white=key=="baita"
    dark=key=="wuta"
    s.clearance(0,0,2.5*radius,2.5*radius)
    # Seven octagonal stages with stepped platforms. The pale tower ends
    # in a longer double gourd finial. The stone towers have shallower caps.
    h=height
    pedestal=.081*h
    core_h=.744*h if white else .78*h
    scale=radius/5.
    unit=core_h/7.
    for j in range(3):
        y=pedestal*j/3.
        r=radius*(1.225-.063*j)
        s.loft(band(loop(r,r,8,pi/8),y if j else -3.6),
               band(loop(r,r,8,pi/8),y+pedestal/3.),edge,STONE,solid=True)
    for j in range(7):
        y=pedestal+j*unit
        r=radius*(.953-.064*j)
        eave=(.917 if white else .879)*unit
        ro=r+.81*scale
        a=loop(r,r,8,pi/8)
        b=loop(r*.98,r*.98,8,pi/8)
        s.loft(band(a,y),band(b,y+unit),shaft,style,cap=j==6,solid=True)
        s.loft(band(loop(ro,ro,8,pi/8),y+eave),
               band(loop(r*.918,r*.918,8,pi/8),y+unit+.077*scale),edge,TILE,cap=False)
        ring(s,y+.10*unit,ro-.13*scale,.73*scale,.12*unit,edge,STONE)
        ring(s,y+.817*unit,ro-.21*scale,.45*scale,.055*unit,edge,STONE)
        with s.detail():
            ring(s,y+.745*unit,r+.05*scale,.086*scale,.035*unit,
                 "fbc982" if not dark else "fab871",SCREEN)
            if white or j<2:
                ring(s,y+.349*unit,ro-.17*scale,.098*scale,.047*unit,edge,PLAIN)
            for k in range(8):
                with s.at(angle=45*k):
                    # Only the door or statue recess is dark. Capstone,
                    # pilaster and sill remain visible in the sun.
                    out=r*cos(pi/8)
                    opening=k%4==j%4
                    width=(.297 if opening else .211)*r
                    s.box(out-.026*scale,y+.458*unit,0,.105*scale,.425*unit,width,
                          "393938" if white else "302f2a",PLAIN)
                    s.box(out+.076*scale,y+.697*unit,0,.183*scale,.043*unit,width+.23*scale,edge)
                    s.box(out+.069*scale,y+.241*unit,0,.205*scale,.052*unit,width+.211*scale,edge)
                    if not opening:
                        s.box(out+.045*scale,y+.417*unit,0,.082*scale,.27*unit,width*.47,
                              "b18e56" if white else "777565",PLAIN)
                with s.at(angle=45*k+22.5):
                    s.tube(r,y+.19*unit,0,.093*scale,.645*unit,edge,PLAIN,5)
                    if white or j<2:
                        s.tube(ro-.204*scale,y+.19*unit,0,.074*scale,.185*unit,edge,PLAIN,5)
                    s.beam((r*.87,y+unit+.056*scale,0),(ro+.135*scale,y+eave+.05*scale,0),
                           .078*scale,edge,PLAIN)
    y=pedestal+core_h
    tip=h-y
    s.tube(0,y,0,radius*.591,.206*tip,edge,TILE,8,.201*radius)
    finial="76684b" if white else "666252"
    s.tube(0,y+.19*tip,0,.208*radius,.426*tip,finial,PLAIN,8,.078*radius,True)
    s.tube(0,y+.61*tip,0,.105*radius,.39*tip,finial,PLAIN,8,.015*radius)
    with s.detail():
        if white:
            for i in range(2):
                step=tip*(.15-.037*i)
                s.tube(0,y+tip*(.243+.32*i),0,.066*radius,step,"b7a36d",PLAIN,10,(.232-.061*i)*radius)
                s.tube(0,y+tip*(.243+.32*i)+step,0,(.232-.061*i)*radius,step,"93845a",PLAIN,10,.062*radius)
        else:
            for i in range(6):
                s.tube(0,y+tip*(.239+.064*i),0,(.23-i*.019)*radius,.035*tip,edge,PLAIN,8)
    park(s,banyan)
    s.paving(0,0,3.69*radius,3.69*radius,.15,"a39a8b",PAVING,3.8)
    return s


def catalogue(selected=None):
    sites=[
        *skyline(),
        *gulou(banyan,path_lamp),
        lake(banyan,path_lamp),
        *gulangyu(banyan),
        *monuments(banyan),
        *egret(banyan,path_lamp),
        lulei(banyan),
        *oldtowns(banyan,path_lamp),
        *airports(banyan,post=path_lamp),
        *communities(banyan,post=path_lamp),
        *campus(banyan),
        fuzhou_station(banyan,path_lamp),
        *regional_stations(banyan,path_lamp),
        convention(banyan,path_lamp), culture(banyan,path_lamp),
        provincial_library(banyan,path_lamp),
        stadium("olympic","福州海峡奥体中心主体育场",26.020281,119.279692,[1153245755,338329421]),
        north_venues(), sports_ground(banyan,path_lamp),
        square(banyan,path_lamp),
        pagoda("wuta","乌塔",26.0805189,119.2955934,34.74,5.24,"625f57","44454a",STONE,[705408947]),
        pagoda("baita","白塔",26.0809712,119.3008574,45.35,6.31,"f0e9d5","686966",WALL,[904683299]),
        pagoda("liankui","永泰联奎塔",25.8613238,118.937084,21.,4.23,"948d80","645f54",STONE,[9753580856,1077015101]),
    ]
    centre=[s for s in sites if (s.lat,s.lon)==DATUM]
    sites.append(neighbours(centre,banyan))
    for site in sites:
        if (site.lat,site.lon)==DATUM:
            clip_streets(site,980)
            clear_water(site)
        elif site.key in ("fuzhou_south","xiamen_north","xiamen_station"):clip_streets(site,715)
    return sites if not selected else [s for s in sites if s.key in selected]
