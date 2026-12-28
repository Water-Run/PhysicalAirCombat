# SPDX-License-Identifier: GPL-3.0-or-later
"""Encode only original, consecutive simulator frames with their recorded cadence."""
import argparse
import json
from pathlib import Path
import subprocess


def process(folder, camera, start, end, step, rate, width, output, ffmpeg, crop, indexed, pair):
    records = {}
    for row in (folder / "shots.jsonl").read_text(encoding="utf8").splitlines():
        record = json.loads(row)
        key = record["label"]
        if key in records:
            raise ValueError(f"Duplicate frame {key}")
        records[key] = record
    if end <= start or min(width, rate, step) <= 0 or (end - start) % step:
        raise ValueError("Specify a positive, uniform step and an inclusive interval")
    names = [f"{i:05}-{camera:02}" for i in range(start, end + 1, step)]
    first = records[names[0]]
    for name in names:
        current = records[name]
        if current["tick"] != int(name.split("-")[0]) or any(
                first[k] != current[k] for k in ("id", "camera", "width", "hz")):
            raise ValueError(f"Discontinuity at {name}")
        if not (folder / (name + ".png")).is_file():
            raise FileNotFoundError(name)
    transform = (f"crop={crop}," if crop else "") + f"scale={width}:-2:flags=lanczos"
    sources = [folder]
    if pair is not None:
        sources.append(pair)
        companion = {r["label"]: r for r in map(json.loads, (pair / "shots.jsonl").read_text(encoding="utf8").splitlines())}
        for name in names:
            if not (pair / (name + ".png")).is_file() or any(
                    companion[name][k] != records[name][k] for k in ("id", "tick", "hz", "camera", "width")):
                raise ValueError(f"Mismatched comparison at {name}")
        # Interleave before tiling. Browsers may otherwise start two animations
        # at different times when one of the responses is served from cache.
        transform += ",tile=1x2:nb_frames=2:padding=2:color=0x101820"
    args = [ffmpeg, "-v", "error", "-y", "-threads", "2", "-filter_threads", "2",
            "-framerate", str(rate * len(sources)), "-f", "image2pipe", "-vcodec", "png", "-i", "pipe:0", "-an"]
    if output.suffix == ".png":
        if indexed:
            transform += (",split[a][b];[a]palettegen=reserve_transparent=0[pal];"
                          "[b][pal]paletteuse=dither=bayer:bayer_scale=4")
        args += ["-vf", transform, "-c:v", "apng", "-pix_fmt", "pal8" if indexed else "rgb24",
                 "-plays", "0", "-final_delay", "4/5", "-f", "apng"]
    elif output.suffix == ".webp":
        args += ["-vf", transform + ",tpad=stop_mode=clone:stop_duration=0.8",
                 "-pix_fmt", "yuv420p", "-c:v", "libwebp_anim", "-quality", "84",
                 "-compression_level", "4", "-loop", "0"]
    else:
        raise ValueError("Expected .png (APNG) or .webp")
    output.parent.mkdir(parents=True, exist_ok=True)
    with subprocess.Popen([*args, str(output)], stdin=subprocess.PIPE,
                          creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0)) as run:
        for name in names:
            for source in sources:
                run.stdin.write((source / (name + ".png")).read_bytes())
        run.stdin.close()
        if run.wait():
            raise RuntimeError(f"Encoder exited with {run.returncode}")
    print(f"{output} | {len(names)} samples | {rate * step / first['hz']:.3g}x | "
          f"{output.stat().st_size / 1048576:.2f} MiB")


if __name__ == "__main__":
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("folder", type=Path)
    args.add_argument("camera", type=int)
    args.add_argument("start", type=int)
    args.add_argument("end", type=int)
    args.add_argument("step", type=int)
    args.add_argument("rate", type=int, help="Output frames per second")
    args.add_argument("width", type=int)
    args.add_argument("output", type=Path)
    args.add_argument("--ffmpeg", default="ffmpeg")
    args.add_argument("--crop", help="Fixed source crop, in width:height:left:top order")
    args.add_argument("--pair", type=Path, help="Align two recordings in one image with a common clock")
    args.add_argument("--indexed", action="store_true", help="Use one shared palette throughout the APNG")
    process(**vars(args.parse_args()))
