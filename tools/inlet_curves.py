#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Draw docs/catalog-gaps-inlet.svg and print the tables of its page.

Reads the output of `inlet_trials ROOT curves` and `inlet_trials ROOT list`:
  python3 tools/inlet_curves.py path/to/inlet_trials
"""
import csv, io, json, re, subprocess, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
INK, SOFT, GRID, PAPER = "#191919", "#666666", "#e4e4e4", "#ffffff"
HUE = {"J-12": "#f47230", "F-15C": "#257de0", "third": "#00b894"}
NAME = {"J-12": "歼‑12", "F-15C": "F‑15C"}
W, H, LEFT, TOP, GAP_X, GAP_Y = 330, 190, 58, 96, 62, 92


class Panel:
    def __init__(self, column, row, title, x, y, xlabel):
        self.x0, self.y0 = LEFT + column * (W + GAP_X), TOP + row * (H + GAP_Y)
        self.x, self.y, self.out = x, y, []
        self.text(self.x0, self.y0 - 14, title, INK, 13, weight=600)
        for v in self.ticks(y):
            self.out.append(f'<line x1="{self.x0}" x2="{self.x0+W}" y1="{self.v(v):.1f}" y2="{self.v(v):.1f}" stroke="{GRID}"/>')
            self.text(self.x0 - 8, self.v(v) + 4, f"{v:.2f}".rstrip("0").rstrip("."), SOFT, 11, "end")
        for v in self.ticks(x):
            self.text(self.h(v), self.y0 + H + 17, f"{v:g}", SOFT, 11, "middle")
        self.text(self.x0 + W / 2, self.y0 + H + 35, xlabel, SOFT, 11, "middle")

    @staticmethod
    def ticks(axis):
        low, high, step = axis
        return [low + i * step for i in range(round((high - low) / step) + 1)]

    def h(self, v): return self.x0 + W * (v - self.x[0]) / (self.x[1] - self.x[0])
    def v(self, v): return self.y0 + H * (self.y[1] - v) / (self.y[1] - self.y[0])

    def text(self, x, y, s, fill, size, anchor="start", weight=400):
        self.out.append(f'<text x="{x:.1f}" y="{y:.1f}" fill="{fill}" font-size="{size}" font-weight="{weight}" text-anchor="{anchor}">{s}</text>')

    def line(self, points, hue, dash=False, width=2):
        d = " ".join(f"{self.h(a):.1f},{self.v(b):.1f}" for a, b in points)
        self.out.append(f'<polyline points="{d}" fill="none" stroke="{hue}" stroke-width="{width}" stroke-linejoin="round" stroke-linecap="round"'
                        + (' stroke-dasharray="2 6"' if dash else "") + "/>")

    def dot(self, x, y, hue, r=4):
        self.out.append(f'<circle cx="{self.h(x):.1f}" cy="{self.v(y):.1f}" r="{r}" fill="{hue}" stroke="{PAPER}" stroke-width="1.5"/>')

    def key(self, entries, x=None, y=None):
        x, y = self.x0 + 12 if x is None else x, self.y0 + H - 14 * len(entries) if y is None else y
        for i, (hue, label, dash) in enumerate(entries):
            at = y + 16 * i
            if dash is None: self.out.append(f'<circle cx="{x+9}" cy="{at-4}" r="4" fill="{hue}"/>')
            else: self.out.append(f'<line x1="{x}" x2="{x+18}" y1="{at-4}" y2="{at-4}" stroke="{hue}" stroke-width="2" stroke-linecap="round"' + (' stroke-dasharray="2 6"' if dash else "") + "/>")
            self.text(x + 25, at, label, INK, 11)


def mapped(card, mach, height):
    """Share of static thrust, linear between the cells like the engine model."""
    def between(xs, x):
        x = min(max(x, xs[0]), xs[-1])
        i = next(i for i in range(len(xs) - 1) if x <= xs[i + 1])
        return i, (x - xs[i]) / (xs[i + 1] - xs[i])
    rows = card["map"]
    i, a = between([r[0] for r in rows], mach)
    j, b = between(card["heights"], height)
    level = lambda r: r[1 + j] * (1 - b) + r[2 + j] * b
    return level(rows[i]) * (1 - a) + level(rows[i + 1]) * a


def run(program, mode):
    return subprocess.run([program, str(ROOT), mode], check=True, capture_output=True, text=True).stdout


def main():
    program = sys.argv[1]
    rows = list(csv.DictReader(io.StringIO(run(program, "curves"))))
    pick = lambda plane, curve: [r for r in rows if r["aircraft"] == plane and r["curve"] == curve]
    trials = []
    for line in run(program, "list").splitlines():
        m = re.match(r"\d+ (\S+) M.* measured (\S+) solved (\S+) error \S+ (\w+)$", line)
        if m: trials.append((m[1], float(m[2]), float(m[3]), m[4]))
    panels = []

    p = Panel(0, 0, "实测与计算的总压恢复", (.6, 1, .1), (.6, 1, .1), "公开测量值")
    p.line([(.6, .6), (1, 1)], SOFT, width=1)
    group = lambda name: "F-15C" if name == "F-15C" else "nose" if name.startswith("nose") else "side"
    hue = {"F-15C": HUE["F-15C"], "nose": HUE["J-12"], "side": HUE["third"]}
    for name, measured, solved, _ in trials: p.dot(measured, solved, hue[group(name)])
    count = lambda g: sum(group(t[0]) == g for t in trials)
    p.key([(hue["F-15C"], f"F‑15 试飞与风洞，{count('F-15C')} 点", None), (hue["nose"], f"机头进气，四种唇口，{count('nose')} 点", None),
           (hue["side"], f"侧置尖唇，{count('side')} 点", None)], x=p.x0 + 128, y=p.y0 + H - 44)
    panels.append(p)

    p = Panel(1, 0, "F‑15 斜板偏离程序时的总压恢复", (8, 28, 4), (.6, 1, .1), "第三斜板角（度），马赫 0.4、迎角 16.4 度、流量 104%")
    p.line([(float(r["x"]), float(r["recovery"])) for r in pick("F-15C", "ramp")], HUE["F-15C"])
    for r in csv.DictReader(open(ROOT / "data/inlet_trials.csv", encoding="utf-8")):
        if "图 112" in r["figure"]: p.dot(float(r["ramp_deg"]), float(r["recovery"]), HUE["third"], 4.5)
    p.key([(HUE["F-15C"], "计算", False), (HUE["third"], "CR‑144866 图 112", None)], y=p.y0 + H - 28)
    panels.append(p)

    def factor(column, row, curve, title, x, label, y=(.4, 1, .2)):
        p = Panel(column, row, title, x, y, label)
        for plane in ("J-12", "F-15C"):
            got = pick(plane, curve)
            calm = [(float(r["x"]), float(r["factor"])) for r in got if r["stalls"] == "0"]
            p.line(calm, HUE[plane])
            broken = [(float(r["x"]), float(r["factor"])) for r in got if r["stalls"] == "1"]
            if broken:
                p.line([calm[-1]] + broken, HUE[plane], dash=True)
                p.dot(*calm[-1], HUE[plane], 5)
        p.key([(HUE["J-12"], "歼‑12", False), (HUE["F-15C"], "F‑15C", False), (SOFT, "喘振中的平均值", True)], y=p.y0 + H - 44)
        return p
    panels.append(factor(2, 0, "alpha", "推力系数随迎角", (-10, 40, 10), "迎角（度），马赫 0.6、9 km、全加力"))
    panels.append(factor(0, 1, "beta", "推力系数随侧滑", (0, 40, 10), "侧滑（度），马赫 0.6、9 km、全加力"))

    p = Panel(1, 1, "总压恢复随马赫数", (0, 2.5, .5), (.6, 1, .1), "马赫数，11 km")
    p.line([(float(r["x"]), float(r["recovery"])) for r in pick("J-12", "mach")], HUE["J-12"])
    p.line([(float(r["x"]), float(r["recovery"])) for r in pick("F-15C", "mach")], HUE["F-15C"])
    p.line([(float(r["x"]), float(r["recovery"])) for r in pick("F-15C", "stuck")], HUE["F-15C"], dash=True)
    p.key([(HUE["J-12"], "歼‑12，固定", False), (HUE["F-15C"], "F‑15C，斜板按程序", False), (HUE["F-15C"], "F‑15C，斜板停在马赫 1.2 的位置", True)], y=p.y0 + H - 44)
    panels.append(p)

    p = Panel(2, 1, "总压恢复随发动机转速（流量）", (50, 100, 10), (.94, 1, .02), "低压转速（%），马赫 0.9、9 km")
    for plane in ("J-12", "F-15C"): p.line([(float(r["x"]), float(r["recovery"])) for r in pick(plane, "speed")], HUE[plane])
    p.key([(HUE["J-12"], "歼‑12", False), (HUE["F-15C"], "F‑15C", False)], y=p.y0 + H - 28)
    panels.append(p)

    width, height = LEFT + 3 * W + 2 * GAP_X + 24, TOP + 2 * H + GAP_Y + 52
    svg = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}" width="{width}" height="{height}" font-family="Noto Sans CJK SC, PingFang SC, Microsoft YaHei, sans-serif">',
           '<title>进气道计算与公开数据的对照，以及各条件下的结果</title>', f'<rect width="{width}" height="{height}" fill="{PAPER}"/>',
           f'<text x="{LEFT}" y="34" fill="{INK}" font-size="17" font-weight="600">进气道总压恢复与推力系数</text>',
           f'<text x="{LEFT}" y="54" fill="{SOFT}" font-size="12">推力系数 1 是推力表在标准日、直流、程序斜板下的数值。由 tools/inlet_curves.py 生成。</text>']
    for p in panels: svg += p.out
    (ROOT / "docs/catalog-gaps-inlet.svg").write_text("\n".join(svg + ["</svg>", ""]), encoding="utf-8")

    maps = json.loads((ROOT / "data/thrust.json").read_text(encoding="utf-8"))
    print("| 机型 | 高度 | 马赫数 | 改前 | 迎角 0° | 10° | 20° | 30° |\n| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
    for plane, engine in (("J-12", "WP6B"), ("F-15C", "F100-PW-220")):
        card, cells = maps[engine], {}
        for r in pick(plane, "table"): cells.setdefault((float(r["altitude_m"]), float(r["mach"])), []).append(r)
        for (h, m), got in cells.items():
            before = card["thrust_n"] * mapped(card, m, h) / 1000
            print(f"| {NAME[plane]} | {h/1000:g} km | {m:g} | {before:.1f} | "
                  + " | ".join(f"{before*float(r['factor']):.1f}" + ("*" if r["stalls"] == "1" else "") for r in got) + " |")


main()
