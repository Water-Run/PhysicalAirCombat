# SPDX-License-Identifier: GPL-3.0-or-later
"""Distance between the contact solids and the baked dorsal brake of the F-15C.

    python tools/brake_contact.py PATH/TO/brake_panel

Just off its seat, half open and open, the rear edge of the contact panel must
lie within 2 cm of the baked mesh. The panel has rounded corners, which the
solids leave square, so only the straight part of the edge is measured. The
shut brake adds no solids of its own: the hull sections stand in for it.
"""
import json
import subprocess
import sys

import numpy as np

from check_external_stores import meshes
from crew_guard import nearest
from skin import ROOT

LIMIT = .02


def panel():
    """Triangles of the shut panel."""
    nodes = json.loads((ROOT/"local/bake/F-15C.json").read_text("utf8"))["nodes"]
    out = []
    for i, _, p, f, m in meshes("F-15C"):
        j, names = i, []
        while j >= 0:
            names.append(nodes[j]["name"])
            j = nodes[j]["parent"]
        if "dorsal brake" in names:
            out.append((p@m[:3] + m[3])[f])
    return np.concatenate(out)


def main():
    shape = json.loads((ROOT/"data/shells/F-15C.json").read_text("utf8"))["dorsal"]
    hinge, rows = np.array(shape["hinge"]), {}
    out = subprocess.run([sys.argv[1], str(ROOT/"data"), "--list"], capture_output=True, text=True, check=True).stdout
    for line in out.splitlines():
        if line.startswith("EDGE"):
            brake, *p = map(float, line.split()[1:])
            rows.setdefault(brake, []).append(p)
    shut = panel()
    bad = len(rows) != 3
    for brake, edge in sorted(rows.items()):
        a = shape["travel"]*brake
        turn = np.array([[1, 0, 0], [0, np.cos(a), np.sin(a)], [0, -np.sin(a), np.cos(a)]])
        edge, mesh = np.array(edge), (shut - hinge)@turn.T + hinge
        x = np.linspace(-.4, .4, 41)
        line = np.column_stack([x, np.interp(x, edge[:, 0], edge[:, 1]), np.interp(x, edge[:, 0], edge[:, 2])])
        gap = nearest(line, mesh, .2).max()
        print(f"brake {brake:g}: rear edge within {gap*1000:.1f} mm of the baked panel")
        bad |= gap > LIMIT
    sys.exit(int(bad))


if __name__ == "__main__":
    main()
