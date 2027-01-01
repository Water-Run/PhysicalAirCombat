# SPDX-License-Identifier: GPL-3.0-or-later
"""Verify levels of detail, mounted obstacle data and terrain masks agree."""
from collections import Counter
from pathlib import Path
import json,struct,sys,unittest,zlib
import numpy as np
from scipy.ndimage import label

ROOT=Path(__file__).resolve().parents[1]
CITY=ROOT/"data/city"
sys.path.insert(0,str(ROOT/"tools"))
from strait_pages import WEST, SOUTH, NORTH, WIDTH, HEIGHT, STEP, Reader, WATER_TAG, WATER_COLUMN

class Districts(unittest.TestCase):
    def test_water_visual_matches_contact_grid(self):
        # Check every rendered texel against the four physical cells.
        # Unpack in strips to keep the peak memory low on smaller hosts.
        raw=(CITY/"metro.water").read_bytes()
        magic,w,h,west,north,scale=struct.unpack_from("<4sII3d",raw)
        self.assertEqual((magic,w,h,west,north,scale),
                         (WATER_TAG,WIDTH*STEP,HEIGHT*STEP,WEST,NORTH,STEP))
        offsets=np.frombuffer(raw,dtype="<u4",count=h+1,offset=36)
        edges=np.frombuffer(raw,dtype=WATER_COLUMN,offset=36+(h+1)*4)
        self.assertEqual((offsets[0],offsets[-1]),(0,len(edges)))
        self.assertTrue((offsets[1:]>=offsets[:-1]).all())
        self.assertFalse((offsets%2).any())
        self.assertTrue((edges[::2]<edges[1::2]).all() and edges.max()<=w)
        grid=Reader(CITY/"metro.grid")
        self.assertEqual((grid.tag,grid.edge,grid.channels,grid.divisions),(b"WG02",STEP//2,1,1))
        samples=0
        for j in range(0,h,128):
            if j%STEP==0:
                pages=[grid.read(i,HEIGHT-1-j//STEP) for i in range(WIDTH)]
            rows=offsets[j:j+129]
            local=edges[rows[0]:rows[-1]]
            indices=np.repeat(np.arange(128),np.diff(rows).astype(int))
            self.assertTrue(((indices[1:]!=indices[:-1])|(local[1:]>local[:-1])).all())
            # Decode only populated columns. Empty pages must have no
            # physical intervals, even when a river crosses the page seam.
            strip=np.zeros((128,w+1),np.uint8)
            strip[indices,local]=1
            np.bitwise_xor.accumulate(strip,axis=1,out=strip)
            self.assertFalse(strip[:,-1].any())
            y=(j%STEP)//2
            for i,page in enumerate(pages):
                part=strip[:,i*STEP:(i+1)*STEP]
                if page is None:
                    self.assertFalse(part.any(),(j,i))
                    continue
                expected=(part[0::2,0::2]+part[0::2,1::2]+part[1::2,0::2]+part[1::2,1::2])*63
                np.testing.assert_array_equal(page[y:y+64,:,0],expected,err_msg=f"contact row {j} page {i}")
                samples+=int(part.sum())
        self.assertEqual(samples,int(np.sum(edges[1::2]-edges[::2])))
        self.assertGreater(samples,8_000_000)
        regions=json.loads((CITY/"regions.json").read_text("utf8"))
        self.assertEqual(len(regions),len({x["key"] for x in regions}))
        for r in regions:
            self.assertTrue(west<=r["lon"]<west+w/scale and north-h/scale<r["lat"]<=north,r["key"])

    def test_water_line_coverage(self):
        # Qingliang Creek from the Ruyi crossing down to South Gate.
        # The former 14 m width left dry cells at oblique grid crossings.
        from river_coverage import intervals, supercover, W, dry_only
        points=np.array([[118.9267414,25.8681322],[118.9283326,25.8666901],
                         [118.9295159,25.8654877]])
        xy=(points-[WEST,NORTH])*[STEP,-STEP]
        path=supercover(xy[:-1],xy[1:])
        _,water=intervals(CITY/"metro.water")
        self.assertGreater(len(path),20)
        self.assertEqual(len(dry_only(path,water)),0)
        # Reverse a short diagonal and straddle a degree boundary.
        a=np.array([[STEP-1.9,12.26]])
        b=np.array([[STEP+2.6,13.9]])
        cross=supercover(a,b)
        np.testing.assert_array_equal(cross,supercover(b,a))
        columns=cross%(W+1)
        self.assertEqual(set(columns),set(range(STEP-2,STEP+3)))
        self.assertTrue(np.all(np.diff(cross)>0))

    def test_thin_banks_between_ponds(self):
        import shapely as sp
        from river_coverage import thin_banks, BLOCK
        west,north=113.5,22.75
        box=(west,north-1/BLOCK,west+1/BLOCK,north)
        across,down=1/102700,1/110790
        # Two ponds on a slant, 7 m apart. The bank misses most cell centres.
        ring=lambda y:sp.Polygon([(west+x*across,north-(y+dy+.21*x)*down) for x,dy in ((200,0),(2200,0),(2200,90),(200,90))])
        first,second=ring(600),ring(697)
        lake=np.array([],dtype=object)
        dried=thin_banks(box,np.array([first,second]),lake)
        centre=(np.arange(STEP//BLOCK)+.5)/STEP
        lon,lat=np.meshgrid(west+centre,north-centre)
        land=~(sp.contains_xy(first,lon,lat)|sp.contains_xy(second,lon,lat))
        columns=slice(int(250*across*STEP),int(2150*across*STEP))
        def joined(dry):
            # From one end of the bank to the other, over sides and corners.
            strip=dry[:,columns].copy()
            inside=sp.contains_xy(sp.MultiPoint(list(first.exterior.coords)+list(second.exterior.coords)).convex_hull,lon,lat)[:,columns]
            marks,_=label(strip&inside,structure=np.ones((3,3)))
            return bool((set(marks[:,0])&set(marks[:,-1]))-{0})
        self.assertFalse(joined(land))
        self.assertTrue(joined(land|dried))
        self.assertFalse(np.any(dried&land))
        # The ponds keep four fifths of their cells, and no other water gives way.
        self.assertLess(dried.sum(),.2*(~land).sum())
        self.assertFalse(thin_banks(box,np.array([first]),np.array([second]))[sp.contains_xy(second,lon,lat)].any())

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

    def test_strait_approaches(self):
        airports = json.loads((ROOT/"data/airfields.json").read_text("utf8"))
        districts = json.loads((CITY/"districts.json").read_text("utf8"))
        fields = [a for a in airports if a["id"] in
                  ("ZSAM","ZSQZ","RCBS","RCQC","RCMQ","RCTP","RCSS","RCKH","RCYU","RCFN")]
        self.assertEqual(len(fields), 12)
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

    def test_light_atlas_covers_strait(self):
        grid=Reader(CITY/"night.atlas")
        self.assertEqual((grid.tag,grid.edge,grid.channels,grid.divisions),(b"NL02",1706,2,1))
        for lon,lat in [(118.06,24.45),(118.32,24.43),(118.58,24.91),(119.31,26.06),
                        (121.53,25.05),(120.30,22.64),(120.66,24.15),(121.61,23.98),
                        (117.012,25.077),(117.634,26.267),(117.642,24.516),(118.075,27.386),
                        (119.565,23.567),(119.933,26.155)]:
            intensity=grid.read(int(lon)-WEST,int(lat)-SOUTH)
            self.assertIsNotNone(intensity,(lon,lat))
            i, j = int((1.-lat%1)*grid.edge), int((lon%1)*grid.edge)
            patch = intensity[max(0,i-28):i+28,max(0,j-28):j+28]
            self.assertGreater(np.count_nonzero(patch[:,:,0]), 24,(lon,lat))
            self.assertGreater(np.count_nonzero(patch[:,:,1]), 12,(lon,lat))

    def test_street_pages(self):
        grid=Reader(CITY/"streets.grid")
        self.assertEqual((grid.tag,grid.edge,grid.channels,grid.divisions),(b"SC02",1024,2,8))
        for lon,lat in [(117.012,25.077),(117.634,26.267),(117.642,24.516),
                        (118.672,24.875),(119.565,23.567),(119.933,26.155),
                        (121.53,25.05),(120.30,22.64),(120.66,24.15)]:
            x,y=(lon-WEST)*grid.divisions,(lat-SOUTH)*grid.divisions
            tile=grid.read(int(x),int(y))
            self.assertIsNotNone(tile,(lon,lat))
            u,v=int((x%1)*grid.edge),int((1.-y%1)*grid.edge)
            near=tile[max(0,v-120):v+120,max(0,u-120):u+120]
            self.assertGreater(np.count_nonzero(near[:,:,0]),32,(lon,lat))
            self.assertLessEqual(tile[:,:,1].max(),128)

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
