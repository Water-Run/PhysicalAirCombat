# SPDX-License-Identifier: GPL-3.0-or-later
"""The clear ground beside runways and taxi lanes, by aerodrome reference code.

One table for everything that places, or takes away, an object near a strip.
Before it every layer had its own number, from 19 to 82 m.

The values are those of ICAO Annex 14 Volume I, read in the edition of a state
that prints it in full: CAAN, Civil Aviation Requirements CAR-14 Part 1, 2018.
The paragraph and table numbers below are the same in both. Every strip of the
scenery draws approach lights and a glide path, so the values for instrument
runways apply.

What was mapped stays where it was surveyed, even inside a strip: several
island terminals do stand there. tests/runway_strips.cpp lists those houses.
Anything estimated or furnished by this project has to keep clear.
"""
from math import cos, pi, sin

import numpy as np

# Table 1-1: the runway length stands in for the aeroplane reference length.
LENGTHS = (800., 1200., 1800.)
# 3.4.3 and 3.4.4: half the width of the strip of an instrument runway.
STRIP = {1: 70., 2: 70., 3: 140., 4: 140.}
# 3.4.8: half the width of its graded part. 9.9.2 wants what has to be nearer
# than 75 or 45 m to be frangible and low.
GRADED = {1: 40., 2: 40., 3: 75., 4: 75.}
# 3.4.2: the strip goes on beyond both ends of the runway.
BEYOND = 60.
# 3.5.4: then follows the runway end safety area, as wide as the graded part (3.5.6).
SAFETY = {1: 120., 2: 120., 3: 240., 4: 240.}
# Table 3-2, non-precision approach: centre line to a holding position.
HOLD = {1: 40., 2: 40., 3: 75., 4: 75.}
# Table 3-1, column 11: centre line of a taxiway to an object, and column 13:
# the same for a taxilane between aircraft stands.
TAXIWAY = {"A": 15.5, "B": 20., "C": 26., "D": 37., "E": 43.5, "F": 51.}
TAXILANE = {"A": 12., "B": 16.5, "C": 22.5, "D": 33.5, "E": 40., "F": 47.5}


def number(field):
    """Code number, Table 1-1."""
    return 1+sum(field["length"] >= limit for limit in LENGTHS)


def letter(field):
    """Code letter of the widest aeroplane the strip is made for.

    There is no public letter for every field. 3.1.10 ties the width of the
    pavement to the main gear of the aeroplane, which grows with the span:
    23 m for the commuters of code B, 30 m for code C, 45 m for the wide
    bodies of code E and 60 m for code F.
    """
    width = field["width"]
    return "B" if width < 30. else "C" if width < 45. else "E" if width < 60. else "F"


def served(fields):
    """Code letter of the lanes that several strips of one field share."""
    return letter(max(fields, key=lambda f: f["width"]))


def strip(field):
    return STRIP[number(field)]


def graded(field):
    return GRADED[number(field)]


def hold(field):
    return HOLD[number(field)]


def beside(field, x, half=0.):
    """Across position of a fixed object, moved out until it is clear of the strip."""
    least = strip(field)+half
    return x if abs(x) >= least else least if x > 0. else -least


def local(field, x, z, lat, lon, east, north):
    """Distances along and to the right of a runway, for metres east and south of a datum."""
    a = field["heading"]*pi/180.
    dx = x+(lon-field["lon"])*east
    dz = z+(field["lat"]-lat)*north
    return dx*sin(a)-dz*cos(a), dx*cos(a)+dz*sin(a)


def within(field, along, across, radius=0.):
    """Whether a round plan touches the strip or the safety areas at its ends."""
    past = np.maximum(0., np.maximum(-along, along-field["length"]))-radius
    side = np.abs(across)-radius
    n = number(field)
    return ((side < STRIP[n]) & (past < BEYOND)) | ((side < GRADED[n]) & (past < BEYOND+SAFETY[n]))
