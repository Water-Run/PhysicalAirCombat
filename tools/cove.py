# SPDX-License-Identifier: GPL-3.0-or-later
"""Room that the flap and the aileron leave for tanks and units in the wing.

The trailing panels turn a round nose in a cove of the fixed wing, see foil()
and slotGap() in tools/modeler/geometry.ts. Nothing may stand behind its wall.
"""
import math

from fuel_tanks import bay_volume, between, fullness, profile

# Skin of the cove and the clearance ahead of it, metres.
WALL = .006
# Deepest tank in parts of the section, the skins and the stringers need the
# rest. tests/fuel_tanks.cpp holds the same bound.
DEEPEST = .92


def full_depth(bay, back=None):
    # math.floor keeps the last digit inside the bound.
    return math.floor(min(DEEPEST, .955*fullness(bay["front"], back or bay["back"]))*1e5)/1e5


def cove_limit(ribs, hinge, x):
    """Chord fraction where the rear wall of a wing tank may stand at span x.

    The flap and the aileron turn a round nose in a cove of the fixed wing,
    see foil() and slotGap() in tools/modeler/geometry.ts. Its radius is half
    the depth of the section at the hinge plus the slot, and along the chord it
    grows with the sweep of the hinge line. WALL covers the cove skin.
    """
    _, lead, trail, _, thick = between(ribs, x)[:5]
    half = thick*(.5*profile(hinge)+.012)
    def line(q):
        r = between(ribs, q)
        return r[1]+hinge*(r[2]-r[1])
    low, high = max(ribs[0][0], x-.08), min(ribs[-1][0], x+.08)
    stretch = min(1.7, math.hypot(1., (line(high)-line(low))/(high-low)))
    return hinge-((half+.0015+.02*half)*stretch+WALL)/(trail-lead)


def clear_coves(plan, bay):
    """Stand the rear wall ahead of the cove and keep the volume if the depth of
    the section allows it. What does not fit comes out of the expansion space."""
    inner, outer = bay["inner_m"], bay["outer_m"]
    limit = min(cove_limit(plan["ribs"], plan["hinge"], inner+(outer-inner)*i/60.) for i in range(61))
    if bay["back"] <= limit:
        return bay
    back = math.floor(limit*10000.)/10000.
    if back <= bay["front"]:
        raise ValueError("no room ahead of the flap")
    depth = bay["depth_fraction"]*(bay["back"]-bay["front"])/(back-bay["front"])
    return dict(bay, back=back, depth_fraction=min(math.floor(depth*1e5)/1e5, full_depth(bay, back)))


def refill(ribs, before, after, divisions=()):
    """Return the volume that the bays of one wing lost to the other bays of the
    same tank. Each takes the same share of the depth it has left."""
    group = lambda b: sum(b["inner_m"] >= x-1e-6 for x in divisions)
    out = list(after)
    for g in {group(b) for b in after}:
        own = [i for i, b in enumerate(after) if group(b) == g]
        lost = sum(bay_volume(ribs, before[i])-bay_volume(ribs, after[i]) for i in own)
        if lost <= 1e-4*sum(bay_volume(ribs, before[i]) for i in own):
            continue
        full = {i: full_depth(after[i]) for i in own}
        room = {i: bay_volume(ribs, dict(after[i], depth_fraction=max(full[i], after[i]["depth_fraction"])))
                -bay_volume(ribs, after[i]) for i in own}
        part = min(1., lost/max(1e-9, sum(room.values())))
        for i in own:
            depth = after[i]["depth_fraction"]
            out[i] = dict(after[i], depth_fraction=round(depth+part*max(0., full[i]-depth), 5))
    return out
