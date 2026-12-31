# SPDX-License-Identifier: GPL-3.0-or-later
"""The provenance register must notice drift, missing evidence and new sharing."""
import csv
import io
import json
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/"tools"))
import traits  # noqa: E402


def run(action, root=ROOT):
    out, err = io.StringIO(), io.StringIO()
    with redirect_stdout(out), redirect_stderr(err):
        code = traits.main([action, "--root", str(root)])
    return code, err.getvalue()


class Register(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        (self.root/"data/traits").mkdir(parents=True)
        (self.root/"src").mkdir()
        (self.root/"src/a.cpp").write_text("one\ntwo\n", "utf8")
        self.fleet = {"A": {"gear_time_s": 4.7, "span_m": 9.}, "B": {"gear_time_s": 4.7, "span_m": 11.},
                      "C": {"gear_time_s": 6., "span_m": 13.}}
        self.save()

    def tearDown(self):
        self.temp.cleanup()

    def save(self):
        (self.root/"data/fleet.json").write_text(json.dumps(self.fleet), "utf8")

    def table(self, *rows):
        with (self.root/"data/traits/gear.csv").open("w", encoding="utf8", newline="") as target:
            csv.writer(target).writerows([traits.HEADER, *rows])

    def row(self, aircraft, value, kind="published", source="Manual p. 4", used="data/fleet.json#gear_time_s"):
        return [aircraft, "gear", "travel_time", value, "s", kind, source, used, ""]

    def test_repository(self):
        code, errors = run("check")
        self.assertEqual(code, 0, errors)

    def test_drift(self):
        self.table(self.row("A", "4.7"), self.row("C", "6"))
        self.assertEqual(run("tighten", self.root)[0], 0)
        self.assertEqual(run("check", self.root)[0], 0)
        self.fleet["C"]["gear_time_s"] = 6.4
        self.save()
        code, errors = run("check", self.root)
        self.assertEqual(code, 1)
        self.assertIn("table says 6", errors)

    def test_evidence(self):
        self.table(self.row("A", "4.7", source=""), self.row("B", "", kind="published"),
                   self.row("C", "6", kind="missing"))
        errors = run("check", self.root)[1]
        self.assertIn("published without a source", errors)
        self.assertIn("published without a value", errors)
        self.assertIn("missing entry carries", errors)

    def test_locations(self):
        self.table(self.row("A", "4.7", used="src/a.cpp#two"), self.row("B", "4.7", used="src/a.cpp#tw"),
                   self.row("C", "6", used="src/b.cpp#two"), self.row("C", "6", used="src/a.cpp:2"))
        errors = run("check", self.root)[1]
        self.assertNotIn("contains 'two'", errors)
        self.assertIn("a.cpp no longer contains 'tw'", errors)
        self.assertIn("src/b.cpp does not exist", errors)
        self.assertIn("a.cpp:2 is a line number", errors)
        self.assertIn("already given", errors)

    def test_ratchet(self):
        self.assertEqual(run("tighten", self.root)[0], 0)
        limits = json.loads((self.root/"data/traits/limits.json").read_text("utf8"))
        self.assertEqual(limits, {"fleet/gear_time_s": 2})
        self.fleet["C"]["gear_time_s"] = 4.7
        self.save()
        self.assertIn("3 types share", run("check", self.root)[1])
        self.assertEqual(run("tighten", self.root)[0], 1)
        # Three published figures may agree. A default may not.
        self.table(*(self.row(k, "4.7") for k in "ABC"))
        self.assertEqual(run("check", self.root)[0], 0)
        self.table(self.row("A", "4.7"), self.row("B", "4.7"), self.row("C", "4.7", kind="shared", source="default"))
        self.assertIn("gear/travel_time: 3 types", run("check", self.root)[1])


if __name__ == "__main__":
    unittest.main()
