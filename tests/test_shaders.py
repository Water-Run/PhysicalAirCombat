# SPDX-License-Identifier: GPL-3.0-or-later
"""pow() with a negative base is undefined on the GPU and paints black pixels.

A cosine that rounds to -1e-8 was enough to dot every afterburner plume.
Each base must therefore be visibly bounded, or be a name whose definition in
the same file is bounded.
"""
from pathlib import Path
import re
import unittest

SHADERS = Path(__file__).resolve().parents[1]/"native/shaders"
NUMBER = re.compile(r"\d*\.?\d*")
CALL = re.compile(r"(?:max|clamp|abs|fract|length|exp|smoothstep)\(")
# Bounded by construction, checked by hand.
KNOWN = {
    ("fireball.gdshader", "stretch"): "ratio of two positive radii",
    ("works.gdshaderinc", "srgb"): "authored colour multiplied by a positive factor",
}


def bases(text):
    for found in re.finditer(r"\bpow\(", text):
        depth, start = 0, found.end()
        for i in range(start, len(text)):
            c = text[i]
            if c == "(":
                depth += 1
            elif c == ")":
                depth -= 1
            elif c == "," and depth == 0:
                yield found.start(), text[start:i].strip()
                break


def positive(expression):
    """A number, or one bounding call with nothing subtracted after it."""
    if NUMBER.fullmatch(expression):
        return True
    if not CALL.match(expression):
        return False
    depth = 0
    for i, c in enumerate(expression):
        depth += (c == "(")-(c == ")")
        if c == ")" and depth == 0:
            return "-" not in expression[i+1:]
    return False


def bounded(base, text):
    if positive(base) or re.fullmatch(r"1\.0?-clamp\(.*,0\.,1\.\)", base):
        return True
    name = re.fullmatch(r"(1\.0?-)?(\w+)(?:\.\w+)?", base)
    if not name:
        return False
    given = re.findall(rf"\b(?:float|vec3|vec2)\s+{name[2]}\s*=\s*([^;]+);", text)
    if name[1]:  # one minus something that stays between zero and one
        if re.search(rf"uniform\s+float\s+{name[2]}\b", text):
            return True
        return bool(given) and all(re.match(r"(?:clamp|fract|smoothstep)\(", g) for g in given)
    return bool(given) and all(positive(g) or g.startswith("1.-min(1.,") for g in given)


class Powers(unittest.TestCase):
    def test_bases(self):
        loose = []
        for path in sorted(SHADERS.glob("*.gdshader*")):
            if path.suffix not in (".gdshader", ".gdshaderinc"):
                continue
            text = path.read_text("utf8")
            for at, base in bases(text):
                known = any(path.name == file and base.startswith(name) for file, name in KNOWN)
                if not known and not bounded(base, text):
                    loose.append(f"{path.name}:{text.count(chr(10), 0, at)+1}: pow({base}, ...)")
        self.assertEqual(loose, [])

    def test_rule(self):
        self.assertFalse(bounded("core", "float core=.5+.5*cos(x);"))
        self.assertFalse(bounded("sin(x)", ""))
        self.assertFalse(bounded("max(a,0.)-b", ""))
        self.assertFalse(bounded("1.-g", "float g=dot(a,b);"))
        self.assertTrue(bounded("max(core,0.)", ""))
        self.assertTrue(bounded("1.-g", "float g=clamp(dot(a,b),0.,1.);"))


if __name__ == "__main__":
    unittest.main()
