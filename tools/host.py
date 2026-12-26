# SPDX-License-Identifier: GPL-3.0-or-later
"""Single-owner offline simulator. Also used by the authoritative multiplayer service."""
from __future__ import annotations

import ctypes
import json
from pathlib import Path
import sys
from typing import Any

BASE = Path(__file__).resolve().parents[1]


class Rejected(ValueError):
    """Input was rejected without exiting the simulator."""


def library() -> Path:
    names = ("libaircombat_host.dll", "aircombat_host.dll", "libaircombat_host.so", "libaircombat_host.dylib")
    for directory in ("build-sim", "build", "out/server"):
        for variant in ("", "Release", "Debug"):
            for filename in names:
                candidate = BASE / directory / variant / filename
                if candidate.is_file():
                    return candidate
    raise FileNotFoundError("Build aircombat_host or pass its full library path")


class Simulator:
    def __init__(self, dll: Path | str | None = None, data: Path | str | None = None):
        self.lib = ctypes.CDLL(str(Path(dll or library()).resolve()))
        self.lib.ac_open.argtypes = [ctypes.c_char_p]
        self.lib.ac_open.restype = ctypes.c_void_p
        self.lib.ac_request.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
        self.lib.ac_request.restype = ctypes.c_char_p
        self.lib.ac_close.argtypes = [ctypes.c_void_p]
        self.lib.ac_close.restype = None
        path = Path(data or BASE/"data").resolve()
        self.handle = self.lib.ac_open(path.as_posix().encode("utf8"))
        if not self.handle:
            raise RuntimeError(f"Cannot open simulator data directory {path}")

    def request(self, op: str, **fields: Any) -> dict:
        if not self.handle:
            raise RuntimeError("Session closed")
        payload = json.dumps(dict(fields, op=op), separators=(",", ":"), allow_nan=False).encode("utf8")
        data = json.loads(self.lib.ac_request(self.handle, payload))
        if not data["ok"]:
            raise Rejected(data.get("error", "Command rejected"))
        return data

    def start(self, **config: Any) -> dict:
        return self.request("start", config=config)

    def frame(self, steps=1, slot=0, *, axes=None, buttons=(), **extra: Any) -> dict:
        if axes is not None:
            extra["axes"] = axes
        return self.request("frame", slot=slot, steps=steps, buttons=buttons, **extra)

    def close(self):
        if self.handle:
            self.lib.ac_close(self.handle)
            self.handle = None

    def __enter__(self):
        return self

    def __exit__(self, *args):
        self.close()


def main() -> None:
    # Line-oriented JSON allows piping a deterministic local exercise from
    # other languages. This is a trusted local interface, never an HTTP handler.
    with Simulator() as sim:
        for line in sys.stdin:
            try:
                result = sim.request(**json.loads(line))
            except (TypeError, ValueError) as exc:
                result = {"ok": False, "error": str(exc)}
            print(json.dumps(result, separators=(",", ":")), flush=True)


if __name__ == "__main__":
    main()
