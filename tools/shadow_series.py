# SPDX-License-Identifier: GPL-3.0-or-later
"""Measure transient brightness in paired 24-frame land.gd captures."""
from pathlib import Path
import argparse

import numpy as np
from PIL import Image


def sequence(folder, moving):
    frames = []
    for i in range(24):
        with Image.open(folder / f"{i:03}.png") as image:
            if image.size != (1000, 564):
                raise ValueError(f"{folder} frame {i} has size {image.size}")
            rgb = np.asarray(image.convert("RGB"), dtype=np.float32)
        frame = rgb.mean(axis=2)
        # Trim sky, or compensate the nominal two-pixel ground translation.
        # Parallax, altitude and the lighting model still affect the result.
        frames.append(frame[:, 48-2*i:998-2*i] if moving else frame[60:])
    return np.stack(frames)


def measure(plane):
    residual = abs(plane[1:-1] - .5 * (plane[2:] + plane[:-2]))
    return (float(residual.mean()), float(100 * (residual > 12).mean()),
            float(residual.mean(axis=(1, 2)).max()))


def report(root, tag):
    for view in ("drift", "flight"):
        off, on = [sequence(root / f"{tag}-{view}-{key}", view == "flight")
                   for key in ("off", "on")]
        difference = off - on
        strength = float(abs(difference).mean())
        print(f"{tag} {view} mean absolute on/off difference {strength:.4f}")
        if strength <= .01:
            raise ValueError("no usable shadow contrast in paired renders")
        for layer, plane in (("off", off), ("on", on), ("difference", difference)):
            average, transient, peak = measure(plane)
            print(f"  {layer:<10} mean {average:.4f}  over 12 {transient:.4f}%  worst mean {peak:.4f}")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("tag", nargs="+")
    cli.add_argument("--root", type=Path, default=Path("build/pictures"))
    args = cli.parse_args()
    for identifier in args.tag:
        report(args.root, identifier)
