#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Lightweight sampler for playtest flight journals and replay windows.

Reads .jsonl sidecars and only the 12-byte record headers of .acr files
(without re-simulating physics or decompressing whole files). Copies all
journals/logs for the selected build and slices contiguous .acr byte ranges
around each sortie's first notable event so users can delete multi-GB
originals under user://dumps while keeping playable clips.

Pure standard library. Samples stay in local/ (gitignored) and never enter Git.
"""
from __future__ import annotations

import argparse
import bisect
import csv
import hashlib
import json
import os
import shutil
import struct
import sys
from datetime import datetime
from pathlib import Path

MAGIC = 0x33434150
LIMIT = 64 * 1024 * 1024
CHUNK = 4 * 1024 * 1024
REPO = Path(__file__).resolve().parents[1]

ANCHOR_KEYS = {
    "collision", "impact", "part_impact", "scrape", "structure", "separation",
    "strut_loss", "fire", "explosion", "break", "wing_loss", "overstress",
    "eject", "proximity", "store_break", "shedding",
}
ACTION_KEYS = {"gun", "release", "burst", "missile_launch", "weapon_release"}


def default_dumps_dir() -> Path:
    appdata = os.environ.get("APPDATA")
    base = Path(appdata) if appdata else Path.home() / "AppData" / "Roaming"
    return base / "Godot" / "app_userdata" / "PhysicalAirCombat" / "dumps"


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while True:
            block = f.read(CHUNK)
            if not block:
                break
            h.update(block)
    return h.hexdigest()


def safe_name(text: str) -> str:
    return "".join(ch if ch.isalnum() or ch in "-_" else "-" for ch in str(text))


def completed_pair(acr: Path, jpath: Path):
    if not acr.is_file() or not jpath.is_file():
        return False, {}, "missing pair"
    size = acr.stat().st_size
    with acr.open("rb") as af:
        magic_b = af.read(4)
    if len(magic_b) != 4 or struct.unpack("<I", magic_b)[0] != MAGIC:
        return False, {}, "bad magic"
    tail_bytes = 65536
    fsize = jpath.stat().st_size
    with jpath.open("rb") as jf:
        begin = max(0, fsize - tail_bytes)
        jf.seek(begin)
        tail = jf.read(fsize - begin)
    tail = tail.rstrip(b"\r\n")
    if not tail:
        return False, {}, "empty journal tail"
    start = tail.rfind(b"\n") + 1
    last = tail[start:].decode("utf-8", "replace")
    if not last.startswith("{") or '"finished"' not in last:
        return False, {}, "not finished"
    try:
        footer = json.loads(last)
    except json.JSONDecodeError:
        return False, {}, "bad footer json"
    finished = footer.get("finished")
    if not isinstance(finished, dict) or not finished or footer.get("error", "") != "":
        return False, footer, "footer error or empty finished"
    if not isinstance(footer.get("bytes"), (int, float)) or int(footer["bytes"]) != size:
        return False, footer, "size mismatch with journal footer"
    return True, footer, ""


def scan_journals(dumps: Path, version: str | None, since_minutes: float | None):
    now = datetime.now().timestamp()
    found = []
    for jpath in sorted(dumps.glob("flight-*.jsonl")):
        mtime = jpath.stat().st_mtime
        if since_minutes is not None and now - mtime > since_minutes * 60:
            continue
        try:
            with jpath.open("r", encoding="utf-8") as f:
                first_line = f.readline()
            head = json.loads(first_line)
        except Exception:
            continue
        if not isinstance(head, dict) or head.get("format") != 3:
            continue
        if version and head.get("version") != version:
            continue
        acr = jpath.with_suffix(".acr")
        ok, footer, why = completed_pair(acr, jpath)
        found.append({
            "journal": jpath, "acr": acr, "head": head, "footer": footer,
            "complete": ok, "note": why, "mtime": mtime,
        })
    found.sort(key=lambda item: item["mtime"])
    return found


def analyze_journal(item):
    jpath: Path = item["journal"]
    head = item["head"]
    hz = float(head.get("hz", 540) or 540)
    events_by_seq = {}
    transitions = []
    first_summary = {}
    last_summary = {}
    max_peak_g = 0.0
    min_integrity = 1.0
    max_shards = 0
    sample_count = 0
    prev_frac_val = None
    prev_end_val = None
    best_nz_dev = -1.0
    best_nz_tick = 0
    footer = item["footer"]

    with jpath.open("r", encoding="utf-8") as f:
        f.readline()
        for line in f:
            line = line.strip()
            if not line or line.startswith('{"finished"'):
                continue
            try:
                row = json.loads(line)
            except json.JSONDecodeError:
                continue
            r = row.get("result")
            if not isinstance(r, dict):
                continue
            sample_count += 1
            if not first_summary:
                first_summary = r
            last_summary = r
            tick = int(r.get("tick", 0))
            tms = float(r.get("timeMs", round(tick * 1000.0 / hz)))
            frac = r.get("fractures")
            end = r.get("end")
            frac_changed = prev_frac_val is not None and frac is not None and int(frac) != prev_frac_val
            end_changed = prev_end_val is not None and end is not None and int(end) != prev_end_val
            try:
                nz_dev = abs(float(r.get("nz", 1) or 1) - 1.0)
                if nz_dev > best_nz_dev:
                    best_nz_dev = nz_dev
                    best_nz_tick = tick
            except (TypeError, ValueError):
                pass
            try:
                max_peak_g = max(max_peak_g, float(r.get("peakG", 0) or 0))
            except (TypeError, ValueError):
                pass
            try:
                min_integrity = min(min_integrity, float(r.get("integrity", 1) or 1))
            except (TypeError, ValueError):
                pass
            try:
                max_shards = max(max_shards, int(r.get("shards", 0) or 0))
            except (TypeError, ValueError):
                pass
            for ev in row.get("events") or []:
                if not isinstance(ev, dict):
                    continue
                seq = ev.get("seq", -1)
                etick = int(ev.get("tick", tick))
                if seq not in events_by_seq:
                    events_by_seq[seq] = {
                        "tick": etick, "time_s": round(etick / hz, 4), "kind": "event",
                        "key": str(ev.get("key", "")), "actor": ev.get("actor"),
                        "target": ev.get("target"), "part": ev.get("part"),
                        "value": ev.get("value"), "weapon": ev.get("weapon"),
                    }
            if frac_changed or end_changed:
                transitions.append({
                    "tick": tick, "time_s": round(tick / hz, 4), "kind": "transition",
                    "key": f"fractures:{prev_frac_val}->{frac} end:{prev_end_val}->{end}",
                    "actor": 0, "target": -1, "part": -1, "value": None, "weapon": None,
                    "fractures": frac, "end": end, "integrity": r.get("integrity"),
                })
            if frac is not None:
                prev_frac_val = int(frac)
            if end is not None:
                prev_end_val = int(end)

    events = sorted(events_by_seq.values(), key=lambda e: (e["tick"], e["key"]))
    last_tick_hint = int(footer.get("finished", {}).get("tick", 0) or 0)
    fallback_tick = best_nz_tick if best_nz_dev > 0.25 else min(last_tick_hint, int(2.0 * hz))
    anchor_tick = choose_anchor_tick(events, transitions, int(hz), fallback_tick)
    fin = footer.get("finished", {}) if isinstance(footer.get("finished"), dict) else {}
    cfg = head.get("config", {}) if isinstance(head.get("config"), dict) else {}
    return {
        "hz": int(hz), "first_summary": first_summary, "last_summary": last_summary,
        "finished": fin, "config": cfg, "events": events, "transitions": transitions,
        "sample_count": sample_count, "max_peak_g": round(max_peak_g, 4),
        "min_integrity": round(min_integrity, 6), "max_shards": max_shards,
        "anchor_tick": anchor_tick,
    }


def choose_anchor_tick(events, transitions, hz, fallback_tick):
    anchor_candidates = [e["tick"] for e in events if e["key"] in ANCHOR_KEYS and e["tick"] > 0]
    if transitions:
        # transitions are already filtered to real fracture/end changes above.
        frac_ticks = [t["tick"] for t in transitions if t["tick"] > 0]
    else:
        frac_ticks = []
    if anchor_candidates or frac_ticks:
        pool = anchor_candidates + frac_ticks
        return min(pool)
    action_ticks = [e["tick"] for e in events if e["key"] in ACTION_KEYS and e["tick"] > 0]
    if action_ticks:
        return min(action_ticks)
    life_ticks = [e["tick"] for e in events if e["key"] == "liftoff"]
    if life_ticks:
        return min(life_ticks)
    return fallback_tick


def acr_index(fd, file_size: int):
    hdr = os.pread(fd, 8, 0) if hasattr(os, "pread") else _read_at(fd, 8, 0)
    if len(hdr) != 8:
        raise ValueError("short acr header")
    magic, hsize = struct.unpack("<II", hdr)
    if magic != MAGIC or hsize < 2 or hsize > 65536 or 8 + hsize > file_size:
        raise ValueError("invalid acr magic or header size")
    hbytes = _read_at(fd, hsize, 8)
    head = json.loads(hbytes.decode("utf-8"))
    if not isinstance(head, dict) or head.get("format", 0) != 3:
        raise ValueError("unsupported acr format")
    pos = 8 + hsize
    ticks, starts, ends = [], [], []
    last_tick = -1
    raw_read = _pread
    while pos + 12 <= file_size:
        rh = raw_read(fd, 12, pos)
        if len(rh) != 12:
            break
        tick, plain, length = struct.unpack("<III", rh)
        if plain < 1 or plain > LIMIT or length < 1 or length > LIMIT or pos + 12 + length > file_size:
            break
        if tick <= last_tick:
            break
        ticks.append(tick)
        starts.append(pos)
        ends.append(pos + 12 + length)
        last_tick = tick
        pos += 12 + length
    return head, ticks, starts, ends


def _pread(fd, n, offset):
    if hasattr(os, "pread"):
        return os.pread(fd, n, offset)
    return _read_at(fd, n, offset)


def _read_at(fd, n, offset):
    os.lseek(fd, offset, os.SEEK_SET)
    out = bytearray()
    while len(out) < n:
        chunk = os.read(fd, n - len(out))
        if not chunk:
            break
        out.extend(chunk)
    return bytes(out)


def write_clip(src_fd, prefix_bytes, starts, ends, i0, i1, dst: Path):
    a = starts[i0]
    b = ends[i1]
    remaining = b - a
    written = 0
    with dst.open("wb") as out:
        out.write(prefix_bytes)
        pos = a
        while remaining > 0:
            want = min(CHUNK, remaining)
            block = _pread(src_fd, want, pos)
            if not block:
                raise IOError(f"unexpected eof while slicing at {pos}")
            out.write(block)
            pos += len(block)
            remaining -= len(block)
            written += len(block)
    return dst.stat().st_size, a, b


def build_slice_plan(ticks, starts, ends, anchor_tick, hz, pre_sec, post_sec, max_clip_bytes):
    first_tick = ticks[0]
    last_tick = ticks[-1]
    w0 = max(first_tick, anchor_tick - int(round(pre_sec * hz)))
    w1 = min(last_tick, anchor_tick + int(round(post_sec * hz)))
    i0 = max(0, bisect.bisect_left(ticks, w0) - 1)
    i1 = min(len(ticks) - 1, bisect.bisect_right(ticks, w1))
    if i1 < i0:
        i1 = i0
    # Shrink symmetric outer margins (around anchor) until byte budget is met.
    anchor_idx = min(max(bisect.bisect_left(ticks, anchor_tick), i0), i1)
    max_bytes = max(1024, int(max_clip_bytes))
    while ends[i1] - starts[i0] > max_bytes and (i0 < anchor_idx or i1 > anchor_idx):
        span_now = max(1, ends[i1] - starts[i0])
        keep_ratio = max(0.2, (max_bytes * 0.92) / span_now)
        half_span = max(1, int((i1 - i0) * keep_ratio * 0.5))
        i0 = max(i0, anchor_idx - half_span)
        i1 = min(i1, anchor_idx + half_span)
        if i0 == i1:
            break
    return i0, i1, anchor_idx


def extract_custom(dumps: Path, stem_part: str, anchor_tick: int, pre_sec: float, post_sec: float, out: Path) -> Path:
    matches = [p for p in sorted(dumps.glob("flight-*.jsonl")) if stem_part in p.stem]
    if len(matches) != 1:
        raise SystemExit(f"--extract matched {len(matches)} journals; use a more specific stem substring")
    jpath = matches[0]
    with jpath.open("r", encoding="utf-8") as f:
        head = json.loads(f.readline())
    acr = jpath.with_suffix(".acr")
    hz = float(head.get("hz", 540) or 540)
    out_dir = out / "clips"
    out_dir.mkdir(parents=True, exist_ok=True)
    fd = os.open(str(acr), os.O_RDONLY | getattr(os, "O_BINARY", 0))
    try:
        _, ticks, starts, ends = acr_index(fd, acr.stat().st_size)
        i0 = max(0, bisect.bisect_left(ticks, anchor_tick - int(round(pre_sec * hz))) - 1)
        i1 = min(len(ticks) - 1, bisect.bisect_right(ticks, anchor_tick + int(round(post_sec * hz))))
        if i1 < i0:
            i1 = i0
        dst = out_dir / f"{jpath.stem}-custom-t{ticks[i0]}-t{ticks[i1]}.acr"
        write_clip(fd, _pread(fd, starts[0], 0), starts, ends, i0, i1, dst)
        print(json.dumps({"clip": str(dst), "tick_range": [ticks[i0], ticks[i1]],
                          "seconds": [round(ticks[i0] / hz, 4), round(ticks[i1] / hz, 4)]}, ensure_ascii=False))
        return dst
    finally:
        os.close(fd)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--version", default="2027.01.01.1", help="Only include journals of this version (empty for all)")
    ap.add_argument("--dumps-dir", default=str(default_dumps_dir()), help="Directory containing .acr/.jsonl")
    ap.add_argument("--out", default="", help="Output dir under local/ (default local/playtest/<version>)")
    ap.add_argument("--since-minutes", type=float, default=None, help="Also filter by journal mtime within N minutes")
    ap.add_argument("--pre-sec", type=float, default=2.0)
    ap.add_argument("--post-sec", type=float, default=4.5)
    ap.add_argument("--max-clip-mb", type=float, default=320.0)
    ap.add_argument("--budget-mb", type=float, default=8000.0, help="Max total bytes for newly created .acr clips")
    ap.add_argument("--extract", default="", help="Only slice one ad-hoc window from journal stem containing this substring")
    ap.add_argument("--anchor-tick", type=int, default=None, help="Event tick for --extract")
    args = ap.parse_args()

    version = args.version
    if args.extract:
        if args.anchor_tick is None:
            raise SystemExit("--extract requires --anchor-tick")
        out_dir = Path(args.out) if args.out else REPO / "local" / "playtest" / (version.replace("/", "_") if version else "custom")
        extract_custom(Path(args.dumps_dir), args.extract, args.anchor_tick, args.pre_sec, args.post_sec, out_dir)
        return 0
    dumps = Path(args.dumps_dir)
    if not dumps.is_dir():
        print(f"dumps dir not found: {dumps}", file=sys.stderr)
        return 2
    out = Path(args.out) if args.out else REPO / "local" / "playtest" / (version.replace("/", "_") if version else "all")
    for sub in ("journals", "logs", "configs", "clips"):
        (out / sub).mkdir(parents=True, exist_ok=True)

    budget_left = int(args.budget_mb * 1024 * 1024)
    max_clip_bytes = int(args.max_clip_mb * 1024 * 1024)
    items = scan_journals(dumps, version or None, args.since_minutes)
    build_info = {}
    pkg_dir = REPO / "out" / version
    if version and (pkg_dir / "commit.txt").is_file():
        build_info["commit"] = (pkg_dir / "commit.txt").read_text(encoding="utf-8").strip()
    if version and (pkg_dir / "build-info.json").is_file():
        build_info.update(json.loads((pkg_dir / "build-info.json").read_text(encoding="utf-8")))

    logs_src = dumps.parent / "logs"
    copied_logs = []
    if logs_src.is_dir():
        for lf in sorted(logs_src.glob("*.log")):
            dst = out / "logs" / lf.name
            if not dst.exists() or dst.stat().st_size != lf.stat().st_size:
                shutil.copy2(lf, dst)
            copied_logs.append(lf.name)

    manifest_sorties = []
    csv_sorties = []
    csv_events = []
    copied_journals = 0
    clips_created = 0
    total_clip_bytes = 0
    incomplete_skipped = 0

    for index, item in enumerate(items, start=1):
        stem = item["journal"].stem
        tag = stem[7:26]  # 2027-01-01T20-03-58
        tag_compact = tag.replace("-", "")  # 20270101T200358 unique sortie tag
        j_dst = out / "journals" / item["journal"].name
        if not j_dst.exists() or j_dst.stat().st_size != item["journal"].stat().st_size:
            shutil.copy2(item["journal"], j_dst)
        copied_journals += 1

        info = analyze_journal(item)
        hz = info["hz"]
        cfg = info["config"]
        fin = info["finished"]
        aircraft = str(cfg.get("aircraft", "?"))
        opponent = str(cfg.get("opponent", ""))
        anchor_tick = info["anchor_tick"]

        cfg_record = {
            "version": item["head"].get("version", version), "build": item["head"].get("build", ""),
            "created": item["head"].get("created", ""), "hz": hz, "stream": item["head"].get("stream", "physics"),
            "config": cfg, "initial_summary": info["first_summary"], "finished_summary": fin,
        }
        (out / "configs" / f"{stem}.json").write_text(
            json.dumps(cfg_record, ensure_ascii=False, indent=2, sort_keys=True) + "\n", encoding="utf-8")

        acr = item["acr"]
        complete = item["complete"]
        clip_rel = ""
        clip_bytes = 0
        clip_first_tick = None
        clip_last_tick = None
        clip_records = 0
        clip_note = item["note"]
        if not complete:
            incomplete_skipped += 1
            clip_note = "incomplete source: journal-only sample (" + item["note"] + ")"
        elif budget_left < 1024 * 1024:
            clip_note = "budget exhausted: journal-only sample"
        else:
            fd = os.open(str(acr), os.O_RDONLY | getattr(os, "O_BINARY", 0))
            try:
                file_size = acr.stat().st_size
                _, ticks, starts, ends = acr_index(fd, file_size)
                if not ticks:
                    clip_note = "no records indexed"
                else:
                    # Re-anchor against actual recorded tick range if journal ticks lag/lead.
                    anchor_c = min(max(anchor_tick, ticks[0]), ticks[-1])
                    i0, i1, anchor_idx = build_slice_plan(
                        ticks, starts, ends, anchor_c, hz,
                        args.pre_sec, args.post_sec, min(max_clip_bytes, budget_left))
                    if i1 <= anchor_idx or (i1 - i0) < 4:
                        lo = max(0, anchor_idx - 30)
                        hi = min(len(ticks) - 1, anchor_idx + 45)
                        i0, i1 = min(i0, lo), max(i1, hi)
                    clip_first_tick = ticks[i0]
                    clip_last_tick = ticks[i1]
                    prefix = _pread(fd, starts[0], 0)
                    clip_name = f"{tag_compact}-{safe_name(aircraft)}-t{clip_first_tick}-t{clip_last_tick}.acr"
                    clip_path = out / "clips" / clip_name
                    prefix_len = len(prefix)
                    expected_size = (ends[i1] - starts[i0]) + prefix_len
                    clip_bytes = expected_size
                    clip_records = i1 - i0 + 1
                    clip_rel = f"clips/{clip_name}"
                    clips_created += 1
                    total_clip_bytes += clip_bytes
                    if clip_path.is_file() and clip_path.stat().st_size == expected_size:
                        clip_note = "ok (reused existing)"
                    else:
                        if clip_path.exists():
                            clip_path.unlink()
                        write_clip(fd, prefix, starts, ends, i0, i1, clip_path)
                        budget_left -= clip_bytes
                        clip_note = "ok"
            finally:
                os.close(fd)

        key_counts = {}
        for ev in info["events"]:
            k = ev["key"]
            key_counts[k] = key_counts.get(k, 0) + 1
        top_events = sorted(key_counts.items(), key=lambda kv: (-kv[1], kv[0]))[:8]
        anchor_s = round(anchor_tick / hz, 4)
        dur_s = round(int(fin.get("tick", 0) or 0) / hz, 3)
        end_val = fin.get("end")
        integ = fin.get("integrity")
        row = {
            "seq": index, "stem": stem, "version": item["head"].get("version", version),
            "created": item["head"].get("created", ""), "aircraft": aircraft, "opponent": opponent,
            "scenario": cfg.get("scenario"), "runway": cfg.get("runway"), "loadout": cfg.get("loadout"),
            "weather": cfg.get("weather"), "hour": cfg.get("hour"), "physics_hz": hz,
            "seed": cfg.get("seed"), "weather_seed": cfg.get("weatherSeed"),
            "duration_s": dur_s, "anchor_tick": anchor_tick, "anchor_time_s": anchor_s,
            "end": end_val, "integrity": integ, "shards": fin.get("shards"),
            "max_peak_g": info["max_peak_g"], "min_integrity": info["min_integrity"],
            "journal_bytes": item["journal"].stat().st_size,
            "journal_sha256": sha256_file(j_dst),
            "source_acr_bytes": acr.stat().st_size if acr.is_file() else None,
            "clip": clip_rel, "clip_bytes": clip_bytes, "clip_records": clip_records,
            "clip_first_tick": clip_first_tick, "clip_last_tick": clip_last_tick,
            "clip_first_s": round(clip_first_tick / hz, 4) if clip_first_tick is not None else None,
            "clip_last_s": round(clip_last_tick / hz, 4) if clip_last_tick is not None else None,
            "complete_source": complete, "note": clip_note,
        }
        manifest_sorties.append({**row, "top_events": [{"key": k, "count": n} for k, n in top_events],
                                 "anchor_events": [ev for ev in info["events"] if abs(ev["tick"] - anchor_tick) <= int(0.25 * hz)][:20]})
        csv_sorties.append(row)
        for ev in info["events"]:
            csv_events.append([stem, "event", ev["tick"], ev["time_s"], ev["key"], ev["actor"], ev["target"], ev["part"], ev["value"], ""])
        for tr in info["transitions"]:
            csv_events.append([stem, "transition", tr["tick"], tr["time_s"], tr["key"], "", "", "", "", tr["integrity"]])

    referenced = {Path(s["clip"]).name for s in csv_sorties if s["clip"]}
    for stale in ((out / "clips").glob("*.acr") if args.since_minutes is None else []):
        if stale.name not in referenced:
            stale.unlink()

    sortie_fields = list(csv_sorties[0].keys()) if csv_sorties else ["stem"]
    suffix = "-recent" if args.since_minutes is not None else ""
    with (out / f"sorties{suffix}.csv").open("w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, fieldnames=sortie_fields)
        w.writeheader()
        w.writerows(csv_sorties)
    with (out / f"events{suffix}.csv").open("w", encoding="utf-8", newline="") as f:
        w = csv.writer(f)
        w.writerow(["sortie", "kind", "tick", "time_s", "key", "actor", "target", "part", "value", "integrity"])
        w.writerows(csv_events)

    manifest = {
        "generated_at": datetime.now().strftime("%Y-%m-%dT%H:%M:%S"),
        "version": version, "build": build_info,
        "window_seconds": [args.pre_sec, args.post_sec],
        "total_clip_bytes": total_clip_bytes, "clips_created": clips_created,
        "sorties_total": len(items), "journals_copied": copied_journals,
        "incomplete_journals": incomplete_skipped, "engine_logs_copied": copied_logs,
        "replay_command_template": "PhysicalAirCombat.exe -- --replay=<本片段的绝对路径.acr>",
        "sorties": manifest_sorties,
    }
    (out / f"manifest{suffix}.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(f"sampled {len(items)} sorties ({copied_journals} journals, {clips_created} clips, "
          f"{total_clip_bytes / 1024 / 1024:.1f} MiB clips) -> {out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
