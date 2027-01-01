# SPDX-License-Identifier: GPL-3.0-or-later
"""Sort the light of a wood by slope, aspect, cover and way of drawing.

python tools/wood_light.py build/pictures/woodland/LABEL/light [--fit]

Reads the pictures of native/tests/woodland_light.gd. The meshes with cast
shadows are the reference. Every row below gives the mean and the spread of
ln(other/reference) in sun and sky together, so that .05 means five per cent
too bright. The next table has the share of the sunlight that the crowns let
pass: measured from the shadow maps, and as crown_lit() of
native/shaders/canopy.gdshaderinc gives it. With --fit it also fits
stand_light() of that file to the sunlit pictures of the middle mesh.
"""
import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image

LUMA = np.array([.2126, .7152, .0722])
WAYS = ("mesh0", "mesh1", "mesh2", "paint")
CODE = np.arange(256)/255.
LINEAR = np.where(CODE <= .04045, CODE/12.92, ((CODE+.055)/1.055)**2.4)


def picture(path):
    """Linear values of the tone-mapped picture, which was drawn without a curve."""
    return LINEAR[np.asarray(Image.open(path).convert("RGB"))]


def tiles(image, edge):
    h, w = image.shape[0]//edge, image.shape[1]//edge
    return image[:h*edge, :w*edge].reshape(h, edge, w, edge, -1).mean((1, 3)).reshape(h*w, -1)


def read(folder, edge=50):
    """One row per tile of closed wood and per height of the sun."""
    out = []
    for index in sorted(folder.glob("*.jsonl")):
        for line in index.read_text().splitlines():
            shot = json.loads(line)
            at = str(folder/shot["name"])
            ground = tiles(picture(at+"-ground1.png"), edge)*2.-1.
            cover = tiles(picture(at+"-ground3.png"), edge)
            seen = [tiles(picture(f"{at}-mesh{k}-probe2.png"), edge)[:, 2] for k in range(3)]
            # By the map of the woods alone. To ask for tiles that are full of
            # crowns would leave out the gaps, and an error there unseen.
            good = (cover[:, 1] > .97) & (np.min(seen, 0) > .5) & (ground[:, 1] > .1)
            if not good.any():
                continue
            n = ground/np.linalg.norm(ground, axis=1, keepdims=True)
            wide, high = 1200//edge, 750//edge
            half = np.tan(np.radians(shot["fov"])/2.)
            px = ((np.arange(wide)+.5)*edge-600.)/375.*half
            py = -((np.arange(high)+.5)*edge-375.)/375.*half
            gx, gy = np.meshgrid(px, py)
            ray = np.stack([gx.ravel(), gy.ravel(), -np.ones(gx.size)], 1)@np.array(shot["basis"]).reshape(3, 3)
            eye = -ray/np.linalg.norm(ray, axis=1, keepdims=True)
            sky = np.stack([tiles(picture(f"{at}-sky-{w}.png"), edge)@LUMA for w in WAYS], 1)
            for k, sun in enumerate(shot["suns"]):
                if sun[1] < .05:
                    continue
                light = np.stack([tiles(picture(f"{at}-sun{k}-{w}.png"), edge)@LUMA for w in ("cast",)+WAYS], 1)
                m = good.sum()
                out.append(np.concatenate([np.tile(sun, (m, 1)), n[good], eye[good], cover[good][:, 1:], light[good], sky[good],
                                           np.stack(seen, 1)[good], cover[good][:, :1]], 1))
    return np.concatenate(out)


NAMES = "sx sy sz nx ny nz vx vy vz trees built cast mesh0 mesh1 mesh2 paint sky0 sky1 sky2 skyp full0 full1 full2 fullp".split()


def crown_lit(facing):
    return 1.-.97*np.exp(-3.3*np.maximum(0., facing))


# stand_light() of canopy.gdshaderinc, without its lower bound.
STAND = np.array([.174, .172, .484, .331, .447, -.466, .799, -1.155])


def stand_terms(d, facing, slant):
    across = d["vx"]*d["sx"]+d["vz"]*d["sz"]
    facing = np.maximum(0., facing)
    return np.stack([np.ones_like(across), slant, slant*across, facing**2, facing*d["vy"], facing*slant, facing*across,
                     facing*across*slant], 1)


def fit(d, facing, slant):
    """What stand_light() should give for the painted crowns to match the meshes.

    The pictures decide, not the normals alone: a crown has its light leaves
    where it gets most sun. Both ways of drawing share the part of the picture
    that no sun makes, so fit again with new pictures until nothing changes.
    """
    use = (facing > .05) & (slant > .15) & (d["paint"] > 2e-3)
    terms = stand_terms(d, facing, slant)[use]
    need = np.maximum(.012, terms@STAND)*(d["mesh1"]/d["paint"])[use]
    k = STAND.copy()
    for _ in range(40):
        # Least squares in parts of the light, with less say for stray tiles.
        left = (terms@k-need)/np.hypot(need, .04)
        weight = 1./(np.hypot(need, .04)*(1.+(left/.15)**2)**.25)
        k = np.linalg.lstsq(terms*weight[:, None], need*weight, rcond=None)[0]
    print("\nstand_light: 1, square, square across, facing^2, facing eye.y, facing square, facing across, facing across square")
    for name, c in (("now", STAND), ("fit", k)):
        left = np.log(np.maximum(.012, terms@c)/need)
        print(f"  {name} "+" ".join(f"{x:+.3f}" for x in c)+f"   left {left.mean():+.3f} {left.std():.3f} over {len(need)} tiles")


def table(title, key, edges, error):
    print(f"\n{title:24s}{'tiles':>8s}"+"".join(f"{w:>16s}" for w in WAYS))
    for a, b in zip(edges[:-1], edges[1:]):
        m = (key >= a) & (key < b)
        if m.sum() < 30:
            continue
        print(f"{a:10.2f} to {b:6.2f}    {m.sum():8d}"+"".join(f"{error[m, k].mean():+9.3f}{error[m, k].std():7.3f}" for k in range(len(WAYS))))


def main():
    cli = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    cli.add_argument("folder", type=Path)
    cli.add_argument("--fit", action="store_true")
    args = cli.parse_args()
    rows = read(args.folder)
    np.save(args.folder/"rows.npy", rows)
    d = dict(zip(NAMES, rows.T))
    facing = d["nx"]*d["sx"]+d["ny"]*d["sy"]+d["nz"]*d["sz"]
    phase = d["vx"]*d["sx"]+d["vy"]*d["sy"]+d["vz"]*d["sz"]
    slant = d["nx"]*d["vx"]+d["ny"]*d["vy"]+d["nz"]*d["vz"]
    keep = (d["cast"] > 2e-3) & (slant > .05)
    error = np.log((rows[:, 12:16]+rows[:, 16:20])/np.maximum(1e-4, rows[:, 11:12]+rows[:, 16:17]))
    pick = lambda v: v[keep]
    print(f"{keep.sum()} tiles of {len(keep)}, share of bright enough ones")
    table("all", pick(facing*0.), [-.5, .5], error[keep])
    table("sun on the slope, n.s", pick(facing), [-.6, -.1, .1, .2, .3, .45, .6, .8, 1.01], error[keep])
    share = rows[:, 11]/np.maximum(1e-4, rows[:, 12])*crown_lit(facing)
    print("\nsunlight that passes the crowns, by n.s and sun height: measured/model")
    for low, high in ((.05, .2), (.2, .4), (.4, .7), (.7, 1.01)):
        line = ""
        for a, b in ((-.6, -.05), (-.05, .05), (.05, .15), (.15, .3), (.3, .45), (.45, .6), (.6, .8), (.8, 1.01)):
            m = (d["sy"] >= low) & (d["sy"] < high) & (facing >= a) & (facing < b) & (rows[:, 12] > 2e-3)
            line += f"  {np.median(share[m]):.2f}/{crown_lit(facing[m]).mean():.2f}" if m.sum() > 30 else "      -    "
        print(f"  {low:.2f} to {high:.2f}"+line)
    table("slope against level", pick(facing-d["sy"]), [-.6, -.3, -.2, -.1, -.03, .03, .1, .2, .3, .6], error[keep])
    table("sun height", pick(d["sy"]), [.05, .2, .4, .6, .8, 1.01], error[keep])
    table("steepness, 1-n.y", pick(1.-d["ny"]), [0., .01, .03, .06, .1, .2, .5], error[keep])
    table("eye to sun, v.s", pick(phase), [-1., -.6, -.3, 0., .3, .6, .8, 1.01], error[keep])
    table("eye on the slope, n.v", pick(slant), [.05, .2, .35, .5, .7, .85, 1.01], error[keep])
    table("built share", pick(d["built"]), [0., .01, .05, .2, 1.], error[keep])
    sky = np.log(np.maximum(1e-4, rows[:, 17:20])/np.maximum(1e-4, rows[:, 16:17]))
    sky = np.concatenate([sky[:, :1]*0., sky], 1)
    table("sky light, by n.v", slant, [.05, .2, .35, .5, .7, .85, 1.01], sky)
    table("sky light, by 1-n.y", 1.-d["ny"], [0., .01, .03, .06, .1, .2, .5], sky)
    print("\nshare of the picture under crowns, by n.v")
    for a, b in ((.05, .2), (.2, .35), (.35, .5), (.5, .7), (.7, .85), (.85, 1.01)):
        m = (slant >= a) & (slant < b)
        if m.sum() > 30:
            print(f"  {a:.2f} to {b:.2f}"+"".join(f"  {w} {d[k][m].mean():.3f}" for w, k in zip(WAYS, ("full0", "full1", "full2", "fullp"))))
    if args.fit:
        fit(d, facing, slant)


if __name__ == "__main__":
    main()
