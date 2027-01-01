# SPDX-License-Identifier: GPL-3.0-or-later
"""Join the pictures of native/tests/ditching_clip.gd into one animated WebP.

  python tools/clip.py FOLDER OUT.webp "B737-800" "水上迫降"

Every frame carries the readings of its own physics step below the picture.
"""
import csv, sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
BAR = 78
INK, DIM, BLUE, AMBER = (244, 247, 250), (150, 163, 178), (108, 190, 255), (255, 178, 86)


def font(size, weight=400):
    face = ImageFont.truetype(str(ROOT/"native/fonts/NotoSansSC.ttf"), size)
    face.set_variation_by_axes([weight])
    return face


def compose(folder, out, title, subtitle, ms=67, quality=72):
    small, large = font(13), font(19, 600)
    rows = list(csv.DictReader((folder/"readings.csv").open(encoding="utf-8")))
    frames = []
    for k, row in enumerate(rows):
        shot = Image.open(folder/f"{int(row['frame']):04d}.png").convert("RGB")
        w, h = shot.size
        image = Image.new("RGB", (w, h+BAR), (18, 30, 44))
        image.paste(shot, (0, 0))
        draw = ImageDraw.Draw(image)
        draw.rectangle((18, h+18, 21, h+58), fill=BLUE)
        draw.text((34, h+14), title, INK, large)
        draw.text((34, h+42), subtitle, DIM, small)
        cells = (("时间", f"{float(row['seconds']):.2f} s", BLUE), ("速度", f"{float(row['tas_mps']):.1f} m/s", INK),
                 ("俯仰", f"{float(row['pitch_deg']):+.1f}°", INK), ("峰值水压", f"{float(row['peak_pa'])/1e3:.0f} kPa", AMBER),
                 ("进水", f"{float(row['flooded_l']):,.0f} L", INK))
        step = (w-176)//len(cells)
        for n, (name, value, colour) in enumerate(cells):
            x = 176+n*step
            draw.line((x-14, h+16, x-14, h+60), fill=(52, 68, 86))
            draw.text((x, h+14), name, DIM, small)
            draw.text((x, h+36), value, colour, large)
        draw.rectangle((0, h+BAR-3, int(w*(k+1)/len(rows)), h+BAR), fill=BLUE)
        frames.append(image)
    frames[0].save(out, save_all=True, append_images=frames[1:], duration=[ms]*(len(frames)-1)+[1500], loop=0, quality=quality, method=6)
    print(out, len(frames), "frames", Path(out).stat().st_size//1024, "KiB")


if __name__ == "__main__":
    compose(Path(sys.argv[1]), sys.argv[2], sys.argv[3], sys.argv[4])
