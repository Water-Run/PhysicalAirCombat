# SPDX-License-Identifier: GPL-3.0-or-later
"""Assemble sequential listening tests from the simulation's own PCM output."""
from pathlib import Path
import argparse
import shutil
import wave

RATE = 48_000
OUT = Path(__file__).resolve().parents[1] / "docs/media/listen"
# Start each 1.90-second clip two seconds after the previous one, retaining
# the original attack, decay, relative level, phase and stereo channels.
SERIES = {
    "panels": ("contact-aluminium", "contact-steel", "contact-steel-same-gauge", "contact-offset"),
    "cabin": ("flash-closed", "flash-breached", "flash-open"),
    "wind": ("flash-upwind", "flash-still", "flash-downwind"),
    "rolling": ("wheel-unloaded", "wheel-roll", "wheel-slip"),
    "power": ("engine-core", "engine-windmill"),
    "wing": ("wing-held", "wing-vibration"),
    "fuel": ("mist-cold", "mist-burning"),
    "air": ("airflow", "airflow-gust", "rain"),
}


def pcm(file, frames):
    with wave.open(str(file), "rb") as sound:
        if sound.getparams()[:4] != (2, 2, RATE, frames) or sound.getcomptype() != "NONE":
            raise ValueError(f"Unexpected PCM format or duration: {file}")
        buf = sound.readframes(frames)
        if len(buf) != 4 * frames:
            raise ValueError(f"Truncated recording: {file}")
        return buf


def render(source, output):
    output.mkdir(parents=True, exist_ok=True)
    for key, names in SERIES.items():
        parts = [pcm(source / (n + ".wav"), RATE * 19 // 10) for n in names]
        samples = bytes(4 * RATE // 10).join(parts)
        dest = output / (key + ".wav")
        with wave.open(str(dest), "wb") as result:
            result.setparams((2, 2, RATE, 0, "NONE", "not compressed"))
            result.writeframes(samples)
        if pcm(dest, len(samples) // 4) != samples:
            raise ValueError(f"Unexpected PCM change: {dest}")
        print(f"{key}  " + "   ".join(f"{i*2}s {name}" for i, name in enumerate(names)))
    for stem, duration in (("contact-737", 9), ("contact-737-39m", 9), ("engine-cut", 3.5), ("thunder", 8 / 3)):
        filename = stem + ".wav"
        pcm(source / filename, round(RATE * duration))
        shutil.copyfile(source / filename, output / filename)
    for name, duration in (("sideline-737.wav", 9), ("fan-B737-800-sweep.wav", 8),
                           ("fan-A340-313-sweep.wav", 8)):
        sample = source / name
        if sample.is_file():
            pcm(sample, duration * RATE)
            shutil.copyfile(sample, output / name)
    shutil.copyfile(source / "acoustics.png", output / "acoustics.png")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="Output of acoustic_sources and acoustic_report.py")
    parser.add_argument("--output", type=Path, default=OUT)
    args = parser.parse_args()
    render(args.source, args.output)
