# SPDX-License-Identifier: GPL-3.0-or-later
"""A new region must not rewrite the pages of the earlier ones."""
from pathlib import Path
import struct
import sys
import tempfile
import unittest
import zlib

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/"tools"))
import shards


def lamps(level, count):
    body = np.arange(count*16, dtype="<f4").tobytes()
    data = zlib.compress(body, level)
    return struct.pack("<iiII", 0, 0, count, len(data))+data


class Pages(unittest.TestCase):
    def test_another_compression_is_the_same_page(self):
        self.assertNotEqual(lamps(1, 400), lamps(9, 400))
        self.assertTrue(shards._alike("roadlights.batches", lamps(1, 400), lamps(9, 400)))
        self.assertFalse(shards._alike("roadlights.batches", lamps(1, 400), lamps(1, 399)))

    def test_railway_rows_in_another_order(self):
        rows = np.random.default_rng(3).uniform(-500., 500., (40, 16)).astype("<f4")
        head = struct.pack("<iiII", 1, 2, 3, 40)
        self.assertTrue(shards._alike("railways.rls", head+rows.tobytes(), head+rows[::-1].tobytes()))
        moved = rows.copy()
        moved[7, 7] += .2
        self.assertFalse(shards._alike("railways.rls", head+rows.tobytes(), head+moved.tobytes()))
        # The fit may leave a few centimetres sideways. A track that followed the ground by as much is another one.
        for column, same in ((3, True), (7, False), (13, False)):
            moved = rows.copy()
            moved[7, column] += .04
            self.assertEqual(shards._alike("railways.rls", head+rows.tobytes(), head+moved[::-1].tobytes()), same)

    def test_grid_of_a_larger_frame_takes_the_earlier_pages(self):
        tag, size = b"FG01", (2, 4, 1)
        page = lambda value, level: zlib.compress(bytes([value])*3000+bytes(range(200)), level)
        old = [page(k, 9) for k in range(8)]
        # One more degree to the west: 2 x 2 pages a degree.
        new = [b""]*16
        for k in range(8):
            row, column = divmod(k, 2)
            new[row*4+2+column] = page(k if k != 5 else 99, 1)
        new[0] = page(50, 1)
        with tempfile.TemporaryDirectory() as folder:
            before, city = Path(folder)/"before", Path(folder)/"city"
            for place, west, width, pages in ((before, 113, 1, old), (city, 112, 2, new)):
                place.mkdir()
                (place/"grounds.grid").write_bytes(shards._pack_grid((tag, west, 21, width, 2, *size[:1], 64, 1), pages))
                for name in ("railways.rls", "roadlights.batches"):
                    (place/name).write_bytes(shards.BATCHES[name][0]+struct.pack("<I", 0))
            shards.keep(city, before)
            raw = (city/"grounds.grid").read_bytes()
        _, at = shards._grid(raw)
        pages = [raw[a:b] for a, b in zip(at, at[1:])]
        for k in range(8):
            row, column = divmod(k, 2)
            self.assertEqual(pages[row*4+2+column] == old[k], k != 5)
        self.assertEqual(pages[0], new[0])


if __name__ == "__main__":
    unittest.main()
