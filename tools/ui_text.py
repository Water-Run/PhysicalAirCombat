# SPDX-License-Identifier: GPL-3.0-or-later
"""List interface strings that still show Chinese in the other languages.

Reads the literals in native/*.gd and applies the same splitting rules as
native/ui_language.gd. Counts per file are a ratchet stored beside the
catalogue: they may only go down. Long manual articles are listed apart,
because their translations live with the articles.
"""
import argparse
from collections import defaultdict
import json
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
LIMITS = "native/ui_text_limits.json"
HAN = re.compile(r"[\u3400-\u9fff]")
JOINERS = ["    /    ", "  /  ", "   /   ", "    ·    ", "  ·  ", " · ", "    ", "  ", " / ", "\n", "…"]
STRING = re.compile(r'"((?:[^"\\\n]|\\.)*)"')
# Prompts and tool descriptions for the language model are not interface text.
# The two word lists carry their own eight columns.
OUTSIDE = {"native/ui_catalog.gd", "native/ui_language.gd", "native/zh_script.gd",
           "native/components/words.gd", "native/launcher/words.gd"}
OUTSIDE_FOLDERS = ("native/dsh/", "native/tests/")
ARTICLE = 60


def unescape(text):
    return text.replace("\\n", "\n").replace("\\t", "\t").replace('\\"', '"').replace("\\\\", "\\")


def catalogue(root):
    words = {}
    for line in (root/"native/ui_catalog.gd").read_text("utf8").splitlines():
        cells = [unescape(c) for c in STRING.findall(line)]
        if len(cells) == 8 and line.lstrip().startswith('"'):
            words[cells[0]] = cells[1]
    return words


def component(text, words):
    if text in words:
        return words[text]
    key = text.strip()
    if not key:
        return text
    if key in words:
        return text.replace(key, words[key])
    fields = key.split(" ")
    if len(fields) == 1:
        return text
    return text.replace(key, " ".join(words.get(f, f) for f in fields))


def translate(text, words, start=0):
    if text in words:
        return words[text]
    for j in range(start, len(JOINERS)):
        if JOINERS[j] in text:
            return JOINERS[j].join(translate(p, words, j+1) if p else p for p in text.split(JOINERS[j]))
    return component(text, words)


def survey(root):
    words = catalogue(root)
    found = defaultdict(set)
    for path in sorted((root/"native").rglob("*.gd")):
        name = path.relative_to(root).as_posix()
        if name in OUTSIDE or name.startswith(OUTSIDE_FOLDERS):
            continue
        source = re.sub(r"(?m)^\s*#.*$", "", path.read_text("utf8"))
        for raw in STRING.findall(source):
            text = unescape(raw)
            if HAN.search(text) and len(text) <= ARTICLE and HAN.search(translate(text, words)):
                found[name].add(text)
    return words, found


def main(argv=None):
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("action", choices=("check", "report", "tighten"))
    cli.add_argument("files", nargs="*", help="limit the report to these files")
    cli.add_argument("--root", type=Path, default=ROOT)
    options = cli.parse_args(argv)
    words, found = survey(options.root)
    now = {name: len(texts) for name, texts in found.items()}
    store = options.root/LIMITS
    limits = json.loads(store.read_text("utf8")) if store.is_file() else None
    if options.action == "report":
        for name, texts in sorted(found.items(), key=lambda pair: -len(pair[1])):
            if options.files and name not in options.files:
                continue
            print(f"{name}: {len(texts)}")
            if options.files:
                print("\n".join("  "+t.replace("\n", "\\n") for t in sorted(texts)))
        print(f"{sum(now.values())} untranslated, {len(words)} in the catalogue")
        return 0
    grown = [f"{name}: {n} untranslated strings, limit {(limits or {}).get(name, 0)}"
             for name, n in now.items() if limits is not None and n > limits.get(name, 0)]
    if grown:
        print("\n".join(grown), file=sys.stderr)
        return 1
    if options.action == "tighten":
        store.write_text(json.dumps(now, indent=2, sort_keys=True)+"\n", "utf8")
    elif limits is None:
        print("run tighten first", file=sys.stderr)
        return 1
    print(f"{sum(now.values())} untranslated in {len(now)} files")
    return 0


if __name__ == "__main__":
    sys.exit(main())
