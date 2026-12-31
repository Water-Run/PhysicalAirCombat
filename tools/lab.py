# SPDX-License-Identifier: GPL-3.0-or-later
"""Serve the touch/gyro instrument on loopback. No third-party modules."""
import argparse
import json
import math
import subprocess
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from socketserver import TCPServer

ROOT = Path(__file__).resolve().parents[1]
ASSETS = {
    "/": ("index.html", "text/html"),
    "/mark.svg": ("../native/aircombat.svg", "image/svg+xml"),
    "/panel.css": ("panel.css", "text/css"),
    **{f"/{name}.mjs": (f"{name}.mjs", "text/javascript")
       for name in ("panel", "motion", "sky", "hud")},
}


def axis(value, limit=1):
    if type(value) not in (float, int) or not -limit <= value <= limit:
        raise ValueError("invalid axis")
    return value


def pair(values, limit):
    if values is None:
        return [0, 0, 0]
    if type(values) is not list or len(values) != 2:
        raise ValueError("invalid axis pair")
    return [1, axis(values[0], limit), axis(values[1], limit)]


class Lab:
    """One local pilot. Keep the control process alive between sensor events."""

    def __init__(self, binary, fg=None):
        self.fg = fg
        self.lock = threading.Lock()
        self.owner = None
        self.active = False
        self.last = -math.inf
        self.child = subprocess.Popen([str(binary)], stdin=subprocess.PIPE,
                                      stdout=subprocess.PIPE, text=True, encoding="ascii")
        self.aircraft = {}
        for line in self.child.stdout:
            if line.strip() == "ready":
                break
            name, mask = line.split()
            if int(mask):
                self.aircraft[name] = int(mask)
        else:
            self.close()
            raise RuntimeError("Native input process failed to start")

    def release(self):
        if self.active:
            # Return the flight surfaces to neutral. Do not cut engine power.
            self.fg.send(0, 0, 0, self.throttle)
            self.active = False

    def watchdog(self):
        with self.lock:
            if time.monotonic() - self.last > 0.5:
                self.release()

    def close(self):
        with self.lock:
            self.release()
            if self.fg:
                self.fg.close()
            self.child.stdin.close()
            self.child.wait(timeout=3)
            self.child.stdout.close()

    def frame(self, data):
        if type(data) is not dict:
            raise ValueError("expected snapshot")
        name, mode, owner = data["aircraft"], data["mode"], data["pilot"]
        if (not isinstance(name, str) or name not in self.aircraft or
                type(mode) is not int or not 1 <= mode <= 7 or
                type(data["center"]) is not bool or
                not isinstance(owner, str) or not 1 <= len(owner) <= 64):
            raise ValueError("invalid snapshot")
        args = [int(data["center"]), *pair(data["motion"], math.pi), *pair(data["stick"], 1),
                axis(data["yaw"]), axis(data["throttle"])]
        if args[-1] < 0:
            raise ValueError("invalid throttle")
        with self.lock:
            now = time.monotonic()
            if now - self.last <= 0.5 and owner != self.owner:
                return None
            self.owner, self.last = owner, now
            print(name, mode, now, *args, file=self.child.stdin, flush=True)
            selected, *values = self.child.stdout.readline().split()
            axes = list(map(float, values))
            telemetry = self.fg.read() if self.fg else None
            if telemetry is not None:
                self.fg.send(*axes)
                self.active = True
                self.throttle = axes[3]
            else:
                self.release()
            return {"mode": int(selected), "axes": axes, "telemetry": telemetry}


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass  # Suppress per-frame logging.

    def respond(self, payload, mime="application/json", status=200):
        if not isinstance(payload, bytes):
            payload = json.dumps(payload, allow_nan=False).encode()
        self.send_response(status)
        self.send_header("Content-Type", mime + "; charset=utf-8")
        self.send_header("Content-Length", str(len(payload)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Frame-Options", "DENY")
        self.end_headers()
        self.wfile.write(payload)

    def local(self):
        port = self.server.server_port
        host = self.headers.get("Host")
        return (host in (f"127.0.0.1:{port}", f"localhost:{port}") and
                self.headers.get("Origin", f"http://{host}") == f"http://{host}")

    def do_GET(self):
        if not self.local():
            return self.send_error(403)
        if self.path == "/config":
            lab = self.server.lab
            return self.respond({"aircraft": lab.aircraft, "flightgear": lab.fg is not None})
        if self.path not in ASSETS:
            return self.send_error(404)
        name, mime = ASSETS[self.path]
        self.respond((ROOT / "web" / name).read_bytes(), mime)

    def do_POST(self):
        allowed = self.local() and self.path == "/frame" and self.headers.get_content_type() == "application/json"
        try:
            length = int(self.headers.get("Content-Length", 0))
            # WinSock can reset an HTTP connection closed with unread data,
            # masking the rejection status. Discard a bounded, declared body
            # without dispatching it. Large or streamed bodies are not read.
            if not allowed or length > 1024:
                if 0 < length <= 4096 and not self.headers.get("Transfer-Encoding"):
                    self.rfile.read(length)
                return self.send_error(403 if not allowed else 400)
            if not 1 <= length <= 1024:
                raise ValueError("invalid length")
            frame = self.server.lab.frame(json.loads(self.rfile.read(length)))
        except (ValueError, KeyError, RecursionError):
            return self.send_error(400)
        if frame is None:
            return self.respond({"error": "busy"}, status=409)
        self.respond(frame)


class Server(ThreadingHTTPServer):
    def server_bind(self):
        # HTTPServer asks for the full host name here. That lookup can take
        # seconds on some machines, and a loopback server has no use for it.
        TCPServer.server_bind(self)
        self.server_name, self.server_port = self.server_address[:2]

    def service_actions(self):
        self.lab.watchdog()


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--port", type=int, default=8765)
    cli.add_argument("--binary", type=Path, help="Path to the aircombat-lab executable")
    cli.add_argument("--flightgear", action="store_true", help="Enable local FlightGear UDP I/O")
    args = cli.parse_args()
    binary = args.binary or next((base / exe for base in
                                  (ROOT/"build", ROOT/"build"/"Release", ROOT/"build"/"Debug")
                                  for exe in ("aircombat-lab", "aircombat-lab.exe")
                                  if (base / exe).is_file()), None)
    if not binary or not binary.is_file():
        cli.error("Build aircombat-lab in build/ first, or specify --binary PATH")
    fg = None
    with Server(("127.0.0.1", args.port), Handler) as server:
        if args.flightgear:
            from flightgear import FlightGear
            fg = FlightGear()
        server.lab = Lab(binary.resolve(), fg)
        print(f"PhysicalAirCombat | http://127.0.0.1:{server.server_port}/ | "
              f"{'FlightGear UDP' if fg else 'input preview'}", flush=True)
        try:
            server.serve_forever(poll_interval=0.05)
        except KeyboardInterrupt:
            pass
        finally:
            server.lab.close()


if __name__ == "__main__":
    main()
