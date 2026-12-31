#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Draw docs/actuators.svg from the output of `actuator_checks --curves`.

  build/actuator_checks --curves > curves.csv
  python3 tools/actuator_curves.py curves.csv
"""
import csv, sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from inlet_curves import GAP_X, GAP_Y, H, INK, LEFT, NAME, PAPER, ROOT, SOFT, TOP, W, Panel

# Supply pressure is ordered, so it takes one hue from light to dark.
SHADE = {1.: "#123f7a", .7: "#2f7bd6", .4: "#7fb2ee"}
TYPES = {"F-15C": NAME["F-15C"], "B737-800": "737‑800", "J-12": NAME["J-12"]}
LIMIT = 60.  # the program gives up here, the gear has stalled


def main():
    with open(sys.argv[1], encoding="utf8") as source:
        rows = [r for r in csv.DictReader(line for line in source if line.count(",") == 5) if r["aircraft"] in TYPES]
    out = []
    for column, (key, name) in enumerate(TYPES.items()):
        for row, (item, mode, title, x, y) in enumerate((
                ("gear", "up", "收起时间，秒", (0, 500, 100), (0, 30, 5)),
                ("airbrake", "extension", "减速板能保持的开度", (0, 700, 100), (0, 1, .25)))):
            panel = Panel(column, row, f"{name} · {title}", x, y, "表速，节")
            for supply, hue in SHADE.items():
                line = [(float(r["knots"]), float(r["seconds"])) for r in rows if r["aircraft"] == key
                        and r["item"] == item and r["direction"] == mode and float(r["supply"]) == supply]
                assert line, (key, item, supply)
                if item == "gear":
                    done = [p for p in line if p[1] < LIMIT and p[1] <= y[1]]
                    if not done:
                        continue
                    panel.line(done, hue)
                    if len(done) < len(line):
                        panel.out.append(f'<circle cx="{panel.h(done[-1][0]):.1f}" cy="{panel.v(done[-1][1]):.1f}" r="4.5" fill="{PAPER}" stroke="{hue}" stroke-width="2"/>')
                else:
                    panel.line(line, hue)
            if column == 0:
                panel.key([(hue, f"供压 {supply:.0%}", False) for supply, hue in SHADE.items()],
                          *((panel.x0 + 235, panel.y0 + 20) if row == 0 else (None, None)))
            out += panel.out
    width, height = LEFT + 3 * W + 2 * GAP_X + 24, TOP + 2 * H + GAP_Y + 52
    text = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}" width="{width}" height="{height}" font-family="Noto Sans CJK SC, PingFang SC, Microsoft YaHei, sans-serif">',
            "<title>供压和迎风载荷改变时的起落架收起时间与减速板开度</title>",
            f'<rect width="{width}" height="{height}" fill="{PAPER}"/>',
            f'<text x="{LEFT}" y="34" fill="{INK}" font-size="17" font-weight="600">供压和迎风载荷怎样改变收放</text>',
            f'<text x="{LEFT}" y="54" fill="{SOFT}" font-size="12">空心圆是还能收到位的最高表速，再快就停在半路。737‑800 和歼‑12 在 40% 供压下任何速度都收不起来。由 tools/actuator_curves.py 生成。</text>']
    (ROOT / "docs/actuators.svg").write_text("\n".join(text + out + ["</svg>"]) + "\n", "utf8")


if __name__ == "__main__":
    main()
