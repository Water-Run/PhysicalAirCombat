# SPDX-License-Identifier: GPL-3.0-or-later
"""Closing of the mainland side and clearance of low decks, without map extracts."""
from pathlib import Path
import sys
import types
import unittest

import numpy as np

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
try:import osmium
except ImportError:sys.modules["osmium"]=types.ModuleType("osmium")
import shore_grades as sg


class ShoreGrades(unittest.TestCase):
    def test_mainland_closes_past_a_western_peninsula(self):
        # The coast leaves its start to the south and west before it runs
        # east, as it does around Leizhou. A straight sweep would cross it.
        w=sg.WEST
        chain=np.array([[w-3.2,21.5],[w-3.3,20.4],[w-2.9,20.2],[w-2.7,21.3],[w+.8,22.2],
                        [w+1.,22.6],[w+4.,23.6],[w+7.4,27.2]])
        side=sg.mainland(chain)
        self.assertTrue(side.is_valid)
        points=np.array([[w+.9,22.9],[w+4.,24.5],[w+.9,22.1],[w+6.,24.]])
        import shapely as sp
        self.assertEqual(sp.contains_xy(side,*points.T).tolist(),[True,True,False,False])

    def test_part_of_the_mainland_is_refused(self):
        # One province holds a piece of the chain. Every road on the mainland
        # was once taken for a road at sea because of this.
        import shapely as sp
        w=sg.WEST
        coast=[(w-.9,21.4),(w+1.,22.),(w+4.,22.9),(w+8.,23.6),(w+10.,25.6),(w+12.,27.2)]
        island=[(w+6.,21.),(w+6.1,21.),(w+6.1,21.1),(w+6.,21.1),(w+6.,21.)]
        whole=sg.faces([sp.LineString(coast),sp.LineString(island)])
        self.assertEqual(len(whole),2)
        self.assertTrue(sp.contains_xy(whole[0],w+4.,24.))
        with self.assertRaises(ValueError):
            sg.faces([sp.LineString(coast[:4]),sp.LineString(island)])
        self.assertEqual(len(sg.faces([sp.LineString(island)])),1)

    def test_new_bank_clears_a_deck_beside_a_published_node(self):
        # A published 5 m node carried the old surface up to the deck only
        # because its neighbours stayed at sea. They may not all rise.
        x,y=(114-0)*sg.R+10,22*sg.R+400
        corner=np.array([[x,y],[x+1,y],[x,y+1],[x+1,y+1]])
        before=sg.samples(corner)
        nodes=np.column_stack((corner,before,[5,4,4,4])).astype(np.int64)
        centre=np.array([[(x+.5)/sg.R,(y+.5)/sg.R]])
        for soffit in (1.,2.5,3.2,9.):
            fitted,keep=sg.under_decks(nodes,1,centre,np.array([soffit]))
            ground=sg.altitude(centre)[0]+(fitted[:,3]-fitted[:,2]).mean()
            old=sg.altitude(centre)[0]+(5-before[0])*.25
            self.assertLessEqual(ground,max(soffit-.6,old,0.)+.002)
            self.assertEqual(fitted[0,3],5)
            self.assertTrue((fitted[keep,3]>=sg.LOWEST).all())
        self.assertTrue(keep.all())

    def test_lowered_bank_rises_again_where_it_can(self):
        # A group of nodes is lowered together. Only the member beside the
        # obstacle may stay low; the others return to the wanted height.
        grid=np.array([[x,y] for y in range(6) for x in range(6)])+[114*sg.R,22*sg.R]
        nodes=np.column_stack((grid,np.full(36,-3),np.full(36,sg.LOWEST))).astype(np.int64)
        wanted=np.where(np.arange(36)<3,5,4)
        limit=np.full(36,9);limit[14]=2;limit[21]=3
        out=sg.raise_to_limit(nodes,wanted,2,lambda n:n[:,3]>limit)
        expected=np.minimum(wanted,limit);expected[:2]=sg.LOWEST
        self.assertEqual(out[:,3].tolist(),expected.tolist())

    def test_published_range(self):
        raw=(sg.CITY/"shore-grades.bin").read_bytes()
        rows=np.frombuffer(raw,dtype=[("id","<u4"),("before","i1"),("after","u1")],offset=sg.HEADER.size)
        self.assertEqual(len(rows),sg.HEADER.unpack_from(raw)[-1])
        self.assertTrue((np.diff(rows["id"].astype(np.int64))>0).all())
        self.assertGreaterEqual(rows["after"].min(),sg.LOWEST)
        self.assertLessEqual(rows["after"].max(),5)
        self.assertLessEqual(rows["before"].max(),0)


if __name__=="__main__":unittest.main()
