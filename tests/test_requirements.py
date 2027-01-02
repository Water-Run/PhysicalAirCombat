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
    def test_audit_rows(self):
        # An ASCII comma in the text splits a cell and shifts the rest.
        with (DOC/'audit-inputs.csv').open(encoding='utf-8-sig',newline='') as f:rows=list(csv.reader(f))
        self.assertEqual([r[0] for r in rows if len(r)!=5],[])
    def test_roots(self):
        # Every request belongs to one underlying cause, listed in roots.md.
        txt=(DOC/'inputs.md').read_text('utf8')
        ids=[int(n) for n in re.findall(r'^\| U(\d+)',txt,re.M)]
        with (DOC/'roots.csv').open(encoding='utf8',newline='') as f:rows=list(csv.reader(f))[1:]
        self.assertEqual([int(r[0][1:]) for r in rows],ids)
        causes=re.findall(r'^\| (\d+) \| \*\*',(DOC/'roots.md').read_text('utf8'),re.M)
        self.assertEqual({r[1] for r in rows},set(causes))
    def test_aircraft_paint(self):
        """Every installed airframe, including AI, advertises its optional packs."""
        client=ROOT/'native'
        library=(client/'liveries.gd').read_text('utf8')
        titles=json.loads(library.split('const TITLES:=',1)[1].split('\n}',1)[0]+'}')
        manifests={p.stem:json.loads(p.read_text('utf8'))
                   for p in (client/'components/known/aircraft').glob('*.json')}
        self.assertEqual(set(titles),set(manifests))
        for key,names in titles.items():
            with self.subTest(aircraft=key):
                self.assertTrue(3<=len(names)<=8)
                self.assertEqual(len(names),len(set(names)))
                expected={str(i):f'{key}.livery-{i}.res' for i in range(1,len(names))}
                self.assertEqual(manifests[key]['roles']['liveries'],expected)
                files={f['path'] for f in manifests[key]['files']
                       if '.livery-' in f['path'] and f.get('optional')}
                self.assertEqual(files,set(expected.values()))
        self.assertEqual(titles['MiG-29A'][:2],['灰绿迷彩 217','朝鲜空军 555'])
        self.assertEqual([name.split()[-1] for name in titles['B737-800'][:4]],
                         ['B-1348','B-5743','B-5350','B-1791'])
        self.assertIn('空中游击战 · 裸铝（假设）',titles['J-12'])
        for mark in ('俄罗斯','乌克兰','中国空军','美国','德国'):
            self.assertTrue(any(mark in name for name in titles['MiG-29A']))
        for key,mark in [('F-20','ROCAF'),('Mirage-2000-5','ROCAF'),('J-12','假设服役'),('B737-800','专机')]:
            self.assertTrue(any(mark in name for name in titles[key][1:]))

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
