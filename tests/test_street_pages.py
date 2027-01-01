# SPDX-License-Identifier: GPL-3.0-or-later
"""Both forms of a street archive hold the same pages."""
from pathlib import Path
import struct
import sys
import tempfile
import unittest
import zlib

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/"tools"))
import street_pages

CITY = ROOT/"data/city"


def archive(path):
    """The installed file in the first form, whichever form it has."""
    return street_pages.classic(path.read_bytes(), 6)


class StreetPages(unittest.TestCase):
    def test_installed_pages(self):
        for name in ("st0047.roads", "st0047.walls", "tw020700.walls"):
            old = archive(CITY/name)
            new = street_pages.compact(old)
            self.assertEqual(new[:4], b"WL02")
            self.assertLess(len(new), .8*len(old))
            self.assertEqual(list(street_pages.pages(old)), list(street_pages.pages(new)))
            self.assertEqual(list(street_pages.pages(old)), list(street_pages.pages(street_pages.classic(new))))

    def test_page_shapes(self):
        """Irregular indices and the spare vertices of a triangle come back as they were."""
        dice = np.random.default_rng(1)
        for vertices, indices in ((4, 6), (4096, 6144), (174, 261), (3, 3)):
            index = street_pages.regular(vertices//4) if indices == vertices//4*6 else dice.integers(0, vertices, indices, "<u4")
            body = dice.normal(size=vertices*10).astype("<f4").tobytes()+index.astype("<u4").tobytes()
            packed = zlib.compress(body)
            raw = struct.pack("<4sI", b"WL01", 1)+struct.pack("<iiIIII", -3, 7, vertices, indices, len(body), len(packed))+packed
            self.assertEqual(list(street_pages.pages(street_pages.compact(raw))), [((-3, 7, vertices, indices), body)])

    def test_save_keeps_the_form(self):
        old = archive(CITY/"st0047.walls")
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder)/"a.walls"
            street_pages.save(path, old)
            self.assertEqual(path.read_bytes(), old)
            path.write_bytes(street_pages.compact(old))
            street_pages.save(path, old)
            self.assertEqual(path.read_bytes()[:4], b"WL02")
            self.assertEqual(street_pages.open_pages(path).read(), street_pages.classic(path.read_bytes()))
            self.assertEqual({k: len(b) for k, b in ((h[:2], b) for h, b in street_pages.pages(old))}.keys(), street_pages.sizes(path).keys())


if __name__ == "__main__":
    unittest.main()
