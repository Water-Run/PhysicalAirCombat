# SPDX-License-Identifier: GPL-3.0-or-later
"""Store the large map layers as one archive per 2 x 2 degree block.

The hosting service refuses files over 100 MB, and one growing file per layer
would be rewritten whole whenever any region changes. A shard is a complete
archive of the same format that holds the pages of one block. Pages keep their
bytes and their order, so joining the shards returns the original file. The
bakers write undivided layers, and settle() divides them on installation. A
folder that holds both forms of one layer is refused: one of them is stale.

  shards.py split [--city DIR] [--source DIR]
  shards.py join DIR [--city DIR]
  shards.py check [--city DIR]
  shards.py keep BEFORE [--city DIR]

Run keep after a bake, with the city folder from before it. Another build of
zlib, or another order of rows, writes different bytes for the same content.
Such pages take their earlier bytes again. A new region then only adds files
and pages, and the history of the repository does not store the map twice.
"""
from pathlib import Path
import argparse
import copy
import hashlib
import json
import math
import struct
import tempfile
import zlib

ROOT = Path(__file__).resolve().parents[1]
CITY = ROOT/"data/city"
BOOK = "shards.json"
FOLDER = "shards"
LIMIT = 95_000_000

# Page lattice of each batch format: header, stride, pitch and projection.
# The origins and scales are those of the bakers and the renderer.
CHART = (119., 26., 100120., 110790.)
COAST = (119.31, 26.057, 100069.349705, 110788.866478)
BATCHES = {
    # Survey page centres in 1e-5 degrees east and south. Contents may use
    # a different map projection, independent of shard ownership.
    "roads.bin": (b"RDS1", "<ii4fII", lambda h: h[6], 1., (0., 0., 100000., 100000.)),
    "bridges.batches": (b"BR01", "<iiI", lambda h: h[2]*48, 12000., COAST),
    "railways.rls": (b"RR02", "<iiII", lambda h: h[3]*64, 4000., CHART),
    "roadlights.batches": (b"RL01", "<iiII", lambda h: h[3], 2400., CHART),
}
GRIDS = {"streets.grid": b"SC02"}
MODELS = {"landmarks.lmk": b"LM01", "communities.lmk": b"CH01"}
LAYERS = (*BATCHES, *GRIDS, *MODELS)


def block(lon, lat):
    """South-west corner. The seams follow 112 E, 21 N and 29 N."""
    return 2*math.floor(lon/2), 2*math.floor((lat-1)/2)+1


def label(layer, corner):
    stem, suffix = layer.split(".")
    return f"{FOLDER}/{stem}.E{corner[0]:03d}N{corner[1]:02d}.{suffix}"


def book(city):
    path = Path(city)/BOOK
    if not path.is_file():
        return None
    data = json.loads(path.read_text("utf8"))
    if data["format"] != 1:
        raise ValueError("Unsupported shard list")
    return data


def rows(city, layer):
    """Shards of one layer in order, or None for an undivided layer."""
    data = book(city)
    entry = data and data["layers"].get(layer)
    if entry and (Path(city)/layer).exists():
        raise ValueError(f"{layer} exists both undivided and as shards. Run tools/shards.py split")
    return entry and entry["files"]


# --- batches: sorted pages behind a count -----------------------------------
def _pages(raw, layer):
    tag, fmt, body, *_ = BATCHES[layer]
    if raw[:4] != tag:
        raise ValueError(f"Unexpected format in {layer}")
    n, = struct.unpack_from("<I", raw, 4)
    size, at, out = struct.calcsize(fmt), 8, []
    for _ in range(n):
        head = struct.unpack_from(fmt, raw, at)
        end = at+size+body(head)
        out.append((head, raw[at:end]))
        at = end
    if at != len(raw):
        raise ValueError(f"Trailing data in {layer}")
    return out


def _key(layer, head):
    return head[:3] if layer == "railways.rls" else head[:2]


def split_batches(raw, layer):
    tag, _, _, pitch, (lon, lat, east, north) = BATCHES[layer]
    pages = _pages(raw, layer)
    keys = [_key(layer, h) for h, _ in pages]
    if keys != sorted(set(keys)):
        raise ValueError(f"Pages of {layer} are not in order")
    groups = {}
    for head, data in pages:
        corner = block(lon+(head[0]+.5)*pitch/east, lat-(head[1]+.5)*pitch/north)
        groups.setdefault(corner, []).append(data)
    return {c: tag+struct.pack("<I", len(v))+b"".join(v) for c, v in groups.items()}


def join_batches(parts, layer):
    pages = [p for raw in parts for p in _pages(raw, layer)]
    pages.sort(key=lambda p: _key(layer, p[0]))
    return BATCHES[layer][0]+struct.pack("<I", len(pages))+b"".join(d for _, d in pages)


# --- grids: a page directory over a rectangle of whole degrees --------------
GRID = "<4s6HI"


def _grid(raw):
    tag, west, south, nx, ny, div, edge, channels = struct.unpack_from(GRID, raw)
    n = nx*ny*div*div
    at = struct.unpack_from(f"<{n+1}I", raw, 20)
    if at[0] != 20+4*(n+1) or at[-1] != len(raw):
        raise ValueError("Damaged page directory")
    return (tag, west, south, nx, ny, div, edge, channels), at


def _pack_grid(head, pages):
    at = [struct.calcsize(GRID)+4*(len(pages)+1)]
    for p in pages:
        at.append(at[-1]+len(p))
    return struct.pack(GRID, *head)+struct.pack(f"<{len(at)}I", *at)+b"".join(pages)


def split_grid(raw, layer):
    (tag, west, south, nx, ny, div, edge, channels), at = _grid(raw)
    if tag != GRIDS[layer]:
        raise ValueError(f"Unexpected format in {layer}")
    out = {}
    corners = sorted({block(x, y) for x in range(west, west+nx) for y in range(south, south+ny)})
    for corner in corners:
        x0, x1 = max(west, corner[0]), min(west+nx, corner[0]+2)
        y0, y1 = max(south, corner[1]), min(south+ny, corner[1]+2)
        pages = []
        for y in range((y0-south)*div, (y1-south)*div):
            for x in range((x0-west)*div, (x1-west)*div):
                k = y*nx*div+x
                pages.append(raw[at[k]:at[k+1]])
        if any(pages):
            out[corner] = _pack_grid((tag, x0, y0, x1-x0, y1-y0, div, edge, channels), pages)
    return out


def join_grid(parts, extent):
    west, south, nx, ny = extent
    table, form = {}, None
    for raw in parts:
        (tag, x0, y0, w, h, *rest), at = _grid(raw)
        if form is None:
            form = (tag, *rest)
        elif form != (tag, *rest):
            raise ValueError("Shards disagree on their page layout")
        div = rest[0]
        for k in range(w*h*div*div):
            table[(y0-south)*div+k//(w*div), (x0-west)*div+k % (w*div)] = raw[at[k]:at[k+1]]
    tag, div, edge, channels = form
    pages = [table.get((y, x), b"") for y in range(ny*div) for x in range(nx*div)]
    return _pack_grid((tag, west, south, nx, ny, div, edge, channels), pages)


# --- models: ranges named by landmarks.json ---------------------------------
def _records(site, level):
    value = site[level]
    return value if isinstance(value[0], list) else [value]


def _ranges(site):
    """Every byte range of a site: (layer, holder, length), in file order."""
    mesh = "communities.lmk" if site.get("housing") else "landmarks.lmk"
    out = [(mesh, r, r[1]) for level in ("high", "low") for r in _records(site, level)]
    out.append(("landmarks.lmk", site["solids"], site["solids"][1]*96))
    # A site without solids still records where they would have started.
    return sorted(out, key=lambda r: (r[1][0], r[2]))


PART = {"landmarks.lmk": "part", "communities.lmk": "housing_part"}


def split_models(blobs, index):
    """Return {layer: {corner: bytes}} and the rebased index."""
    index = copy.deepcopy(index)
    corners = {layer: [] for layer in MODELS}
    for site in index["sites"]:
        for layer, _, _ in _ranges(site):
            corners[layer].append(block(site["lon"], site["lat"]))
    corners = {k: sorted(set(v)) for k, v in corners.items()}
    out = {k: {c: bytearray(MODELS[k]) for c in v} for k, v in corners.items()}
    for site in index["sites"]:
        corner = block(site["lon"], site["lat"])
        for layer, holder, size in _ranges(site):
            target = out[layer][corner]
            data = blobs[layer][holder[0]:holder[0]+size]
            if len(data) != size:
                raise ValueError(f"Range beyond {layer}: {site['key']}")
            holder[0] = len(target)
            target += data
            site[PART[layer]] = corners[layer].index(corner)
    for name in ("bytes", "sha256", "housing_bytes", "housing_sha256"):
        index.pop(name, None)
    return {k: {c: bytes(b) for c, b in v.items()} for k, v in out.items()}, index


def join_models(parts, index):
    index = copy.deepcopy(index)
    out = {k: bytearray(tag) for k, tag in MODELS.items()}
    for site in index["sites"]:
        for layer, holder, size in _ranges(site):
            data = parts[layer][site[PART[layer]]][holder[0]:holder[0]+size]
            if len(data) != size:
                raise ValueError(f"Range beyond {layer}: {site['key']}")
            holder[0] = len(out[layer])
            out[layer] += data
        site.pop("part", None)
        site.pop("housing_part", None)
    blobs = {k: bytes(v) for k, v in out.items()}
    index["bytes"] = len(blobs["landmarks.lmk"])
    index["sha256"] = digest(blobs["landmarks.lmk"])
    index["housing_bytes"] = len(blobs["communities.lmk"])
    index["housing_sha256"] = digest(blobs["communities.lmk"])
    return blobs, index


# --- access -----------------------------------------------------------------
def digest(raw):
    return hashlib.sha256(raw).hexdigest()


def _parts(city, layer):
    return [(Path(city)/r["file"]).read_bytes() for r in rows(city, layer)]


def read(city, layer):
    """The undivided bytes of a layer, however it is stored."""
    if rows(city, layer) is None:
        return (Path(city)/layer).read_bytes()
    if layer in BATCHES:
        return join_batches(_parts(city, layer), layer)
    if layer in GRIDS:
        return join_grid(_parts(city, layer), book(city)["layers"][layer]["extent"])
    return models(city)[0][layer]


def models(city):
    """Undivided model archives and the index whose offsets refer to them."""
    index = json.loads((Path(city)/"landmarks.json").read_text("utf8"))
    if rows(city, "landmarks.lmk") is None:
        return {k: (Path(city)/k).read_bytes() for k in MODELS}, index
    return join_models({k: _parts(city, k) for k in MODELS}, index)


def stream(city, layer):
    """Undivided layer as a real file, for readers that seek or use numpy."""
    if rows(city, layer) is None:
        return (Path(city)/layer).open("rb")
    out = tempfile.TemporaryFile()
    out.write(read(city, layer))
    out.seek(0)
    return out


def exists(city, layer):
    return rows(city, layer) is not None or (Path(city)/layer).is_file()


def model_stream(city, site, *, solids=False):
    """Open the archive that the offsets in a landmarks.json row refer to."""
    layer = "communities.lmk" if site.get("housing") and not solids else "landmarks.lmk"
    files = rows(city, layer)
    return (Path(city)/(files[site[PART[layer]]]["file"] if files else layer)).open("rb")


def solids(city, site):
    """Contact hulls of one landmarks.json row, as n x 8 corners x 3."""
    import numpy as np
    start, count = site["solids"]
    with model_stream(city, site, solids=True) as file:
        file.seek(start)
        return np.fromfile(file, "<f4", count*24).reshape(-1, 8, 3)


def encode(index):
    return (json.dumps(index, ensure_ascii=False, sort_keys=True, separators=(",", ":"))+"\n").encode("utf8")


def split(city, source=None, layers=LAYERS):
    """Divide undivided layers from source and install them in city."""
    city, source = Path(city), Path(source or city)
    ready = book(city) or {"format": 1, "layers": {}}
    fresh, index = {}, None
    names = [n for n in layers if (source/n).is_file()]
    if any(n in MODELS for n in names):
        if not all((source/n).is_file() for n in (*MODELS, "landmarks.json")):
            raise ValueError("Model archives and landmarks.json are divided together")
        blobs = {k: (source/k).read_bytes() for k in MODELS}
        fresh, index = split_models(blobs, json.loads((source/"landmarks.json").read_text("utf8")))
        again, restored = join_models({k: [fresh[k][c] for c in sorted(fresh[k])] for k in MODELS}, index)
        if again != blobs or encode(restored) != (source/"landmarks.json").read_bytes():
            raise ValueError("The model shards do not restore their source")
    for name in names:
        raw = (source/name).read_bytes()
        entry = {"bytes": len(raw), "sha256": digest(raw)}
        if name in BATCHES:
            fresh[name] = split_batches(raw, name)
            again = join_batches(list(fresh[name].values()), name)
        elif name in GRIDS:
            fresh[name] = split_grid(raw, name)
            entry["extent"] = list(_grid(raw)[0][1:5])
            again = join_grid(list(fresh[name].values()), entry["extent"])
        else:
            again = raw
        if again != raw:
            raise ValueError(f"The shards do not restore {name}")
        entry["files"] = []
        for corner in sorted(fresh[name]):
            data = fresh[name][corner]
            if len(data) > LIMIT:
                raise ValueError(f"{label(name, corner)} is too large: {len(data)} bytes")
            row = {"file": label(name, corner), "bytes": len(data), "sha256": digest(data)}
            if name in GRIDS:
                row["cells"] = list(_grid(data)[0][1:5])
            entry["files"].append(row)
        ready["layers"][name] = entry
    (city/FOLDER).mkdir(parents=True, exist_ok=True)
    for name in names:
        keep = set()
        for corner, data in fresh[name].items():
            path = city/label(name, corner)
            keep.add(path)
            if not path.is_file() or path.read_bytes() != data:
                path.write_bytes(data)
        stem, suffix = name.split(".")
        for path in (city/FOLDER).glob(f"{stem}.E*.{suffix}"):
            if path not in keep:
                path.unlink()
    if index is not None:
        (city/"landmarks.json").write_bytes(encode(index))
    text = json.dumps(ready, ensure_ascii=False, sort_keys=True, indent=1)+"\n"
    (city/BOOK).write_text(text, "utf8", newline="\n")
    return names


def settle(city):
    """Divide what a baker has just written into a folder that uses shards."""
    city = Path(city)
    if book(city) is None:
        return []
    names = [n for n in LAYERS if (city/n).is_file()]
    split(city, layers=names)
    for name in names:
        (city/name).unlink()
    return names


def join(city, target):
    """Write the undivided layers, for a baker that edits them in place."""
    target = Path(target)
    target.mkdir(parents=True, exist_ok=True)
    for name in (*BATCHES, *GRIDS):
        if exists(city, name):
            (target/name).write_bytes(read(city, name))
    if not any(exists(city, layer) for layer in MODELS):
        return
    blobs, index = models(city)
    for name, raw in blobs.items():
        (target/name).write_bytes(raw)
    (target/"landmarks.json").write_bytes(encode(index))


HEIGHTS = [5, 6, 7, 12, 13]    # of a railway row: size upwards, rise, foot, height above the ground at both ends


def _alike(layer, now, before):
    """Same content of two pages. Night light may round one step apart, and
    fitted rows of a railway page may come in another order. Their heights
    have to agree with the ground to a centimetre, so those stay exact."""
    if now == before:
        return True
    if layer == "railways.rls":
        import numpy as np
        from scipy.spatial import cKDTree
        if len(now) != len(before) or now[:16] != before[:16]:
            return False
        a, b = (np.frombuffer(v, "<f4", offset=16).reshape(-1, 16) for v in (now, before))
        d, i = cKDTree(b).query(a)
        return d.max() < .06 and len(np.unique(i)) == len(b) and np.abs((a-b[i])[:, HEIGHTS]).max() < .002
    if not now or not before:
        return False
    skip = 16 if layer in BATCHES else 0
    if now[:skip-4 if skip else 0] != before[:skip-4 if skip else 0]:
        return False
    a, b = zlib.decompress(now[skip:]), zlib.decompress(before[skip:])
    if layer == "night.atlas" and len(a) == len(b):
        import numpy as np
        return int(np.abs(np.frombuffer(a, "u1").astype(int)-np.frombuffer(b, "u1")).max()) <= 1
    return a == b


PAGED = ("grounds.grid", "corridors.grid", "tree-clearance.grid", "littoral.grid", "night.atlas")


def keep(city, before):
    """Give every page whose content did not change its earlier bytes."""
    city, before = Path(city), Path(before)
    for layer in ("railways.rls", "roadlights.batches"):
        old = {_key(layer, h): d for h, d in _pages(read(before, layer), layer)}
        out, count = [], 0
        for head, data in _pages(read(city, layer), layer):
            was = old.get(_key(layer, head))
            if was is not None and was != data and _alike(layer, data, was):
                data, count = was, count+1
            out.append(data)
        (city/layer).write_bytes(BATCHES[layer][0]+struct.pack("<I", len(out))+b"".join(out))
        print(f"{layer:20s} {count} of {len(out)} pages restored", flush=True)
        if book(city):
            _replace(city, layer)
    for layer in (*GRIDS, *PAGED):
        if not exists(before, layer):
            continue
        (_, west, south, nx, _, div, *form), at = _grid(was := read(before, layer))
        old = {(south*div+k//(nx*div), west*div+k % (nx*div)): was[a:b] for k, (a, b) in enumerate(zip(at, at[1:]))}
        raw = read(city, layer)
        head, at = _grid(raw)
        _, west, south, nx, _, div, *same = head
        if same != form:
            continue
        pages, count = [], 0
        for k, (a, b) in enumerate(zip(at, at[1:])):
            data = raw[a:b]
            was = old.get((south*div+k//(nx*div), west*div+k % (nx*div)))
            if was is not None and was != data and _alike(layer, data, was):
                data, count = was, count+1
            pages.append(data)
        (city/layer).write_bytes(_pack_grid(head, pages))
        print(f"{layer:20s} {count} of {len(pages)} pages restored", flush=True)
        if layer in GRIDS and book(city):
            _replace(city, layer)


def _replace(city, layer):
    """Divide one undivided layer that stands beside its own stale shards."""
    with tempfile.TemporaryDirectory(dir=city.parent) as folder:
        target = Path(folder)/layer
        (city/layer).replace(target)
        split(city, folder, layers=(layer,))


def check(city):
    """Every shard is intact, and together they are the recorded layer."""
    data = book(city)
    if data is None:
        raise ValueError("No shard list")
    listed = set()
    for name, entry in data["layers"].items():
        for row in entry["files"]:
            raw = (Path(city)/row["file"]).read_bytes()
            listed.add(row["file"])
            if len(raw) != row["bytes"] or digest(raw) != row["sha256"]:
                raise ValueError(f"Changed shard: {row['file']}")
    stray = {f"{FOLDER}/{p.name}" for p in (Path(city)/FOLDER).iterdir()}-listed
    if stray:
        raise ValueError(f"Unlisted shards: {sorted(stray)}")
    blobs = models(city)[0] if "landmarks.lmk" in data["layers"] else {}
    for name, entry in data["layers"].items():
        raw = blobs[name] if name in blobs else read(city, name)
        if len(raw) != entry["bytes"] or digest(raw) != entry["sha256"]:
            raise ValueError(f"The shards do not restore {name}")
    return data


def main():
    cli = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    cli.add_argument("action", choices=("split", "join", "check", "keep"))
    cli.add_argument("target", nargs="?", type=Path)
    cli.add_argument("--city", type=Path, default=CITY)
    cli.add_argument("--source", type=Path)
    args = cli.parse_args()
    if args.action == "split":
        names = split(args.city, args.source)
        if args.source is None or args.source.resolve() == args.city.resolve():
            for name in names:
                (args.city/name).unlink()
        print("Divided", ", ".join(names))
    elif args.action == "join":
        if args.target is None:
            cli.error("join needs a target directory")
        join(args.city, args.target)
    elif args.action == "keep":
        if args.target is None:
            cli.error("keep needs the earlier city folder")
        keep(args.city, args.target)
    data = check(args.city)
    for name, entry in data["layers"].items():
        sizes = [r["bytes"] for r in entry["files"]]
        print(f"{name:20s} {len(sizes):3d} shards, largest {max(sizes)/1e6:5.1f} MB, total {sum(sizes)/1e6:6.1f} MB")


if __name__ == "__main__":
    main()
