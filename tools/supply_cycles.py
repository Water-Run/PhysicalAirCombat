# SPDX-License-Identifier: GPL-3.0-or-later
"""FlightRuntime accessory checks with real controls, no display or profile."""
from argparse import ArgumentParser
from math import isclose
from pathlib import Path

from host import Simulator


def config(model, hz):
    return dict(aircraft=model, scenario=0, runway=0, weather=0, assist=False, assistLevel=0,
                physicsHz=hz, loadout=3, fuel=.75, hour=11., sandbox=1, testHeight=2400.,
                testSpeed=118., testSink=0., testBank=0., testPitch=1., testGear=False)


def check_current(state):
    electric = state["electrical"]
    generated = sum(state["generated"])
    assert isclose(generated + electric["batteryA"], state["current"] + electric["faultA"], abs_tol=1e-7)
    assert isclose(state["current"] * state["volts"], electric["loadW"], abs_tol=.0002)
    assert isclose(generated * electric["sourceV"], electric["generatorW"], abs_tol=.0002)


def check_hot(sim, model):
    setup = config(model, 480)
    setup.update(testHeight=1200., testSpeed=142.)
    initial = sim.start(**setup)["state"]
    assert initial["pressure"] == [1., 1.] and min(initial["reserveL"]) > 0
    state = sim.frame(25)["state"]
    check_current(state)
    assert state["electrical"]["charge"] == 1. and state["electrical"]["batteryA"] == 0.
    print(f'{model} initial {initial["reserveL"][0]:.4f} L per circuit, '
          f'tick 25 bus {state["current"]:.2f} A, generators {sum(state["generated"]):.2f} A')


def check_cycle(sim, hz):
    initial = sim.start(**config("MiG-29A", hz))
    assert initial["hz"] == hz and initial["own"]["legs"] == [0., 0., 0.]
    extension = retraction = None
    flow = {}
    for i in range(42):
        buttons = [["gear", 1], ["level", 1]] if i == 0 else [["gear", 0]] if i == 18 else []
        frame = sim.frame(hz // 2, axes={"throttle": .43}, buttons=buttons)
        time = (i + 1) * .5
        assert frame["tick"] == round(time * hz) and frame["own"]["end"] == 0
        own, state = frame["own"], frame["state"]
        check_current(state)
        assert state["gearDown"] == (time <= 9.) and state["gearLock"] == 0
        assert min(state["pressure"]) > .98
        assert all(isclose(leg, own["gear"], abs_tol=.0001) for leg in own["legs"])
        if time <= 9. and min(own["legs"]) > .99999 and extension is None:
            extension = time
        if time > 9. and max(own["legs"]) < .00001 and retraction is None:
            retraction = time - 9.
        flow[time] = state["hydraulics"]["actuatorLps"][0]
    assert extension and retraction
    assert flow[5.] > flow[9.] + .15 and flow[15.] > flow[21.] + .12
    print(f'MiG-29A {hz} Hz, stroke sampled at 0.5 s, down {extension:g} s, up {retraction:g} s, '
          f'main actuator flow {flow[5.]:.4f} / {flow[9.]:.4f} / {flow[15.]:.4f} / {flow[21.]:.4f} L/s')
    return extension, retraction


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("library", type=Path)
    parser.add_argument("--rates", nargs="+", type=int, choices=(30, 120, 360, 480, 720),
                        default=[30, 120, 360, 480, 720])
    args = parser.parse_args()
    with Simulator(args.library) as sim:
        for model in ("F-20", "MiG-29A", "B737-800"):
            check_hot(sim, model)
        results = [check_cycle(sim, hz) for hz in args.rates]
        assert len(set(results)) == 1, results


if __name__ == "__main__":
    main()
