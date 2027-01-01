# SPDX-License-Identifier: GPL-3.0-or-later
"""Read the shipped survey bytes, without the source cache or a network connection."""
from collections import Counter
from pathlib import Path
import json
import struct
import sys
import unittest
import zlib

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/"tools"))
import package_data
import plan_terrain
import road_profile
import shards

PACK = ROOT/"data/development/caucasus"
REGION = PACK/"region"


def read(path):
    return json.loads(path.read_text("utf8"))


def roads(data):
    magic, count = struct.unpack_from("<4sI", data)
    if magic != b"RDS1" or count == 0 or 8+count*32 > len(data):
        raise ValueError("bad road file")
    at = 8
    for i in range(count):
        _, _, left, bottom, right, top, length, size = struct.unpack_from("<ii4fII", data, at)
        at += 32
        raw = zlib.decompress(data[at:at+length])
        at += length
        if len(raw) != size or not raw or left>right or bottom>top:
            raise ValueError("bad road page")
        k = 0
        while k < size:
            tier, flags, width, n = struct.unpack_from("<BBHH", raw, k)
            k += 6
            if tier > 5 or flags > 3 or not (200 <= width <= 3500) or n < 2:
                raise ValueError("invalid road stroke")
            points = np.frombuffer(raw, "<f4", 2*n, k).reshape(-1, 2)
            yield i, tier, flags, points
            k += 8*n
    if at != len(data):
        raise ValueError("invalid road directory")


class Survey(unittest.TestCase):
    def test_extent_and_signed_heights(self):
        config = read(PACK/"map.json")
        self.assertEqual(plan_terrain.build_plan(config)["id"], "caucasus")
        f = config["frame_m"]
        self.assertEqual((f["west"], f["south"], f["east"], f["north"]),
                         (-560000, -600000, 1130000, 380000))
        info = read(REGION/"summary.json")
        # Ground area from a densely sampled WGS84 perimeter, distinct from
        # the product of projected spans and the much larger source envelope.
        self.assertAlmostEqual(info["area_km2"], 1642008.43, delta=1.)
        nx, ny = info["coords"]
        coords = np.fromfile(REGION/"coordinates.bin", "<f4").reshape(ny, nx, 2)
        np.testing.assert_allclose(coords[[0, 0, -1, -1], [0, -1, 0, -1]],
                                   [[26.778744, 48.387663], [49.309787, 47.382222],
                                    [27.637331, 39.608932], [47.142314, 38.865111]], atol=.00001)
        w, h = info["grid"]
        data = np.frombuffer(zlib.decompress((REGION/"height.bin").read_bytes()), "<i2").reshape(h, w)
        self.assertEqual(((w-1)*config["sample_m"], (h-1)*config["sample_m"]), (1690000, 980000))
        self.assertGreater(data.max(), 5100)  # main range
        self.assertGreaterEqual(data.min(), -40)
        self.assertEqual(data[1184, 1116], 0)    # open Black Sea
        self.assertEqual(data[743, 3338], -28)  # western Caspian
        self.assertGreater(data[390, 965], 0)   # western mainland

    def test_every_shard_and_both_halves(self):
        entry = shards.check(REGION)["layers"]["roads.bin"]
        self.assertGreater(len(entry["files"]), 40)
        joined = shards.read(REGION, "roads.bin")
        info = read(REGION/"summary.json")
        coverage = read(REGION/"coverage.json")
        self.assertEqual(len(set((x, y) for x, y, _, _ in coverage)), info["tiles"])
        self.assertEqual(sum(n>0 for _, _, n, _ in coverage), info["road_pages"])
        counts = [0]*6
        ends = {}
        joins = set()
        parts = []
        for i, tier, flags, line in roads(joined):
            counts[tier] += len(line)-1
            parts.append(line)
            for endpoint in (line[0], line[-1]):
                key = tuple(endpoint)
                if ends.setdefault(key, i) != i:
                    joins.add(key)
        self.assertEqual(i+1, info["road_pages"])
        self.assertEqual(len(parts), sum(n for _, _, n, _ in coverage))
        self.assertEqual(counts, info["segments"])
        self.assertGreater(len(joins), 4000)
        points = np.concatenate(parts)
        self.assertTrue(np.isfinite(points).all())
        # All four edges must be reached. A high-detail eastern strip cannot pass.
        np.testing.assert_allclose(points.min(axis=0), [-560000, -600000], atol=1)
        np.testing.assert_allclose(points.max(axis=0), [1130000, 380000], atol=1)
        bands = np.histogram(points[:, 0], bins=4, range=(-560000, 1130000))[0]
        self.assertTrue((bands > 100000).all())
        self.assertFalse(np.any((abs(points[:, 0]) < 50000) & (abs(points[:, 1]+230000) < 50000)))
        self.assertEqual(road_profile.classify("motorway_link"), 1)
        self.assertEqual(road_profile.classify("primary"), 2)
        self.assertEqual(road_profile.classify("tertiary"), 3)
        self.assertEqual(road_profile.classify("residential"), 4)
        with self.assertRaises(ValueError):
            list(roads(joined[:6]+b"xx"))

    def test_landmarks_and_local_streets(self):
        sites = read(PACK/"sites.json")
        districts = PACK/"districts"
        index = {d["id"]: d for d in read(districts/"index.json")}
        markers = read(REGION/"summary.json")["markers"]
        self.assertEqual(set(index), {s["id"] for s in sites})
        self.assertEqual(set(index), set(markers))
        self.assertEqual(set(index), {d.name for d in districts.iterdir() if d.is_dir()})
        self.assertTrue({"varna","odesa","akkerman","yalta","kerch","sochi","tbilisi","batumi"} <= set(index))
        self.assertFalse({"lviv","kyiv","baku"} & set(index))
        halves = Counter(x<285000 for x, y in markers.values())
        self.assertGreaterEqual(min(halves[True], halves[False]), 8)
        for site in sites:
            key = site["id"]
            row = index[key]
            with self.subTest(site=key):
                folder = districts/key
                self.assertTrue(site["source"].startswith("https://"))
                self.assertEqual(row["wet_fraction"], 0)
                self.assertGreater(row["blocks"], 0)
                n = row["grid"]
                h = np.frombuffer(zlib.decompress((folder/"height.bin").read_bytes()), "<i2").reshape(n, n)
                self.assertEqual(h[n//2, n//2], row["base"])
                for layer, count in [("blocks", row["block_triangles"]), ("landmark", row["triangles"])]:
                    raw = (folder/(layer+".bin")).read_bytes()
                    self.assertEqual(struct.unpack_from("<4sI", raw), (b"PAC1", count*3))
                    verts = np.frombuffer(zlib.decompress(raw[8:]), "<f4")
                    self.assertEqual(len(verts), count*30)
                    self.assertTrue(np.isfinite(verts).all())
                    if layer == "landmark":
                        y = verts[:9*count].reshape(-1, 3)[:, 1]
                        self.assertLessEqual(y.min(), row["base"])
                        self.assertAlmostEqual(y.max(), site["height"]+row["base"], delta=3)
                paths = list(roads((folder/"roads.bin").read_bytes()))
                self.assertEqual(len(paths), row["strokes"])
                xy = np.concatenate([p for _, _, _, p in paths])
                west, south, east, north = row["bounds"]
                self.assertTrue((xy.min(axis=0) >= np.array([west, south])-.000005).all())
                self.assertTrue((xy.max(axis=0) <= np.array([east, north])+.000005).all())

    def test_public_airport_references_are_in_the_same_frame(self):
        config = read(PACK/"map.json")
        self.assertRegex(config["version"], r"^\d{4}\.\d\d\.\d\d\.\d+$")
        sites = read(PACK/config["airport_catalog"])
        self.assertEqual(len(sites), len({field["id"] for field in sites}))
        self.assertEqual((len(sites), sum(len(s["runways"]) for s in sites)), (60, 78))
        self.assertTrue({"LBBG", "UKOO", "UGTB", "URSS"} <= {f["id"] for f in sites})
        f = config["frame_m"]
        for site in sites:
            with self.subTest(airport=site["id"]):
                self.assertRegex(site["id"], r"^[A-Z]{4}$")
                self.assertTrue(site["name"] and site["zh_CN"] and site["runways"])
                strips = np.asarray(site["runways"])
                self.assertEqual(strips.shape[1:], (2, 2))
                points = np.vstack([site["point"], strips.reshape(-1, 2)])
                self.assertTrue((points >= [f["west"], f["south"]]).all())
                self.assertTrue((points <= [f["east"], f["north"]]).all())
                lengths = np.linalg.norm(strips[:, 1]-strips[:, 0], axis=1)
                self.assertTrue((lengths > 490).all() and (lengths < 6700).all())
                self.assertLess(np.linalg.norm(strips.mean(axis=1)-site["point"], axis=1).min(), 6000)
        self.assertTrue({f["id"] for f in sites}.isdisjoint({r["id"] for r in read(ROOT/"data/airfields.json")}))

    def test_preview_stays_out_of_flight_data(self):
        paths = {name for _, name in package_data.records()}
        self.assertTrue({"strait.json", "terrain/strait.acd", "airfields.json"} <= paths)
        self.assertFalse(any(p.startswith("development/") for p in paths))
        for file in (ROOT/"native/survey").glob("*.gd"):
            text = file.read_text("utf8")
            for name in ["strait.json", "airfields.json", "caucasus", "GEO.use_map", "flight_scene.gd"]:
                self.assertNotIn(name, text, file.name)


if __name__ == "__main__":
    unittest.main()
