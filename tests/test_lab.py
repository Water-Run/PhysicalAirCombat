# SPDX-License-Identifier: GPL-3.0-or-later
"""Exercise the loopback HTTP controller and real native process without FlightGear."""

from http.client import HTTPConnection
import json
from pathlib import Path
from queue import Queue
import sys
import threading
from types import SimpleNamespace
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import lab

BINARY = None
FRAME = dict(pilot="tab-1", aircraft="MiG-29A", mode=1, center=False,
             motion=None, stick=None, yaw=0, throttle=0.6)


class FlightGearStub:
    def __init__(self):
        self.telemetry = None
        self.commands = Queue()

    def read(self):
        return self.telemetry

    def send(self, *axes):
        self.commands.put(list(axes))

    def close(self):
        pass


class LabTests(unittest.TestCase):
    def setUp(self):
        if BINARY is None:
            self.skipTest("Run tests/test_lab.py with the aircombat-lab binary path")
        # Set the simulation clock explicitly. HTTP and watchdog scheduling
        # still use real time, including on slow or heavily loaded builders.
        self.now = 100.0
        clock = patch.object(lab, "time", SimpleNamespace(monotonic=lambda: self.now))
        clock.start()
        self.addCleanup(clock.stop)
        self.fg = FlightGearStub()
        server = lab.Server(("127.0.0.1", 0), lab.Handler)
        self.addCleanup(server.server_close)
        server.lab = lab.Lab(BINARY, self.fg)
        self.addCleanup(server.lab.close)
        thread = threading.Thread(target=server.serve_forever, args=(0.01,), daemon=True)
        thread.start()
        self.addCleanup(thread.join, 2)
        self.addCleanup(server.shutdown)
        self.port = server.server_port
        self.host = f"127.0.0.1:{self.port}"

    def request(self, path, body=None, *, status=200, **headers):
        connection = HTTPConnection("127.0.0.1", self.port, timeout=3)
        try:
            defaults = {"Host": self.host, "Origin": "http://" + self.host,
                        "Content-Type": "application/json", "Connection": "close"}
            connection.request("GET" if body is None else "POST", path,
                               body, defaults | headers)
            response = connection.getresponse()
            raw = response.read()
            self.assertEqual(response.status, status, raw[:250])
            if response.headers.get_content_type() == "application/json":
                return json.loads(raw)
        finally:
            connection.close()

    def frame(self, status=200, **fields):
        self.now += 0.05
        return self.request("/frame", json.dumps(FRAME | fields), status=status)

    def test_host_origin_and_protocol(self):
        local = f"localhost:{self.port}"
        config = self.request("/config", Host=local, Origin="http://" + local)
        self.assertTrue(config["flightgear"])
        self.assertEqual(set(config["aircraft"]), {"MiG-29A", "F-20", "F-15C", "J-7G", "J-10A", "J-8I", "F-CK-1A", "H-6N", "J-12", "B737-800", "B-52H","Mirage-2000-5","Su-15TM","Lightning-F6"})
        self.request("/config", status=403, Host="example.invalid",
                     Origin="http://example.invalid")
        body = json.dumps(FRAME)
        self.request("/frame", body, status=403, Origin="http://example.invalid")
        self.request("/frame", body, status=403, Host=local)
        self.request("/frame", body, status=403, **{"Content-Type": "text/plain"})
        self.request("/unknown", body, status=403)
        self.request("/unknown", status=404)
        self.frame(pilot="other")  # Blocked requests cannot claim the pilot seat.

    def test_snapshot_validation(self):
        for body in ("", "{", "[]", "{}", json.dumps(FRAME).ljust(1025)):
            with self.subTest(body=body[:10]):
                self.request("/frame", body, status=400)
        for fields in ({"aircraft": "F-5E"}, {"aircraft": "MiG-21bis"}, {"aircraft": "not-a-model"},
                       {"mode": 8}, {"mode": 0}, {"mode": True}, {"pilot": ""},
                       {"pilot": "x" * 65}, {"center": 1}, {"throttle": -0.1},
                       {"throttle": 2}, {"motion": [0, 4]}, {"motion": [1]},
                       {"stick": [True, 0]}, {"stick": [-1.1, 1]}, {"yaw": float("nan")}):
            with self.subTest(fields=fields):
                self.frame(status=400, **fields)
        self.request("/frame", json.dumps(FRAME | {"pilot": "other"}).ljust(1024))

    def test_native_modes_and_axes(self):
        neutral = self.frame(mode=5, center=True, motion=[0.1, 0.6])
        self.assertEqual(neutral["mode"], 5)
        self.assertEqual(neutral["axes"], [0, 0, 0, 0.6])
        roll, pitch, *_ = self.frame(motion=[0.4, 0.3])["axes"]
        self.assertGreater(roll, 0)
        self.assertLess(pitch, 0)
        touched = self.frame(motion=[0.4, 0.3], stick=[-1, 1], yaw=0.3, throttle=0.8)
        self.assertLess(touched["axes"][0], 0)
        self.assertGreater(touched["axes"][1], 0)
        self.assertEqual(touched["axes"][2:], [0.3, 0.8])
        self.assertEqual(self.frame(aircraft="F-20", mode=5)["mode"], 1)
        self.assertEqual(self.frame(aircraft="F-20", mode=7)["mode"], 7)
        self.assertEqual(self.frame(aircraft="F-20", mode=5)["mode"], 7)

    def test_telemetry_gate_and_loss(self):
        self.assertIsNone(self.frame(stick=[1, 0])["telemetry"])
        self.assertTrue(self.fg.commands.empty())
        self.fg.telemetry = {"speed": 350, "altitude": 2000, "roll": 0, "pitch": 0, "heading": 90}
        result = self.frame(stick=[1, -1], yaw=1, throttle=0.85)
        self.assertEqual(result["telemetry"], self.fg.telemetry)
        self.assertEqual(self.fg.commands.get_nowait(), result["axes"])
        self.fg.telemetry = None
        self.frame(stick=[1, 1], throttle=0.2)
        self.assertEqual(self.fg.commands.get_nowait(), [0, 0, 0, 0.85])
        self.frame(stick=[1, 1])
        self.assertTrue(self.fg.commands.empty())

    def test_tab_conflict_and_watchdog(self):
        self.fg.telemetry = {"speed": 300}
        first = self.frame(stick=[1, -1], yaw=-1, throttle=0.75)
        self.assertEqual(self.fg.commands.get_nowait(), first["axes"])
        self.assertEqual(self.frame(status=409, pilot="tab-2")["error"], "busy")
        self.assertTrue(self.fg.commands.empty())
        self.now += 1
        # No HTTP requests while the first tab is disconnected.
        self.assertEqual(self.fg.commands.get(timeout=2), [0, 0, 0, 0.75])
        resumed = self.frame(pilot="tab-2", motion=[0.8, 0.5])
        self.assertEqual(resumed["axes"], [0, 0, 0, 0.6])
        self.assertEqual(self.fg.commands.get_nowait(), resumed["axes"])


if __name__ == "__main__":
    if len(sys.argv) < 2:
        raise SystemExit("usage: python -B tests/test_lab.py <aircombat-lab>")
    BINARY = Path(sys.argv.pop(1)).resolve()
    unittest.main()
