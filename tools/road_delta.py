# SPDX-License-Identifier: GPL-3.0-or-later
"""Long bridges of the Pearl River estuary.

The main spans are published, except at Yamen and Haiyin. Tower heights, side
spans and clearances are published for some bridges and estimated for others.
ESTIMATED names every figure without a public source, docs/transport.md has the
sources. The places come from OpenStreetMap: mapped towers, mapped outlines or the
middle of the channel. Girder depths, tower legs, cables and anchor blocks are
estimates throughout.
Map data © OpenStreetMap contributors, ODbL 1.0.
"""
from __future__ import annotations

import numpy as np

# key, name, latitude, longitude, bearing, main span, tower top above the sea,
# clearance above the water, girder depth, half width of both decks
SUSPENDED = (
    ("humen", "虎门大桥", 22.797086, 113.615708, 57.9, 888., 148., 60., 3., 19.),
    ("nizhou", "南沙大桥坭洲水道桥", 22.884695, 113.565400, 101.6, 1688., 260., 60., 4., 23.),
    ("dasha", "南沙大桥大沙水道桥", 22.883156, 113.51887, 63.6, 1200., 193., 49., 4., 23.),
    ("shenzhong", "深中大桥", 22.555360, 113.725600, 71.2, 1666., 270., 76.5, 4., 24.),
    ("huangpu", "黄埔大桥南汊桥", 23.070335, 113.474935, 32.4, 1108., 190., 60., 3.5, 20.),
)
# side spans to the anchor blocks, and whether the deck hangs there too
BACK = {"humen": ((302., False), (348., False)), "nizhou": ((658., True), (522., False)),
        "dasha": ((360., False), (480., False)), "shenzhong": ((580., True), (580., True)),
        "huangpu": ((290., False), (350., False))}
STAYED = (
    ("hzmb_qingzhou", "港珠澳大桥青州航道桥", 22.283100, 113.731609, 90., 458., 163., 42., 4.5, 21.),
    ("hzmb_jiuzhou", "港珠澳大桥九洲航道桥", 22.220467, 113.596464, 55.2, 268., 120., 40., 4.5, 21.),
    ("zhongshan", "深中通道中山大桥", 22.555746, 113.630818, 74.3, 580., 213., 43., 4., 24.),
    ("yamen", "崖门大桥", 22.219520, 113.087275, 68.8, 338., 116., 48., 3.5, 16.),
    ("hedong", "鹤洞大桥", 23.082300, 113.248200, 67., 360., 128., 34., 3., 18.),
    ("panyu", "番禺大桥", 23.047775, 113.335840, 12.6, 380., 144., 34., 3., 21.),
    ("gaolan", "高栏港大桥", 22.021010, 113.121310, 61.2, 700., 254.7, 64., 4.5, 27.),
    ("haiyin", "海印大桥", 23.112165, 113.281780, 16.1, 175., 74., 9., 2.5, 19.),
)
SIDES = {"hzmb_qingzhou": 236., "hzmb_jiuzhou": 127., "zhongshan": 185., "yamen": 115., "hedong": 144.,
         "panyu": 161., "gaolan": 340., "haiyin": 85.}
# One mast per tower between the carriageways. The stays run in one plane along the
# middle, or in two planes to the outer edges.
CENTRAL = {"hzmb_jiuzhou": 1, "yamen": 1, "haiyin": 1, "gaolan": 2}
# Three masts: the distance between them, the reach of the stays and the planes.
TRIPLE = (
    ("hzmb_jianghai", "港珠澳大桥江海直达船航道桥", 22.248656, 113.649465, 74.7, 516., 110., 24.5, 4.5, 21.),
    ("huangmaohai", "黄茅海大桥", 22.009185, 113.090911, 71.8, 1440., 254.7, 64., 4.5, 27.),
)
MASTS = {"hzmb_jianghai": (118., 9, 1), "huangmaohai": (345., 24, 2)}
TOWERS = {row[0]: row for row in (*SUSPENDED, *STAYED, *TRIPLE)}
# span, side, tower and clearance without a public source
ESTIMATED = {
    "humen": ("side", "tower"), "nizhou": ("side",), "dasha": ("side", "tower", "clearance"),
    "hzmb_qingzhou": ("side",), "hzmb_jiuzhou": ("side", "clearance"), "hzmb_jianghai": ("tower", "clearance"),
    "zhongshan": ("side", "clearance"), "yamen": ("span", "side", "tower", "clearance"), "panyu": ("side",),
    "gaolan": ("side",), "haiyin": ("span", "side", "clearance"),
}


def shares(key):
    """Two of these can stand on one expressway, with approaches that meet."""
    return key in TOWERS


def sites(make):
    out = []
    for key, name, lat, lon, bearing, span, _, clear, depth, half in TOWERS.values():
        opening = span*.5-14.
        # The channel takes the middle of the span.
        crown = span*(.42 if key in MASTS else .3)
        out.append(make(key, name, lat, lon, bearing, (-opening, opening), (-crown, crown), clear, depth, half,
                        max(2900., (clear+depth)*48.)))
    return tuple(out)


def curve(a, b, sag, count):
    t = np.linspace(0., 1., count+1)[:, None]
    points = a*(1.-t)+b*t
    points[:, 1] -= (4.*sag*t*(1.-t))[:, 0]
    return points


def suspended(shape):
    _, _, _, _, _, span, crest, _, _, _ = TOWERS[shape.key]
    gates = []
    for sign in (-1., 1.):
        x = sign*span*.5
        deck = shape.cut(x)[1]
        gates.append(shape.gate(x, crest-deck, 18., 0, .94, 2))
    for side in (-1., 1.):
        peaks = [np.array([sign*span*.5, g[2]-.4, g[0]+side*g[3]]) for sign, g in zip((-1., 1.), gates)]
        # The cable comes down to a few metres above the girder at midspan.
        low = shape.cut(0.)[1]+4.
        sag = .5*(peaks[0][1]+peaks[1][1])-low
        hang(shape, curve(peaks[0], peaks[1], sag, 2*round(span/36.)), side)
        for peak, sign, (length, loaded) in zip(peaks, (-1., 1.), BACK[shape.key]):
            tip = shape.attach(sign*(span*.5+length), side, 1.2)
            cable = curve(peak, tip, length*(.02 if loaded else .008), round(length/18.))
            hang(shape, cable, side, loaded)
    for sign, (length, _) in zip((-1., 1.), BACK[shape.key]):
        anchor(shape, sign*(span*.5+length+14.))
    reach = span*.5+min(length for length, _ in BACK[shape.key])
    shape.lamps(-reach, reach, 36.)


def hang(shape, points, side, loaded=True):
    for k, (a, b) in enumerate(zip(points, points[1:])):
        shape.line(a, b, .9, 2)
        if loaded and k:
            shape.line(a, shape.attach(a[0], side, .7), .16, 1)
        if k % 3 == 0:
            shape.light(a, .38, 2)


def anchor(shape, x):
    """A block under the deck that holds both cables."""
    from road_crossings import bed
    mid, deck, half = shape.cut(x)
    ground = max(0., bed(shape.site, x, mid))
    top = deck-5.5
    if top-ground < 4.:
        return
    shape.reserve(x, mid, 48., 2.*half+12.)
    shape.strut([x-22., ground-1.+.5*(top-ground), mid], [x+22., ground-1.+.5*(top-ground), mid],
                2.*half+8., top-ground, 0)


def central(shape):
    """One mast per tower between the carriageways, with a single plane of stays."""
    _, _, _, _, _, span, crest, _, _, _ = TOWERS[shape.key]
    side = SIDES[shape.key]
    for sign in (-1., 1.):
        x = sign*span*.5
        mid, deck, half = shape.cut(x)
        mast(shape, x, mid, deck, half, crest)
        for toward, length in ((-sign, span*.5-10.), (sign, side)):
            fan(shape, x, mid, deck, crest, toward, length, round(length/13.), CENTRAL[shape.key])
    shape.lamps(-span*.5-side, span*.5+side, 25.)


def mast(shape, x, mid, deck, half, crest):
    shape.reserve(x, mid, 13., 2.*half)
    shape.strut([x, -1.5, mid], [x, deck-3.5, mid], 2.*half*.6, 8., 0, 1.)
    shape.strut([x, deck-3.5, mid], [x, crest, mid], 3.6, 7., 0, .7)
    shape.beacon([x, crest+.3, mid], 2)


def fan(shape, x, mid, deck, crest, toward, length, count, planes):
    for k in range(count):
        t = k/(count-1)
        top = [x+toward*1.8, deck+(crest-deck)*(.42+.53*t), mid]
        for side in (0.,) if planes == 1 else (-1., 1.):
            shape.line(top, shape.attach(x+toward*length*(.14+.86*t), side, .9), .18, 1)


def triple(shape):
    span, crest = TOWERS[shape.key][5:7]
    reach, count, planes = MASTS[shape.key]
    for x in (-span*.5, 0., span*.5):
        mid, deck, half = shape.cut(x)
        mast(shape, x, mid, deck, half, crest)
        for toward in (-1., 1.):
            fan(shape, x, mid, deck, crest, toward, reach, count, planes)
    shape.lamps(-span*.5-reach, span*.5+reach, 25.)


def build(shape):
    key = shape.key
    if key in BACK:
        suspended(shape)
    elif key in CENTRAL:
        central(shape)
    elif key in MASTS:
        triple(shape)
    else:
        row = TOWERS[key]
        shape.twin_stays(row[5], (SIDES[key],)*2, (row[6],)*2, round(row[5]/30.), False)
