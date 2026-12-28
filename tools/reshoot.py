# SPDX-License-Identifier: GPL-3.0-or-later
"""List the exact shots touched by a model change, or render them for review."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import subprocess

from flight_album import ROOT, SCENES, build, load


def select(args):
    for book in sorted(SCENES.glob("*.json")):
        for key, setup in load(book).items():
            ref = setup["capture"]
            if args.id and key not in args.id:
                continue
            if args.model and args.model not in ref["aircraft"]:
                continue
            if args.field and args.field != ref["field"]:
                continue
            if args.subject and setup["gallery"]["subject"] != args.subject:
                continue
            yield book, key, setup


def measured(folder, key, setup):
    lines = (folder / "shots.jsonl").read_text(encoding="utf8").splitlines()
    if len(lines) != 1:
        raise ValueError(f"{key}: expected one selected frame")
    frame = json.loads(lines[0])
    ref = setup["capture"]
    if (frame["tick"] != setup["ticks"][0] or frame["hz"] != setup["start"]["physicsHz"]
            or frame["width"] != ref["width"] or frame["id"] != setup["start"]["aircraft"]
            or frame["field"] != ref["field"] or frame["camera"] != setup["cameras"][0]):
        raise ValueError(f"{key}: the scene or lens changed")
    if {s["id"] for s in frame["subjects"]} != set(ref["aircraft"]):
        raise ValueError(f"{key}: the participating aircraft changed")
    if ref.get("lightning") and not frame.get("lightning"):
        raise ValueError(f"{key}: no discharge visible in the new simulation")
    if "storePosition" in ref and "storePosition" not in frame:
        raise ValueError(f"{key}: expected the departing store in this frame")
    return frame


def render(args, book, key, setup):
    ref = setup["capture"]
    folder = ROOT / "build/captures/reshoot" / key
    cmd = [args.godot, "--path", str(ROOT / "native"), "--audio-driver", "Dummy", "--no-focus",
           "-s", "res://tests/flight_stills.gd", "--", str(book), key, "reshoot",
           str(ref["width"]), str(ref["quality"]), str(ref["settle"])]
    subprocess.run(cmd, cwd=ROOT, check=True)
    frame = measured(folder, key, setup)
    source = folder / f"{setup['ticks'][0]:05}-00.png"
    output = folder / (key + ".webp")
    subprocess.run([args.ffmpeg, "-v", "error", "-y", "-i", str(source), "-frames:v", "1",
                    "-pix_fmt", "yuv420p", "-c:v", "libwebp", "-compression_level", "5",
                    "-quality", "92", str(output)], check=True)
    # Only the review directory is touched. Keep the current image and
    # measured metadata together until the replacement has been examined.
    print(f"  previous position {ref['position']}   reshoot {frame['position']}")
    print(f"  {output}   {sha256(output.read_bytes()).hexdigest()}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", help="Airframe ID of any participant, including a wingman")
    parser.add_argument("--field", help="Airport ID")
    parser.add_argument("--subject", help="Primary subject, e.g. store:5 or map:fuzhou")
    parser.add_argument("--id", action="append", help="Single shot key, can be repeated")
    parser.add_argument("--render", action="store_true", help="Render using Godot, default is to list")
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--ffmpeg", default="ffmpeg")
    args = parser.parse_args()
    build()
    shots = list(select(args))
    if not shots:
        parser.error("No matching shots")
    print(f"{len(shots)} matched")
    for book, key, setup in shots:
        ref = setup["capture"]
        print(f"{key:26} {ref['field']}  {setup['start']['hour']:5.2f} h   "
              f"{setup['ticks'][0]:5} / {setup['start']['physicsHz']} Hz   {setup['gallery']['caption']}")
        if args.render:
            render(args, book, key, setup)


if __name__ == "__main__":
    main()
