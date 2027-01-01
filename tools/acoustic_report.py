# SPDX-License-Identifier: GPL-3.0-or-later
"""Plot native mixer test output at its measured level, without playing audio."""
import argparse
import csv
from functools import lru_cache
from pathlib import Path
import wave

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
RATE = 48000
INK, MUTED, RULE = "#132B42", "#53677D", "#D9E2EB"
BLUE, TEAL, ORANGE = "#1364B5", "#007D77", "#C24918"


@lru_cache(None)
def font(size):
    face = ImageFont.truetype(str(ROOT / "native/fonts/NotoSansSC.ttf"), size)
    face.set_variation_by_axes([620 if size >= 28 else 450])
    return face


def samples(filename):
    with wave.open(str(filename), "rb") as source:
        if source.getnchannels() != 2 or source.getframerate() != RATE or source.getsampwidth() != 2:
            raise ValueError(f"expected interleaved 48 kHz PCM16: {filename.name}")
        data = source.readframes(source.getnframes())
    return np.frombuffer(data, dtype="<i2").reshape(-1, 2).astype(float) / 32768


def measurements(signal):
    power = (abs(np.fft.rfft(signal, axis=0)) ** 2).sum(axis=1)
    hz = np.fft.rfftfreq(len(signal), 1 / RATE)
    peak = np.max(abs(signal))
    if not 0 <= peak < .904:
        raise ValueError("sample exceeds the linked limiter")
    return {"seconds": len(signal) / RATE, "peak": peak,
            "rms": np.sqrt((signal ** 2).mean()),
            "rms_left": np.sqrt((signal[:, 0] ** 2).mean()),
            "rms_right": np.sqrt((signal[:, 1] ** 2).mean()),
            "below_125hz_fraction": power[hz < 125].sum() / max(1e-12, power.sum()),
            "500_2000hz_fraction": power[(hz >= 500) & (hz < 2000)].sum() / max(1e-12, power.sum()),
            "above_4khz_fraction": power[hz >= 4000].sum() / max(1e-12, power.sum()),
            "tail_250ms_rms": np.sqrt((signal[-RATE // 4:] ** 2).mean())}


def compare(before, after):
    """Only compare equal source histories. Voice counts may change."""
    fields = ("seconds", "tas_mps", "dynamic_pa", "sliding_mps", "sliding_w",
              "normal_w", "fragment_slide_w", "fragment_impacts", "thermal_w")

    def history(path):
        with path.open(encoding="utf8") as stream:
            return [tuple(float(row[key]) for key in fields) for row in csv.DictReader(stream)]

    rows = []
    for case in ("contact-737", "contact-737-39m"):
        a, b = [history(path / (case + "-state.csv")) for path in (before, after)]
        if len(a) != len(b) or not a or a[-1][0] < 9:
            raise ValueError(f"{case} needs two complete 9-second trials")
        for old, new in zip(a, b):
            for key, x, y in zip(fields, old, new):
                if x != y:
                    raise ValueError(f"{case} at {new[0]} s differs in {key}: {x} vs {y}")
        for label, folder in (("before", before), ("after", after)):
            audio = samples(folder / (case + ".wav"))
            if len(audio) != 9 * RATE:
                raise ValueError(f"unexpected duration for {case}")
            for start, end in ((0, 9), (1, 2.2), (2.2, 4), (4, 9)):
                part = audio[round(start * RATE):round(end * RATE)]
                rows.append({"case": case, "mix": label, "start": start, "end": end, **measurements(part)})
        print(f"{case}: matched {len(a)} samples of {len(fields)} physics fields")
    with (after / "comparison.csv").open("w", encoding="utf8", newline="") as out:
        writer = csv.DictWriter(out, list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)


def draw_report(folder):
    with (folder / "contact-737-state.csv").open(encoding="utf8") as file:
        physics = list(csv.DictReader(file))
    if not physics or float(physics[-1]["seconds"]) < 9:
        raise ValueError("run acoustic_sources with an output directory for the long trial")
    canvas = Image.new("RGB", (1760, 1250), "#F4F7FA")
    pen = ImageDraw.Draw(canvas)

    def text(x, y, value, size=22, color=INK, anchor="lt"):
        pen.text((x, y), value, font=font(size), fill=color, anchor=anchor)

    def line(x1, y1, x2, y2, color=RULE):
        pen.line((x1, y1, x2, y2), fill=color, width=1)

    def label(x, y, title, color):
        pen.rectangle((x, y + 4, x + 22, y + 19), fill=color)
        text(x + 32, y, title, 20, color)

    def curve(xs, ys, color, width=3):
        pen.line(list(zip(xs.tolist(), ys.tolist())), fill=color, width=width)

    pen.rectangle((0, 0, 1760, 123), fill=INK)
    text(56, 30, "物理声场核对", 48, "#FFFFFF")
    text(1704, 48, "原生混音输出    /    48 kHz 双声道    /    无二次增益", 25, "#DAE8F4", "rt")
    text(56, 157, "737-800    触地与滑动", 34)
    last = physics[-1]
    hits = int(last["fragment_impacts"]) - int(physics[180]["fragment_impacts"])
    text(1704, 166, f"第 3 至 9 秒，残件重新接触 {hits} 次    ·    末帧真空速 {float(last['tas_mps']):.1f} m/s", 23, MUTED, "rt")
    sound = samples(folder / "contact-737.wav")[-9 * RATE:]
    left, right, middle = 150, 1680, 356
    pen.rectangle((left, 230, right, 482), fill="#FFFFFF")
    for level in (-1., -.5, 0., .5, 1.):
        y = middle - level * 126
        line(left, y, right, y)
        text(left - 15, y, f"{level:.1f}", 19, MUTED, "rm")
    for second in range(10):
        x = left + (right - left) * second / 9
        line(x, 230, x, 625)
        text(x, 639, str(second), 20, MUTED, "mt")
    for x, segment in enumerate(np.array_split(sound, right - left)):
        line(x + left, middle - segment.max() * 126, x + left, middle - segment.min() * 126, BLUE)
    for row in physics:
        if int(row["fragment_impacts"]) <= 0:
            continue
        x = left + (right - left) * float(row["seconds"]) / 9
        # One mark per new impulse, not one per displayed frame.
        index = round(float(row["seconds"]) * 60)
        if int(row["fragment_impacts"]) > int(physics[index - 1]["fragment_impacts"]):
            line(x, 481, x, 497, ORANGE)
    xs = np.linspace(left, right, len(physics))
    slip = np.array([float(row["sliding_mps"]) for row in physics])
    curve(xs, 621 - np.minimum(slip, 160.) * .59, TEAL)
    text(left - 15, 526, "160", 18, TEAL, "rm")
    text(left - 15, 621, "0", 18, TEAL, "rm")
    line(left, 625, right, 625)
    label(left, 682, "左右声道振幅范围", BLUE)
    label(left + 330, 682, "残件接触", ORANGE)
    label(left + 555, 682, "接触面滑动速度（m/s）", TEAL)
    text(right, 680, "物理时间（秒）", 20, MUTED, "rt")
    line(56, 741, 1704, 741)
    text(56, 775, "等尺寸、等质量    板件敲击", 30)
    text(918, 775, "同一压力波    座舱传递", 30)
    label(126, 840, "铝质", BLUE)
    label(259, 840, "钢质", ORANGE)
    label(987, 840, "打开", ORANGE)
    label(1128, 840, "破口", TEAL)
    label(1269, 840, "关闭", BLUE)
    for x in [126, 988]:
        pen.rectangle((x, 884, x + 682, 1104), fill="white")
        for k in range(5):
            line(x, 884 + 55 * k, x + 682, 884 + 55 * k)
    for n, suffix in enumerate(["aluminium", "steel"]):
        signal = samples(folder / f"contact-{suffix}.wav")
        start = np.flatnonzero(abs(signal).max(axis=1) > 1e-4)[0]
        signal = signal[start:start + RATE // 2]
        response = abs(np.fft.rfft(signal, axis=0)).mean(axis=1) / len(signal)
        decibels = np.clip(20 * np.log10(np.maximum(response, 1.e-8)), -95, -15)
        curve(np.linspace(126, 808, 751), 884 - 2.75 * (decibels[:751] + 15), [BLUE, ORANGE][n], 2)
    for n in range(5):
        text(111, 884 + 55*n, str(-15 - 20*n), 18, MUTED, "rm")
        text(970, 884 + 55*n, f"{.4-.2*n:.1f}", 18, MUTED, "rm")
    for n in range(4):
        text(126 + 682 * n / 3, 1121, str(n*500), 18, MUTED, "mt")
        text(988 + 682 * n / 3, 1121, str(540 + n*50), 18, MUTED, "mt")
    for suffix, color in [("open", ORANGE), ("breached", TEAL), ("closed", BLUE)]:
        signal = samples(folder / f"flash-{suffix}.wav")[25920:33120, 0]
        curve(np.linspace(988, 1670, len(signal)), 994 - 275 * np.clip(signal, -.4, .4), color, 2)
    text(126, 1176, "频率（Hz）    /    数字相对幅度（dB）", 20, MUTED)
    text(988, 1176, "时间（ms）    /    左声道振幅", 20, MUTED)
    canvas.save(folder / "acoustics.png")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path, nargs="?", default=ROOT / "local/acoustic-review")
    parser.add_argument("--before", type=Path, help="check matching physics and compare both 737 trials")
    args = parser.parse_args()
    folder = args.folder
    if args.before:
        compare(args.before, folder)
    values = {f.stem: measurements(samples(f)) for f in sorted(folder.glob("*.wav"))}
    if not values:
        raise ValueError("render the acoustic fixtures first")
    with (folder / "acoustics.csv").open("w", encoding="utf8", newline="") as out:
        rows = csv.DictWriter(out, ["clip", *next(iter(values.values()))])
        rows.writeheader()
        for name, result in values.items():
            rows.writerow({"clip": name, **result})
    draw_report(folder)
    print(f"{len(values)} stereo clips verified")


if __name__ == "__main__":
    main()
