# SPDX-License-Identifier: GPL-3.0-or-later
"""Stage runtime data without touching the user's global Godot configuration."""
from pathlib import Path
from hashlib import sha256
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED, ZIP_STORED
import argparse
import json
import shutil
import re
from urllib.parse import urljoin

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT/"data"
BUNDLE = ROOT/"native/generated/data.bundle"
LICENSES = ["LICENSE","third_party/Godot-LICENSE.txt","third_party/Godot-COPYRIGHT.txt",
    "third_party/godot-cpp-LICENSE.md","third_party/simgear-COPYING","third_party/simgear-xml-COPYING",
    "third_party/AUTHORS","third_party/json/LICENSE.MIT","third_party/Three-LICENSE",
    "native/fonts/OFL-IBM-Plex.txt","native/fonts/OFL-NotoSC.txt","native/icons/Carbon-LICENSE.txt","native/icons/LobeIcons-LICENSE.txt"]


NOTES = "更新说明.md"


def release_notes(version=None):
    """Ship the same versioned text as the repository, with usable portable links."""
    version = version or (ROOT/"VERSION").read_text("utf8").strip()
    if not re.fullmatch(r"\d{4}\.\d{2}\.\d{2}\.\d+", version):
        raise ValueError("Invalid release number")
    source = ROOT/"docs"/f"{version}.md"
    text = source.read_text("utf8")
    if text.splitlines()[0].strip() != f"# PhysicalAirCombat {version}":
        raise ValueError(f"Release heading must match VERSION in {source}")
    base = "https://github.com/Water-Run/PhysicalAirCombat/blob/main/docs/"
    def portable(match):
        link = match.group(1)
        if link == "quick-flight.md":
            link = "Flight.md"
        elif link.startswith("file:///") and "/PhysicalAirCombat/" in link:
            link = "../"+link.split("/PhysicalAirCombat/",1)[1]
        if link != "Flight.md" and not link.startswith(("#", "https:", "http:")):
            link = urljoin(base, link)
        return "]("+link+")"
    return re.sub(r"\]\(([^)]+)\)", portable, text)


def records():
    districts={d["key"] for d in json.loads((DATA/"city/districts.json").read_text("utf8"))}
    for path in sorted(DATA.rglob("*")):
        if path.parent==DATA/"city" and path.suffix in {".roads",".sfc",".blocks",".cells",".walls",".spans"} and path.stem not in districts:
            continue
        if path.is_file() and path.suffix.lower() not in (".log",".tmp",".pyc"):
            yield path,path.relative_to(DATA).as_posix()
    for item in LICENSES:
        yield ROOT/item,"licenses/"+Path(item).name
    yield ROOT/"docs/quick-flight.md","Flight.md"


def bundle():
    BUNDLE.parent.mkdir(parents=True,exist_ok=True)
    tag=sha256()
    with ZipFile(BUNDLE,"w",compression=ZIP_DEFLATED,compresslevel=5) as archive:
        for path,name in records():
            data=path.read_bytes()
            tag.update(name.encode("utf8")+b"\0"+sha256(data).digest())
            entry=ZipInfo(name,(2026,1,1,0,0,0))
            entry.compress_type=ZIP_STORED if path.suffix==".webp" else ZIP_DEFLATED
            archive.writestr(entry,data)
        notes=release_notes().encode("utf8")
        tag.update(NOTES.encode("utf8")+b"\0"+sha256(notes).digest())
        archive.writestr(NOTES,notes)
        archive.writestr("version.txt",tag.hexdigest()[:16])
    BUNDLE.with_suffix(".version").write_text(tag.hexdigest()[:16],encoding="ascii")
    print("Bundled",BUNDLE.stat().st_size,"bytes")


def desktop(target,mcp=None):
    root = ROOT/"out"/target
    root.mkdir(parents=True,exist_ok=True)
    for source,name in records():
        dest=root/"data"/name
        dest.parent.mkdir(parents=True,exist_ok=True)
        if not dest.exists() or dest.stat().st_size!=source.stat().st_size or (
                dest.stat().st_mtime_ns!=source.stat().st_mtime_ns and
                sha256(dest.read_bytes()).digest()!=sha256(source.read_bytes()).digest()):
            shutil.copy2(source,dest)
    shutil.copy2(ROOT/"docs/quick-flight.md", root/"Flight.md")
    shutil.copy2(ROOT/"LICENSE",root/"LICENSE")
    (root/NOTES).write_text(release_notes(),encoding="utf8")
    if mcp:
        path=Path(mcp).resolve(strict=True)
        shutil.copy2(path,root/("pac_mcp.exe" if target=="windows" else "pac_mcp"))


def mac():
    root=ROOT/"out/macos"
    src=root/"PhysicalAirCombat.zip"
    out=ROOT/"out/PhysicalAirCombat-macOS.zip"
    with ZipFile(src,"r") as original,ZipFile(out,"w",compression=ZIP_DEFLATED,compresslevel=5) as result:
        for original_file in original.infolist():
            result.writestr(original_file,original.read(original_file))
        # Keep data alongside the bundle. Modifying a signed .app's resources
        # after export invalidates the code signature.
        for source,name in records():result.write(source,"data/"+name)
        result.write(ROOT/"docs/quick-flight.md","Flight.md")
        result.write(ROOT/"LICENSE","LICENSE")
        result.writestr(NOTES,release_notes().encode("utf8"))
    print(out)


def archive(target):
    if target=="macos":
        mac()
        return
    root=ROOT/"out"/target
    out=ROOT/"out"/("PhysicalAirCombat-"+("Windows" if target=="windows" else "Linux")+".zip")
    with ZipFile(out,"w",compression=ZIP_DEFLATED,compresslevel=5) as result:
        for path in sorted(root.rglob("*")):
            if not path.is_file():continue
            key=path.relative_to(root).as_posix()
            if not key.startswith("data/") and path.suffix.lower() not in (".exe",".dll",".so",".x86_64",".pck",".md",""):
                continue
            info=ZipInfo.from_file(path,"PhysicalAirCombat/"+key)
            info.create_system=3
            info.external_attr=(0o100755 if key.endswith((".x86_64",".so",".exe")) else 0o100644)<<16
            info.compress_type=ZIP_DEFLATED
            result.writestr(info,path.read_bytes())
    print(out)


if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("platform",choices=["windows","linux","macos","android"])
    p.add_argument("--zip",action="store_true")
    p.add_argument("--mcp",type=Path,help="desktop pac_mcp executable for this target")
    args=p.parse_args()
    if args.platform=="android":bundle()
    else:
        if args.platform!="macos":desktop(args.platform,args.mcp)
        if args.zip:archive(args.platform)
