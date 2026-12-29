# SPDX-License-Identifier: GPL-3.0-or-later
"""Runway-relative position and extended landing gear in the editor and live frame."""
import argparse
import json
import math
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from host import Simulator


def along(rwy, p):
    lat = math.radians(rwy["lat"])
    h = math.radians(rwy["heading"])
    n = 6378137 / math.sqrt(1. - .00669437999014 * math.sin(lat)**2)
    m = n * (1. - .00669437999014) / (1. - .00669437999014 * math.sin(lat)**2)
    x = math.radians(p[1] - rwy["lon"]) * n * math.cos(lat)
    y = math.radians(p[0] - rwy["lat"]) * m
    return x * math.sin(h) + y * math.cos(h)


def main(library):
    fields = json.loads((ROOT / "data/airfields.json").read_text("utf8"))
    profiles = json.loads((ROOT / "data/fleet.json").read_text("utf8"))
    common = dict(aircraft="B737-800", scenario=0, weather=0, loadout=3, assist=False,
                  assistLevel=0, physicsHz=480, fuel=.75)
    conditions = dict(sandbox=1, testGear=True, testFlaps=1., testBank=0., testPitch=3.4,
                      testSpeed=82., testPower=.39, testHeight=235., testSink=4.29)
    count = 0
    with Simulator(library) as sim:
        for i, field in enumerate(fields):
            for opt, expected in [
                (dict(scenario=3), -6800.),
                (dict(conditions, testFinalDistanceM=4200.), -4200.),
            ]:
                options = common | opt | dict(runway=i)
                plan = sim.request("departure", config=options)
                result = sim.start(**options)
                pos = result["own"]["position"]
                assert plan["allowed"] and abs(plan["along"] - expected) < 1., (field, plan)
                assert abs(along(field, pos)-expected) < 8., (field["id"],expected,pos)
                assert abs(pos[2]-plan["position"][2]) < .2, (field["id"],pos,plan)
                assert min(result["own"]["legs"]) > .99
                count += 1
        print(count, "approaches before threshold", flush=True)
        for key, profile in profiles.items():
            gear = ROOT / "data/gear" / (key + ".json")
            if not gear.exists():
                continue
            options = common | conditions | dict(aircraft=key, runway=2, testTouchdown=True,
                      testHeight=4., testPitch=3.4, testSink=1.1, testGear=False)
            plan = sim.request("departure", config=options)
            frame = sim.start(**options)
            pos = frame["own"]["position"]
            assert abs(along(fields[2],pos)-240.) < 2., (key,pos)
            assert min(frame["own"]["legs"]) > .99
            assert abs(pos[2]-plan["position"][2]) < .2
            assert frame["own"]["end"] == 0
            assert 1. < pos[2] - plan["ground"] < 12.
            if key == "B737-800":
                angle = math.radians(options["testPitch"])
                height, _, aft, _ = profile["contact_m"]
                clearance = pos[2] - plan["ground"] - height*math.cos(angle) - aft*math.sin(angle)
                assert abs(clearance-.55) < .02, (key,clearance)
                print("B737-800 main wheel clearance",round(clearance,4),flush=True)
            count += 1
        print(count,"runway-relative starts passed",flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("library", type=Path)
    main(parser.parse_args().library.resolve())
