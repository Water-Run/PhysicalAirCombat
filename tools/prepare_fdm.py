# SPDX-License-Identifier: GPL-3.0-or-later
"""Repack upstream FlightGear sources for repeatable builds with no network.

The release archives are verified before reading. Only the library and its
standalone SimGear support are selected. The CMake build needs only the
checked-in source zip; this script is for re-importing, not for compilation.
"""
from hashlib import sha256
from pathlib import Path, PurePosixPath
import tarfile
import urllib.request
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED

BASE = Path(__file__).resolve().parents[1]
DEST = BASE / "third_party"
CACHE = BASE / "local/cache"
FG = "f23dba62df7abce3355ea96d5713ad87cffeb907"
FG_URL = f"https://gitlab.com/flightgear/flightgear/-/archive/{FG}/flightgear-{FG}.tar.gz?path=src/FDM/JSBSim"
JSB_URL = "https://codeload.github.com/JSBSim-Team/jsbsim/tar.gz/refs/tags/"
SOURCE = {
    "fg-jsbsim": (FG_URL, "211196796daec38607055fe813a740a354963e7f38d0439d575fa9a69c788b60"),
    "jsb-1.1.13": (JSB_URL+"v1.1.13", "e6cc167d4e7bb9d36e8cbb75bfaac270b15926e87367eebe9559e69ca32ad7e6"),
    "jsb-1.3.3": (JSB_URL+"v1.3.3", "e102dadba6f7f2b4d2f1d056d0e25ae87fa350ef440d573e0151e6221de73a62"),
}


def read_files(name):
    url, digest = SOURCE[name]
    path = CACHE / (name + ".tar.gz")
    if not path.is_file():
        with urllib.request.urlopen(url, timeout=120) as data:
            path.write_bytes(data.read())
    if sha256(path.read_bytes()).hexdigest() != digest:
        raise ValueError(f"unexpected digest for {name}")
    with tarfile.open(path, "r:gz") as f:
        for member in f:
            if member.isfile():
                parts = PurePosixPath(member.name).parts[1:]
                if not parts or ".." in parts:
                    raise ValueError(f"unexpected path {member.name}")
                yield "/".join(parts), f.extractfile(member).read()


def pack():
    CACHE.mkdir(parents=True, exist_ok=True)
    DEST.mkdir(exist_ok=True)
    items = {}
    for name, data in read_files("fg-jsbsim"):
        short = name.removeprefix("src/FDM/JSBSim/")
        if short not in {"CMakeLists.txt", "JSBSim.cpp", "JSBSim.hxx", "JSBSim.cxx"}:
            items[short] = data
    for name, data in read_files("jsb-1.1.13"):
        if name in {"AUTHORS", "COPYING"}:
            items["simgear/" + name] = data
        elif name.startswith("src/simgear/") and not name.endswith("CMakeLists.txt"):
            if not name.startswith("src/simgear/xml/") or "easyxml" in name:
                items[name[4:]] = data
    for name, data in read_files("jsb-1.3.3"):
        if name.startswith("src/simgear/xml/") and "easyxml" not in name and not name.endswith("CMakeLists.txt"):
            items[name[4:]] = data

    archive = DEST / "flightgear-fdm.zip"
    with ZipFile(archive, "w") as out:
        for name, data in sorted(items.items()):
            info = ZipInfo(name, (2024, 1, 1, 0, 0, 0))
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            out.writestr(info, data, ZIP_DEFLATED, compresslevel=9)
    for name in ("simgear/COPYING", "simgear/xml/COPYING", "AUTHORS"):
        (DEST / name.replace("/", "-")).write_bytes(items[name])
    print(len(items), "source files", sha256(archive.read_bytes()).hexdigest())


if __name__ == "__main__":
    pack()
