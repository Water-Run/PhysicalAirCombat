#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Direct and diffuse light of a low sun in clear air, against native/sky_light.gd.

  python tools/low_sun.py          print the tables
  python tools/low_sun.py --check  fail where the game leaves the limits below

The reference is a spherical atmosphere with the two layers of sky_light.gd and the
same optical depths. Scattering is summed along 1920 view rays, the first order
exactly, all higher ones as light that comes evenly from all sides (Hillaire 2020).
Left out are refraction, which lifts a sun at the horizon by half a degree, and
ozone. The sky of the game is drawn, not computed: its formulas from atmosphere.gd
and sky_colour.gdshaderinc are repeated in drawn().
"""
import re
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
CODE = (ROOT / "native/sky_light.gd").read_text("utf8")
EARTH, TOP = 6371e3, 80e3
SCALE = (8000., 1600.)  # molecules, aerosol
ALBEDO_AEROSOL, FORWARD, ALBEDO_GROUND = .93, .76, .15
INK = np.array([1., .948, .883])
LUMA = np.array([.2126, .7152, .0722])
ELEVATIONS = (0., .25, .5, 1., 1.5, 2., 3., 4., 6., 10., 20., 40.)
MASS_LIMIT = .01
# Direct over diffuse light on a wall that faces the sun, game over reference, in
# red and green from half a degree up. The drawn sky is bluer than the real one, so
# blue stays too low: a third of the reference at half a degree.
RATIO_LIMITS = (.5, 1.25)


def numbers(pattern):
    return [float(x) for x in re.search(pattern, CODE).groups()]


N = r"([\d.]+)"
MOLECULES = np.array(numbers(rf"MOLECULES:=Vector3\({N},{N},{N}\)"))
AEROSOL = np.array(numbers(rf"AEROSOL:=Vector3\({N},{N},{N}\)"))
MASSES = [numbers(rf"1\./\(s\+{a}\*pow\({N}\+degrees,-{N}\)\)") for a in ("(1[.][0-9]+)", "([.][0-9]+)")]
EXPOSURE = numbers(rf"return {N}\*pow\(1\.\+maxf\(0\.,elevation_sine\)/{N},-{N}\)")
DISC = numbers(rf"DISC:={N}")[0]


def code_mass(elevation, layer):
    a, b, c = MASSES[layer]
    return 1 / (np.sin(np.radians(elevation)) + a * (b + elevation) ** -c)


def code_exposure(elevation):
    a, b, c = EXPOSURE
    return 1 + a * (1 + np.sin(np.radians(elevation)) / b) ** -c


def height_along(h, up, s):
    return np.maximum(0, np.sqrt((EARTH + h) ** 2 + s * s + 2 * (EARTH + h) * s * up) - EARTH)


def reach(h, up):
    """Length of a ray to the ground or out of the air, and whether it is the ground."""
    b = (EARTH + h) * up
    out = -b + np.sqrt(np.maximum(0, b * b - (EARTH + h) ** 2 + (EARTH + TOP) ** 2))
    d = b * b - (EARTH + h) ** 2 + EARTH ** 2
    ground = (up < 0) & (d >= 0)
    return np.where(ground, -b - np.sqrt(np.maximum(0, d)), out), ground


def layers(h):
    return (MOLECULES / SCALE[0] * np.exp(-h[..., None] / SCALE[0]),
            AEROSOL / SCALE[1] * np.exp(-h[..., None] / SCALE[1]))


def exact_mass(elevation, scale):
    up = np.sin(np.radians(elevation))
    length, _ = reach(0., np.array(up))
    s = np.linspace(0, 1, 8001) ** 2 * length
    mid = .5 * (s[1:] + s[:-1])
    return (np.exp(-height_along(0., up, mid) / scale) * np.diff(s)).sum() / scale


def table():
    heights = np.concatenate([[0.], np.geomspace(20, TOP, 63)])
    ups = np.sort(np.concatenate([-np.geomspace(.16, 1e-4, 60), [0], np.geomspace(1e-4, 1, 120)]))
    h, up = np.meshgrid(heights, ups, indexing="ij")
    length, ground = reach(h, up)
    s = length[..., None] * np.linspace(0, 1, 400) ** 2
    mid = .5 * (s[..., 1:] + s[..., :-1])
    r, a = layers(height_along(h[..., None], up[..., None], mid))
    return heights, ups, np.exp(-((r + a) * np.diff(s)[..., None]).sum(-2)) * ~ground[..., None]


def bilinear(rows, columns, values, x, y):
    i = np.clip(np.searchsorted(rows, x) - 1, 0, len(rows) - 2)
    j = np.clip(np.searchsorted(columns, y) - 1, 0, len(columns) - 2)
    a = np.clip((x - rows[i]) / (rows[i + 1] - rows[i]), 0, 1)[..., None]
    b = np.clip((y - columns[j]) / (columns[j + 1] - columns[j]), 0, 1)[..., None]
    return ((values[i, j] * (1 - b) + values[i, j + 1] * b) * (1 - a)
            + (values[i + 1, j] * (1 - b) + values[i + 1, j + 1] * b) * a)


TRANSMITTANCE = table()


def beam(h, up):
    return bilinear(*TRANSMITTANCE, h, up)


def directions(rows, columns):
    x, w = np.polynomial.legendre.leggauss(rows)
    turn = (np.arange(columns) + .5) * 2 * np.pi / columns
    y, t = np.meshgrid(x, turn, indexing="ij")
    flat = np.sqrt(1 - y * y)
    return (np.stack([flat * np.cos(t), y, flat * np.sin(t)], -1).reshape(-1, 3),
            np.repeat(w * 2 * np.pi / columns, columns))


def radiance(h, rays, sun, steps, higher=None, even=False):
    length, ground = reach(h, rays[:, 1])
    s = length[:, None] * np.linspace(0, 1, steps + 1) ** 2
    mid = .5 * (s[:, 1:] + s[:, :-1])
    at = np.array([0, EARTH + h, 0]) + mid[..., None] * rays[:, None, :]
    r = np.linalg.norm(at, axis=-1)
    height, up = np.maximum(0, r - EARTH), (at @ sun) / r
    molecules, aerosol = layers(height)
    c = rays @ sun
    if even:
        phase = (1 / (4 * np.pi),) * 2
    else:
        phase = ((3 / (16 * np.pi) * (1 + c * c))[:, None, None],
                 ((1 - FORWARD ** 2) / (4 * np.pi * (1 + FORWARD ** 2 - 2 * FORWARD * c) ** 1.5))[:, None, None])
    scattered = molecules + ALBEDO_AEROSOL * aerosol
    source = beam(height, up) * (molecules * phase[0] + ALBEDO_AEROSOL * aerosol * phase[1])
    if higher is not None:
        source = source + higher(height, up) * scattered
    lost = molecules + aerosol
    step = lost * np.diff(s, axis=1)[..., None]
    weight = np.exp(step - np.cumsum(step, 1)) * (1 - np.exp(-step)) / np.maximum(lost, 1e-30)
    light = (weight * source).sum(1)
    foot = np.array([0, EARTH + h, 0]) + length[:, None] * rays
    up = (foot / np.linalg.norm(foot, axis=1)[:, None]) @ sun
    light += (ground * np.maximum(0, up))[:, None] * np.exp(-step.sum(1)) * ALBEDO_GROUND / np.pi * beam(0 * up, up)
    return light, (weight * scattered).sum(1)


def higher_orders():
    heights = np.concatenate([[0.], np.geomspace(100, TOP, 23)])
    ups = np.sort(np.concatenate([np.linspace(-.3, -.05, 6), np.linspace(-.04, .1, 15), np.linspace(.15, 1, 10)]))
    rays, weight = directions(16, 16)
    values = np.zeros((len(heights), len(ups), 3))
    for i, h in enumerate(heights):
        for j, up in enumerate(ups):
            light, passed = radiance(h, rays, np.array([np.sqrt(1 - up * up), up, 0]), 30, even=True)
            values[i, j] = (light * weight[:, None]).sum(0) / (4 * np.pi - (passed * weight[:, None]).sum(0))
    return lambda h, up: bilinear(heights, ups, values, h, up)


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def drawn(rays, elevation, ink):
    """The clear dome of the game over dark ground."""
    up = np.sin(np.radians(elevation))
    sun = np.array([np.cos(np.radians(elevation)), up, 0.])
    day = smooth(-.136, .066, up)
    dusk = day * (1 - smooth(.01, .358, up))
    mix = lambda a, b, t: np.array(a) * (1 - t) + np.array(b) * t
    low = mix([.003, .005, .012], mix([.504, .658, .825], [.56, .31, .195], dusk * .804), day)
    high = mix([.0008, .0018, .005], mix([.038, .145, .372], [.083, .125, .21], dusk), day)
    y = rays[:, 1]
    mu = np.clip(rays @ sun, -1, 1)
    m = np.maximum(mu, 0)
    color = low + (high - low) * (np.clip(y + .016, 0, 1) ** .411)[:, None]
    color = color * (1 + .073 * mu * mu)[:, None]
    color += ink * ((m ** 11 * .229 + m ** 76 * .481 + .14 * m ** 4) * day)[:, None]
    color += np.array([.6, .179, .046]) * (np.exp(-abs(y) * 9.3) * dusk * np.maximum(0, .54 + .46 * mu) ** 3)[:, None]
    down = 1 - smooth(-.431, .007, y)
    below = color + (low * np.array([.164, .206, .276]) - color) * down[:, None]
    return np.where((y <= .008)[:, None], below, color)


def main():
    good = True
    print("air mass: elevation, molecules in the integral and in the code, aerosol likewise")
    for elevation in ELEVATIONS:
        row = []
        for layer, scale in enumerate(SCALE):
            exact, code = exact_mass(elevation, scale), code_mass(elevation, layer)
            good &= abs(code / exact - 1) <= MASS_LIMIT
            row += [f"{exact:7.2f} {code:7.2f}"]
        print(f"{elevation:6.2f}", *row)
    rays, weight = directions(40, 48)
    higher = higher_orders()
    face = lambda light, n: (light * (weight * np.maximum(0, rays @ np.array(n)))[:, None]).sum(0)
    rows = []
    for elevation in ELEVATIONS:
        up = np.sin(np.radians(elevation))
        sun = np.array([np.cos(np.radians(elevation)), up, 0.])
        light, _ = radiance(0., rays, sun, 80, higher)
        direct = beam(np.zeros(1), np.array([up]))[0]
        mass = [max(0., code_mass(elevation, k) - 1) for k in (0, 1)]
        ink = INK * np.exp(-mass[0] * MOLECULES - mass[1] * AEROSOL)
        sky = drawn(rays, elevation, ink) / np.pi
        u = np.clip(up / DISC, -1, 1)
        disc = .5 + (u * np.sqrt(1 - u * u) + np.arcsin(u)) / np.pi
        rows.append((elevation, direct * sun[0] / face(light, [1, 0, 0]),
                     1.956 * ink * disc * code_exposure(elevation) * sun[0] / face(sky, [1, 0, 0]),
                     face(sky, [0, 1, 0]) @ LUMA / (face(light, [0, 1, 0]) @ LUMA)))
    print("\nwall facing the sun, direct over diffuse light in red, green and blue: reference, game\n"
          "and the drawn sky as a multiple of the real one, over the same at noon: wanted, in the code")
    for elevation, real, game, multiple in rows:
        wanted = multiple / rows[-1][3]
        mark = ""
        if elevation >= .5:
            part = game[:2] / real[:2]
            if part.min() < RATIO_LIMITS[0] or part.max() > RATIO_LIMITS[1]:
                good, mark = False, "  OUT OF LIMITS"
        print(f"{elevation:6.2f}  " + " ".join(f"{x:6.3f}" for x in real) + "  | " +
              " ".join(f"{x:6.3f}" for x in game) + f"  | {wanted:5.2f} {code_exposure(elevation):5.2f}{mark}")
    print("\nlow sun", "ok" if good else "FAILED")
    return 0 if good or "--check" not in sys.argv else 1


if __name__ == "__main__":
    sys.exit(main())
