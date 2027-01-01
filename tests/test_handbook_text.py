# SPDX-License-Identifier: GPL-3.0-or-later
"""Validate the handbook's bilingual content in addition to the UI catalogue."""
import csv
import json
from pathlib import Path
import re
import unittest

NATIVE = Path(__file__).resolve().parents[1] / "native"


def unique(items):
    result = dict(items)
    if len(result) != len(items):
        raise ValueError("Duplicate handbook key")
    return result


def read(name):
    return (NATIVE / name).read_text(encoding="utf-8")


def article(name):
    return json.loads(read("handbook/" + name + ".json"), object_pairs_hook=unique)


class HandbookText(unittest.TestCase):
    def pair(self, pair):
        self.assertIsInstance(pair, list)
        self.assertEqual(len(pair), 2)
        for text in pair:
            self.assertIsInstance(text, str)
            self.assertTrue(text.strip())
        self.assertNotRegex(pair[1], r"[\u3400-\u9fff]", "English fallback contains Chinese")

    def test_service_index(self):
        with (NATIVE.parent / "data/traits/armament-service.csv").open(encoding="utf8",newline="") as file:
            source = list(csv.DictReader(file))
        installed = {path.stem for path in (NATIVE / "components/known/aircraft").glob("*.json")}
        archive = article("armament")
        actual = [dict(aircraft=model, **{k: v for k, v in row.items() if k not in ("code","production","upperBound")})
                  for model, series in archive.items() for row in series["rows"]]
        self.assertCountEqual(actual,[row for row in source if row["aircraft"] in installed])
        for model, series in archive.items():
            for row in series["rows"]:
                self.assertTrue(row["source"].startswith("https://"))
                self.assertIsInstance(row["code"],int)
                self.assertEqual(row.get("upperBound",False),"使用方机型上限" in row["note"])
                if model=="Su-15TM" and row["operator"]=="苏联国土防空军":
                    self.assertTrue(row["upperBound"])
                    self.assertEqual(row["to"],"1991")
        self.assertTrue(any(row.get("production") and row["code"] == 0 and "TC-2C" in row["weapon"]
                            for row in archive["F-CK-1A"]["rows"]))
        self.assertEqual({row["code"] for row in archive["J-8I"]["rows"] if row["weapon"]=="PL-2B"}, {43})

    def test_studies(self):
        images = set()
        for name in ("aircraft_photos.gd", "component_photos.gd"):
            data = json.loads(read(name).split("const DATA:=", 1)[1], object_pairs_hook=unique)
            for key, row in data.items():
                with self.subTest(image=key):
                    self.pair([row["caption"], row["caption_en"]])
                    self.assertTrue(row["license"] and row["credit"])
                    self.assertTrue(row["source"].startswith("https://"))
                    self.assertTrue(row["license_url"].startswith("https://"))
                    self.assertTrue((NATIVE / row["path"].removeprefix("res://")).is_file())
            images.update(data)
        studies = article("studies")
        for code, row in studies.items():
            with self.subTest(study=code):
                for field in ("heading", "body"):
                    self.pair(row[field])
                if row["photo"]:
                    self.assertIn(row["photo"], images)
                    self.assertNotEqual(row["photo"], code)
        for code, rows in article("tanks").items():
            with self.subTest(tank=code):
                self.assertIn(code, studies)
                self.assertEqual(len(rows), 6)
                for pair in rows[:5]:
                    self.pair(pair)
                self.assertTrue(rows[5].strip())

    def test_glossary(self):
        script = read("wiki_glossary.gd")
        references = script.split("const GLOSSARY:", 1)[0]
        sources = set(re.findall(r'"([a-z0-9_]+)"\s*:\s*\[', references))
        ids = set()
        for row in article("glossary"):
            with self.subTest(term=row["term"]):
                if "id" in row:
                    self.assertNotIn(row["id"], ids)
                    ids.add(row["id"])
                for field in ("term", "title", "body"):
                    self.pair(row[field])
                self.assertIn(row["source"], sources)
                for field in ("only", "except"):
                    if field in row:
                        self.assertIsInstance(row[field], list)
                        self.assertTrue(all(isinstance(v, str) and v for v in row[field]))
        selection, _ = json.JSONDecoder().raw_decode(script.split("const SELECTION:=", 1)[1])
        for keys in selection.values():
            self.assertLessEqual(set(keys), ids)
            self.assertIn("737-ng", keys)

    def test_diagrams(self):
        for name, caption in article("diagrams").items():
            with self.subTest(diagram=name):
                self.pair(caption)
                self.assertIn('"' + name + '"', read("wiki_figure.gd"))


if __name__ == "__main__":
    unittest.main()
