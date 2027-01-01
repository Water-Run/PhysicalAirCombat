# SPDX-License-Identifier: GPL-3.0-or-later
"""Structural silhouettes of selected bridges, fitted to the real deck cells.

The visible tower faces and the contact hulls use the same eight points.
Thin stay cables, lamp bands and secondary braces are visual detail.
See docs/roads-review29.md for the public sources and remaining estimates.
"""
from __future__ import annotations

import argparse
from math import cos, pi, radians, sin
from pathlib import Path
import json

import numpy as np

import road_delta
from map_edges import owned
from road_levels import Crossing, SITES, nearby
from strait_pages import CITY


class Structure:
    def __init__(self, city: Path, site: Crossing, with_deck=True):
        self.site = site
        if with_deck:
            self.sections = np.vstack([chunk for _, _, chunk in nearby(city, site)])
            self.centre = self.sections[:, :, :2].mean(axis=2)
        self.key = site.key
        self.result = {
            "key":site.key, "name":site.name, "lat":site.lat, "lon":site.lon,
            "base":0., "clearance":[], "hulls":[], "paint":[], "wires":[], "marks":[],
        }

    def cut(self, along):
        """Recover deck centres and edges on the same axis as the solver."""
        start, end = self.centre[:,0], self.centre[:,1]
        ds = end[:,0]-start[:,0]
        across = end[:,2]-start[:,2]
        choose = ((start[:,0]-along)*(end[:,0]-along)<=0.) & (np.abs(ds)>.84*np.hypot(ds,across))
        q = np.flatnonzero(choose)
        f = ((along-start[q,0])/ds[q])[:,None,None]
        edges = self.sections[q,0,:2]*(1.-f)+self.sections[q,1,:2]*f
        widths = np.abs(edges[:,1,2]-edges[:,0,2])
        c = edges.mean(axis=1)
        use = np.abs(c[:,2])<self.site.half_width+5.
        if self.key=="xinbei":
            use &= widths>4.
        if self.key=="gushan":
            use &= np.abs(c[:,2])<11.
        if self.key=="sanxianzhou":
            use &= widths>10.
        if not np.any(use):
            raise ValueError((self.key,along,c.round(2)))
        active = edges[use]
        a, b = active[:,:,2].min(), active[:,:,2].max()
        return .5*(a+b), float(np.max(active[:,:,1])), .5*(b-a)

    def attach(self, station, side=0., offset=0.):
        mid, elevation, half = self.cut(station)
        return np.array([station, elevation+offset, mid+side*half])

    def xyz(self, point):
        return np.round(np.asarray(point) @ self.site.frame, 4).tolist()

    def strut(self, p, q, width, height=None, material=0, scale=1.):
        """Closed, convex, tapered section. Corner bits are X, Y, Z."""
        if height is None:
            height = width
        p, q = np.asarray(p,dtype=float), np.asarray(q,dtype=float)
        axis = q-p
        length = float(np.linalg.norm(axis))
        if length < .05 or min(width,height,scale)<=0.:
            raise ValueError((self.key, p, q, width, height, scale))
        z = axis/length
        ref = np.array([1.,0.,0.]) if abs(float(z[1]))>.76 else np.array([0.,1.,0.])
        x = np.cross(ref,z)
        x /= np.linalg.norm(x)
        y = np.cross(z,x)
        block = []
        for i in range(8):
            tip = bool(i & 4)
            a = x*(width*.5 if i&1 else -width*.5)
            b = y*(height*.5 if i&2 else -height*.5)
            block.append(self.xyz((q if tip else p)+(a+b)*(scale if tip else 1.)))
        self.result["hulls"].append(block)
        self.result["paint"].append(material)

    def line(self, p, q, diameter=.153, material=1):
        if np.linalg.norm(np.asarray(p)-q)<.05:
            return
        self.result["wires"].append([*self.xyz(p), *self.xyz(q), diameter,material])

    def light(self, p, radius=.32, material=0):
        self.result["marks"].append([*self.xyz(p),radius,material])

    def beacon(self, centre, count=1):
        self.light(centre,.58,1)
        if count==2:
            self.light(np.array(centre)+[0.,0.,1.75],.43,1)

    def gate(self, station, rise, spread, tint=0, upper=.89, bright=2, twin=True):
        """Tapering legs either side of the two carriageways."""
        mid, base, half = self.cut(station)
        spread = max(spread,half+3.1)
        top = base+rise
        edge = spread*.78
        for s in [-1.,1.]:
            foot = [station, -1., mid+s*spread]
            deck = [station, base+1.1, mid+s*spread]
            crest = [station, top, mid+s*edge]
            self.reserve(station,foot[2],15.,11.)
            self.strut(foot,deck,6.7,8.7,tint,.87)
            self.strut(deck,crest,5.6,7.5,tint,.63)
            self.line([station-3.7,deck[1],deck[2]],[station-2.36,top-.4,crest[2]],.346,bright)
            self.line([station+3.7,deck[1],deck[2]],[station+2.36,top-.4,crest[2]],.346,bright)
            self.beacon([station,top+.2,crest[2]])
            self.strut([station,-.7,foot[2]],[station,1.05,foot[2]],10.1,14.4,0)
        for ratio in ([.39, upper] if twin else [upper]):
            x = spread*(1.-ratio)+ratio*edge
            y = base+rise*ratio
            self.strut([station,y,mid-x],[station,y,mid+x],4.67,4.26,tint)
            self.line([station,y+2.19,mid-x],[station,y+2.19,mid+x],.382,bright)
        return mid,base,top,edge

    def lamps(self, lo:float, hi:float, spacing:float, tint=0):
        for s in np.arange(lo,hi,spacing):
            c,y,w = self.cut(float(s))
            for side in [-1.,1.]:
                self.light((s,y+.97,c+side*(w-.17)),.34,tint)

    def sanxianzhou(self):
        mid, deck, _ = self.cut(0.)
        # Single central cable plane. Two lower legs occupy the median.
        node = np.array([0.,deck+42.,mid])
        for side in [-1.,1.]:
            point = self.attach(side*6.8)
            point[1] = -.7
            self.reserve(point[0],point[2],5.,2.1)
            self.strut(point,node,1.75,4.4,0,.89)
        crown = np.array([0.,deck+105.,mid])
        self.strut(node,crown,2.95,6.3,0,.75)
        self.line(node+[0,0,1.5],crown+[0,0,1.12],.28,2)
        self.line(node-[0,0,1.5],crown-[0,0,1.12],.28,2)
        self.beacon(crown+[0,.28,0],2)
        for bank,length in [(-1.,238.),(1.,175.)]:
            for frac in np.linspace(.18,.974,18):
                self.line([0.,deck+41.+frac*60.,mid],self.attach(bank*length*frac,0.,.93),.24,1)
        self.lamps(-237.,171.,21.)

    def gushan(self):
        mid,deck,top,edge = self.gate(0.,110.,21.,0,.879,3,False)
        # Traditional gate lintel with a shallow crown and cap moulding.
        for dy,width in [(-2.,18.),(0.,21.),(1.6,22.)]:
            self.strut([0.,top+dy,mid-width],[0.,top+dy,mid+width],4.6,1.76,0)
        for face in [-1.,1.]:
            self.line([-2.41,top+2.5,mid],[-2.41,top+3.7,mid+face*22.],.55,3)
            self.line([2.41,top+2.5,mid],[2.41,top+3.7,mid+face*22.],.55,3)
        for length,n in [(235.,32),(-150.,19)]:
            for side in [-1.,1.]:
                points=[]
                for k in range(n+2):
                    t=k/(n+1)
                    s=length*t
                    c,y,w=self.cut(s)
                    pos=np.array([s, (top-.82)*(1.-t)+(y+1.39)*t-19.*4.*t*(1.-t), c+side*edge])
                    points.append(pos)
                    if k:
                        self.line(points[k-1],pos,.63,3)
                    if 0<k<n+1:
                        self.line(pos,[s,y+.5,c+side*w],.132,1)
        self.lamps(-149.,234.,20.)

    def haicang(self):
        height = max(75.5,133.525-self.cut(0.)[1])
        gates = [self.gate(sign*324.,height,18.,0,.925,2) for sign in (-1.,1.)]
        for side in (-1.,1.):
            peaks = [np.array([sgn*324.,v[2]-.49,v[0]+side*v[3]]) for sgn,v in zip((-1.,1.),gates)]
            prior=None
            for i in range(55):
                t=i/54.
                spot=peaks[0]*(1.-t)+peaks[1]*t
                spot[1]-=64.8*4.*t*(1.-t)
                if prior is not None:self.line(prior,spot,.57,2)
                if 0<i<54:
                    self.line(spot,self.attach(spot[0],side,.74),.154,1)
                    if i%3==0:self.light(spot,.38,2)
                prior=spot
            for peak,sgn in zip(peaks,(-1.,1.)):
                tip=self.attach(sgn*554.,side,1.22)
                prior=peak
                for i in range(1,21):
                    t=i/20.
                    spot=peak*(1.-t)+tip*t
                    spot[1]-=11.7*4.*t*(1.-t)
                    self.line(prior,spot,.57,2)
                    if i<20:self.line(spot,self.attach(spot[0],side,.74),.146,1)
                    prior=spot
        # The two terminal anchorages have a heavy open frame below
        # the suspended deck. Their footprints replace generic boxes.
        for sign in (-1.,1.):
            x=sign*569.
            c,y,w=self.cut(x)
            centre=c+(4.65 if sign<0 else 2.7)
            self.reserve(x,centre,69.,57.)
            ground=2.8 if sign<0 else 21.8
            h=max(3.4,y-ground-5.25)
            self.strut([x-29.5,ground+2.45,centre],[x+29.5,ground+2.45,centre],44.,4.84,0)
            for v in (-1.,1.):
                end=[x+sign*21.,ground+4.,centre+v*16.]
                cap=[x-sign*15.,ground+h,centre+v*16.]
                self.strut(end,cap,8.3,9.4,0,.83)
                self.strut([x-sign*21.,ground+3.1,centre+v*16.],cap,7.3,8.5,0,.9)
                self.line(cap,self.attach(sign*554.,v,1.2),.54,2)
            self.strut([x-sign*15.,ground+h,centre-20.],[x-sign*15.,ground+h,centre+20.],9.4,5.6,0)
        self.lamps(-551.,552.,26.)

    def langqi(self):
        # Diamond towers. Pylon axes are aligned with the support points
        # and road tangents rather than the grid of the surrounding town.
        for bank in (-1.,1.):
            s=bank*338.
            mid,deck,half=self.cut(s)
            top=205.
            shoulder=max(half+5.2,17.5)
            for side in (-1.,1.):
                support=np.array([s,3.5,mid+side*6.3])
                elbow=np.array([s,deck+8.,mid+side*shoulder])
                stem=np.array([s,deck+(top-deck)*.64,mid+side*1.85])
                self.reserve(s,support[2],16.5,12.4)
                self.strut([s,-.86,support[2]],support,12.,16.,0)
                self.strut(support,elbow,6.3,9.2,0,.89)
                self.strut(elbow,stem,5.9,8.5,0,.74)
                self.line(elbow-[3.9,0,0],stem-[3.1,0,0],.44,3)
                self.line(elbow+[3.9,0,0],stem+[3.1,0,0],.44,3)
                for direction,distance in [(-bank,324.),(bank,269.)]:
                    for k in range(1,24):
                        t=k/24.
                        a=[s,stem[1]-9.+t*(top-stem[1]+6.),mid+side*2.8]
                        b=self.attach(s+direction*distance*(.16+.84*t),side,.87)
                        self.line(a,b,.192,4)
            self.strut([s,stem[1]-.9,mid],[s,top,mid],8.3,6.3,0,.72)
            self.beacon([s,top+.26,mid],2)
        self.lamps(-609.,610.,29.)

    def guandu(self):
        # Five continuous spans. The main three arches rise above the
        # carriageway. The two end spans remain below deck level.
        for station in [-225.5,-82.5,82.5,225.5]:
            mid,deck,w = self.cut(station)
            self.reserve(station,mid,7.2,19.1)
            self.strut([station,-.72,mid],[station,deck-1.45,mid],14.6,5.1,0,.89)
            self.strut([station,deck-1.91,mid-9.3],[station,deck-1.91,mid+9.3],6.8,1.22,0)
        for span,(a,b) in enumerate([(-225.5,-82.5),(-82.5,82.5),(82.5,225.5)]):
            rise = 23.6 if span==1 else 19.8
            before=None
            for i in range(17):
                u=i/16.
                section=a+(b-a)*u
                mid,deck,w=self.cut(section)
                arc=deck-.32+rise*4*u*(1.-u)
                pair=[np.array([section,arc,mid+side*(w+.67)]) for side in (-1.,1.)]
                if before is not None:
                    for j in (0,1):
                        self.strut(before[j],pair[j],1.16,1.31,5)
                        side=-1. if j==0 else 1.
                        self.line(before[j]+[0,.69,0],pair[j]+[0,.69,0],.163,5)
                        self.line(before[j]+[0,-.68,0],pair[j]+[0,-.68,0],.163,5)
                        if i<16:
                            self.line(pair[j],[section,deck+.36,mid+side*w],.176,5)
                if i%2==0 and 9.<arc-deck:
                    self.strut(pair[0],pair[1],.65,.58,5)
                if 3<=i<=13:
                    self.line(before[0],pair[1],.17,5)
                    self.line(before[1],pair[0],.17,5)
                if i%4==0:
                    self.light(pair[0],.31,1)
                    self.light(pair[1],.31,1)
                before=pair
        self.lamps(-236.,236.,19.)

    def xinbei(self):
        mid,deck,half=self.cut(0.)
        foot=max(18.,half+4.7)
        top=135.75
        merge=deck+44.
        for side in (-1.,1.):
            base=[0.,-1.,mid+side*foot]
            support=[0.,deck+1.,mid+side*foot]
            fork=[0.,merge,mid+side*1.28]
            self.reserve(0.,base[2],9.,7.5)
            self.strut(base,support,7.,8.7,0,.71)
            self.strut(support,fork,5.2,7.9,0,.84)
            self.line(np.array(support)+[3.8,0,0],np.array(fork)+[3.3,0,0],.61,2)
            self.line(np.array(support)-[3.8,0,0],np.array(fork)-[3.3,0,0],.61,2)
            self.line([0.,merge,mid+side*3.1],[0.,top,mid+side*2.2],.47,2)
            for k in range(17):
                ratio=k/16.
                x=side*(28.+143.*ratio)
                apex=[side*2.21,merge-2.+ratio*(top-merge-.73),mid]
                self.line(apex,self.attach(x,0.,.85),.24,1)
        self.strut([0.,merge-.83,mid],[0.,top,mid],6.1,7.,0,.68)
        self.beacon([0.,top+.12,mid],2)
        self.lamps(-172.,171.,24.)

    def danjiang(self):
        # Two bases occupy the longitudinal gap of the divided deck.
        # They meet near +72 m. The high tip is +200 m above sea level.
        mid,deck,half=self.cut(0.)
        self.reserve(0.,mid,34.,13.)
        self.strut([0.,-.98,mid],[0.,2.,mid],12.6,33.,0)
        for side in (-1.,1.):
            base=np.array([side*13.4,1.3,mid])
            ankle=np.array([side*11.6,deck+7.,mid])
            knee=np.array([side*6.4,53.,mid])
            merge=np.array([side*3.6,72.,mid])
            self.strut(base,ankle,8.1,8.76,0,.88)
            self.strut(ankle,knee,7.2,7.64,0,.94)
            self.strut(knee,merge,6.78,7.12,0,.92)
            self.line(base+[0.,0.,side*4.1],ankle+[0.,0.,side*3.62],.51,2)
            self.line(ankle+[0.,0.,side*3.62],knee+[0.,0.,side*3.39],.51,2)
            self.line(knee+[0.,0.,side*3.39],merge+[0.,0.,side*3.17],.51,2)
        axis=[(0.,71.,mid),(1.6,91.,mid),(3.6,125.,mid),(3.3,153.,mid),
              (1.4,180.,mid),(-.59,194.,mid),(-2.1,200.,mid)]
        sizes=[(7.,13.8),(6.7,12.),(5.9,10.4),(5.2,9.3),(4.7,8.),(3.6,6.1),(2.1,3.1)]
        for i,(a,b) in enumerate(zip(axis,axis[1:])):
            x,y=sizes[i]
            self.strut(a,b,x,y,0,sizes[i+1][0]/x)
            for side in (-1.,1.):
                self.line(np.array(a)+[0.,0.,side*x*.51],np.array(b)+[0.,0.,side*sizes[i+1][0]*.51],.44,2)
        self.beacon(axis[-1],2)
        for side,limit in [(-1.,175.),(1.,450.)]:
            for j in range(21):
                t=j/20.
                y=72.+t*120.
                x=float(np.interp(y,[v[1] for v in axis],[v[0] for v in axis]))
                s=side*(.143+.841*t)*limit
                for bank in (-1.,1.):
                    self.line([x+side*2.15,y,mid+bank*1.6],self.attach(s,bank*.29,.65),.176,1)
        self.lamps(-170.,442.,25.,2)


    def wuyuan(self):
        # Inward-leaning basket handle arch and two shorter shore arches.
        for x in [-104.,104.]:
            mid, deck, w = self.cut(x)
            self.strut([x,-.7,mid],[x,deck-1.6,mid],2.*w+3.,6.1,0,.85)
            self.reserve(x,mid,9.,2.*w+5.)
        for lo,hi,rise,steps in [(-162.,-104.,6.8,7),(-104.,104.,32.6,24),(104.,162.,6.8,7)]:
            before=None
            for k in range(steps+1):
                u=k/steps
                x=lo*(1.-u)+hi*u
                mid,deck,half=self.cut(x)
                h=4.*u*(1.-u)
                elevation=deck-1.+rise*h
                spread=half+1.35-h*rise*.071
                ends=[np.array([x,elevation,mid+sign*spread]) for sign in (-1.,1.)]
                if before is not None:
                    for side,sign in enumerate([-1.,1.]):
                        self.strut(before[side],ends[side],1.4,2.42-.67*h,0)
                        self.line(before[side]+[0.,1.04,0.],ends[side]+[0.,1.04,0.],.31,3)
                        if k<steps:
                            self.line(ends[side],self.attach(x,sign,.31),.166,1)
                    if rise>10. and k%3==0 and 8.<elevation-deck:
                        self.strut(ends[0],ends[1],.94,.81,0)
                before=ends
        self.lamps(-162.,162.,16.,2)

    def kinmen(self):
        # A low single-plane extradosed bridge, five narrow split heads.
        for x in [-400.,-200.,0.,200.,400.]:
            mid,deck,half=self.cut(x)
            top=deck+31.
            self.strut([x,-1.,mid],[x,2.4,mid],11.6,13.1,0)
            self.reserve(x,mid,14.,13.)
            self.strut([x,2.4,mid],[x,deck-2.5,mid],7.4,7.,0,.73)
            self.strut([x,deck-3.1,mid-half],[x,deck-3.1,mid+half],6.2,2.5,0)
            # The two cheeks preserve the lower and upper slots.
            for j in (-1.,1.):
                self.strut([x,deck-3.1,mid+j*1.57],[x,top,mid+j*.86],1.4,4.33,0,.8)
                self.line([x+j*1.9,deck+3.,mid+j*1.52],[x+j*1.66,top,mid+j*.88],.28,3)
                for n in range(8):
                    t=n/7.
                    target=x+j*(26.5+61.*t)
                    self.line([x+j*1.93,deck+10.1+t*19.4,mid],
                              self.attach(target,0.,.88),.18,1)
            self.strut([x,deck+12.,mid-1.57],[x,deck+12.,mid+1.57],4.06,2.41,0)
            self.strut([x,top-4.3,mid-1.2],[x,top-4.3,mid+1.2],3.9,1.7,0)
            self.beacon([x,top+.22,mid])
        self.lamps(-480.,481.,22.,2)

    def twin_stays(self,span,side_length,tops,count,lower):
        for direction in (-1.,1.):
            x=direction*span*.5
            mid,base,w=self.cut(x)
            top=tops[int(direction>0.)]
            footing=w+3.35
            neck=5.82 if lower else 3.38
            y=base+(top-base)*.54
            for sign in (-1.,1.):
                pad=[x,-1.55,mid+sign*(footing-4.8)]
                deck=[x,base+1.47,mid+sign*footing]
                shoulder=np.array([x,y,mid+sign*neck])
                crest=np.array([x,top,mid+sign*(neck-.41)])
                self.strut(pad,deck,5.6,8.1,0)
                self.strut(deck,shoulder,5.6,8.1,0,.81)
                self.strut(shoulder,crest,4.5,6.54,0,.93)
                self.reserve(x,pad[2],10.,8.21)
                self.beacon(crest+[0.,.36,0.])
                self.line(shoulder+[3.32,0.,0.],crest+[3.07,0.,0.],.45,2)
                self.line(shoulder-[3.32,0.,0.],crest-[3.07,0.,0.],.45,2)
                # End suspenders at the last elevated road section. The
                # southern hillside then carries the ground approach.
                back=side_length[int(direction>0.)]
                for side,length in [(-direction,span*.5-12.),(direction,back)]:
                    for k in range(count):
                        t=k/(count-1)
                        s=x+length*side*(.14+.86*t)
                        v=shoulder*(1.-t)+crest*t
                        self.line([v[0]+side*2.62,v[1]-7.15,v[2]],self.attach(s,sign,.83),.17,1)
            for h in [y+.72,top-7.1]:
                self.strut([x,h,mid-neck],[x,h,mid+neck],4.1,3.1,0)
            self.strut([x,base-4.5,mid-footing],[x,base-4.5,mid+footing],7.6,3.5,0)
        self.lamps(-span*.5-side_length[0],span*.5+side_length[1],25.)

    def changmen(self):
        self.twin_stays(550.,(67.,133.),(184.2,186.2),17,True)

    def qingzhou(self):
        self.twin_stays(605.,(241.,241.),(175.5,175.5),23,False)

    def reserve(self,station,offset,width,depth):
        pos=self.xyz([station,0.,offset])
        self.result["clearance"].append([pos[0],pos[2],round(float(width),3),round(float(depth),3),self.site.bearing-90.])

    def finish(self):
        if hasattr(self,self.key):
            getattr(self,self.key)()
        elif self.key in road_delta.TOWERS:
            road_delta.build(self)
        else:
            from road_crossings import build
            build(self)
        if len(self.result["paint"])!=len(self.result["hulls"]):
            raise ValueError("Unmatched paint on collision member")
        return self.result



def steelwork(city):
    """Place truss chords on the same cut sections as the height solve.

    Paired roads are not snapped together. Each side feeds its support
    line from the corresponding lane and the nearest parallel rail.
    Millimetric fixtures are optical. A wider bearing at a bent is solid.
    """
    from dataclasses import replace
    from road_pairs import PAIR_AXES, find_pairs, rail_page
    for code,lat,lon,heading,reach,width,rise in PAIR_AXES:
        site=Crossing(code,code,lat,lon,heading,(-reach,reach),(-1.,1.),0.,0.,0.,reach)
        chunks,sections,lines,ids,levels,spacing=find_pairs(city,site,width,rise,nearby)
        rails=rail_page(city,site.lat,site.lon,site.metric,site.frame,site.reach)
        # Orient each truss toward the outboard road shoulder. Use the
        # projected rail tangent, not the rail segment's nearest vertex.
        from scipy.spatial import cKDTree
        centres=rails.mean(axis=1)
        axis=rails[:,1,::2]-rails[:,0,::2]
        lane=lines[ids].mean(axis=1)
        dist,k=cKDTree(centres[:,::2]).query(lane[:,::2],k=7)
        v=lane[:,None,::2]-centres[k][:,:,::2]
        u=(v*axis[k]).sum(axis=2)/np.maximum(.001,(axis[k]**2).sum(axis=2))
        d=v-axis[k]*np.clip(u,-.5,.5)[:,:,None]
        closest=d[np.arange(len(ids)),np.linalg.norm(d,axis=2).argmin(axis=1)]
        grouped={}
        for iy,index in enumerate(ids):
            m=sections[index]
            left=m[:,2,::2].mean(axis=0)
            right=m[:,3,::2].mean(axis=0)
            outside=(left-right).dot(closest[iy])>0.
            edge=m[:,2 if outside else 3]
            other=m[:,3 if outside else 2]
            upper=.84*edge+.16*other
            lower=.76*edge+.24*other
            lower[:,1]=levels[iy,::2]-.82
            if np.min(upper[:,1]-lower[:,1])<6.8:continue
            if upper[0,0]>upper[1,0]:
                upper=upper[::-1]
                lower=lower[::-1]
            number=int(np.floor(upper[:,0].mean()/750.))
            group=grouped.setdefault(number,[])
            group.append((upper,lower))
        for number,items in grouped.items():
            centre=np.mean([q.mean(axis=0) for q,_ in items],axis=0)
            centre[1]=0.
            cx,_,cz=centre@site.frame
            anchor=replace(site, key=code+"_"+str(number).replace("-","n"),
                           lon=lon+cx/site.metric[0],lat=lat-cz/site.metric[1])
            section=Structure(city,anchor,with_deck=False)
            section.result["paired"]=code
            supports=[]
            for k,(hi,lo) in enumerate(sorted(items,key=lambda q:q[0][0,0])):
                a,b=hi-centre
                c,d=lo-centre
                section.line(a,b,.42,0)
                section.line(c,d,.65,0)
                if int(np.floor((hi[0,0]+hi[1,0])/24.))%2:
                    section.line(a,d,.37,0)
                else:section.line(c,b,.37,0)
                if not supports or min(np.linalg.norm((c[::2]-p)*[1.,4.]) for p in supports)>48.:
                    section.strut(c,a,.76,.85,6)
                    supports.append(c[::2].copy())
                    section.light(a,.22,0)
                else:
                    section.line(a,c,.29,0)
            if section.result["hulls"]:yield section.result


def build(city: Path, target: Path):
    group=[]
    for site in SITES:
        if not owned(site.lon,site.lat):continue
        rows=Structure(city,site).finish()
        group.append(rows)
        print(site.key,len(rows["hulls"]),"solid parts",len(rows["wires"]),"visual spans")
    from road_county import CROSSINGS,districts
    from road_pairs import PAIR_AXES
    if owned(CROSSINGS[0][3],CROSSINGS[0][2]):group.extend(districts(city,Structure))
    if any(owned(lon,lat) for _,lat,lon,*_ in PAIR_AXES):group.extend(steelwork(city))
    if (city/"hongtang.json").is_file():
        from road_hongtang import crossing
        group.append(crossing(city,Structure))
    print("Combined",len(group),"regions,",sum(len(g["hulls"]) for g in group),"solid sections")
    target.write_text(json.dumps({"format":1,"sites":group},ensure_ascii=False,
                                 separators=(",",":"),allow_nan=False)+"\n",
                      encoding="utf8",newline="\n")


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--city",type=Path,default=CITY)
    parser.add_argument("--output",type=Path,default=CITY/"bridge-markers.json")
    args=parser.parse_args()
    build(args.city,args.output)
