# SPDX-License-Identifier: GPL-3.0-or-later
"""Read and write the street (.roads) and facade (.walls) archives.

python tools/street_pages.py pack [KEY...] [--city DIR] [--suffix roads walls]
python tools/street_pages.py compare OLD_DIR NEW_DIR [KEY...]

WL01 pages are deflated vertex arrays. WL02 keeps the same words by column in
a Zstandard frame at about a quarter of the size. The game reads both, see
include/aircombat/street_pages.hpp for the layout. Every tool goes through
open_pages(), which hands out the WL01 form of either, and through save(),
which keeps the form a file already has. WL02 needs the
zstandard package. Python 3.14 reads it without.
"""
import argparse
from concurrent.futures import ProcessPoolExecutor
import io
import json
from pathlib import Path
import struct
import zlib

import numpy as np

CITY = Path(__file__).resolve().parents[1]/"data/city"
CHAIN, INDICES = 1, 2
PARTS = (0, 3), (3, 6), (6, 8), (8, 10)
CORNERS = np.array([0, 1, 2, 0, 2, 3], "<u4")


def regular(quads):
    return (4*np.arange(quads, dtype="<u4")[:, None]+CORNERS).ravel()


def braid(body, vertices, indices, mode):
    """Column form of one WL01 body and the mode that describes it."""
    columns, at = [], 0
    for a, b in PARTS:
        columns.append(np.frombuffer(body, "<u4", vertices*(b-a), at).reshape(-1, b-a))
        at += vertices*(b-a)*4
    index = np.frombuffer(body, "<u4", indices, at)
    quads = vertices//4
    words = np.concatenate(columns, 1)
    rest = words[4*quads:].tobytes()
    words = words[:4*quads].reshape(quads, 4, 10)
    if mode & CHAIN:
        chained = words.copy()
        chained[1:, 0] ^= words[:-1, 3]
        chained[1:, 1] ^= words[:-1, 2]
        out = np.ascontiguousarray(chained.reshape(quads, 40).T).view("u1").reshape(40, quads, 4).transpose(0, 2, 1).tobytes()
    else:
        out = words.reshape(quads, 40).T.tobytes()
    out += rest
    if not rest and len(index) == 6*quads and np.array_equal(index, regular(quads)):
        return out, mode
    return out+np.diff(index, prepend=np.zeros(1, "<u4")).astype("<u4").tobytes(), mode | INDICES


def weave(body, vertices, indices, mode):
    """The WL01 body of one page in column form."""
    quads = vertices//4
    if mode & CHAIN:
        planes = np.frombuffer(body, "u1", 160*quads).reshape(40, 4, quads).transpose(2, 0, 1)
        words = np.ascontiguousarray(planes).view("<u4").reshape(quads, 4, 10).copy()
        # Corners 3 and 2 are stored as they are, so no running sum is needed.
        words[1:, 0] ^= words[:-1, 3]
        words[1:, 1] ^= words[:-1, 2]
    else:
        words = np.frombuffer(body, "<u4", 40*quads).reshape(40, quads).T.copy()
    words = np.concatenate((words.reshape(-1, 10), np.frombuffer(body, "<u4", vertices%4*10, 160*quads).reshape(-1, 10)))
    index = np.cumsum(np.frombuffer(body, "<u4", indices, 40*vertices), dtype="<u4") if mode & INDICES else regular(quads)
    return b"".join(words[:, a:b].tobytes() for a, b in PARTS)+index.tobytes()


def pages(raw):
    """(x, z, vertices, indices), body of every page of either form."""
    tag, n = struct.unpack_from("<4sI", raw)
    at = 8
    if tag == b"WL01":
        for _ in range(n):
            *head, size, packed = struct.unpack_from("<iiIIII", raw, at)
            body = zlib.decompress(raw[at+24:at+24+packed])
            if len(body) != size:
                raise ValueError("Truncated street page")
            yield tuple(head), body
            at += 24+packed
    elif tag == b"WL02":
        expand = reader()
        if not expand:
            raise ModuleNotFoundError("These street pages need the zstandard package", name="zstandard")
        for _ in range(n):
            *head, size, packed, mode = struct.unpack_from("<iiIIIII", raw, at)
            yield tuple(head), weave(expand(raw[at+28:at+28+packed], size), *head[2:], mode)
            at += 28+packed
    else:
        raise ValueError("Unknown street archive")
    if at != len(raw):
        raise ValueError("Trailing bytes in a street archive")


def reader():
    """A function of a frame and its size, or None without a Zstandard library."""
    try:
        from zstandard import ZstdDecompressor
        return lambda frame, size: ZstdDecompressor().decompress(frame, max_output_size=size)
    except ModuleNotFoundError:
        pass
    try:
        from compression import zstd
        return lambda frame, size: zstd.decompress(frame)
    except ModuleNotFoundError:
        return None


def classic(raw, level=1):
    """The WL01 form of an archive."""
    if raw[:4] == b"WL01":
        return raw
    out = [struct.pack("<4sI", b"WL01", struct.unpack_from("<I", raw, 4)[0])]
    for head, body in pages(raw):
        packed = zlib.compress(body, level)
        out += [struct.pack("<iiIIII", *head, len(body), len(packed)), packed]
    return b"".join(out)


def compact(raw):
    """The WL02 form of an archive. Each page takes the smaller of its two layouts."""
    from zstandard import ZstdCompressor
    pack = ZstdCompressor(level=19)
    out = [struct.pack("<4sI", b"WL02", struct.unpack_from("<I", raw, 4)[0])]
    for head, body in pages(raw):
        best = None
        for first in (0, CHAIN):
            stored, mode = braid(body, *head[2:], first)
            packed = pack.compress(stored)
            if best is None or len(packed) < len(best[1]):
                best = struct.pack("<iiIIIII", *head, len(stored), len(packed), mode), packed
        out += best
    return b"".join(out)


def sizes(path):
    """Encoded size of every page, as the directory of the file states it."""
    raw, out, at = Path(path).read_bytes(), {}, 8
    head = struct.Struct("<iiIIIII" if raw[:4] == b"WL02" else "<iiIIII")
    for _ in range(struct.unpack_from("<I", raw, 4)[0]):
        row = head.unpack_from(raw, at)
        out[row[:2]] = row[5]
        at += head.size+row[5]
    return out


def open_pages(path):
    """A file object with the WL01 form of a .roads or .walls file."""
    return io.BytesIO(classic(Path(path).read_bytes()))


def save(path, raw):
    """Write a WL01 archive in the form the file already has."""
    path = Path(path)
    if path.is_file():
        with path.open("rb") as f:
            if f.read(4) == b"WL02":
                raw = compact(raw)
    path.write_bytes(raw)


def convert(path):
    raw = path.read_bytes()
    if raw[:4] == b"WL02":
        return len(raw), len(raw)
    new = compact(raw)
    if any(a != b for a, b in zip(pages(raw), pages(new), strict=True)):
        raise ValueError("The compact form of "+path.name+" differs")
    path.write_bytes(new)
    return len(raw), len(new)


def same(pair):
    a, b = (Path(p).read_bytes() for p in pair)
    return pair[1], all(x == y for x, y in zip(pages(a), pages(b), strict=True))


def main():
    cli = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    work = cli.add_subparsers(dest="work", required=True)
    pack = work.add_parser("pack", help="rewrite districts in the compact form, all without a name")
    pack.add_argument("keys", nargs="*")
    pack.add_argument("--city", type=Path, default=CITY)
    pack.add_argument("--suffix", nargs="+", default=("roads", "walls"), choices=("roads", "walls"))
    check = work.add_parser("compare", help="decode both folders and compare every page")
    check.add_argument("old", type=Path)
    check.add_argument("new", type=Path)
    check.add_argument("keys", nargs="*")
    args = cli.parse_args()
    folder = args.city if args.work == "pack" else args.new
    keys = args.keys or [r["key"] for r in json.loads((folder/"districts.json").read_text("utf8"))]
    with ProcessPoolExecutor() as pool:
        if args.work == "pack":
            sizes = np.array(list(pool.map(convert, [folder/f"{k}.{s}" for k in keys for s in args.suffix], chunksize=4)))
            print(len(sizes), "files", *sizes.sum(0), "bytes")
        else:
            wrong = [str(p) for p, ok in pool.map(same, [(args.old/f"{k}.{s}", folder/f"{k}.{s}") for k in keys for s in ("roads", "walls")], chunksize=4) if not ok]
            print("\n".join(wrong) or f"{2*len(keys)} files decode to the same pages")
            raise SystemExit(bool(wrong))


if __name__ == "__main__":
    main()
