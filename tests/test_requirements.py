# SPDX-License-Identifier: GPL-3.0-or-later
"""Keep the published project register independent from private chat exports."""
import csv,json,re,unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
DOC=ROOT/'docs/requirements'
class Coverage(unittest.TestCase):
    def test_sequences(self):
        txt=(DOC/'inputs.md').read_text('utf8')
        ids=[int(n) for n in re.findall(r'^\| U(\d+)(?: · (?:图\d+|接入文档))? \|',txt,re.M)]
        self.assertEqual(ids,list(range(1,len(ids)+1)))
        self.assertGreaterEqual(len(ids),360)
        self.assertNotIn('codex-clipboard-',txt)
        self.assertNotIn('C:\\Users\\',txt)
    def test_roots(self):
        # Every request belongs to one underlying cause, listed in roots.md.
        txt=(DOC/'inputs.md').read_text('utf8')
        ids=[int(n) for n in re.findall(r'^\| U(\d+)',txt,re.M)]
        with (DOC/'roots.csv').open(encoding='utf8',newline='') as f:rows=list(csv.reader(f))[1:]
        self.assertEqual([int(r[0][1:]) for r in rows],ids)
        causes=re.findall(r'^\| (\d+) \| \*\*',(DOC/'roots.md').read_text('utf8'),re.M)
        self.assertEqual({r[1] for r in rows},set(causes))
    def test_fleet(self):
        doc=(DOC/'aircraft.md').read_text('utf8')
        ids=re.findall(r'^\| ([A-Za-z][A-Za-z0-9-]*) \|',doc,re.M)
        self.assertEqual(len(set(ids)),len(ids))
        catalog=json.loads((ROOT/'data/fleet.json').read_text('utf8'))
        self.assertFalse(set(catalog)-set(ids))
        self.assertTrue({'F-5A','Su-15TM','J-12','Tu-22K','Tu-22M3','An-22','C-130H',
                         'Mirage-2000C','Mirage-2000-5','Tu-154','B737-800','J-7G'}<=set(ids))
        self.assertGreaterEqual(len(ids),55)
if __name__=='__main__':unittest.main()
