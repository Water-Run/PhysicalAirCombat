# SPDX-License-Identifier: GPL-3.0-or-later
"""Purpose-built skyline approximations. Footprint fits, not architectural plans."""
from math import cos, sin, tau
from mesh import Mesh

STONE, IVORY, GOLD = "d4b591", "f1e3c8", "edb646"
DARK, SLATE, GLASS, COPPER = "354459", "586370", "477993", "36807b"


def hall(m, x, z, y, w, d, h, colour=IVORY, roof=SLATE):
    """Masonry building, fascia, repeated bays and parapet."""
    m.block(x, z, y, w, d, h, colour, roof)
    m.block(x, z, y+h*.88, w+1, d+1, h*.07, STONE)
    for side in (-1, 1):
        bays = max(2, round(w/6))
        for i in range(bays):
            m.block(x+(i+.5-bays/2)*w/bays, z+side*d/2, y+h*.16, .47*w/bays, .4, h*.58, DARK)
        for i in range(1, int(d/5)):
            m.block(x+side*w/2, z+i*5-d/2, y+h*.16, .4, 2.1, h*.58, DARK)


def dome(m, x, z, base, r, h, roof):
    drum = base+h*.45
    m.lathe(x, z, [(base, r*.85), (drum, r*.85), (drum, r)], IVORY, sides=12)
    rings = [(0, 1), (.27, .96), (.57, .77), (.83, .38), (1, .03)]
    m.lathe(x, z, [(drum+.55*h*v, r*a) for v, a in rings], roof)
    for i in range(12):
        a = i*tau/12
        m.lathe(x+r*.83*cos(a), z+r*.83*sin(a),
                [(base+.06*h, r*.085), (drum-.08*h, r*.085)], DARK, sides=6)


def church(m, site):
    k, w, d, h = (site[v] for v in ("id", "width", "depth", "height"))
    mosque = k in ("grozny", "makhachkala")
    t = h*(.31 if mosque else .42)
    hall(m, 0, 0, -2, w*.84, d*.78, t+2, IVORY, COPPER if k == "chisinau" else SLATE)
    if mosque:
        dome(m, 0, 0, t, w*.255, h*.39, SLATE)
        for sign in (-1, 1):
            for side in (-1, 1):
                dome(m, w*.26*sign, d*.25*side, t, w*.115, h*.21, SLATE)
                if k == "makhachkala" and side < 0:
                    continue
                x, z = sign*w*.44, side*d*.4
                m.lathe(x, z, [(-2, 2.7), (h*.17, 2.6), (h*.2, 1.65), (h*.81, 1.4)], IVORY)
                for height in (.45, .58, .72):
                    m.lathe(x, z, [(height*h-1, 1.5), (height*h, 2.5), (height*h+.75, 2.5)], STONE)
                m.lathe(x, z, [(.81*h, 1.7), (h, .08)], SLATE)
        return
    if k == "tbilisi":
        for i in range(3):
            scale = 1-i*.18
            m.block(0, 0, t*.68+i*6, w*.46*scale, d*scale, 9, STONE, "927653")
            m.block(0, 0, t*.68+i*6, w*scale, d*.5*scale, 10, IVORY, "927653")
        m.lathe(0, 0, [(47, 14), (49, 11), (68, 11)], IVORY, sides=12)
        for i in range(12):
            a = i*tau/12
            m.lathe(10.6*cos(a), 10.6*sin(a), [(52, .95), (65, .95)], DARK, sides=6)
        m.lathe(0, 0, [(68, 12), (h-4, .4)], GOLD, sides=12)
        m.block(0, 0, h-5, .6, .6, 5, GOLD)
        m.block(0, 0, h-2, 3, .6, .6, GOLD)
        return
    if k == "chisinau":
        dome(m, 0, 0, t, 10, h-t, SLATE)
        for q in (-1, 1):
            for i in range(6):
                m.lathe((i-2.5)*3.4, q*18, [(-1, .75), (13, .75)], IVORY)
            m.block(0, q*17, 13, 21, 5, 2, IVORY)
        return
    if k == "kerch":
        dome(m, 5, 0, t, 5, h-t, SLATE)
        hall(m, -11, 0, -2, 7, 8, 16, STONE)
        m.lathe(-11, 0, [(14, 6), (19, 0)], SLATE, sides=4)
        return
    roof = GOLD if k != "trabzon" else "b76343"
    dome(m, 0, 0, t, min(w, d)*.21, h-t, roof)
    if k == "sevastopol":
        m.block(0, 0, 0, w*.58, d, t+4, STONE, SLATE)
        return
    if k == "trabzon":
        hall(m, -w*.64, 0, -2, 6, 6, 16, STONE)
        m.lathe(-w*.64, 0, [(14, 4), (19, 0)], roof, sides=4)
    else:
        for x in (-1, 1):
            for z in (-1, 1):
                dome(m, x*w*.29, z*d*.27, t, w*.087, h*.37, roof)


def stadium(m, site):
    key, w, d, h = (site[v] for v in ("id", "width", "depth", "height"))
    def ring(scale, height):
        result = []
        for i in range(80):
            a = i*tau/80
            wave = 1
            if key == "sochi":
                wave = .48+.52*cos(a)**2
            elif key == "samsun":
                wave = .81+.19*abs(cos(a))
            elif key == "rostov":
                wave = .84+.16*cos(3*a)
            result.append((w/2*scale*cos(a), height*wave, d/2*scale*sin(a)))
        return result
    m.block(0, 0, -.5, 78, 114, 1, "558451")
    m.wall(ring(.91, -4), ring(1, h*.82), STONE if key == "krasnodar" else GLASS)
    m.wall(ring(1, h*.82), ring(.87, h), IVORY)
    m.wall(ring(.87, h), ring(.56, h*.94), "ebece9")
    m.wall(ring(.56, h*.94), ring(.56, h*.8), SLATE)
    m.wall(ring(.84, h*.69), ring(.43, 1), "538a8a" if key == "krasnodar" else "5e7498")
    for a, b in zip(ring(.91, -2), ring(1, h*.85)):
        m.lathe(a[0], a[2], [(-2, 1.4), (b[1], 1.1, b[0]-a[0], b[2]-a[2])], IVORY, sides=6)


def towers(m, site):
    key, h = site["id"], site["height"]
    if key == "batumi":
        m.lathe(0, 0, [(-3, 12), (9, 9), (99, 9)], DARK)
        for side in (-1, 1):
            for i in range(120):
                a = i*tau/48
                b = a+tau/48
                x, z = side*11*cos(a), side*11*sin(a)
                m.lathe(x, z, [(.81*i, 1.7), (.81*(i+1), 1.7, side*11*cos(b)-x, side*11*sin(b)-z)],
                        IVORY, sides=6, cap=False)
        m.lathe(0, 0, [(113-17*cos(i*tau/32), 17*sin(i*tau/32)) for i in range(17)], GLASS)
        m.lathe(0, 0, [(111, 17.5), (114, 17.5)], IVORY)
    elif key == "istanbul":
        m.lathe(0, 0, [(-2, 8.5), (40, 7.8), (42, 9), (44, 9), (44, 7.4), (50, 7.4)], STONE)
        for i in range(16):
            a = i*tau/16
            m.lathe(7.3*cos(a), 7.3*sin(a), [(45, .83), (49, .83)], DARK, sides=6)
        m.lathe(0, 0, [(50, 8.6), (h-1, .38), (h, 0)], SLATE)
    else:
        hall(m, -10, 0, -3, 85, 75, 18, STONE)
        m.lathe(0, 0, [(15, 8), (75, 5), (86, 19), (94, 19)], IVORY)
        m.lathe(0, 0, [(94, 19.5), (103, 19.5)], GLASS)
        m.lathe(0, 0, [(103, 20), (105, 17), (114, 10), (117, 2), (h, .3)], IVORY)


def build(site):
    m = Mesh()
    k, w, d, h = (site[v] for v in ("id", "width", "depth", "height"))
    if k in ("ankara", "batumi", "istanbul"):
        towers(m, site)
    elif k in ("chisinau", "sevastopol", "kerch", "varna", "tbilisi", "grozny", "makhachkala", "trabzon"):
        church(m, site)
    elif k in ("krasnodar", "sochi", "rostov", "samsun"):
        stadium(m, site)
    elif k == "akkerman":
        # Irregular perimeter, inner court and a four-tower citadel by the estuary.
        corners = [(-80,-26), (-51,-76), (21,-79), (78,-39), (83,27), (19,83), (-63,61)]
        for ring, high in [(corners, 8), ([(-52,-47),(-52,-82),(-12,-82),(-12,-47)], 12)]:
            for i, (x,z) in enumerate(ring):
                dx, dz = ring[i-1][0]-x, ring[i-1][1]-z
                length = max(1, round((dx*dx+dz*dz)**.5/3))
                for j in range(length):
                    m.block(x+dx*j/length, z+dz*j/length, -4, 4, 4, high+4, STONE)
                m.lathe(x, z, [(-3, 6), (high+3, 6), (high+4, 6.5),
                               (high+6, 6.5)], STONE, sides=10)
        hall(m, 0, 12, -2, 20, 14, 8, STONE)
    elif k == "dnipro":
        hall(m, 0, 0, -2, 81, 81, 13, STONE)
        for i in range(7):
            top = h-abs(i-3)*16
            x, z = (min(3, i)-1.5)*19, (1.5-max(0, i-3))*19
            m.block(x, z, 10, 18, 18, top-10, STONE)
            for level in range(14, top-1, 4):
                m.block(x, z, level, 18.2, 18.2, 2, GLASS)
    elif k == "yalta":
        hall(m, 0, 0, -4, w, d, 13, STONE)
        m.block(0, 0, -3, 25, 12, 4, STONE)
        for edge in (-5, 5):
            for x in range(-11, 5, 3):
                m.block(x, edge, 9, 1.5, 1, 1.5, IVORY)
        for x in (-10, -3):
            for z in (-5, 5):
                m.lathe(x, z, [(0, 1.6), (10, 1.6), (10.5, 1.9), (12, 1.9)], IVORY, sides=8)
                m.lathe(x, z, [(12, 2), (14.5, .03)], SLATE, sides=8)
        m.lathe(7, 0, [(-3, 4), (12, 4), (14, 5), (16, 5)], IVORY)
        for i in range(10):
            m.block(7+4.6*cos(i*tau/10), 4.6*sin(i*tau/10), 16, 1, 1, 2, IVORY)
    elif k in ("odesa", "yerevan"):
        hall(m, 0, 0, -2, w*.88, d*.6, h*.68, STONE)
        for sign in ([1, -1] if k == "yerevan" else [1]):
            m.lathe(0, sign*d*.22, [(-2, w*.4), (22, w*.4), (25, w*.43), (28, w*.37), (h, 7)],
                    COPPER if k == "odesa" else SLATE, .68)
            for i in range(17):
                a = i*tau/32
                m.lathe(w*.41*cos(a), sign*(d*.22+w*.279*sin(a)), [(-1, 1.45), (24, 1.45)], IVORY)
    elif k == "constanta":
        hall(m, 0, 0, -2, w, d, 17, IVORY, COPPER)
        for x in (-21, 21):
            dome(m, x, 0, 15, 7, 8, COPPER)
        hall(m, 0, 0, 15, 19, d-4, 9, IVORY, COPPER)
    else:
        raise ValueError(k)
    return m
