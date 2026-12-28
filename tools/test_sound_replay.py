# SPDX-License-Identifier: GPL-3.0-or-later
"""Record anonymous ACRs, restore them and compare the native mix sample for sample."""
from argparse import ArgumentParser
from pathlib import Path
import os
import subprocess
import tempfile
import wave

ROOT = Path(__file__).resolve().parents[1]
FLAGS = getattr(subprocess, "CREATE_NO_WINDOW", 0) | getattr(subprocess, "BELOW_NORMAL_PRIORITY_CLASS", 0)


def run(cmd, profile):
    env = dict(os.environ, HOME=profile, APPDATA=profile, LOCALAPPDATA=profile, XDG_DATA_HOME=profile,
               XDG_CACHE_HOME=profile, XDG_CONFIG_HOME=profile, PAC_SOUND_TEST="isolated", JSBSIM_DEBUG="0")
    p = subprocess.run(cmd, cwd=ROOT, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                       text=True, encoding="utf8", errors="replace", timeout=240, creationflags=FLAGS)
    print(p.stdout.rstrip(), flush=True)
    if p.returncode or "ERROR:" in p.stdout or "leaked at exit" in p.stdout:
        raise RuntimeError("Acoustic replay stage failed")


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("godot")
    parser.add_argument("renderer", type=Path, help="acoustic_sources executable")
    parser.add_argument("--output", type=Path, default=ROOT / "local/acoustic-review")
    args = parser.parse_args()
    cases = [("MiG-29A", False), ("B737-800", False), ("B737-800", True), ("F-15C", False)]
    with tempfile.TemporaryDirectory(prefix="pac-clock-") as profile:
        run([args.godot, "--headless", "--audio-driver", "Dummy", "--disable-crash-handler",
             "--path", str(ROOT / "native"), "-s", "res://tests/sound_clock.gd"], profile)
    for model, high in cases:
        destination = args.output / "height39" if high else args.output
        extra = ["--height39"] if high else []
        with tempfile.TemporaryDirectory(prefix="pac-sound-") as profile:
            run([args.godot, "--headless", "--audio-driver", "Dummy", "--disable-crash-handler", "--path", str(ROOT / "native"),
                 "-s", "res://tests/audio_tape.gd", "--", model, *extra], profile)
            live, = Path(profile).rglob("acoustic-fixture/live.txt")
            run([str(args.renderer.resolve()), str(ROOT), str(destination.resolve()),
                 str(live), str(live.with_name("replay.txt"))], profile)
            with wave.open(str(destination / f"archive-{model}.wav"), "rb") as f:
                assert f.getnchannels() == 2 and f.getframerate() == 48000 and f.getsampwidth() == 2
                assert f.getnframes() == 115200


if __name__ == "__main__":
    main()
