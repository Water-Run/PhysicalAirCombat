# SPDX-License-Identifier: GPL-3.0-or-later
"""Offline consistency check for the handbook's attributed aircraft photographs."""
from hashlib import sha256
import json
from pathlib import Path
import re
from urllib.parse import unquote

from check_docs import image_size
from fleet import PLAYERS

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / "native/reference_aircraft"
INDEX = ROOT / "native/aircraft_photos.gd"
NOTES = ROOT / "docs/aircraft-photographs.md"
COMPANIONS = {"B737-800", "F-5A", "J-12", "Trident-1E", "Tu-154", "A340-313","B-52H","Lightning-F6"}
COMMONS = "https://commons.wikimedia.org/wiki/"
FIELDS = ("path", "caption", "caption_en", "caption_tw", "credit", "title", "source", "license", "license_url")


def require(condition, why):
    if not condition:
        raise ValueError(why)


def unique_keys(pairs):
    values = {}
    for key, value in pairs:
        require(key not in values, f"Duplicate photo key {key}")
        values[key] = value
    return values


def check():
    # The GDScript constant deliberately uses JSON syntax. This test never
    # executes scripts, downloads images or needs an editor import cache.
    body = re.split(r"(?m)^const DATA\s*:=\s*", INDEX.read_text("utf8"))
    require(len(body) == 2, "Expected one DATA dictionary")
    records = json.loads(body[1], object_pairs_hook=unique_keys)
    expected = set(PLAYERS) | COMPANIONS
    require(set(records) == expected, f"Photo roster differs by {set(records) ^ expected}")
    files = {path.name for path in ASSETS.iterdir() if not path.name.startswith(".")}
    wanted = {model + ext for model in expected for ext in (".webp", ".webp.import")}
    require(files == wanted, f"Unexpected or missing photo files {files ^ wanted}")
    notes = NOTES.read_text("utf8").splitlines()
    hashes, uids, sources = set(), set(), set()
    for model, record in records.items():
        for key in FIELDS:
            require(isinstance(record.get(key), str) and record[key].strip(), f"{model} missing {key}")
        file = ASSETS / f"{model}.webp"
        path = f"res://reference_aircraft/{file.name}"
        require(record["path"] == path, f"{model} resource path")
        data = file.read_bytes()
        require(data[:4] == b"RIFF" and data[8:12] == b"WEBP" and
                int.from_bytes(data[4:8], "little") + 8 == len(data), f"{model} malformed WebP")
        width, height = image_size(file)
        require(width > height and height >= 720, f"{model} undersized or portrait image")
        digest = sha256(data).digest()
        require(digest not in hashes, f"{model} duplicate image")
        hashes.add(digest)
        meta = file.with_suffix(".webp.import").read_text("utf8")
        require('importer="texture"' in meta and f'source_file="{path}"' in meta,
                f"{model} stale Godot import")
        uid = re.search(r'(?m)^uid="(uid://[a-z0-9]+)"$', meta)
        require(uid and uid[1] not in uids, f"{model} invalid or duplicate import UID")
        uids.add(uid[1])

        source = record["source"]
        require(source.startswith(COMMONS + "File:") and source not in sources, f"{model} source")
        sources.add(source)
        title = unquote(source.split("File:", 1)[1]).replace("_", " ")
        require(title == record["title"], f"{model} title and source differ")
        if model == "J-7G" and "Sri Lanka" in title:
            require(record.get("related") is True and
                    all("F-7GS" in record[k] for k in ("caption", "caption_tw", "caption_en")),
                    "The Sri Lankan export variant needs a visible, translated distinction")
        name = record["license"]
        if name == "Public domain (US)":
            license_url = COMMONS + "Template:PD-USGov-Military-Air_Force"
        else:
            parts = re.fullmatch(r"CC (BY|BY-SA) ([234]\.0)", name)
            require(parts, f"{model} unrecognized permission {name}")
            license_url = f"https://creativecommons.org/licenses/{parts[1].lower()}/{parts[2]}/"
        require(record["license_url"] == license_url, f"{model} license version mismatch")
        rows = [line for line in notes if f"(../native/reference_aircraft/{file.name})" in line]
        require(len(rows) == 1, f"{model} needs one photograph in the credits")
        old = re.search(r"(\d+) × (\d+) → ", rows[0])
        require(old, f"{model} missing original dimensions")
        ow, oh = map(int, old.groups())
        require(record.get("resized") is (width != ow), f"{model} inconsistent resize flag")
        require(width <= ow and abs(height - oh * width / ow) <= .5, f"{model} crop or distortion")
        for value in (record["caption"], record["credit"], f"[{title}]({source})",
                      f"[{name}]({license_url})", f"→ {width} × {height}"):
            require(value in rows[0], f"{model} inconsistent credit or caption: {value}")
    related = [m for m, r in records.items() if r.get("related")]
    print(f"{len(hashes)} photographs, {len(uids)} imports, {len(sources)} credits, related variants {related}")


if __name__ == "__main__":
    check()
