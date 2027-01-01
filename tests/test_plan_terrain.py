# SPDX-License-Identifier: GPL-3.0-or-later
"""Check the coverage and the CLI independently of a FlightGear installation."""

import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import plan_terrain


class TerrainPlanTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.region = json.loads(plan_terrain.DEFAULT_REGION.read_text(encoding="utf-8"))
        cls.plan = plan_terrain.build_plan(cls.region)
        cls.bounds = cls.region["bounds_deg"]
        cls.width = cls.bounds["east"]-cls.bounds["west"]
        cls.height = cls.bounds["north"]-cls.bounds["south"]
        cls.chunks = {c["base_path"]: c for c in cls.plan["chunks_1deg"]}

    def test_directory_split_and_width_transition(self):
        b = self.bounds
        tens = {f"e{x//10*10}n{y//10*10}" for x in range(b["west"], b["east"]) for y in range(b["south"], b["north"])}
        self.assertEqual(self.plan["directories_10deg"], sorted(tens))
        self.assertEqual(len(self.chunks), self.width*self.height)
        self.assertIn("e110n20/e119n22", self.chunks)
        south = self.chunks["e120n20/e120n21"]
        north = self.chunks["e120n20/e120n22"]
        self.assertEqual(south["bucket_width_deg"], 0.125)
        self.assertEqual(south["bucket_ids"], list(range(4922304, 4922368)))
        self.assertEqual(north["bucket_width_deg"], 0.25)
        self.assertEqual(len(north["bucket_ids"]), 32)
        self.assertEqual(north["bucket_ids"][:5], [4922368, 4922369, 4922370, 4922371, 4922376])

    def test_decode_every_bucket_and_cover_each_eighth_degree_once(self):
        # Independently decode each ID. Split 1/4° buckets into two 1/8° cells.
        rows = sum(64 if y<22 else 32 for y in range(self.bounds["south"],self.bounds["north"]))
        self.assertEqual(self.plan["bucket_count"], self.width*rows)
        self.assertEqual(self.plan["bucket_height_deg"], 0.125)
        cells = set()
        for chunk in self.plan["chunks_1deg"]:
            for bucket in chunk["bucket_ids"]:
                lon, remainder = divmod(bucket, 16384)
                lat, offset = divmod(remainder, 64)
                lon, lat = lon - 180, lat - 90
                y, x = divmod(offset, 8)
                self.assertEqual((lon, lat), (chunk["west_deg"], chunk["south_deg"]))
                width = 1 if lat < 22 else 2
                self.assertLess(x * width, 8)
                for dx in range(width):
                    cell = (lon * 8 + x * width + dx, lat * 8 + y)
                    self.assertNotIn(cell, cells)
                    cells.add(cell)
        expected = {(x, y) for x in range(self.bounds["west"] * 8, self.bounds["east"] * 8)
                    for y in range(self.bounds["south"] * 8, self.bounds["north"] * 8)}
        self.assertEqual(cells, expected)

    def test_unsupported_bounds_are_rejected(self):
        for patch in ({"south": -1}, {"west": 115.5}, {"east": self.bounds["west"]}, {"north": 63},
                      {"west": True}, {"north": self.bounds["south"]}, {"east": 181}):
            region = dict(self.region, bounds_deg={**self.region["bounds_deg"], **patch})
            with self.subTest(patch=patch), self.assertRaises(ValueError):
                plan_terrain.build_plan(region)

    def test_cli_from_another_working_directory(self):
        with tempfile.TemporaryDirectory() as folder:
            cmd = [sys.executable, "-B", str(ROOT / "tools" / "plan_terrain.py"),
                   "--output", "nested/manifest.json"]
            run = subprocess.run(cmd, cwd=folder, check=True, capture_output=True, text=True)
            self.assertIn(f"{len(self.chunks)} chunks | {self.plan['bucket_count']} buckets", run.stdout)
            output = Path(folder) / "nested" / "manifest.json"
            self.assertEqual(json.loads(output.read_text(encoding="utf-8")), self.plan)


if __name__ == "__main__":
    unittest.main()
