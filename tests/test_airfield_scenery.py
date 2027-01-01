# SPDX-License-Identifier: GPL-3.0-or-later
"""Check airport compatibility, both approaches and the public model archive."""
from pathlib import Path
import json
import math
import struct
import sys
import unittest

import numpy as np

ROOT=Path(__file__).resolve().parents[1]
CITY=ROOT/"data/city"
BOOK=ROOT/"data/airfield-guide"
sys.path.insert(0,str(ROOT/"tools"))
import shards
from civic_geometry import scales,surface
from map_edges import contains


def read(path):
    return json.loads(path.read_text("utf8"))


FIELDS=read(ROOT/"data/airfields.json")
KEYS=[a["id"]+"-"+a["end"] for a in FIELDS]
APPROACH=read(BOOK/"approach.json")
PLANS=read(ROOT/"tools/airfield_plans.json")["strips"]


class AirportScenery(unittest.TestCase):
    def test_save_slots_and_registry(self):
        self.assertEqual(KEYS[:15],[
            "YIXU-08","ZSAM-05","ZSFZ-03","ZSFZ-04","ZSQZ-03","RCBS-06",
            "RCQC-02","RCMQ-18","RCTP-05L","RCTP-05R","RCSS-10","RCKH-09",
            "RCYU-03","RCYU-03R","RCFN-04"])
        self.assertEqual(len(KEYS),len(set(KEYS)))
        self.assertEqual(set(PLANS),set(KEYS))
        self.assertEqual(set(APPROACH),set(KEYS))
        self.assertTrue({"ZSSM-06","XMAA-06","XMAA-07","RCFG-03","RCMT-03",
                         "RCWA-02","RCGI-17","RCLY-13","RCCM-02",
                         "ZGSZ-15","ZGSZ-16L","ZGSZ-16R","VHHH-07L","VHHH-07C",
                         "VHHH-07R","TZGA-03","ZSGS-08","ZSGZ-07"}.issubset(KEYS))
        source=(ROOT/"src/runways.inc").read_text("utf8").splitlines()[2:]
        self.assertEqual(len(source),len(FIELDS))
        for f,row in zip(FIELDS,source):
            self.assertEqual(row,'    {"%(id)s", "%(end)s", {%(lat)s, %(lon)s, %(alt)s}, %(heading)s, %(length)s, %(width)s},'%f)
            self.assertEqual((int(f["end"][:2])+17)%36+1,int(f["opposite"][:2]))
            self.assertTrue(contains(f["lon"],f["lat"]))

    def test_guide(self):
        from PIL import Image
        from airfield_atlas import extent
        places=read(BOOK/"places.json")
        photos=read(BOOK/"photos.json")
        self.assertEqual(set(places),{f["id"] for f in FIELDS})
        translated=read(BOOK/"places-en.json")
        self.assertEqual(set(places),set(translated))
        self.assertEqual(places["VHHH"]["standard"][:2],"4F")
        self.assertIn("1989",places["ZGSZ"]["construction"])
        for key,record in translated.items():
            self.assertEqual(set(record["notes"]),set(places[key]["runways"]))
            for field in ("construction","opened","history","story"):
                self.assertEqual(bool(places[key][field]),bool(record[field]),(key,field))
                self.assertNotRegex(record[field],r"[一-鿿]")
        self.assertIn("2027",places["XMAA"]["opened"])
        self.assertEqual(places["ZSQZ"]["runways"]["03"]["published"],"2,600 × 50 米")
        self.assertEqual(places["ZSSM"]["standard"],"4C")
        for code,entry in places.items():
            self.assertEqual({r["end"] for r in FIELDS if r["id"]==code},set(entry["runways"]))
            self.assertTrue(all(entry[k] for k in ("local_name","english_name","story","history","category")))
            self.assertTrue(entry["sources"] and all(url.startswith("https://") for url in entry["sources"]))
            for runway in entry["runways"].values():
                self.assertIn("published",runway)
                self.assertIn(runway["photo"],photos)
            rows=[f for f in FIELDS if f["id"]==code]
            camera=photos[entry["model"]]["capture"]
            self.assertEqual(camera["runway"],rows[0]["end"])
            self.assertGreater(camera["local_eye"][2],30.)
            self.assertGreater(camera["fov"],15.)
            self.assertLess(camera["fov"],70.)
            self.assertTrue(0.<=camera["hour"]<24.)
            satellite=photos[entry["satellite"]]
            geo=satellite["frame"]
            lon,lat,width=extent(rows)
            self.assertTrue(geo["north_up"])
            self.assertAlmostEqual(geo["centre_lon"],lon,places=6)
            self.assertAlmostEqual(geo["centre_lat"],lat,places=6)
            self.assertAlmostEqual(geo["width_m"],width,delta=.01)
            self.assertEqual("2020" in satellite["year"],satellite.get("prior_grid_cells",0)>0)
            for role,size in (("model",(1920,1080)),("satellite",(896,504))):
                key=entry[role]
                self.assertEqual(key,code+"-"+role)
                self.assertTrue(all(photos[key][f] for f in ("artist","license","terms","source","year")))
                with Image.open(BOOK/(key+".jpg")) as frame:
                    self.assertEqual(frame.size,size)
                    frame.verify()

    def test_hub_cameras(self):
        """Keep the mapped primary roof and both HK halls in the frame."""
        from PIL import Image
        photos=read(BOOK/"photos.json")
        def xyz(local):
            u,v,y=local
            return np.array([v,y,-u],dtype=float)
        for key in ("VHHH-07C","ZGSZ-15"):
            code,end=key.split("-")
            camera=photos[code+"-model"]["capture"]
            self.assertEqual(camera["runway"],end)
            eye=xyz(camera["local_eye"])
            look=xyz(camera["local_target"])-eye
            look/=np.linalg.norm(look)
            right=np.cross(look,[0.,1.,0.])
            right/=np.linalg.norm(right)
            up=np.cross(right,look)
            f=math.tan(math.radians(camera["fov"])*.5)
            halls=[(np.array(h["footprint"]).reshape(-1,2),h["height"])
                   for h in PLANS[key]["halls"]]
            main=max(halls,key=lambda item:np.ptp(item[0][:,0]))
            include=[main]
            if code=="VHHH":include.extend((p,h)for p,h in halls if p[:,0].min()>4200.)
            self.assertEqual(len(include),2 if code=="VHHH" else 1)
            local=np.array([xyz((u,v,y)) for p,h in include for u,v in p for y in (0,h+12.)])-eye
            depth=local@look
            self.assertGreater(float(depth.min()),0.,code)
            points=(local@np.array([right*9./16.,up]).T)/(depth*f)[:,None]
            self.assertLess(float(np.abs(points).max()),.945,code)
            self.assertGreater(float(np.ptp(points[:,0])),1.55,code)
            plate=photos[code+"-apron"]
            self.assertEqual(plate["capture"]["runway"],end)
            self.assertTrue(all(plate[k]for k in ("name","caption","source","license","terms","year","artist")))
            self.assertLess(plate["capture"]["local_eye"][2],40.)
            with Image.open(BOOK/(code+"-apron.jpg"))as frame:
                self.assertEqual(frame.size,(1920,1080))
                frame.verify()

    def test_plain_fields(self):
        """A field without a public terminal has the common layout and says so."""
        places,sites=read(BOOK/"places.json"),{s["key"]:s for s in read(CITY/"landmarks.json")["sites"]}
        plain={code for code,entry in places.items() if entry["status"]=="跑道场景"}
        self.assertGreaterEqual(len(plain),19)
        self.assertEqual(plain,{key[:4] for key,plan in PLANS.items() if "fitted" in plan})
        for key,plan in PLANS.items():
            if key[:4] in plain:
                self.assertNotIn("halls",plan,key)
                self.assertRegex(plan["osm"],r"^w\d+$")
        for code in plain:
            self.assertTrue(places[code]["category"].startswith("军用"),code)
            for runway in places[code]["runways"].values():
                self.assertIn("不表示实际设施",runway["note"],code)
            site=sites["terminal_"+code.lower()]
            self.assertLess(site["solids"][1],40,code)
            self.assertFalse(site.get("parked"),code)

    def test_grading_keeps_the_shore(self):
        """Grading a plain strip leaves the sea open beyond its own shoulder."""
        import bake_terrain as bake
        for f,key in zip(FIELDS,KEYS):
            if "fitted" not in PLANS[key] or f["id"] in {k["id"] for k in FIELDS if k is not f}:
                continue
            lat,lon=math.floor(f["lat"]),math.floor(f["lon"])
            h=np.full((bake.R+1,bake.R+1),bake.SEA,float)
            old=bake.AIRFIELDS
            bake.AIRFIELDS=[f]
            try:bake.flatten(h,lon,lat)
            finally:bake.AIRFIELDS=old
            j,i=np.nonzero(h!=bake.SEA)
            east,north=scales(f["lat"])
            x,y=(lon+i/bake.R-f["lon"])*east,(lat+j/bake.R-f["lat"])*north
            c,s=math.cos(math.radians(f["heading"])),math.sin(math.radians(f["heading"]))
            u,v=y*c+x*s,x*c-y*s
            away=np.hypot(np.maximum(0,np.maximum(-u,u-f["length"])),v)
            margin=PLANS[key].get("margin",195 if f["length"]<1800 else 320)
            self.assertTrue(len(away),key)
            self.assertLess(away.max(),margin+2.,key)

    def test_catalog(self):
        from collections import Counter
        index=read(BOOK/"catalog.json")
        self.assertEqual(index["format"],1)
        self.assertRegex(index["source_sha256"],r"^[a-f0-9]{64}$")
        rows=index["entries"]
        self.assertEqual(len(rows),len({r["key"] for r in rows}))
        self.assertEqual(Counter(r["source_type"] for r in rows),{
            "small_airport":59,"medium_airport":37,"large_airport":18,"closed":21,
            # Strips that no register lists. They are drawn on the public map.
            "map":3,
            # Two army strips are listed as heliports. They are in the book because they have a scene.
            "heliport":2})
        self.assertTrue(all(r["scene_id"] for r in rows if r["source_type"]=="heliport"))
        linked=[r["scene_id"] for r in rows if r["scene_id"]]
        self.assertCountEqual(linked,{f["id"] for f in FIELDS})
        categories={"民用","军民合用","军用","历史","待核"}
        linked_status={"客运场景","通航场景","预览","历史训练","跑道场景"}
        for row in rows:
            self.assertIn(row["category"],categories)
            self.assertTrue(row["region"] and row["reason"] and row["english_name"])
            self.assertTrue(row["name"] and row["local_name"] and row["sources"])
            self.assertTrue(all(a.startswith("https://") for a in row["sources"]))
            self.assertEqual(bool(row["scene_id"]),row["status"] in linked_status)
            if row["category"]=="待核":
                self.assertFalse(row["scene_id"])
            # A military field gets its public runway and nothing that is copied from the site.
            if row["scene_id"]:
                self.assertEqual(row["category"]=="军用",row["status"]=="跑道场景",row["name"])
            self.assertTrue(set(row).isdisjoint({"lat","lon","position","heading","runways"}))
        special={r["scene_id"]:r for r in rows if r["scene_id"]}
        self.assertEqual(special["XMAA"]["status"],"预览")
        self.assertEqual(special["YIXU"]["status"],"历史训练")
        self.assertEqual(special["ZSYH"]["status"],"通航场景")
        self.assertEqual(special["VHHH"]["local_name"],"香港國際機場")
        self.assertTrue(any("福清" in row["aliases"] and row["scene_id"]=="XFLT" for row in rows))
        self.assertEqual(len({r["name"] for r in rows}),len(rows))
        for code,aliases in {"ZSSM":["沙县机场","三明机场"],"ZSQZ":["泉州机场","晋江机场"],
                             "XMAA":["厦门新机场","翔安机场"],"VHHH":["赤鱲角機場"],
                             "RCTP":["桃園機場","中正國際機場"],"RCQC":["馬公機場"],
                             "ZSWZ":["温州永强机场"]}.items():
            self.assertTrue(set(aliases)<=set(special[code]["aliases"]),code)

    def test_supports_and_grade(self):
        bulbs=0
        for f,key in zip(FIELDS,KEYS):
            lat,lon=f["lat"],f["lon"]
            east,north=scales(lat)
            c,s=math.cos(math.radians(f["heading"])),math.sin(math.radians(f["heading"]))
            def height(u,v):
                return surface(lat+(u*c-v*s)/north,lon+(u*s+v*c)/east)-f["alt"]
            pair=APPROACH[key]
            self.assertEqual([row["end"] for row in pair],[f["end"],f["opposite"]])
            self.assertTrue(pair[0]["grounds"])
            for far,profile in enumerate(pair):
                for distance,half,crossbar,*feet in profile["rows"]:
                    self.assertNotIn(distance,profile.get("gaps",[]))
                    self.assertEqual(len(feet),3)
                    self.assertGreaterEqual(crossbar-max(feet),.61)
                    bulbs+=half*2+1
                    u=f["length"]+distance if far else -distance
                    for index,v in enumerate([-half*2.17,0.,half*2.17]):
                        self.assertLess(abs(height(u,v)-feet[index]),.16,(key,u,v))
            # Spot a signed-distance bug that made a trough on both sides
            # of the new island terminal despite two perfectly flat strips.
            for start,end,left,right,_ in PLANS[key].get("platforms",[]):
                for u in np.linspace(start+100.,end-100.,9):
                    for v in np.linspace(left+100.,right-100.,7):
                        self.assertLess(abs(height(u,v)),.2,(key,u,v))
        self.assertGreater(bulbs,1500)

    def test_hall_geometry(self):
        sites={s["key"]:s for s in read(CITY/"landmarks.json")["sites"]}
        count=0
        if True:
            for field,key in zip(FIELDS,KEYS):
                ident=field["id"]
                hall_name={"XMAA":"xiangan_terminals","ZSFZ":"changle_terminals",
                           "ZSAM":"gaoqi_terminals"}.get(ident,"terminal_"+ident.lower())
                if ident=="YIXU":continue
                s=sites[hall_name]
                self.assertGreater(s["solids"][1],0)
                self.assertTrue(s["high"] and s["low"])
                e,n=scales(field["lat"])
                theta=math.radians(field["heading"])
                # The same projected civic geometry is loaded no matter
                # which runway is active. Include secondary parallel strips.
                q=shards.solids(CITY,s).astype(float)
                blocks=len(q)
                dx=q[:,:,0]+(s["lon"]-field["lon"])*e
                dz=q[:,:,2]+(field["lat"]-s["lat"])*n
                u=dx*math.sin(theta)-dz*math.cos(theta)
                v=dx*math.cos(theta)+dz*math.sin(theta)
                touch=(u.max(axis=1)>0)&(u.min(axis=1)<field["length"])
                touch&=(v.min(axis=1)<field["width"]*.5+1.)&(v.max(axis=1)>-field["width"]*.5-1.)
                self.assertFalse(touch.any(),(key,np.where(touch)[0][:10]))
                count+=blocks
        self.assertGreater(count,3000)

    def test_static_aprons(self):
        """Parking bays belong to public terminals and remain outside walls.

        Inspect the actual exported solids. A decorative overlap in one's
        own aircraft is fine, but all other supports must leave its fuselage
        and wings free. Three wheel groups must bear on the apron.
        """
        import shapely as sp
        sites=read(CITY/"landmarks.json")["sites"]
        seen=set()
        total=0
        boardings=0
        if True:
            for site in sites:
                if not site.get("parked"):continue
                key=site["key"]
                self.assertNotIn(key,seen)
                self.assertNotEqual(key,"xiangan_terminals")
                seen.add(key)
                corners=shards.solids(CITY,site).astype(float)
                n=len(corners)
                outlines=sp.convex_hull(sp.multipoints(corners[:,:,[0,2]]))
                tree=sp.STRtree(outlines)
                used=np.zeros(n,dtype=bool)
                east,north=scales(site["lat"])
                access={k:(r,p,h) for k,r,p,h in site.get("boarding",[])}
                if key in ("terminal_zgsz","terminal_vhhh"):
                    self.assertGreaterEqual(len(access),19,key)
                    self.assertTrue(site.get("housing"),key)
                for start,count in site["parked"]:
                    self.assertGreater(count,30)
                    self.assertLessEqual(start+count,n)
                    self.assertFalse(used[start:start+count].any())
                    used[start:start+count]=True
                    q=corners[start:start+count]
                    bbox=sp.convex_hull(sp.multipoints(q[:,:,[0,2]].reshape(-1,2)))
                    conflict=tree.query(bbox,predicate="intersects")
                    foreign=conflict[(conflict<start)|(conflict>=start+count)]
                    if start in access:
                        # The bridge head lies in the empty triangle between
                        # nose and wing tip. Only the boarding assembly can
                        # enter that triangle. Inspect every individual hull
                        # in it and reject any penetration of actual solids.
                        ramp,post,head=access[start]
                        self.assertLess(ramp,post)
                        self.assertLess(post,head)
                        self.assertLess(head,n)
                        self.assertGreaterEqual(ramp,start+count)
                        self.assertTrue(((foreign>=ramp)&(foreign<=head)).all(),key)
                        cells=outlines[start:start+count]
                        for i in range(ramp,head+1):
                            self.assertGreater(float(sp.distance(cells,outlines[i]).min()),.08,key)
                        def section(i):
                            return q[i:i+8][:,[0,1,4,5]].mean(axis=(0,1))[[0,2]]
                        # The fuselage starts at the nose, +X toward
                        # the tail, +Z toward the front left entry door.
                        nose=section(0)
                        aft=section(8)-nose
                        aft/=np.linalg.norm(aft)
                        headpoint=corners[head].mean(axis=0)[[0,2]]-nose
                        self.assertAlmostEqual(float(headpoint@aft),5.45,delta=.025)
                        self.assertAlmostEqual(float(headpoint@[-aft[1],aft[0]]),5.37,delta=.025)
                        for foot in corners[post:head]:
                            x,y,z=foot[foot[:,1].argmin()]
                            ground=surface(site["lat"]-z/north,site["lon"]+x/east)-site["base"]
                            self.assertTrue(-.44<y-ground<.012,key)
                            self.assertGreater(float(foot[:,1].max()),ground+2.,key)
                        boardings+=1
                    else:
                        self.assertEqual(len(foreign),0,key)
                    wheels=[]
                    for block in q:
                        i=block[:,1].argmin()
                        x,y,z=block[i]
                        ground=surface(site["lat"]-z/north,site["lon"]+x/east)-site["base"]
                        self.assertGreater(y-ground,-.02,key)
                        if y-ground<.19:wheels.append((x,z))
                    self.assertGreaterEqual(len(wheels),6,key)
                    self.assertGreater(sp.convex_hull(sp.multipoints(wheels)).area,32.,key)
                    total+=1
        self.assertTrue({"terminal_zssm","terminal_zsqz","terminal_zgsz",
                         "terminal_vhhh","terminal_rctp"}<=seen)
        self.assertGreaterEqual(total,10)
        print(total,"illustrative passenger aircraft checked in",len(seen),"scenes,",
              boardings,"front-left bridge contacts")

    def test_field_clearance(self):
        zones=read(CITY/"landmarks.json")["zones"]
        fields=FIELDS
        for r in read(CITY/"districts.json"):
            subset=[f for f in fields if abs(r["lon"]-f["lon"])<.21 and abs(r["lat"]-f["lat"])<.21]
            if not subset:continue
            with (CITY/(r["key"]+".blocks")).open("rb") as stream:
                _,n,lon,lat,east,north=struct.unpack("<4sI4d",stream.read(40))
                rows=np.fromfile(stream,"<f4").reshape(n,10)
            keep=rows[:,9]<=1
            keep[zones.get(r["key"],{}).get("skip",[])]=False
            x,z,_,w,_,d,*_=rows[keep].T
            for f in subset:
                a=np.radians(f["heading"])
                v=(x+(lon-f["lon"])*east)*np.cos(a)+(z+(f["lat"]-lat)*north)*np.sin(a)
                u=(x+(lon-f["lon"])*east)*np.sin(a)-(z+(f["lat"]-lat)*north)*np.cos(a)
                radius=np.hypot(w,d)*.5
                inside=(np.abs(v)<radius+f["width"]*.5+9.)&(np.maximum(-u,u-f["length"])<radius)
                self.assertFalse(inside.any(),(r["key"],f["id"]))


if __name__=="__main__":
    unittest.main()
