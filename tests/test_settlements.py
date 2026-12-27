# SPDX-License-Identifier: GPL-3.0-or-later
"""Verify levels of detail, mounted obstacle data and terrain masks agree."""
from collections import Counter
from pathlib import Path
import json,struct,sys,unittest,zlib
import numpy as np

ROOT=Path(__file__).resolve().parents[1]
CITY=ROOT/"data/city"
sys.path.insert(0,str(ROOT/"tools"))

class Districts(unittest.TestCase):
    def test_water_visual_matches_contact_grid(self):
        # Check every rendered texel against the four physical cells.
        # Unpack in strips to keep the peak memory low on smaller hosts.
        raw=(CITY/"metro.water").read_bytes()
        magic,w,h,west,north,scale=struct.unpack_from("<4sII3d",raw)
        self.assertEqual((magic,w%2,h%2),(b"WT01",0,0))
        bits=np.frombuffer(raw,dtype=np.uint8,offset=36).reshape(h,(w+7)//8)
        grid=np.frombuffer(zlib.decompress((CITY/"metro.grid").read_bytes()),np.uint8).reshape(h//2,w//2)
        for j in range(0,h,128):
            strip=np.unpackbits(bits[j:j+128],axis=1,count=w,bitorder="little")
            expected=strip.reshape(-1,2,w//2,2).sum(axis=(1,3),dtype=np.uint8)*63
            np.testing.assert_array_equal(grid[j//2:j//2+64],expected,err_msg=f"contact row {j}")
        regions=json.loads((CITY/"regions.json").read_text("utf8"))
        self.assertEqual(len(regions),len({x["key"] for x in regions}))
        for r in regions:
            self.assertTrue(west<=r["lon"]<west+w/scale and north-h/scale<r["lat"]<=north,r["key"])

    def test_town_pages(self):
        regions=json.loads((CITY/"regions.json").read_text("utf8"))
        districts={r["key"] for r in json.loads((CITY/"districts.json").read_text("utf8"))}
        tile=1280
        grid=np.frombuffer(zlib.decompress((CITY/"towns.grid").read_bytes()),np.uint8)
        atlas=grid.reshape((len(regions)+3)//4,tile,4,tile,2)
        for i,region in enumerate(regions):
            key=region["key"]
            self.assertIn(key,districts)
            self.assertTrue(atlas[i//4,:,i%4].any(),key)
            info=json.loads((CITY/(key+".json")).read_text("utf8"))
            np.testing.assert_allclose(info["origin"],[region["lat"],region["lon"]],atol=1e-6)
            self.assertEqual((info["width_m"],info["height_m"]),(region["width"],region["height"]))

    def test_bay_approaches(self):
        airports = json.loads((ROOT/"data/airfields.json").read_text("utf8"))
        districts = json.loads((CITY/"districts.json").read_text("utf8"))
        fields = [a for a in airports if a["id"] in ("ZSAM", "ZSQZ", "RCBS")]
        self.assertEqual(len(fields), 3)
        for a in fields:
            angle = np.deg2rad(a["heading"])
            c, s = np.cos(angle), np.sin(angle)
            nearby = 0
            for r in districts:
                if abs(a["lon"]-r["lon"])>.21 or abs(a["lat"]-r["lat"])>.21:
                    continue
                with (CITY/(r["key"]+".blocks")).open("rb") as f:
                    _, count, lon, lat, east, north = struct.unpack("<4sI4d", f.read(40))
                    rows = np.fromfile(f, dtype="<f4").reshape(count, 10)
                x, z, base, w, h, d, yaw, style, _, mode = rows.T
                dx = x + (lon-a["lon"])*east
                dz = z + (a["lat"]-lat)*north
                forward = dx*s-dz*c
                cross = np.abs(dx*c+dz*s)
                outside = np.maximum(-forward, forward-a["length"])
                radius = np.hypot(w,d)*.5
                # Leave a margin for each box. Surveyed buildings outside
                # the strip retain their heights and are checked in flight.
                runway = (cross < 45.+radius) & (outside < 30.+radius)
                self.assertFalse(runway.any(), (a["id"],r["key"],int(runway.sum())))
                corridor = (mode==1) & (cross < 82.+.07*outside+radius) & (outside<3000.)
                nearby += int(((mode==1)&(cross < 2400.)&(outside<3000.)).sum())
                high = corridor & (base+h+1. > a["alt"]+.04*(outside-radius))
                self.assertFalse(high.any(), (a["id"],r["key"],int(high.sum())))
            self.assertGreater(nearby, 30, a["id"])

    def test_light_atlas_covers_bay(self):
        data = (CITY/"night.atlas").read_bytes()
        tag, w, h = struct.unpack_from("<4sII", data)
        self.assertEqual((tag,w,h),(b"NL01",5120,5120))
        intensity = np.frombuffer(zlib.decompress(data[12:]), np.uint8).reshape(h,w,2)
        for lon,lat in [(118.06,24.45),(118.32,24.43),(118.58,24.91),(119.31,26.06)]:
            i, j = int((27.125-lat)*h/3.), int((lon-117.75)*w/3.)
            patch = intensity[i-28:i+28,j-28:j+28]
            self.assertGreater(np.count_nonzero(patch[:,:,0]), 24)
            self.assertGreater(np.count_nonzero(patch[:,:,1]), 12)

    def test_density(self):
        summary=Counter()
        for record in json.loads((CITY/"districts.json").read_text("utf8")):
            key=record["key"]
            report=json.loads((CITY/(key+".json")).read_text("utf8"))
            census=report["settlements"]
            self.assertEqual(census.pop("model"),"settlement-2")
            summary.update(census)
            data=CITY/(key+".blocks")
            with data.open("rb") as stream:
                magic,n,*_=struct.unpack("<4sI4d",stream.read(40))
                rows=np.fromfile(stream,dtype="<f4").reshape(-1,10)
            self.assertEqual((magic,n,len(rows)),(b"BL01",record["boxes"],record["boxes"]))
            self.assertEqual(int((rows[:,9]==1).sum()),record["infill"])
            self.assertEqual(sum(census.values()),record["infill"])
            summary["mapped"]+=record["buildings"]
            index=(CITY/(key+".cells")).read_bytes()
            sig,size,count=struct.unpack_from("<4sII",index)
            self.assertEqual(sig,b"CX01")
            self.assertEqual(len(index),12+count*28)
            end=0
            for u,v,t,offset,number,h,radius in struct.iter_unpack("<iiiIIff",index[12:]):
                self.assertEqual(offset,end)
                self.assertGreater(number,0)
                end=offset+number
            self.assertEqual(end,n)
        self.assertGreater(summary["mapped"],0)
        self.assertGreater(summary["urban"],summary["suburbs"])
        self.assertGreater(summary["suburbs"],summary["hills"])
        print(summary)
    @unittest.skipUnless((ROOT/"local/cache/N24E117-map.npy").exists(),"Bake cache optional")
    def test_only_eligible_neighborhoods(self):
        from filter_estates import refine
        for r in json.loads((CITY/"districts.json").read_text("utf8")):
            with (CITY/(r["key"]+".blocks")).open("rb") as stream:
                _,_,*origin=struct.unpack("<4sI4d",stream.read(40))
                rows=np.fromfile(stream,dtype="<f4").reshape(-1,10)
            stats={}
            kept=refine(rows.copy(),*origin,stats)
            self.assertTrue(np.array_equal(rows,kept),r["key"])

if __name__=="__main__":unittest.main()
