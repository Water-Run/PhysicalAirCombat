# SPDX-License-Identifier: GPL-3.0-or-later
"""Check local links, chapter navigation and media in the flight guide, offline."""
from functools import lru_cache
from pathlib import Path
import os
import re
import sys
from urllib.parse import unquote, urlsplit
import wave

ROOT = Path(__file__).resolve().parents[1]
GUIDE = ROOT / "docs"
LINK = re.compile(r'(!?)\[[^\]\n]*\]\(([^)\s]+)(?:\s+"[^"]*")?\)')
FENCE = re.compile(r"(?ms)^\s*```[^\n]*\n.*?^```\s*$")
CAPTION = re.compile(r"(?:<br>|\n\n)\*图 ([1-9]\d*)　[^\s|][^|\n]*?\*(?= *\||\n|$)")
ERRORS = []


def fail(file, reason):
    ERRORS.append(f"{file.relative_to(ROOT)}: {reason}")


@lru_cache(None)
def headings(path):
    titles = re.findall(r"(?m)^#+\s+(.+)$", path.read_text(encoding="utf8"))
    return {re.sub(r"[^\w -]", "", title.lower()).replace(" ", "-") for title in titles}


@lru_cache(None)
def exact_file(path):
    if not path.is_relative_to(ROOT):
        return False
    if path == ROOT:
        return True
    return path.exists() and path.name in os.listdir(path.parent) and exact_file(path.parent)


def image_size(file):
    with file.open("rb") as handle:
        b = handle.read(32)
    if b.startswith(b"\x89PNG\r\n\x1a\n") and b[12:16] == b"IHDR":
        return int.from_bytes(b[16:20], "big"), int.from_bytes(b[20:24], "big")
    if b[:4] == b"RIFF" and b[8:12] == b"WEBP":
        if b[12:16] == b"VP8X":
            return tuple(int.from_bytes(b[k:k+3], "little")+1 for k in (24, 27))
        if b[12:16] == b"VP8 " and b[23:26] == b"\x9d\x01\x2a":
            return tuple(int.from_bytes(b[k:k+2], "little") & 16383 for k in (26, 28))
        if b[12:16] == b"VP8L" and b[20] == 47:
            n = int.from_bytes(b[21:25], "little")
            return (n & 16383)+1, ((n >> 14) & 16383)+1
    raise ValueError(f"Unknown image format: {file.name}")


def motion_size(media):
    """Read frame tables without an image library, even on a console build."""
    data = media.read_bytes()
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        pos, frames, count = 8, 0, 0
        while pos + 12 <= len(data):
            size = int.from_bytes(data[pos:pos+4], "big")
            key = data[pos+4:pos+8]
            if key == b"acTL":
                count = int.from_bytes(data[pos+8:pos+12], "big")
            elif key == b"fcTL":
                frames += 1
            elif key == b"IEND":
                return frames if frames == count else 0
            pos += 12 + size
    elif data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        pos, frames = 12, 0
        while pos + 8 <= len(data):
            if data[pos:pos+4] == b"ANMF":
                frames += 1
            size = int.from_bytes(data[pos+4:pos+8], "little")
            pos += 8 + size + size % 2
        return frames if pos == len(data) else 0
    return 0


def main():
    files = [ROOT / "README.md", *sorted(GUIDE.rglob("*.md"))]
    chapters = set((GUIDE / "simulation").glob("*.md"))
    linked = {p: set() for p in files}
    images, sounds = set(), set()
    for file in files:
        doc = FENCE.sub("", file.read_text(encoding="utf8"))
        number = 0
        for link in LINK.finditer(doc):
            image, uri = link.groups()
            if image:
                number += 1
                caption = CAPTION.match(doc, link.end())
                if not caption or int(caption[1]) != number:
                    fail(file, f"Expected caption {number} after {uri}")
            parts = urlsplit(uri.strip("<>"))
            if parts.scheme in ("https", "http", "mailto"):
                continue
            if parts.scheme or parts.netloc or uri.startswith("/") or "\\" in uri:
                fail(file, f"Non-portable path {uri}")
                continue
            path = unquote(parts.path)
            # abspath folds '..' without following junctions or correcting case.
            dest = Path(os.path.abspath(file.parent / path)) if path else file
            if not exact_file(dest):
                fail(file, f"Unresolved or wrong case {uri}")
                continue
            linked[file].add(dest)
            if dest.suffix == ".md" and parts.fragment and unquote(parts.fragment) not in headings(dest):
                fail(file, f"Missing heading {uri}")
            if image:
                images.add(dest)
            if dest.suffix == ".wav":
                sounds.add(dest)
    for chapter in chapters:
        if not linked[chapter] & images or GUIDE / "README.md" not in linked[chapter]:
            fail(chapter, "Missing figure or directory link")
        for entry in (ROOT / "README.md", GUIDE / "README.md"):
            if chapter not in linked[entry]:
                fail(entry, f"Missing {chapter.name}")
    for folder in ("flight", "listen"):
        for media in (GUIDE / "media" / folder).iterdir():
            if media not in images | sounds:
                fail(media, "No reference in the guide")
            elif media in images:
                if min(image_size(media)) < 360:
                    fail(media, "Figure too small")
            else:
                with wave.open(str(media), "rb") as sound:
                    if (sound.getparams()[:3] != (2, 2, 48000) or not sound.getnframes()
                            or len(sound.readframes(sound.getnframes())) != 4 * sound.getnframes()):
                        fail(media, "Expected intact 48 kHz stereo PCM16")
    for media in (GUIDE / "media/motion").iterdir():
        if media not in images:
            fail(media, "Animation not embedded")
        elif motion_size(media) < 2:
            fail(media, "Animation has no valid frame table")
    for media in sorted((GUIDE / "media/trials30").glob("*.webp")):
        if media not in images:
            fail(media, "Unlinked flight recording")
        elif motion_size(media)<2 or min(image_size(media))<360:
            fail(media, "Unusable trial animation")
    for error in ERRORS:
        print(error, file=sys.stderr)
    print(f"{len(files)} documents, {len(chapters)} chapters, {sum(map(len, linked.values()))} local targets, "
          f"{len(images)} figures, {len(sounds)} WAVs, {len(ERRORS)} errors")
    return int(bool(ERRORS))


if __name__ == "__main__":
    sys.exit(main())
