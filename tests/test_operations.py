# SPDX-License-Identifier: GPL-3.0-or-later
"""One operation, one name and one set of values at every entry point.

Compares the simulator's own command vocabulary with the shared list in
native/operations.gd, the online room, the key bindings, the control panel,
the agent and the event log.
"""
import ast
from contextlib import redirect_stdout
import io
import re
from pathlib import Path
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/"tools"))
import ui_text  # noqa: E402

STRINGS = re.compile(r'"((?:[^"\\]|\\.)*)"')
# Sent continuously by the head tracker or by a held key. Not listed for players.
STREAMED = {"look_az", "look_el", "eject_hold"}


def read(name):
    return (ROOT/name).read_text("utf8")


def block(text, start, end):
    begin = text.index(start)+len(start)
    return text[begin:text.index(end, begin)]


def operations():
    rows = re.findall(r'^    "(\w+)":\[([^\]]*)\]', block(read("native/operations.gd"), "const LIST:={\n", "\n## Physical"), re.M)
    return {key: STRINGS.findall(cells) for key, cells in rows}


def sends():
    return dict(re.findall(r'"(\w+)":"(\w+)"', block(read("native/operations.gd"), "const SENDS:={", "}")))


def simulator():
    """Commands handled by the aircraft and by the world around it."""
    aircraft = block(read("src/flight.cpp"), "void AircraftSlot::command(", "\n}\n")
    found = set(re.findall(r'key\s*==\s*"(\w+)"', aircraft))
    for name in ("src/world.cpp", "src/interface.cpp"):
        found |= set(re.findall(r'(?:key|name|k|command)\s*==\s*"(\w+)"', read(name)))
    return found


def room():
    tree = ast.parse(read("server/room.py"))
    for node in tree.body:
        if isinstance(node, ast.Assign) and getattr(node.targets[0], "id", "") == "BUTTONS":
            return eval(compile(ast.Expression(node.value), "room", "eval"), {"frozenset": frozenset, "range": range})
    raise AssertionError("room.py has no BUTTONS")


def actions():
    text = block(read("native/hardware.gd"), "ACTIONS:=APPS.register({", "},false)")
    return dict(re.findall(r'"(\w+)":"([^"]+)"', text))


class Operations(unittest.TestCase):
    # These events report what happened to the aircraft, not the operation.
    OTHER_EVENTS = ("canopy", "jettison_tanks", "power", "eject", "mode")

    def setUp(self):
        self.list = operations()

    def test_list(self):
        self.assertGreater(len(self.list), 40)
        for column in (0, 2):
            values = [row[column] for row in self.list.values()]
            self.assertEqual(len(values), len(set(values)), "duplicate name or verb")

    def test_simulator(self):
        aircraft = block(read("src/flight.cpp"), "void AircraftSlot::command(", "\n}\n")
        own = set(re.findall(r'key\s*==\s*"(\w+)"', aircraft))-STREAMED-{"engine10"}
        self.assertEqual(own-set(self.list), set(), "simulator commands nobody can reach")
        engines = {k for k in self.list if re.fullmatch(r"engine\d+", k)}
        self.assertEqual(set(self.list)-engines-simulator(), set(), "listed, but the simulator has no such command")

    def test_room(self):
        self.assertEqual(set(self.list)-room(), set(), "the online room rejects these")

    def test_orders(self):
        text = read("native/input.gd")
        body = block(text, "func button(key:String) -> void:", "\nfunc _take_manual_levers")
        sent = set(re.findall(r'order\("(\w+)"', text))
        self.assertEqual(sent-set(self.list)-STREAMED, set())
        # Everything with a key either sends its own id or is mapped in SENDS.
        for key, target in sends().items():
            self.assertIn(target, self.list)
            self.assertIn(f'"{key}"', body)

    def test_names(self):
        # A label may add a hint, such as "cycle" or "press three times". It must keep the shared word.
        alias = sends()
        labels = actions()
        wrong = []
        for key, label in labels.items():
            if key in self.list and label != self.list[key][0] and self.list[key][1] not in label:
                wrong.append(f"binding {key}: {label} / {self.list[key][1]}")
            elif key in ("store", "track") and self.list[alias[key]][1] not in label:
                wrong.append(f"binding {key}: {label}")
        events = dict(re.findall(r'"(\w+)":"([^"]+)"', block(read("native/flight_history.gd"), "const EVENTS:={", "}")))
        for key, label in events.items():
            if key in self.list and key not in self.OTHER_EVENTS and label != self.list[key][0] and self.list[key][1] not in label:
                wrong.append(f"event {key}: {label} / {self.list[key][1]}")
        self.assertEqual(wrong, [])

    def test_panel(self):
        # The control panel may only spell out wording that has no operation.
        text = read("native/overlay.gd")
        own = dict(re.findall(r'"(\w+)":"([^"]+)"', block(text, "const PANEL_ONLY:={", "}")))
        self.assertEqual(set(own) & set(self.list), set())
        spelled = {self.list[k][1] for k in self.list}
        panel = text[text.index("func _build_panel"):text.index("func set_aids")]
        pairs = re.findall(r'\["([^"]+)","(\w+)"\]', panel)
        self.assertEqual([p for p in pairs if p[0] in spelled], [])

    def test_agent(self):
        text = read("native/dsh/dsh_tools.gd")
        self.assertIn("COMMANDS.SWITCHES.keys()", text)
        self.assertIn("OPERATIONS.console()", read("native/console/commands.gd"))

    def test_refusals(self):
        # Each reason the simulator gives has a sentence in every language.
        body = block(read("src/flight.cpp"), "AircraftSlot::refusal(", "\n}\n")
        named = set(re.findall(r'key\s*==\s*"(\w+)"', body))
        self.assertEqual(named-set(self.list), set())
        reasons = set(re.findall(r'"(\w+)"', re.sub(r'key\s*==\s*"\w+"', "", body)))
        words = dict(re.findall(r'^    "refused_(\w+)":\[(.*)\],?$', read("native/components/words.gd"), re.M))
        self.assertEqual(reasons, set(words))
        for key, cells in words.items():
            row = STRINGS.findall(cells)
            self.assertEqual(len(row), 8, key)
            self.assertTrue(all("{0}" in cell for cell in row), key)

    def test_languages(self):
        # Every operation reads in all interface languages, and no file gains untranslated text.
        words = ui_text.catalogue(ROOT)
        names = {t for row in self.list.values() for t in row[:2]}
        self.assertEqual(names-set(words), set())
        with redirect_stdout(io.StringIO()):
            self.assertEqual(ui_text.main(["check"]), 0)

    def test_switch_words(self):
        """A switch that is off reads "off" in every language, never "close"."""
        rows = re.findall(r'^    "([^"]+)":(\[.*\]),$', (ROOT/"native/ui_catalog.gd").read_text("utf8"), re.M)
        words = {key: ast.literal_eval(value) for key, value in rows}
        for off, on in [("关闭", "开启"), ("关闭", "已启用"), ("关闭", "已开启")]:
            self.assertEqual((words[off][0], len(words[off]), len(words[on])), ("Off", 7, 7))
            for state, other, shut in zip(words[off], words[on], words["关闭图片"]):
                self.assertNotIn(state, (other, shut))
        # Buttons that carry the closing cross need the other word.
        for path in (ROOT/"native").rglob("*.gd"):
            for line in path.read_text("utf8").splitlines():
                if "C.button(" in line and '"close"' in line:
                    self.assertNotIn('"关闭"', line, path.name)


if __name__ == "__main__":
    unittest.main()
