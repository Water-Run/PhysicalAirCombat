# SPDX-License-Identifier: GPL-3.0-or-later
"""Check the actual packaged transport assets and drawable contact geometry."""
from pathlib import Path
import json
import struct
import sys
import unittest
import zlib

import numpy as np
from scipy.spatial import cKDTree

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))

import shards
import street_pages
from road_corridors import Coverage, EDGE
from road_levels import SITES, far_points, json_at, nearby, spans
from strait_pages import CITY, WEST, SOUTH, WIDTH, HEIGHT


class Transport(unittest.TestCase):
    def test_boundary_weight(self):
        # A point on the intersection of two quarter-degree boundaries
        # is split in four. No tile owns a hidden extra half-pixel.
        density=Coverage()
        density.points(np.array([[0.,0.]]),np.array([1.]),np.array([.2]))
        self.assertEqual(len(density.samples),4)
        for cell in density.samples.values():
            index,weight=cell[0]
            self.assertEqual(len(index),1)
            np.testing.assert_allclose(weight,[[.25,.05]],rtol=1.e-6)

    def test_tunnel_mouths_stay_whole(self):
        """Every crossbeam in the city still has its six other parts in place."""
        from road_corridors import fittings
        total=0
        for record in json_at(CITY/"districts.json"):
            rows=np.fromfile(CITY/(record["key"]+".blocks"),"<f4",offset=40).reshape(-1,10)
            beams,parts=np.unique(fittings(rows)[1],return_counts=True)
            self.assertTrue(np.all(parts==7),record["key"])
            total+=len(beams)
        report=json_at(CITY/"transport.json")
        self.assertEqual(total,report["road_portals"]+report["rail_portals"])

    def test_supports_follow_their_own_deck(self):
        """Two crossing roads: the pier of the upper one ignores the lower one."""
        from city_regrade import Decks,supports
        def road(y,along):
            a=np.array([[-50.,y,-4.],[-50.,y,4.],[50.,y,4.],[50.,y,-4.]])
            return a if along else a[:,[2,1,0]]
        old=np.stack((road(12.,True),road(1.,False)))
        new=old.copy()
        new[1,:,1]-=3.
        rows=np.zeros((2,10))
        rows[0,:5]=0.,0.,0.,1.,12.   # pier up to the bridge
        rows[1,:5]=0.,20.,-.5,1.,1.5 # kerb of the street below
        rise,longer=supports(rows,np.array([0,1]),Decks(old,new),np.array([-3.,-3.]))
        np.testing.assert_allclose(rise,[0.,-3.],atol=1e-9)
        np.testing.assert_allclose(longer,[3.,0.],atol=1e-9)

    def test_estates_match_their_blocks(self):
        """An estate whose copy of a block is stale silently falls back to loose houses."""
        from neighbourhoods import NAME,load_overlay
        for key,(total,plans) in load_overlay(CITY/NAME).items():
            rows=np.fromfile(CITY/(key+".blocks"),"<f4",offset=40).reshape(-1,10)
            self.assertEqual(len(rows),total)
            ids=np.fromiter(plans,int)
            np.testing.assert_array_equal(rows[ids],np.stack([p[0] for p in plans.values()]),key)

    def test_corridor_pages(self):
        with (CITY/"corridors.grid").open("rb") as f:
            mark,west,south,w,h,sub,edge,channels=struct.unpack("<4sHHHHHHI",f.read(20))
            self.assertEqual((mark,west,south,w,h,sub,edge,channels),(b"TC01",WEST,SOUTH,WIDTH,HEIGHT,4,EDGE,2))
            offsets=np.fromfile(f,"<u4",w*h*sub*sub+1)
            self.assertEqual(offsets[0],f.tell())
            self.assertTrue(np.all(offsets[1:]>=offsets[:-1]))
            count=0
            for i,length in enumerate(np.diff(offsets)):
                if not length:continue
                count+=1
                a=zlib.decompress(f.read(int(length)))
                self.assertEqual(len(a),EDGE*EDGE*2)
                self.assertTrue(np.frombuffer(a,np.uint8).any())
            self.assertEqual(offsets[-1],f.tell())
            self.assertEqual(f.read(1),b"")
            self.assertGreater(count,150)

    def test_tunnels(self):
        features=json_at(CITY/"transport.json")
        with (CITY/"portals.batches").open("rb") as f:
            tag,n=struct.unpack("<4sI",f.read(8))
            self.assertEqual(tag,b"TP01")
            cells=set()
            counts=[0,0]
            for _ in range(n):
                x,z,k=struct.unpack("<iiI",f.read(12))
                self.assertNotIn((x,z),cells)
                cells.add((x,z))
                a=np.fromfile(f,"<f4",k*16).reshape(k,16)
                self.assertTrue(np.isfinite(a).all())
                rail=a[:,14]>.5
                self.assertTrue((a[:,12]>=3.).all())
                np.testing.assert_allclose(a[:,13],np.where(rail,6.7,5.35),atol=1.e-4)
                self.assertLess(np.abs(a[:,[3,11]]).max(),6000.01)
                self.assertGreater(np.min(a[:,0]*a[:,10]-a[:,8]*a[:,2]),.9)
                counts[0]+=int(np.count_nonzero(~rail))
                counts[1]+=int(np.count_nonzero(rail))
            self.assertEqual(b"",f.read(1))
        self.assertEqual(counts,[features["road_portals"],features["rail_portals"]])

    def test_lamp_buffers(self):
        with shards.stream(CITY,"roadlights.batches") as f:
            tag,n=struct.unpack("<4sI",f.read(8))
            self.assertEqual(tag,b"RL01")
            count=0
            cells=set()
            for _ in range(n):
                i,j,k,size=struct.unpack("<iiII",f.read(16))
                self.assertNotIn((i,j),cells)
                cells.add((i,j))
                self.assertTrue(0<k<=24000)
                a=np.frombuffer(zlib.decompress(f.read(size)),"<f4").reshape(k,16)
                self.assertTrue(np.isfinite(a).all())
                self.assertLessEqual(np.abs(a[:,[3,11]]).max(),1200.)
                self.assertLess(np.max(np.abs(a[:,0]*a[:,10]-a[:,8]*a[:,2]-1.)),1.e-4)
                self.assertTrue(((a[:,13]>6.)&(a[:,13]<15.)).all())
                count+=k
            self.assertEqual(b"",f.read(1))
            self.assertGreater(count,100000)

    def test_solids(self):
        library=json_at(CITY/"bridge-markers.json")
        self.assertEqual(library["format"],1)
        from road_county import CROSSINGS
        standalone=[s for s in library["sites"] if not s.get("paired") and not s.get("regional")]
        hongtang=[s for s in standalone if s["key"]=="hongtang"]
        self.assertEqual(len(hongtang),1)
        self.assertEqual(hongtang[0]["system"],"self-anchored suspension")
        self.assertGreaterEqual(len(hongtang[0]["hulls"]),400)
        landmarks=[s for s in standalone if s["key"]!="hongtang"]
        county=[s for s in library["sites"] if s.get("regional")]
        self.assertEqual({s["key"] for s in county},{q[0] for q in CROSSINGS})
        self.assertEqual(len(landmarks),len(SITES))
        self.assertEqual({site["key"] for site in landmarks},{s.key for s in SITES})
        self.assertEqual({s["paired"] for s in library["sites"] if s.get("paired")},{"pingtan","daoqingzhou"})
        for site in library["sites"]:
            h=np.array(site["hulls"])
            self.assertEqual(h.shape,(len(site["paint"]),8,3))
            self.assertTrue(np.isfinite(h).all())
            u,v,z=(h[:,k]-h[:,0] for k in [1,2,4])
            # A contact tower must have positive volume and the same
            # ordered corners as the scene's procedural box shape.
            self.assertGreater(np.min(np.sum(np.cross(u,v)*z,axis=1)),.005,site["key"])
            self.assertGreater(len(site["wires"]),0)
            self.assertGreater(len(site["marks"]),0)

    def test_vertical_profile(self):
        report=json_at(CITY/"bridge-profiles.json")
        self.assertEqual(len(report["cases"]),len(SITES))
        for site in SITES:
            surfaces=np.vstack([q for _,_,q in nearby(CITY,site)])
            bed=surfaces[:,:,2:].mean(axis=(1,2))
            dx=np.diff(surfaces[:,:,:2].mean(axis=2),axis=1).reshape(-1,3)
            use=(np.abs(bed[:,2])<site.half_width)&(np.abs(dx[:,0])>.89*np.linalg.norm(dx[:,::2],axis=1))
            use&=(bed[:,0]>=site.crown[0])&(bed[:,0]<=site.crown[1])
            # Measure the through carriageways, not the single-lane
            # scooter loops under Xinbei or the lower ramp at Gushan.
            # Width is independent of the fitted elevation being tested.
            width=np.linalg.norm(surfaces[:,:,0]-surfaces[:,:,1],axis=2).mean(axis=1)
            if site.key=="gushan":use&=width>8.
            if site.key=="xinbei":use&=width>5.
            self.assertTrue(use.any(),site.key)
            self.assertGreaterEqual(bed[use,1].min()+.03,site.soffit,site.key)
            self.assertLess(np.percentile(np.abs(dx[use,1])/np.maximum(.02,np.linalg.norm(dx[use,::2],axis=1)),98),.085,site.key)


    def test_paired_tracks(self):
        import road_levels as levels
        import road_pairs as pairs
        report=json_at(CITY/"bridge-profiles.json")
        road={c["key"]:c for c in report["paired"]}
        track={c["key"]:c for c in report["rail"]}
        self.assertEqual(len(road),2)
        for key,lat,lon,heading,reach,width,rise in pairs.PAIR_AXES:
            site=levels.Crossing(key,key,lat,lon,heading,(-reach,reach),(-1.,1.),0.,0.,0.,reach)
            _,box,mid,ids,rail,_=pairs.find_pairs(CITY,site,width,rise,levels.nearby)
            self.assertGreater(len(ids),1800 if key=="pingtan" else 650)
            self.assertEqual(len(ids),road[key]["candidate"])
            self.assertEqual(0,road[key]["short"])
            # Check start, mid-chord and end against the actual underside
            # geometry. The lower track contains both rail heads at 192 mm.
            deck=box[ids,:,2:,1].mean(axis=2)
            heights=np.column_stack((deck[:,0],deck.mean(axis=1),deck[:,1]))
            gap=heights-rail-.192
            self.assertGreater(float(gap.min()),7.72,key)
            # A discontinuity in a raised lane must not be hidden by a
            # low mean slope. Compare every chord, not just its midpoint.
            length=np.linalg.norm(mid[ids,0,::2]-mid[ids,1,::2],axis=1)
            grade=np.abs(deck[:,1]-deck[:,0])/np.maximum(.001,length)
            self.assertLess(np.max(grade),.09,key)
            self.assertLess(np.quantile(grade,.95),road[key]["road_before"][1],key)
            self.assertLess(track[key]["grade_after"][1],track[key]["grade_before"][1],key)
            self.assertGreater(track[key]["piers"],150)
            self.assertGreater(track[key]["posts"],95)
            self.assertLessEqual(track[key]["grade_after"][2],.091,key)

    def test_xiangan_water_gaps(self):
        from road_bridges import Structure
        from road_channels import ROUTE, frame, section
        markers=json_at(CITY/"bridge-markers.json")["sites"]
        supports={item["key"]:item["supports"] for item in markers if "supports" in item}
        self.assertEqual(sorted(j for group in supports.values() for j in group),list(range(36)))
        bays=np.diff(ROUTE[:,0])
        self.assertEqual((len(bays),int((bays==90.).sum()),int((bays==150.).sum())),(35,33,2))
        site=next(r for r in SITES if r.key=="xiangan")
        bridge=Structure(CITY,site)
        axis=frame(site)
        soffits=[]
        for i,station in enumerate(axis):
            nearby=axis[min(i+1,35)]-axis[max(i-1,0)]
            q,_,half=section(bridge,station,nearby)
            self.assertGreater(half,13.)
            soffits.append(q[1])
        np.testing.assert_allclose(np.array(soffits)[[7,16,28]],[26.8,38.8,21.3],atol=.05)
        # The three constraints must meet over their common approaches,
        # with no vertical step or artificial dip between shipping channels.
        self.assertGreaterEqual(min(np.diff(soffits[7:17])),-.07)
        self.assertLessEqual(max(np.diff(soffits[16:29])),.07)
        centre=bridge.centre.mean(axis=1)
        delta=bridge.centre[:,1]-bridge.centre[:,0]
        cover=np.interp(centre[:,0],axis[:,0],axis[:,2])
        use=(np.abs(centre[:,2]-cover)<21.)&(centre[:,0]>axis[0,0])&(centre[:,0]<axis[-1,0])
        self.assertGreater(int(use.sum()),500)
        slope=np.abs(delta[use,1])/np.linalg.norm(delta[use,::2],axis=1)
        self.assertLess(float(np.max(slope)),.048)

    def test_estuary_spans(self):
        """Both roads of every cabled bridge cross the channel at one height with nothing below."""
        import road_delta
        from civic_geometry import scales
        districts=json_at(CITY/"districts.json")
        markers={s["key"]:s for s in json_at(CITY/"bridge-markers.json")["sites"]}
        for key,(_,name,lat,lon,bearing,span,_,clear,depth,half) in road_delta.TOWERS.items():
            east,north=scales(lat)
            a=np.radians(bearing)
            def local(x,y):
                x,y=(x-lon)*east,(y-lat)*north
                return x*np.sin(a)+y*np.cos(a),x*np.cos(a)-y*np.sin(a)
            tops=[]
            for r in districts:
                if abs(r["lat"]-lat)*north>r["height"]*.5+span or abs(r["lon"]-lon)*east>r["width"]*.5+span:continue
                with (CITY/(r["key"]+".blocks")).open("rb") as f:
                    _,n,x0,y0,e,s=struct.unpack("<4sI4d",f.read(40))
                    b=np.fromfile(f,"<f4").reshape(n,10).astype(float)
                u,v=local(x0+b[:,0]/e,y0-b[:,1]/s)
                clearway=(np.abs(u)<span*.5-20.)&(np.abs(v)<half+4.)
                if key in road_delta.MASTS:clearway&=np.abs(u)>20.
                # A pier is taller than any girder, parapet or sign.
                self.assertEqual(int((clearway&(b[:,9]>=2.)&(b[:,4]>8.)).sum()),0,name)
                q=spans(CITY/(r["key"]+".spans"))[:,:12].reshape(-1,4,3).astype(float).mean(axis=1)
                u,v=local(x0+q[:,0]/e,y0-q[:,2]/s)
                middle=(np.abs(u)<20.)&(np.abs(v)<half+4.)
                tops.extend(zip(v[middle],q[middle,1]))
            # One anchor block behind each tower, and no part twice.
            hulls=np.array(markers[key]["hulls"],float).reshape(-1,24)
            self.assertEqual(len(np.unique(hulls.round(2),axis=0)),len(hulls),name)
            tops=np.array(tops)
            self.assertGreater(float(np.ptp(tops[:,0])),6.,name)
            self.assertLess(float(np.ptp(tops[:,1])),1.5,name)
            self.assertGreater(float(tops[:,1].min()),clear,name)

    def test_xinglin_rail(self):
        from road_pairs import _spatial,_in_zone
        site=next(r for r in SITES if r.key=="xinglin")
        tracks=[]
        piers=[]
        with shards.stream(CITY,"railways.rls") as f:
            label,pages=struct.unpack("<4sI",f.read(8))
            self.assertEqual(label,b"RR02")
            for _ in range(pages):
                x,z,flags,n=struct.unpack("<iiII",f.read(16))
                kind=flags&7
                if kind not in (1,2) or abs((x+.5)*4000.-(site.lon-119.)*100120.)>3500. or abs((z+.5)*4000.-(26.-site.lat)*110790.)>3500.:
                    f.seek(n*64,1)
                    continue
                rows=np.fromfile(f,"<f4",count=n*16).reshape(-1,16)
                q=_in_zone(_spatial(rows,x,z),site)
                use=(abs(q[:,0,0])<126.)&(q[:,0,2]>-33.)&(q[:,0,2]<-12.)
                if kind==1:tracks.extend(q[use])
                if kind==2:
                    p=q[:,0].copy()
                    p[:,1]+=rows[:,5]
                    piers.extend(p[use])
        tracks=np.array(tracks)
        piers=np.array(piers)
        self.assertGreaterEqual(len(tracks),10)
        self.assertEqual(len(piers),14)
        for side in (-1.,1.):
            cols=piers[(piers[:,2]+21.4)*side>0.]
            under=cols[np.abs(cols[:,0])<60.]
            np.testing.assert_allclose(np.sort(under[:,0]),[-55.,0.,55.],atol=.01)
            np.testing.assert_allclose(under[:,1],11.717,atol=.005)
            for p in under:
                a,b=tracks[:,0],tracks[:,1]
                u=np.clip((p[0]-a[:,0])/(b[:,0]-a[:,0]),0.,1.)
                predicted=a+(b-a)*u[:,None]-np.array([0.,1.09,0.])
                self.assertLess(np.linalg.norm(predicted-p,axis=1).min(),.008)

    def test_underground_junctions(self):
        from road_portal_nodes import gates,block_ids,read_pages,daylight
        rows,pages=gates(CITY)
        doc=json_at(CITY/"tunnel-junctions.json")
        masks=read_pages(CITY)
        selected={}
        for i,(x,z,slot,n) in enumerate(pages):
            if (x,z) not in masks:continue
            if not daylight(masks,(x,z),n)[slot]:selected[i]=True
        self.assertEqual(len(selected),len(doc["nodes"]))
        self.assertEqual(len({item[0] for item in doc["nodes"]}),len(selected))
        self.assertEqual(block_ids(CITY,rows,selected),doc["zones"])
        active=rows[list(selected)]
        expected=(150,22)
        self.assertEqual((int(np.sum(active[:,14]==0.)),int(np.sum(active[:,14]==1.))),expected)
        # Recheck two independent station cases. In the south forecourt
        # six junctions stay below grade. At the north station the road
        # really does return to the surface and both gates must remain.
        zone=rows[:,[3,11]]
        from road_corridors import GRID
        x0=(np.array([118.111116,24.470364])-[119.,26.])*[GRID[0],-GRID[1]]
        near=np.abs(active[:,[3,11]]-x0)<np.array([400.,440.])
        self.assertEqual(int(near.all(axis=1).sum()),6)
        for lon,lat in [(118.0665902,24.6391718),(118.066452,24.6394341)]:
            distance=np.linalg.norm(zone-[(lon-119.)*GRID[0],(26.-lat)*GRID[1]],axis=1)
            self.assertLess(float(distance.min()),.08)
            self.assertNotIn(int(np.argmin(distance)),selected)

    def test_bank_connections(self):
        import hashlib
        from road_corridors import offsets
        from road_rivers import wet_centres
        catalog=json_at(CITY/"bridge-profiles.json")["rivers"]
        zones=[]
        links=[]
        for region,ranges in catalog["routes"].items():
            all_boxes=spans(CITY/(region+".spans"))[:,:24].reshape(-1,2,4,3)
            ids=np.concatenate([np.arange(start,start+n) for start,n in ranges])
            self.assertEqual(len(np.unique(ids)),len(ids))
            points=all_boxes[ids,:,:2].mean(axis=2,dtype=float)
            profile=json_at(CITY/(region+".json"))
            lat,lon=profile["origin"]
            origin,scale=offsets(lon,lat,*profile["scale"])
            points[:,:,::2]=points[:,:,::2]*scale+origin
            links.append(points)
            zones.extend([region]*len(points)*2)
        line=np.concatenate(links)
        self.assertEqual(len(line),catalog["chords"])
        self.assertEqual(int(wet_centres(CITY,line.mean(axis=1)[:,::2]).sum()),catalog["wet_chords"])
        delta=line[:,1]-line[:,0]
        grade=np.abs(delta[:,1])/np.linalg.norm(delta[:,::2],axis=1)
        self.assertLess(grade.max(),.0821)
        np.testing.assert_allclose(np.quantile(grade,[.5,.95,1.]),catalog["grade_after"],atol=.00015)
        # Every end on an isolated river span must have one partner or
        # be a preserved approach to land. Test across district boundaries.
        endpoints=line.reshape(-1,3)
        distance,index=cKDTree(endpoints).query(endpoints,k=3,distance_upper_bound=.025)
        self.assertFalse(np.any(np.isfinite(distance[:,2])))
        joined=np.isfinite(distance[:,1])
        tips=endpoints[~joined]
        self.assertEqual(len(tips),2*catalog["runs"])
        fixed=np.rint(tips*1000.).astype("<i8")
        fixed=fixed[np.lexsort((fixed[:,1],fixed[:,2],fixed[:,0]))]
        self.assertEqual(hashlib.sha256(fixed.tobytes()).hexdigest(),catalog["ends_sha256"])
        regions=np.array(zones)
        links_between=np.sum(regions[joined]!=regions[index[joined,1]])//2
        self.assertGreater(links_between,0)
        print(len(line),"river/valley chords,",len(tips),"landings,",links_between,
              "cross-district joins, worst seam m",distance[joined,1].max())

    def test_decks_match_both_views(self):
        report=json_at(CITY/"bridge-profiles.json")
        directory={x["key"]:x for x in json_at(CITY/"districts.json")}
        far=[]
        with shards.stream(CITY,"bridges.batches") as f:
            tag,n=struct.unpack("<4sI",f.read(8))
            self.assertEqual(tag,b"BR01")
            for _ in range(n):
                x,z,k=struct.unpack("<iiI",f.read(12))
                far.append(np.fromfile(f,"<f4",12*k).reshape(-1,3))
        tree=cKDTree(np.vstack(far))
        for key in report["districts"]:
            with self.subTest(district=key):
                info=json_at(CITY/(key+".json"))
                contact=spans(CITY/(key+".spans"))[:,:24].reshape(-1,2,4,3)
                self.assertEqual(len(contact),directory[key]["spans"])
                self.assertTrue(np.all(contact[:,:,:2,1]>contact[:,:,2:,1]))
                remote=far_points(contact,info)
                error,_=tree.query(remote,distance_upper_bound=.02)
                self.assertLess(error.max(),.02)
                tops=[]
                bottoms=[]
                with street_pages.open_pages(CITY/(key+".roads")) as f:
                    tag,n=struct.unpack("<4sI",f.read(8))
                    self.assertEqual(tag,b"WL01")
                    for _ in range(n):
                        _,_,nv,ni,raw,stored=struct.unpack("<iiIIII",f.read(24))
                        data=zlib.decompress(f.read(stored))
                        self.assertEqual(len(data),raw)
                        p=np.frombuffer(data,"<f4",nv*3).reshape(-1,3)
                        style=np.frombuffer(data,"<f4",nv*2,32*nv).reshape(-1,2)[:,0]
                        tops.append(p[style>0])
                        bottoms.append(p[style==-1.])
                for mask,group in ((slice(0,2),tops),(slice(2,4),bottoms)):
                    closest=cKDTree(np.vstack(group))
                    errors,_=closest.query(contact[:,:,mask].reshape(-1,3),distance_upper_bound=.003)
                    self.assertLess(errors.max(),.003,key)


if __name__=="__main__":
    unittest.main()
