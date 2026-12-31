# SPDX-License-Identifier: GPL-3.0-or-later
"""The wheels stand where the published drawings put them."""
import csv
import json
from pathlib import Path
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/"tools"))
import wheel_stations  # noqa: E402


class WheelStations(unittest.TestCase):
    fleet = {"A": {"contact_m": [2., -4., 1., 1.5], "nose_m": -9.}}

    def rows(self, **values):
        return [{"aircraft": "A", "system": "gear", "item": k, "value": v} for k, v in values.items()]

    def test_program_values(self):
        self.assertEqual(wheel_stations.used(self.fleet["A"]),
                         {"wheelbase": 5., "wheel_track": 3., "nose_to_main": 10.})

    def test_every_item_needs_a_row(self):
        found, faults = wheel_stations.compare(self.fleet, self.rows(wheelbase="5", wheel_track=""))
        self.assertEqual(len(found), 2)
        self.assertEqual(len(faults), 1)

    def test_difference_is_reported_and_only_shrinks(self):
        found, _ = wheel_stations.compare(self.fleet, self.rows(wheelbase="5.5", wheel_track="", nose_to_main="10.05"))
        self.assertTrue(wheel_stations.judge(found, {})[1])
        self.assertTrue(wheel_stations.judge(found, {"A/wheelbase": .4})[1])
        self.assertFalse(wheel_stations.judge(found, {"A/wheelbase": .5})[1])
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root/"data/traits").mkdir(parents=True)
            (root/"data/fleet.json").write_text(json.dumps(self.fleet), "utf8")
            store = root/"data/traits/wheel_stations.json"
            with (root/"data/traits/gear.csv").open("w", encoding="utf8", newline="") as sink:
                sheet = csv.DictWriter(sink, ("aircraft", "system", "item", "value"))
                sheet.writeheader()
                sheet.writerows(self.rows(wheelbase="5.5", wheel_track="", nose_to_main="10"))
            store.write_text('{"A/wheelbase": 0.3}', "utf8")
            self.assertEqual(wheel_stations.main(["tighten", "--root", folder]), 1)
            self.assertEqual(json.loads(store.read_text("utf8")), {"A/wheelbase": .3})
            store.write_text('{"A/wheelbase": 0.9}', "utf8")
            self.assertEqual(wheel_stations.main(["tighten", "--root", folder]), 0)
            self.assertEqual(json.loads(store.read_text("utf8")), {"A/wheelbase": .5})

    def test_fleet(self):
        self.assertEqual(wheel_stations.main(["check"]), 0)


if __name__ == "__main__":
    unittest.main()
