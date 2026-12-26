# SPDX-License-Identifier: GPL-3.0-or-later
"""Loopback adapter for integrations/flightgear/aircombat.xml."""

import math
import socket
import threading
import time


_HOST = "127.0.0.1"
_FIELDS = ("roll", "pitch", "heading", "altitude", "speed")
_MAX_AGE = 0.5


def _decode(packet):
    """Accept one complete line in the lab's fixed-wing flight envelope."""
    if not packet.endswith(b"\n") or b"\n" in packet[:-1] or b"_" in packet:
        return None
    try:
        values = tuple(map(float, packet.split(b",")))
    except ValueError:
        return None
    if len(values) != len(_FIELDS) or not all(map(math.isfinite, values)):
        return None
    roll, pitch, heading, altitude, speed = values
    if abs(roll) > 180 or abs(pitch) > 90 or not 0 <= heading <= 360:
        return None
    if not -5000 <= altitude <= 200000 or not 0 <= speed <= 5000:
        return None
    return dict(zip(_FIELDS, values))


class FlightGear:
    """Keep telemetry age tied to arrival, even when the UI stops polling."""

    def __init__(self, control_port=5500, telemetry_port=5501):
        self._destination = (_HOST, control_port)
        self._latest = None
        self._lock = threading.Lock()
        self._stop = threading.Event()
        self._socket = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            self._socket.bind((_HOST, telemetry_port))
            self.telemetry_port = self._socket.getsockname()[1]
            self._socket.settimeout(0.05)
            self._receiver = threading.Thread(target=self._receive, daemon=True)
            self._receiver.start()
        except BaseException:
            self._socket.close()
            raise

    def _receive(self):
        while not self._stop.is_set():
            try:
                packet = self._socket.recv(512)
            except (socket.timeout, ConnectionResetError):
                # Windows reports a previous send to an unopened UDP port here.
                continue
            except OSError as error:
                # Windows raises WSAEMSGSIZE on oversized datagrams.
                if getattr(error, "winerror", None) == 10040:
                    continue
                raise
            if len(packet) >= 512:
                continue
            state = _decode(packet)
            if state is not None:
                with self._lock:
                    self._latest = (time.monotonic(), state)

    def read(self):
        """Return the latest fresh snapshot in deg, deg, deg, ft and kt."""
        with self._lock:
            latest = self._latest
        if latest is None or time.monotonic() - latest[0] > _MAX_AGE:
            return None
        return latest[1].copy()

    def send(self, roll, pitch, yaw, throttle):
        """Map positive right roll, nose up and right rudder to FlightGear."""
        if not all(map(math.isfinite, (roll, pitch, yaw, throttle))):
            raise ValueError("flight controls must be finite")
        axes = [max(-1, min(1, value)) for value in (roll, -pitch, yaw)]
        power = max(0, min(1, throttle))
        line = ",".join(f"{value:.6f}" for value in (*axes, power, power))
        self._socket.sendto((line + "\n").encode("ascii"), self._destination)

    def close(self):
        self._stop.set()
        self._receiver.join()
        self._socket.close()
        with self._lock:
            self._latest = None
