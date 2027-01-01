# SPDX-License-Identifier: GPL-3.0-or-later
"""Shared OSM road classes and default cross sections. Independent of city files and projections."""
MOTORWAY, MAIN, SECONDARY, STREET, LANE = range(1, 6)
TIER = {"motorway": 1, "trunk": 2, "primary": 2, "secondary": 3, "tertiary": 3, "unclassified": 4, "residential": 4,
        "living_street": 4, "service": 4, "pedestrian": 4, "busway": 4}
# Lane width, sum of both margins, lanes for one direction and for both when a
# way has no lane count, and the cycle strip on the outer side of each
# direction. In Fuzhou 62 % of the counted primary carriageways have three
# lanes, 59 % of the trunk ones three and 64 % of the secondary ones two. Of
# the counted one-way tertiary roads in Fujian 59 % have two lanes, 14 % one.
SIZE = {"motorway": (3.75, 3.75, 2, 4, 0.), "trunk": (3.6, 1.5, 3, 6, 0.), "primary": (3.5, 1., 3, 4, 2.5),
        "secondary": (3.35, .6, 2, 2, 2.5), "tertiary": (3.25, .5, 2, 2, 1.)}


def classify(kind, motorroad=False):
    if kind == "trunk" and motorroad:
        return MOTORWAY
    return TIER.get(kind.removesuffix("_link"), 0)


def cross_section(kind, lanes, one, mapped=0):
    """Paved width without the cycle strips, painted lanes and width of the strips."""
    if kind.endswith("_link"):
        lanes = lanes or 1
        return mapped or lanes*3.6+(3.4 if kind == "motorway_link" and lanes == 1 else 1.4), lanes, 0.
    if kind in SIZE:
        lane, margin, single, double, strip = SIZE[kind]
        lanes = lanes or (single if one else double)
        return mapped or lanes*lane+margin, lanes, 0. if mapped else strip*(1 if one else 2)
    lanes = lanes or (1 if one else 2)
    return mapped or {"unclassified": 6., "residential": 5.5, "living_street": 4.8, "service": 4., "pedestrian": 5.}.get(kind, 7.), lanes, 0.
