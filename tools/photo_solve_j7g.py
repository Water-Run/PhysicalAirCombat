# SPDX-License-Identifier: GPL-3.0-or-later
"""Solve three photographs of the F-7BGI for the outline of data/shells/J-7G.json.

Photographs 2715, 2720 and 2722 of the Bangladesh Air Force by Shadman Samee,
Wikimedia Commons, CC BY-SA 2.0, at 1600 pixels width. They are not kept in
the repository: OBS holds the pixels read from them. One symmetric airframe
and three cameras are adjusted together. The only length put in is the span
of 8.32 m. Prior positions have a weak pull (0.35 m), so that a feature read
in one picture alone stays near its first estimate.

    python tools/photo_solve_j7g.py

Prints each position in metres (y up, z aft, own origin) with its deviation,
then the residuals in pixels. lip and noz are the circles of the intake lip
and the jet pipe, m the main wheel hub, t the tailplane tip, f the fin.
"""
import numpy as np

SPAN = 8.32
CENTRE = np.array([800., 533.])
FIRST = dict(lipr=.33,lipy=0.,lipz=-6.6,fty=2.45,ftz=5.5,fry=2.45,frz=6.4,fby=.85,fbz=5.2,nr=.45,ny=.1,nz=5.4,
 wy=-.35,wz=2.1,tx=1.9,ty=0.,tz=6.4,mx=1.345,my=-1.25,mz=.9,my2=-1.35,oy=-1.3,oz=-3.7,oy2=-1.4,
 by=.85,bz=1.2,ay=.95,az=-2.3,cy=1.05,cz=-4.)
# name, pixel or side of a circle, weight. None of the readings is finer than a pixel.
OBS = {'2722':[('lipl',151,1),('lipr',209,1),('lipt',493,1),('lipb',579,1),('ft',(1282,239),.7),('fr',(1402,258),.7),('fb',(1300,436),.7),('nozr',1334,.7),
  ('wl',(1325,531),.7),('tl',(1545,520),.7),('ml',(967,678),1),('mr',(733,685),1),('o',(412,696),1),('b',(924,417),1),('a',(597,412),.7),('c',(445,403),.5)],
 '2720':[('lipr',1440,1),('lipt',459,.6),('lipb',538,.6),('ft',(262,305),.7),('fr',(142,328),.7),('fb',(270,484),.7),('nozl',242,1),('nozr',292,1),('nozt',531,1),('nozb',627,1),
  ('tr',(262,581),.7),('tl',(52,566),.7),('Mr',(845,699),1),('Ml',(683,688),1),('O',(1217,664),1),('b',(664,444),1),('a',(1023,415),.7),('c',(1178,405),.5)],
 '2715':[('lipl',1140,1),('lipr',1254,1),('lipt',519,1),('lipb',640,1),('ft',(627,149),.7),('wr',(92,576),.7),('wl',(1494,568),.7),('tr',(275,546),.7),('mr',(635,766),1),('o',(1070,780),1),('b',(813,399),1),('a',(987,394),.7),('c',(1047,394),.5)]}
# Rough viewpoints: eye, pixels per metre, pixel of the origin.
START = {"2722": ((-45, 0, -90), 110, (780, 540)), "2720": ((60, 0, 80), 110, (780, 560)),
         "2715": ((18, 1, -120), 170, (800, 560))}
NAMES, VIEWS = list(FIRST), list(OBS)
COUNT = len(NAMES)


def rot(v):
    """Rotation matrix of a rotation vector."""
    a = np.linalg.norm(v)
    if a < 1e-12:
        return np.eye(3)
    x, y, z = np.asarray(v)/a
    k = np.array([[0, -z, y], [z, 0, -x], [-y, x, 0]])
    return np.eye(3)+np.sin(a)*k+(1-np.cos(a))*k@k


def facing(eye):
    z = -np.array(eye, float)
    z /= np.linalg.norm(z)
    x = np.cross(z, [0, 1, 0])
    x /= np.linalg.norm(x)
    return np.array([x, np.cross(z, x), z])


BASE = {v: facing(START[v][0]) for v in VIEWS}


def project(q, points, view):
    y = points@(rot(np.array(q[:3]))@BASE[view]).T
    w = 1+y[:, 2]/(120*np.exp(q[6]))
    return CENTRE+np.array(q[3:5])*100+100*np.exp(q[5])*y[:, :2]/w[:, None]


def circle(r, y, z, n=72):
    a = np.linspace(0, 2*np.pi, n+1)[:-1]
    return np.c_[r*np.cos(a), y+r*np.sin(a), np.full(n, z)]


def residuals(x):
    """Weighted pixels, and the name of each."""
    d, half = dict(zip(NAMES, x)), .5*SPAN
    at = dict(ft=(0, d["fty"], d["ftz"]), fr=(0, d["fry"], d["frz"]), fb=(0, d["fby"], d["fbz"]),
              wl=(-half, d["wy"], d["wz"]), wr=(half, d["wy"], d["wz"]), tl=(-d["tx"], d["ty"], d["tz"]),
              tr=(d["tx"], d["ty"], d["tz"]), ml=(-d["mx"], d["my"], d["mz"]), mr=(d["mx"], d["my"], d["mz"]),
              Ml=(-d["mx"], d["my2"], d["mz"]), Mr=(d["mx"], d["my2"], d["mz"]), o=(0, d["oy"], d["oz"]),
              O=(0, d["oy2"], d["oz"]), b=(0, d["by"], d["bz"]), a=(0, d["ay"], d["az"]), c=(0, d["cy"], d["cz"]))
    out, names = [], []
    for i, view in enumerate(VIEWS):
        q = x[COUNT+7*i:COUNT+7*i+7]
        for name, pixel, weight in OBS[view]:
            if name[:3] in ("lip", "noz"):
                p = "l" if name[:3] == "lip" else "n"
                ring = circle(d["lipr"], d["lipy"], d["lipz"]) if p == "l" else circle(d["nr"], d["ny"], d["nz"])
                g = project(q, ring, view)
                seen = {"l": g[:, 0].min(), "r": g[:, 0].max(), "t": g[:, 1].min(), "b": g[:, 1].max()}[name[3]]
                out.append((seen-pixel)*weight)
                names.append(view+" "+name)
            else:
                g = project(q, np.array([at[name]], float), view)[0]
                for k in (0, 1):
                    out.append((g[k]-pixel[k])*weight)
                    names.append(f"{view} {name}.{'xy'[k]}")
    return np.array(out), names


def target(x):
    """Pixels, then the priors: lens distance, level tailplane, canopy height, first estimates."""
    sigma = np.full(COUNT, .35)
    sigma[NAMES.index("lipr")] = 5.
    return np.r_[residuals(x)[0], x[COUNT+6::7]/.35, x[NAMES.index("ty")]*5, (x[NAMES.index("cy")]-1.05)*2,
                 (x[:COUNT]-list(FIRST.values()))/sigma*.3]


def solve(x, free, turns=400):
    r, damp = target(x), 1e-2
    for _ in range(turns):
        slope = np.empty((len(r), len(free)))
        for a, j in enumerate(free):
            h, t = 1e-6*(1+abs(x[j])), x.copy()
            t[j] += h
            slope[:, a] = (target(t)-r)/h
        square = slope.T@slope
        t = x.copy()
        t[free] -= np.linalg.solve(square+damp*np.diag(np.diag(square)+1e-9), slope.T@r)
        new = target(t)
        if new@new < r@r:
            done = r@r-new@new < 1e-8*(r@r)
            x, r, damp = t, new, damp*.3
            if done:
                break
        else:
            damp *= 5
            if damp > 1e12:
                break
    return x, r, slope


def main():
    cameras = [[1e-4, 1e-4, 1e-4, (o[0]-800)/100, (o[1]-533)/100, np.log(s/100), 0.] for _, s, o in (START[v] for v in VIEWS)]
    x = np.r_[list(FIRST.values()), np.concatenate(cameras)]
    x, r, _ = solve(x, list(range(COUNT, len(x))))
    x, r, slope = solve(x, list(range(len(x))))
    spread = np.linalg.pinv(slope.T@slope)*(r@r)/(len(r)-len(x))
    for i, name in enumerate(NAMES):
        print(f"{name:5s}{x[i]:8.3f} +-{spread[i, i]**.5:.3f}", end="\n" if i % 4 == 3 else "  ")
    pixels, names = residuals(x)
    print(f"\n{len(pixels)} readings, rms {np.sqrt((pixels**2).mean()):.1f} px, largest {abs(pixels).max():.1f} px")
    print(" ".join(f"{n}:{v:.1f}" for n, v in zip(names, pixels) if abs(v) > 4))


if __name__ == "__main__":
    main()
