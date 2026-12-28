# SPDX-License-Identifier: GPL-3.0-or-later
"""Offline support geometry and spring allocation, independent of a renderer."""
from pathlib import Path
import json
import math
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import aircraft
import gear


def leg(x, z, count=2, rows=1, gap=0.):
    return {"wheel":{"count":count,"spacing":.72 if count>1 else 0.,"width":.31,
                     "radius":.5,"axles":rows,"axle_spacing":1.4 if rows>1 else 0.},
            "axle":[x,-3.+gap,z-.7*(rows-1)],"pivot":[x,-.35,z],
            "retract":{"pitch_deg":60,"roll_deg":0,"roll_sine_deg":0,"swivel_deg":0,"shorten_m":0}}


class Supports(unittest.TestCase):
    def load(self, source):
        with tempfile.TemporaryDirectory(prefix="pac-gear-") as tmp:
            path=Path(tmp)/"trial.json"
            path.write_text(json.dumps(dict(source,id="trial")),encoding="utf8")
            fleet={"trial":{"contact_m":[3.5,-12.,2.,4.]}}
            return [record for _,record in gear.load(path, fleet, with_records=True)]

    def test_centre_leg(self):
        legs=[leg(0.,-12.),leg(-4.,2.,2,2),leg(4.,2.,2,2),leg(0.,3.)]
        for i in (1,2):
            legs[i]["bogie"]=dict(journal_height_m=.22,pitch_deg=0,pitch_start=.1,pitch_end=.9,trail_deg=9.)
        data={"center_to_main_load_ratio":.4,"legs":legs}
        rows=self.load(data)
        tyre=list(gear.tyre_contacts(rows))
        self.assertEqual(len(tyre),12)
        self.assertEqual(len(set(x[1] for x in tyre)),12)
        self.assertAlmostEqual(sum(t[2] for t in tyre),1.)
        for axis in (0,1):
            self.assertAlmostEqual(sum(t[1][axis]*t[2] for t in tyre),0.)
        self.assertAlmostEqual(sum(t[2] for t in tyre[10:])/sum(t[2] for t in tyre[2:6]),.4)
        self.assertAlmostEqual(sum(r["support"]["mass_share"] for r in rows),.047)
        self.assertEqual([t[4] for t in tyre],["NONE"]*2+["LEFT"]*4+["RIGHT"]*4+["NONE"]*2)
        self.assertEqual(rows[1]["bogie"]["trail_deg"],9.)
        legs[2]["bogie"]["trail_deg"]=-9.
        with self.assertRaises(SystemExit):self.load(data)

    def test_closed_oleo_definition(self):
        legs=[leg(0.,-12.),leg(-4.,2.,2,2),leg(4.,2.,2,2),leg(0.,3.)]
        data={"center_to_main_load_ratio":.4,"legs":legs,"reference_compression_m":.25}
        for row in legs:
            row["oleo"]=dict(stroke_m=.5,tyre_bar=11.)
        self.assertEqual(self.load(data)[3]["oleo"]["stroke_m"],.5)
        legs[3]["oleo"]["tyre_bar"]=0.
        with self.assertRaises(SystemExit):self.load(data)
        legs[3]["oleo"]=dict(stroke_m=.2,tyre_bar=11.)
        with self.assertRaises(SystemExit):self.load(data)
        del legs[3]["oleo"]
        with self.assertRaises(SystemExit):self.load(data)

    def test_six_supports(self):
        points=[(-2.,-5.),(-2.,5.),(2.,5.),(2.,-5.),(-17.,0.),(17.,0.)]
        legs=[]
        for i,(x,z) in enumerate(points):
            tip=i>=4
            row=leg(x,z,1 if tip else 2,gap=.6 if tip else 0.)
            row["support"]={"share":0. if tip else .25,"spring_share":.015 if tip else .25,
                            "brake":"NONE" if tip else "LEFT" if x<0. else "RIGHT",
                            "mount":("wingL" if x<0. else "wingR") if tip else "keel",
                            "steer_deg":24. if z<0. else 0.,"crosswind_deg":0. if tip else 20.,
                            "clearance_m":.6 if tip else 0.}
            legs.append(row)
        legs[2]["retract"]["pitch_deg"]=-60.
        legs[3]["retract"]["pitch_deg"]=-60.
        legs[2]["pivot"][2]+=.18
        rows=self.load({"legs":legs})
        legs[3]["axle"][0]+=.11
        with self.assertRaises(SystemExit):self.load({"legs":legs})
        legs[3]["axle"][0]=2.
        contacts=list(gear.tyre_contacts(rows))
        self.assertEqual(len(contacts),10)
        self.assertEqual([r[3] for r in contacts],[44.]*2+[20.]*4+[44.]*2+[0.]*2)
        self.assertEqual([r[1][2] for r in contacts[-2:]],[-2.9]*2)
        spec=json.loads((ROOT/"data/fleet.json").read_text("utf8"))["A340-313"]
        xml=aircraft.airframe("A340-313",spec,rows)
        reactions=xml.findall("ground_reactions/contact")
        self.assertEqual(len(reactions),len(contacts))
        for node, (_,point,fraction,angle,brake) in zip(reactions,contacts):
            self.assertEqual(node.findtext("brake_group"),brake)
            self.assertEqual(float(node.findtext("max_steer")),angle)
            gross=spec["mass_empty_equipped_kg"]+.75*spec["fuel_capacity_kg"]
            mass=gross*fraction
            stiffness=mass*9.80665/spec.get("reference_compression_m",.112)
            scale=aircraft.LBF/aircraft.FT
            self.assertAlmostEqual(float(node.findtext("spring_coeff"))/scale/stiffness,1.,places=8)
            self.assertAlmostEqual(float(node.findtext("damping_coeff"))/scale/(1.28*math.sqrt(mass*stiffness)),1.,places=8)
        legs[4]["support"]["spring_share"]=0.
        with self.assertRaises(SystemExit):self.load({"legs":legs})
        del legs[4]["support"]
        with self.assertRaises(SystemExit):self.load({"legs":legs})


if __name__=="__main__":
    unittest.main()
