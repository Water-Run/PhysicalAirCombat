# SPDX-License-Identifier: GPL-3.0-or-later
"""A plain apron and taxi lane for airfields without a public terminal.

Only the runway follows a public source. The lane, apron, hut and masts are one
common layout fitted beside every such runway. They are not copied from the
site: no real taxiway, shelter, parking or building plan is used here.
"""
import airfield_clearance as clearance
from airport_furniture import hatched, hold, light_mast, line, vehicle
from civic_airports import APRON
from civic_geometry import CANOPY, GLASS, LOUVRE, ROOF, Site
from terminal_hubs import taxiway

# A long strip takes a full parallel lane inside its 320 m graded shoulder.
LONG = 1800.


def hut(site, x, z, width, depth, height, side):
    y = site.earth(x, z)
    with site.at(x, y, z):
        site.clearance(0., 0., width+4., depth+4.)
        site.box(0., height*.5-1.5, 0., width, height+3., depth, "c3c4ba", LOUVRE, roof="8f9a98", roof_style=ROOF, solid=True)
        for k in range(max(2, int(depth/7.))):
            place = ((k+.5)/max(2, int(depth/7.))-.5)*depth
            site.box(-side*(width*.5+.04), height*.52, place, .1, 1.6, 3.2, "55707c", GLASS)
        site.box(-side*(width*.5+1.3), height*.82, 0., 2.6, .22, depth*.4, "aeb6b3", CANOPY)


def link(site, field, other):
    """Join two parallel strips at three places."""
    dx, dz = site.local(other["lat"], other["lon"])
    x, z = dx*site.cs+dz*site.sn, dz*site.cs-dx*site.sn
    first, last = max(0., -z), min(field["length"], -z+other["length"])
    a, b = sorted((field["width"]*.5 if x > 0 else -field["width"]*.5, x+(other["width"]*.5 if x < 0 else -other["width"]*.5)))
    for k in (.08, .5, .92):
        u = first+(last-first)*k
        site.paving((a+b)*.5, -u, b-a+.3, 18.7, .074, "777d7d", APRON, 23.)
        site.clearance((a+b)*.5, -u, b-a, 21.)
        line(site, (a+b)*.5, -u, b-a, .8)
        site.lane([(a, -u), (b, -u)])
        # Distance to hold from the edge of each strip, the left one first.
        near, far = (clearance.hold(f)-f["width"]*.5 for f in ((field, other) if x > 0 else (other, field)))
        if b-a > near+far+6.:
            hold(site, a+near, -u, 16.5, 1)
            hold(site, b-far, -u, 16.5, -1)


def service(field, plan, others, cab):
    side, centre = plan["side"], plan.get("ramp", plan.get("fitted"))
    site = Site("terminal_"+field["id"].lower(), field["name"]+"机场场区", field["lat"], field["lon"], base=field["alt"], near=1980., far=17200.)
    site.letter = clearance.served([field, *others])
    edge = field["width"]*.5
    full = field["length"] >= LONG and not plan.get("compact")
    with site.at(angle=field["heading"]):
        if full:
            taxiway(site, field, side)
            begin, end, span = 141.5, 232., 320.
        else:
            # Hut, masts and tower stand behind this apron, clear of the strip.
            end, span = max(edge+88., clearance.strip(field)+4.), 118.
            begin = end-56.
            site.paving(side*(edge+begin)*.5, -centre, begin-edge+.4, 15., .074, "777d7d", APRON, 21.)
            site.clearance(side*(edge+begin)*.5, -centre, begin-edge, 18.)
            line(site, side*(edge+begin)*.5, -centre, begin-edge, .7)
            hold(site, side*min(clearance.hold(field), begin-4.), -centre, 13., side)
        middle, depth = (begin+end)*.5, end-begin
        site.paving(side*middle, -centre, depth, span, .071, "858881", APRON, 27.)
        site.clearance(side*middle, -centre, depth+4., span+4.)
        lane = begin+(17. if full else 12.)
        line(site, side*lane, -centre, .72, span-14.)
        site.lane([(side*lane, -centre-span*.5+7.), (side*lane, -centre+span*.5-7.)], stand=True)
        site.lane([(side*(131. if full else edge), -centre), (side*lane, -centre)])
        bays = 6 if full else 2
        for k in range(bays):
            z = -centre+((k+.5)/bays-.5)*(span-14.)
            line(site, side*(lane+end-12.)*.5, z, end-12.-lane, .6)
            hatched(site, side*(end-9.), z, 7., 4.)
        for sign in (-1., 1.):
            light_mast(site, side*(end+3.), -centre+sign*(span*.5-9.), 15. if full else 9.)
        hut(site, side*(end+18.), -centre+span*.2, *(16., 46., 7.6) if full else (9., 18., 4.6), side)
        vehicle(site, side*(end-3.), -centre-span*.32, 90., coach=full)
        cab(site, side*(end+15.), -centre-span*.16, not full)
        for other in others:
            link(site, field, other)
    return site
