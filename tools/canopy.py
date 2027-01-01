# SPDX-License-Identifier: GPL-3.0-or-later
"""Draw the far crowns of native/shaders/woodland.gdshaderinc from above into one tile.

python tools/canopy.py [--output data/surface/canopy.webp] [--size 2048]

The tree lattice repeats after PERIOD fine cells. Beyond the range of the crown
meshes the ground shader reads this tile at the same lattice coordinates, so
each crown keeps its place, tone and light when its mesh has gone.
Red and green hold the horizontal normal, blue the brightness of the leaves and
alpha .7 of the lowest draw of any crown over the texel: with a woodland share
above that draw the texel is under a tree. Gaps between the crowns hold 1. Nothing here is measured. The shapes, sizes and
colours are those of the shader and must be baked again when it changes.
"""
import argparse
from pathlib import Path

import numpy as np

PERIOD = 512
CELL = 8.25
# The last mesh in native/woodland.gd: radius and height of its rings, and the
# rise of the normal against height. Every tree of the lattice is drawn.
RINGS = ((.245, .31), (.405, .66), (.02, 1.))
RISE = ((.26, .41, .618, .902, 1.), (-1.101, -.461, .179, .819, 1.459))
SIDES, LEAN = 5, .031
ROUGH = .3
LUMA = np.array([.2126, .7152, .0722], np.float32)
FULL = .16


def fract(x):
    return x-np.floor(x)


def smoothstep(a, b, x):
    t = np.clip((x-a)/(b-a), 0., 1.)
    return t*t*(3.-2.*t)


def variation(x, y):
    """The hash of the shader, in single precision."""
    x, y = np.float32(x), np.float32(y)
    t = [fract(x*np.float32(.13441)), fract(y*np.float32(.19429)), fract(x*np.float32(.15913))]
    s = np.float32(27.12)
    dot = t[0]*(t[2]+s)+t[1]*(t[0]+s)+t[2]*(t[1]+s)
    t = [v+dot for v in t]
    return fract((t[0]+t[1])*t[2]), fract((t[0]+t[2])*t[1]), fract((t[1]+t[0])*t[0])


def crowns():
    """Vertices, normals and tone of every crown of a closed stand, in metres from its cell."""
    cz, cx = np.meshgrid(np.arange(PERIOD, dtype=np.float32), np.arange(PERIOD, dtype=np.float32), indexing="ij")
    r = variation(cx, cz)
    j = variation(cx+np.float32(.649), cz+np.float32(87.02))
    x = (.06+.88*r[0])*CELL
    z = (.06+.88*r[1])*CELL
    height = 6.4+9.9*j[1]
    slender = smoothstep(.67, .95, r[0])
    radius = height*(.83+.43*j[2])*1.14*(1.-.28*slender)*1.27
    turn = 2.*np.pi*j[0]
    green = np.clip(.64*r[0]+.41*j[2], 0., 1.)[..., None]*(np.array([.073, .143, .039])-[.017, .041, .015])+[.017, .041, .015]
    green = green+(np.array([.013, .054, .039])-green)*(.66*slender)[..., None]
    points, normals, tones = [], [], []
    for k, (wide, high) in enumerate(RINGS):
        for i in range(SIDES):
            t = 2.*np.pi*i/SIDES+.19*k
            lobe = .92+.15*np.sin(3.*t+.71*k)+.094*np.cos(2.*t-1.1*k)
            vx, vz = np.cos(t)*wide*lobe+LEAN*high, np.sin(t)*wide*lobe
            vy = high+.17*wide*np.sin(t*4.+k*.418)
            normal = np.array([np.cos(t), np.interp(high, *RISE), np.sin(t)])
            normal /= np.linalg.norm(normal)
            l = variation(np.floor(vx*97.+vz*43.)+cx, np.floor(vy*97.+vz*43.)+cz)
            l = [m+ROUGH*(v-m) for m, v in zip((.46, .5, .5), l)]
            grow = (1.+(l[0]-.46)*.47)*(1.+slender*(.42-vy))
            ex, ez = vx*grow, vz*grow
            ey = vy+(l[1]-.5)*.12
            ey = ey+slender*np.maximum(0., ey-.5)*.48
            c, s = np.cos(turn), np.sin(turn)
            points.append(np.stack([x+(c*ex-s*ez)*radius, ey*height, z+(s*ex+c*ez)*radius], -1))
            normals.append(np.stack([c*normal[0]-s*normal[2], np.full_like(c, normal[1]), s*normal[0]+c*normal[2]], -1))
            tones.append((green*(.86+.26*l[2])[..., None]*(.48+smoothstep(.11, .95, vy)*.71))@LUMA)
    return np.stack(points, 2), np.stack(normals, 2), np.stack(tones, 2), r[2]


def bake(size):
    n = PERIOD
    per = size//n
    P, N, T, rank = crowns()
    step = CELL/per
    offset = (np.arange(per)+.5)*step
    tz, tx = offset[:, None], offset[None, :]
    top = np.zeros((n, n, per, per), np.float32)
    normal = np.zeros((n, n, per, per, 3), np.float32)
    normal[..., 1] = 1.
    tone = np.zeros((n, n, per, per), np.float32)
    least = np.ones((n, n, per, per), np.float32)
    reach = int(np.ceil(np.abs(P[..., ::2]).max()/CELL))
    faces = []
    for k in range(1, len(RINGS)):
        for i in range(SIDES):
            a, b = (k-1)*SIDES+i, (k-1)*SIDES+(i+1) % SIDES
            faces += [(a, b, a+SIDES), (b, b+SIDES, a+SIDES)]
    for dz in range(-reach, reach+1):
        for dx in range(-reach, reach+1):
            q, m, t, r = (np.roll(v, (-dz, -dx), (0, 1)) for v in (P, N, T, rank))
            ox, oz = dx*CELL, dz*CELL
            for f in faces:
                v = [q[:, :, i, :, None, None] for i in f]
                X, Z = [c[:, :, 0]+ox for c in v], [c[:, :, 2]+oz for c in v]
                near = (min(map(np.min, X)) <= CELL) and (max(map(np.max, X)) >= 0.) and (min(map(np.min, Z)) <= CELL) and (max(map(np.max, Z)) >= 0.)
                if not near:
                    continue
                area = (X[1]-X[0])*(Z[2]-Z[0])-(X[2]-X[0])*(Z[1]-Z[0])
                safe = np.where(np.abs(area) < 1e-6, 1e-6, area)
                u = ((tx-X[0])*(Z[2]-Z[0])-(X[2]-X[0])*(tz-Z[0]))/safe
                w = ((X[1]-X[0])*(tz-Z[0])-(tx-X[0])*(Z[1]-Z[0]))/safe
                inside = (u >= 0.) & (w >= 0.) & (u+w <= 1.)
                if not inside.any():
                    continue
                share = (1.-u-w, u, w)
                y = sum(s*c[:, :, 1] for s, c in zip(share, v))
                least = np.where(inside, np.minimum(least, r[:, :, None, None]), least)
                over = inside & (y > top)
                top = np.where(over, y, top)
                tone = np.where(over, sum(s*t[:, :, i, None, None] for s, i in zip(share, f)), tone)
                blend = sum(s[..., None]*m[:, :, i, None, None, :] for s, i in zip(share, f))
                normal = np.where(over[..., None], blend, normal)
    normal /= np.linalg.norm(normal, axis=-1, keepdims=True)
    # Gaps take the average of the crowns, so that reduced copies of the tile
    # do not mix them with a colour that no leaf has.
    bare = top <= 0.
    tone[bare] = tone[~bare].mean()
    normal[bare] = 0.

    def sheet(v):
        return np.moveaxis(v, 2, 1).reshape(size, size, *v.shape[4:])
    # Apart from every crown, so that the edge stays in place between texels.
    least = np.where(bare, 1., least*.7)
    return tuple(map(sheet, (top, normal, tone, least)))


def main():
    from PIL import Image
    cli = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    cli.add_argument("--output", type=Path, default=Path(__file__).resolve().parents[1]/"data/surface/canopy.webp")
    cli.add_argument("--size", type=int, default=2048)
    args = cli.parse_args()
    top, normal, tone, least = bake(args.size)
    out = np.stack([normal[..., 0]*.5+.5, normal[..., 2]*.5+.5, tone/FULL, least], -1)
    Image.fromarray(np.round(np.clip(out, 0., 1.)*255.).astype(np.uint8), "RGBA").save(args.output, lossless=True, exact=True, method=6)
    bare = top <= 0.
    print("mean height %.2f m, bare %.4f, mean tone %.4f, highest %.4f" % (top.mean(), bare.mean(), tone[~bare].mean(), tone.max()))
    print("height above ground, percentiles 5 25 50 75 95 99:", np.round(np.percentile(top, [5, 25, 50, 75, 95, 99]), 1))
    normal, tone = normal[~bare], tone[~bare]
    print("mean normal", np.round(normal.mean(0), 3))
    # Light that the whole stand returns against the height of the sun, for the average at a distance.
    for sun in (.1, .2, .3, .45, .6, .8, 1.):
        side = np.sqrt(1.-sun*sun)
        lit = np.mean([(np.maximum(0., normal[:, 0]*np.cos(a)*side+normal[:, 1]*sun+normal[:, 2]*np.sin(a)*side)*tone).mean() for a in np.linspace(0., 2.*np.pi, 12, endpoint=False)])
        print("sun height %.2f  light / mean tone %.4f" % (sun, lit/tone.mean()))


if __name__ == "__main__":
    main()
