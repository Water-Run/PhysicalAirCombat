# SPDX-License-Identifier: GPL-3.0-or-later
"""Exercise the actual loopback protocol without starting a simulator."""

import socket
import sys
import time
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from flightgear import FlightGear, _decode


class ProtocolTests(unittest.TestCase):
    def test_xml_contract(self):
        root = ET.parse(ROOT / "integrations/flightgear/aircombat.xml").getroot()
        self.assertEqual(root.tag, "PropertyList")
        inputs = root.find("generic/input")
        outputs = root.find("generic/output")
        for channel in (inputs, outputs):
            self.assertEqual(channel.findtext("line_separator"), "newline")
            self.assertEqual(channel.findtext("var_separator"), ",")
            self.assertEqual([c.text for c in channel.findall("chunk/type")], ["double"] * 5)
        self.assertEqual([c.text for c in inputs.findall("chunk/node")], [
            "/controls/flight/aileron", "/controls/flight/elevator",
            "/controls/flight/rudder", "/controls/engines/engine[0]/throttle",
            "/controls/engines/engine[1]/throttle",
        ])
        self.assertEqual([c.text for c in outputs.findall("chunk/node")], [
            "/orientation/roll-deg", "/orientation/pitch-deg",
            "/orientation/heading-deg", "/position/altitude-ft", "/velocities/airspeed-kt",
        ])
        self.assertEqual([c.text for c in outputs.findall("chunk/format")], ["%.6f"] * 5)

    def test_bad_data(self):
        for packet in (
            b"", b"oops\n", b"1,2,3,4\n", b"1,2,3,4,5,6\n",
            b"1,2,3,4,5", b"1,2,3,4,5\n1,2,3,4,5\n", b"1_2,2,3,4,5\n",
            b"NaN,2,3,4,5\n", b"1,2,3,inf,5\n", b"1,2,\xff,4,5\n",
            b"181,0,0,0,0\n", b"0,-91,0,0,0\n", b"0,0,361,0,0\n",
            b"0,0,0,1e40,0\n", b"0,0,0,0,-1\n",
        ):
            with self.subTest(packet=packet):
                self.assertIsNone(_decode(packet))


class LoopbackTests(unittest.TestCase):
    def setUp(self):
        self.fg = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.addCleanup(self.fg.close)
        self.fg.bind(("127.0.0.1", 0))
        self.fg.settimeout(1)
        self.bridge = FlightGear(control_port=self.fg.getsockname()[1], telemetry_port=0)
        self.addCleanup(self.bridge.close)
        self.destination = ("127.0.0.1", self.bridge.telemetry_port)

    def await_roll(self, expected):
        deadline = time.monotonic() + 1
        while time.monotonic() < deadline:
            state = self.bridge.read()
            if state and state["roll"] == expected:
                return state
            time.sleep(0.005)
        self.fail("No matching UDP telemetry")

    def test_controls(self):
        self.bridge.send(0.25, 0.5, -0.125, 0.875)
        self.assertEqual(self.fg.recv(128), b"0.250000,-0.500000,-0.125000,0.875000,0.875000\n")
        self.bridge.send(-2, -2, 2, 1.1)
        self.assertEqual(self.fg.recv(128), b"-1.000000,1.000000,1.000000,1.000000,1.000000\n")
        with self.assertRaises(ValueError):
            self.bridge.send(float("nan"), 0, 0, 0)

    def test_snapshots_expire_and_recover(self):
        self.assertIsNone(self.bridge.read())
        self.fg.sendto(b"0" * 2048 + b"\n", self.destination)
        self.fg.sendto(b"2,1,0,300,80\n", self.destination)
        self.fg.sendto(b"-30.5,3,180,1010,150.25\n", self.destination)
        state = self.await_roll(-30.5)
        self.assertEqual(state, dict(roll=-30.5, pitch=3, heading=180, altitude=1010, speed=150.25))
        state["roll"] = 90
        self.assertEqual(self.bridge.read()["roll"], -30.5)
        time.sleep(0.3)
        self.fg.sendto(b"0,0,0,0,NaN\n", self.destination)
        time.sleep(0.25)
        self.assertIsNone(self.bridge.read())
        self.fg.sendto(b"60,-10,0,-20,75\n", self.destination)
        self.assertEqual(self.await_roll(60)["altitude"], -20)
        self.bridge.close()
        self.assertIsNone(self.bridge.read())
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as check:
            check.bind(self.destination)


if __name__ == "__main__":
    unittest.main()
