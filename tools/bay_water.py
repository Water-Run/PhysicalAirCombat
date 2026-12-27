# SPDX-License-Identifier: GPL-3.0-or-later
"""Build a shared-edge coastal mask for the elevation baker.

Source © ESA WorldCover project 2021. The packed derivative and its use in
the terrain atlas are documented in data/terrain/NOTICE.txt.
"""
import numpy as np
from scipy.ndimage import label
from surface_data import geotiff_layer, ROOT


def connected_sea(cover):
    # Label edge-connected water. Reject disconnected lakes, shrimp ponds
    # and reservoirs. Take the largest region open to the east and south.
    labels, _ = label(cover == 80)
    open_water = np.intersect1d(labels[-1], labels[:, -1])
    open_water = open_water[open_water > 0]
    if not open_water.size:
        raise ValueError("No open sea on the southeast of the source tile")
    size = np.bincount(labels.ravel())
    return labels == open_water[np.argmax(size[open_water])]


def main():
    cover = geotiff_layer((24, 117))[0]
    assert cover.shape == (4500, 4500)
    ocean = connected_sea(cover)
    # Use the elevation atlas grid including boundary samples. Limit the
    # edit to the bay survey. Adjacent tiles select identical edge samples.
    y = 24. + np.arange(901) / 900.
    x = 117. + np.arange(1801) / 900.
    j = ((x - 117.) * 1500.).astype(int)
    i = np.minimum(((27. - y) * 1500.).astype(int), 4499)
    sea = ocean[np.ix_(i, j)]
    sea &= (x >= 117.79) & (x <= 118.98) & (y[:, None] >= 24.20) & (y[:, None] < 24.99)
    path = ROOT / "data/terrain/bay.sea"
    path.write_bytes(np.packbits(sea, bitorder="little").tobytes())
    print("Sea samples", int(sea.sum()), "bytes", path.stat().st_size)


if __name__ == "__main__":
    main()
