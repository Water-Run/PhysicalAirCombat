# SPDX-License-Identifier: GPL-3.0-or-later
"""Turn the project's own aircraft and landscape files into component packages.

  local/py/bin/python tools/component_pack.py aircraft/F-20 landscape/strait
  local/py/bin/python tools/component_pack.py --aircraft --folder
  local/py/bin/python tools/component_pack.py --check out/components/F-20-1.zip

A package is a zip, several zips that are each complete on their own, or a
plain folder. The release record beside it lists the packed sizes and
digests that a zip cannot state about itself. See docs/modules.md.
"""
from concurrent.futures import ProcessPoolExecutor
from hashlib import sha256
from pathlib import Path
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED, ZIP_STORED
import argparse
import json
import re
import shutil
import sys

ROOT = Path(__file__).resolve().parents[1]
KNOWN = ROOT/"native/components/known"
BAKED = ROOT/"native/generated"
DATA = ROOT/"data"
PACKED = {".webp", ".jpg", ".png", ".scn", ".res"}
SKIPPED = {".log", ".tmp", ".pyc"}
# GitHub refuses release files of 2 GiB. Godot's zip reader uses 32-bit
# offsets on some platforms, which gives the same ceiling.
LIMIT = 1500*1000*1000
STAMP = (2026, 1, 1, 0, 0, 0)

AIRCRAFT_NOTICE = """{name}  /  {id}  /  {version}

Aircraft component for PhysicalAirCombat. The meshes, textures and planform
were made for this project and are distributed under the GNU General Public
License, version 3 or later. The full text is in LICENSE.txt.
Source and tools   https://github.com/Water-Run/PhysicalAirCombat
Reference photographs and their authors are listed in docs/aircraft-photographs.md
of the source tree. They are not part of this package.
"""


def version():
    return (ROOT/"VERSION").read_text("utf8").strip()


def catalogue(key):
    path = KNOWN/(key+".json")
    if not path.is_file():
        raise SystemExit(f"Unknown component {key}")
    return json.loads(path.read_text("utf8"))


def landscape_files(entry):
    """Everything below the listed folders, without districts no index names."""
    pages = entry.get("pages", {})
    keys = {row[pages["key"]] for row in json.loads((DATA/pages["index"]).read_text("utf8"))} if pages else set()
    suffixes = set(pages.get("suffixes", []))
    names = {row["path"] for row in entry["files"]}
    for folder in entry["folders"]:
        for path in (DATA/folder).rglob("*"):
            name = path.relative_to(DATA).as_posix()
            if not path.is_file() or path.name.startswith(".") or path.suffix.lower() in SKIPPED:
                continue
            if folder == pages.get("folder") and path.suffix in suffixes and path.stem not in keys:
                continue
            names.add(name)
    return {name: DATA/name for name in sorted(names)}


def collect(key):
    """Manifest without digests, and where each listed file is now."""
    entry = catalogue(key)
    texts = {}
    if entry["kind"] == "landscape":
        files = landscape_files(entry)
        licenses = [name for name in files if Path(name).name.startswith("NOTICE")]
    else:
        files = {}
        for row in entry["files"]:
            source = BAKED/row["path"]
            if row.get("development"):
                continue
            if source.is_file():
                files[row["path"]] = source
            elif not row.get("optional"):
                raise SystemExit(f"{key} is not baked yet, missing {source}")
        roles = entry["roles"]
        if roles.get("cockpit") not in files:
            roles.pop("cockpit", None)
        if "liveries" in roles:
            roles["liveries"] = {k: v for k, v in roles["liveries"].items() if v in files}
        texts["NOTICE.txt"] = AIRCRAFT_NOTICE.format(name=entry["name"]["en"], id=entry["id"], version=entry["version"]).encode("utf8")
        texts["LICENSE.txt"] = (ROOT/"LICENSE").read_bytes()
        licenses = ["NOTICE.txt", "LICENSE.txt"]
    missing = [name for name, path in files.items() if not path.is_file()]
    if missing:
        raise SystemExit(f"{key} is incomplete, missing {missing[:4]}")
    manifest = {k: entry[k] for k in ("format", "kind", "id", "name", "about", "version", "core", "seat", "requires", "roles") if k in entry}
    manifest["licenses"] = licenses
    return manifest, files, texts


def digest(item):
    name, path = item
    value = sha256()
    size = 0
    with open(path, "rb") as stream:
        while block := stream.read(4194304):
            value.update(block)
            size += len(block)
    return {"path": name, "bytes": size, "sha256": value.hexdigest()}


def group_of(name):
    """Neighbouring map pages stay together, so an edit touches one volume."""
    match = re.match(r"city/([a-z]+)\d", name)
    return match.group(1) if match else ""


def divide(rows, limit):
    """Split by expanded size, which the packed size does not exceed by much."""
    volumes = [[]]
    held = 0
    for row in sorted(rows, key=lambda r: (group_of(r["path"]), r["path"])):
        if volumes[-1] and held+row["bytes"] > limit:
            volumes.append([])
            held = 0
        volumes[-1].append(row)
        held += row["bytes"]
    return volumes


def write_volume(job):
    target, manifest_text, rows, files, texts = job
    draft = target.with_suffix(".part")
    with ZipFile(draft, "w", allowZip64=False) as archive:
        def put(name, data, stored):
            entry = ZipInfo(name, STAMP)
            entry.compress_type = ZIP_STORED if stored else ZIP_DEFLATED
            entry.external_attr = 0o644 << 16
            archive.writestr(entry, data, compresslevel=None if stored else 6)
        put("component.json", manifest_text, False)
        for row in rows:
            data = texts[row["path"]] if row["path"] in texts else files[row["path"]].read_bytes()
            if sha256(data).hexdigest() != row["sha256"]:
                raise RuntimeError(f"{row['path']} changed while packing")
            put(row["path"], data, Path(row["path"]).suffix.lower() in PACKED)
    draft.replace(target)
    return {"name": target.name, **{k: v for k, v in digest((target.name, target)).items() if k != "path"}}


def pack(key, out, limit=LIMIT, folder=False, label=None, workers=3):
    manifest, files, texts = collect(key)
    if label:
        manifest["version"] = label
    with ProcessPoolExecutor(workers) as pool:
        rows = list(pool.map(digest, files.items(), chunksize=64))
        rows += [{"path": n, "bytes": len(t), "sha256": sha256(t).hexdigest()} for n, t in texts.items()]
        manifest["bytes"] = sum(row["bytes"] for row in rows)
        manifest["files"] = rows
        stem = f"{manifest['id']}-{manifest['version']}"
        out.mkdir(parents=True, exist_ok=True)
        if folder:
            target = out/stem
            if target.exists():
                raise SystemExit(f"{target} already exists, move it away first")
            for row in rows:
                dest = target/row["path"]
                dest.parent.mkdir(parents=True, exist_ok=True)
                if row["path"] in texts:
                    dest.write_bytes(texts[row["path"]])
                else:
                    shutil.copyfile(files[row["path"]], dest)
            (target/"component.json").write_text(json.dumps(manifest, ensure_ascii=False, separators=(",", ":")), "utf8")
            print(f"{key}  {manifest['bytes']/1e6:.1f} MB  {target}")
            return target
        parts = divide(rows, limit)
        names = [stem+".zip"] if len(parts) == 1 else [f"{stem}.{i+1:02d}of{len(parts):02d}.zip" for i in range(len(parts))]
        if len(names) > 1:
            manifest["volumes"] = names
        text = json.dumps(manifest, ensure_ascii=False, separators=(",", ":")).encode("utf8")
        jobs = [(out/name, text, part, {r["path"]: files[r["path"]] for r in part if r["path"] in files}, texts) for name, part in zip(names, parts)]
        volumes = list(pool.map(write_volume, jobs))
    record = {"format": 1, "manifest": {k: v for k, v in manifest.items() if k != "files"},
              "manifestSha256": sha256(text).hexdigest(), "fileCount": len(rows),
              "expandedBytes": manifest["bytes"], "packedBytes": sum(v["bytes"] for v in volumes), "volumes": volumes}
    (out/(stem+".release.json")).write_text(json.dumps(record, ensure_ascii=False, indent=2)+"\n", "utf8")
    print(f"{key}  {record['expandedBytes']/1e6:.1f} MB -> {record['packedBytes']/1e6:.1f} MB in {len(volumes)} volume(s)")
    return out/names[0]


def check(path):
    """Verify a package without the game, as an independent second reader."""
    path = Path(path)
    if path.is_dir():
        manifest = json.loads((path/"component.json").read_text("utf8"))
        read = lambda name: (path/name).read_bytes()
        have = {p.relative_to(path).as_posix() for p in path.rglob("*") if p.is_file()}-{"component.json"}
    else:
        with ZipFile(path) as first:
            manifest = json.loads(first.read("component.json"))
        archives = [ZipFile(path.parent/name) for name in manifest.get("volumes", [path.name])]
        where = {name: a for a in archives for name in a.namelist() if name != "component.json"}
        read = lambda name: where[name].read(name)
        have = set(where)
    listed = {row["path"]: row for row in manifest["files"]}
    if have != set(listed):
        raise SystemExit(f"File list differs: {sorted(have ^ set(listed))[:4]}")
    for name, row in listed.items():
        data = read(name)
        if len(data) != row["bytes"] or sha256(data).hexdigest() != row["sha256"]:
            raise SystemExit(f"Damaged file {name}")
    print(f"{manifest['kind']}/{manifest['id']} {manifest['version']} is intact, {len(listed)} files")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("components", nargs="*", help="aircraft/F-20, landscape/strait")
    parser.add_argument("--aircraft", action="store_true", help="every catalogued aircraft")
    parser.add_argument("--folder", action="store_true", help="write a plain folder instead of zips")
    parser.add_argument("--out", type=Path, default=ROOT/"out/components")
    parser.add_argument("--volume-mb", type=int, default=LIMIT//1000000)
    parser.add_argument("--version", help="component version, defaults to the catalogue")
    parser.add_argument("--check", nargs="+", metavar="PACKAGE")
    args = parser.parse_args()
    if args.check:
        for path in args.check:
            check(path)
        return
    keys = args.components+([f"aircraft/{p.stem}" for p in sorted((KNOWN/"aircraft").glob("*.json"))] if args.aircraft else [])
    if not keys:
        parser.error("name a component or use --aircraft")
    if not 1 <= args.volume_mb <= 2000:
        parser.error("--volume-mb must be between 1 and 2000")
    if args.version and not re.fullmatch(r"\d+(\.\d+)*", args.version):
        parser.error("--version takes numbers separated by dots")
    for key in keys:
        pack(key, args.out, args.volume_mb*1000000, args.folder, args.version)


if __name__ == "__main__":
    sys.exit(main())
