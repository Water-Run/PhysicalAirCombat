#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Tank geometry, the registered target and the usable load are checked separately."""
import json
import math
from pathlib import Path
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/"tools"))
import cove
import fuel_tanks
import fuel_surface
import wing_feed
import airframe_baseline
import body_feed

# Volume that the round body and the estimated wing of these types leave out, litres. These may only fall.
SHORT = {"B707-320B": 17040, "F-16C": 566, "A-7E": 893, "U-2S": 1946, "MiG-27K": 90}
# Share of a tank that tools/tank_bays.py check may find inside something else.
LIMIT = .02


def read(name):
    return json.loads((ROOT/name).read_text("utf8"))


class FuelTanks(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.fleet, cls.fits, cls.table = read("data/fleet.json"), read("data/installations.json"), fuel_tanks.table()
        cls.layouts = {k: fuel_tanks.layout(k, a, cls.table[k]) for k, a in cls.fleet.items()}

    def test_every_type(self):
        self.assertEqual(self.table.keys(), self.fleet.keys())
        for name, entry in self.table.items():
            with self.subTest(aircraft=name):
                self.assertIn(entry["kind"], ("published", "fitted"))
                self.assertTrue(entry["source"])

    def test_component_baseline(self):
        self.assertGreater(airframe_baseline.run(), 0)

    def test_body_stations(self):
        for key,layout in self.layouts.items():
            with self.subTest(aircraft=key):
                ports=list(body_feed.stations(key,layout))
                self.assertEqual(bool(ports),layout["tanks"][2]["share"]>0.)
                pieces=[]
                for tag,start,count,idx,mask,rank,p,q,r in ports:
                    pieces.extend(range(start,start+count))
                    self.assertIn(idx,range(start,start+count))
                    self.assertGreater(r,0.)
                    self.assertTrue(0<=rank<=2)
                    endpoints=[p,q]
                    if p[0]!=q[0] and p[2]!=q[2]:
                        endpoints.extend([[-v[0],v[1],v[2]] for v in (p,q)])
                    for xyz in endpoints:
                        if layout["cells"]:
                            for _,at,h,_ in layout["cells"][start:start+count]:
                                if all(abs(v-a)+r<=b+1.e-7 for v,a,b in zip(xyz,at,h)):break
                            else:self.fail(key+" "+tag+" screen outside fitted volume")
                        else:
                            low,high=fuel_surface.column(layout["chambers"][idx],xyz)
                            self.assertLessEqual(low,xyz[1]-r)
                            self.assertGreaterEqual(high,xyz[1]+r)
                self.assertEqual(pieces,list(range(len(layout["cells"])+len(layout["chambers"]))))
        plan=body_feed.CONFIG["MiG-29A"]
        self.assertNotEqual(plan["paired_vertical"],plan["accumulator"]["installed_in"])
        self.assertEqual(plan["accumulator"]["capacity_l"],40)

    def test_body_order(self):
        for key in ("A-7E","B-47E","MiG-21bis","F-16C","F-2A","FA-18A","F-4E"):
            body=self.layouts[key]["tanks"][2]
            profile=body["fuselage"]
            self.assertAlmostEqual(profile["limit"],body["share"]*self.fleet[key]["fuel_capacity_kg"])
            pieces=self.table[key]["cells"]
            masses=[8.*math.prod(b[2]) for b in pieces]
            self.assertAlmostEqual(sum(masses),body["volume"],places=7)
            for dim in range(3):
                original=sum(v*b[1][dim] for v,b in zip(masses,pieces))
                divided=sum(row["volume"]*row["center"][dim] for row in profile["rows"])
                self.assertAlmostEqual(original,divided,places=7)
            for portion in (0.,.01,.05,.10,.35,.55,.75,1.):
                charge=profile["limit"]*portion
                masses=body_feed.contents(profile,charge)
                self.assertAlmostEqual(sum(masses),charge)
                for m,vessel in zip(masses,profile["rows"]):
                    self.assertGreaterEqual(m,0.)
                    self.assertLessEqual(m,vessel["kg"]+1.e-8)
                if portion>0.:
                    moment=sum(m*row["center"][2] for m,row in zip(masses,profile["rows"]))
                    self.assertAlmostEqual(moment/charge,fuel_tanks.load_position(body,portion),delta=1.e-6)
        for key in ("A-7E","B-47E","MiG-29A","J-12","F-CK-1A","F-16C","F-2A"):
            self.assertAlmostEqual(fuel_tanks.partial(self.layouts[key]["tanks"],.10)[2],1.,msg=key)
        layout=self.layouts["J-7G"]
        tanks=layout["tanks"]
        retained=tanks[2]["share"]*tanks[2]["hold"]
        for f in (.05,retained,retained+.01,.40,.75,1.):
            body=f*fuel_tanks.partial(tanks,f)[2]
            self.assertAlmostEqual(body,max(min(retained,f),f-2.*tanks[0]["share"]))

    def test_wing_feed_paths(self):
        for key,aircraft in self.fleet.items():
            with self.subTest(model=key):
                layout=self.layouts[key]
                graph=wing_feed.network(key,aircraft,layout)
                if not layout["wing"]:
                    self.assertIsNone(graph)
                    continue
                cells,links,ports=graph
                self.assertGreater(len(cells),len(layout["wing"]))
                self.assertAlmostEqual(sum(c["volume"] for c in cells),layout["volume"][1],places=7)
                for i,panel in enumerate(layout["panels"]):
                    if panel["circuit"]==0:
                        self.assertAlmostEqual(sum(c["volume"] for c in cells if c["panel"]==i),
                                               panel["volume"],places=8)
                drains=set()
                for port in ports:
                    c=cells[port["cell"]]
                    drains.add(port["cell"])
                    self.assertFalse(c["aux"])
                    self.assertGreater(port["radius"],0.)
                    for q,h in zip(port["point"],c["half"]):
                        self.assertLessEqual(abs(q)+port["radius"],h+1.e-8)
                    # A planform station can be metres from the next
                    # station. It cannot define a pump enclosure by itself.
                    if "host" in c:
                        _,at,half=layout["pumps"][1]
                        host=cells[c["host"]]
                        self.assertEqual(host["recess"],port["cell"])
                        for j in (0,2):
                            reach=c["half"][j]+(abs(c["dz"])*c["half"][0] if j==2 else 0.)
                            self.assertLessEqual(abs(at[j]-c["center"][j])+reach,half[j]+1.e-7)
                        if not layout["panels"]:
                            lo,hi=next((lo,hi) for lo,hi in wing_feed.modules(aircraft["plan"])
                                       if lo<=c["center"][0]<=hi)
                            self.assertLessEqual(2.*c["half"][0],(hi-lo)/wing_feed.ROWS+1.e-7)
                            self.assertLessEqual(c["half"][2]*(host["b"]-host["a"])/host["half"][2],
                                                 1./wing_feed.COLUMNS+1.e-7)
                    elif not wing_feed.CONFIG.get(key):
                        self.fail("Missing fitted fuel pickup "+key)
                self.assertEqual(len(ports),len(drains))
                for pair in range((aircraft["engine_count"]+1)//2):
                    self.assertTrue(any(t["engines"]&(1<<pair) for t in ports))
                reached=set(drains)
                while True:
                    old=len(reached)
                    for i,j,mode,a,b,r in links:
                        self.assertTrue(math.isfinite(r) and r>0.)
                        self.assertNotEqual(i,j)
                        if j in reached:reached.add(i)
                        if mode=="hole" and i in reached:reached.add(j)
                    if len(reached)==old:break
                self.assertEqual(reached,set(range(len(cells))))
                for c in cells:
                    self.assertGreater(c["volume"],0.)
                    if c["remote"]:continue
                    displaced=cells[c["recess"]]["volume"] if c.get("recess",-1)>=0 else 0.
                    self.assertAlmostEqual(c["volume"]+displaced,8.*math.prod(c["half"]),places=9)

    def test_main_pump_arrangements(self):
        for key in ("B737-200","B737-800"):
            cells,links,ports=wing_feed.network(key,self.fleet[key],self.layouts[key])
            self.assertEqual([t["engines"] for t in ports],[1,1])
            a,b=[cells[t["cell"]] for t in ports]
            self.assertNotEqual(a["host"],b["host"])
            self.assertLess(a["center"][2],b["center"][2])
            for port in ports:
                self.assertEqual(sum(j==port["cell"] and mode=="check" for i,j,mode,*_ in links),2)
        key="Lightning-F6"
        cells,links,ports=wing_feed.network(key,self.fleet[key],self.layouts[key])
        self.assertEqual(len(ports),1)
        self.assertTrue(wing_feed.CONFIG[key]["opposed"])
        pump=cells[ports[0]["cell"]]
        self.assertEqual(pump["bank"],0)
        self.assertEqual(sum(mode=="flap" for _,_,mode,*_ in links),1)
        self.assertEqual(sum(mode=="electric" for _,_,mode,*_ in links),2)
        self.assertLess(sum(c["volume"] for c in cells if c["bank"]==0),self.layouts[key]["volume"][1]/3)
        for i,j,mode,*_ in links:
            if cells[i]["bank"]!=cells[j]["bank"]:
                self.assertEqual(cells[j]["bank"],0)
                self.assertIn(mode,("check","electric"))

    def test_engine_feed_groups(self):
        for key,litres in [("A380-841",[29349,27632]),("B747-400",[47492,16550]),
                           ("B-36J",[x*3.785411784 for x in (4205.5,4073,2248)]),
                           ("C-130H",[1200*3.785411784,1300*3.785411784])]:
            spec,layout=self.fleet[key],self.layouts[key]
            cells,_,ports=wing_feed.network(key,spec,layout)
            side=spec["fuel_capacity_kg"]*layout["tanks"][1]["share"]*1000./fuel_tanks.DENSITY
            self.assertEqual(len(ports),len(litres))
            for index,liters in enumerate(litres):
                total=sum(c["volume"] for c in cells if c["bank"]==index)
                self.assertAlmostEqual(side*total/layout["volume"][1],liters,delta=.01)
                self.assertEqual(cells[ports[index]["cell"]]["bank"],index)
        for key in ("Tu-144D","A320-214"):
            cells,links,taps=wing_feed.network(key,self.fleet[key],self.layouts[key])
            if key=="A320-214":
                self.assertEqual(sum(mode=="check" for _,_,mode,*_ in links),7)
                self.assertEqual([tap["engines"] for tap in taps],[1,1])
            else:
                self.assertEqual([tap["engines"] for tap in taps],[1,2])
                for tap in taps:
                    c=cells[tap["cell"]]
                    self.assertLess(c["half"][2],self.layouts[key]["pumps"][1][2][2])

    def test_units_and_configuration(self):
        plans = read("data/tank-plans.json")["aircraft"]
        for key in ("A340-313", "F-5A", "J-7G", "J-8I"):
            with self.subTest(aircraft=key):
                q = plans[key]["quantity"]
                litres = q.get("litres", q.get("us_gallons", 0.)*3.785411784)
                kg = q.get("kg", litres*fuel_tanks.DENSITY/1000.)
                self.assertAlmostEqual(self.fleet[key]["fuel_capacity_kg"], kg, delta=.001)
                self.assertNotIn("short", self.table[key])
        airbus = plans["A340-313"]["quantity"]
        self.assertEqual(airbus["wing_pair"]+airbus["centre"]+airbus["trim"], airbus["litres"])
        tail = [c for c in self.layouts["A340-313"]["chambers"] if c["part"] in (9,10)]
        self.assertEqual({c["part"] for c in tail}, {9,10})
        self.assertGreaterEqual(sum(c["volume"] for c in tail)*1000, airbus["trim"])
        self.assertAlmostEqual(sum(c["volume"]*c["center"][0] for c in tail), 0., places=6)

    def test_structural_chambers(self):
        plans = read("data/tank-plans.json")["aircraft"]
        self.assertEqual(plans.keys(), airframe_baseline.roster().keys())
        for key, plan in plans.items():
            with self.subTest(aircraft=key):
                layout = self.layouts[key]
                self.assertFalse(layout["cells"], "a visible aircraft still uses blocks")
                vessels = layout["chambers"]
                self.assertIn(self.table[key]["feed"], {v["name"] for v in vessels})
                expected = sum((2 if plan.get("paired") or s in plan.get("split", []) else 1)*
                               (2 if s in plan.get("dorsal",{}) else 1) for s in plan["names"])+2*len(plan.get("annex", {}).get("names", []))
                self.assertEqual(len([v for v in vessels if v["part"] < 3]), expected)
                for c in vessels:
                    self.assertGreater(len(c["points"]), 32)
                    self.assertGreater(c["volume"], 0.)
                    if self.fleet[key]["role"] == "liner" and c["part"] < 3:
                        self.assertLess(max(p[1] for p in c["points"]), .1*self.fleet[key]["body_radius"])

    def test_topology(self):
        p = [(0,0,0),(1,0,0),(0,1,0),(0,0,1)]
        t = [(0,2,1),(0,1,3),(1,2,3),(2,0,3)]
        fuel_surface.watertight(p,t)
        self.assertAlmostEqual(fuel_surface.properties(p,t)[0],1./6.)
        with self.assertRaises(ValueError):
            fuel_surface.watertight(p,t[:-1])
        with self.assertRaises(ValueError):
            fuel_surface.watertight(p,t+[t[0]])
        split = p+[(x+3,y,z) for x,y,z in p]
        with self.assertRaises(ValueError):
            fuel_surface.watertight(split,t+[tuple(i+4 for i in a) for a in t])
        pinch = p+[(-x,-y,-z) for x,y,z in p[1:]]
        with self.assertRaises(ValueError):
            fuel_surface.watertight(pinch,t+[tuple(i+3 if i else i for i in a) for a in t])

    def test_air_passages(self):
        # A section can fit behind the external skin and still block an
        # engine. Measure the air path without needing a pre-existing bake.
        for key,plan in read("data/tank-plans.json")["aircraft"].items():
            if "barrel_fan" in plan:
                self.assertEqual(plan["barrel_fan"],self.fleet[key]["engines"][1]["point"])
            ducts=list(plan.get("passages",[]))
            if "paired_duct" in plan:ducts.append(plan["paired_duct"])
            for duct in ducts:
                self.assertTrue(all(a[0]<b[0] for a,b in zip(duct,duct[1:])))
                layout=self.layouts[key]
                for v in layout["chambers"]+layout["panels"]:
                    points=v["points"]
                    centres=[tuple((x+y+z)/3 for x,y,z in zip(points[i],points[j],points[k]))
                             for i,j,k in v["faces"]]
                    for x,y,z in [*points,*centres]:
                        if not duct[0][0]<=z<=duct[-1][0]:continue
                        a,b=next((a,b) for a,b in zip(duct,duct[1:]) if z<=b[0])
                        u=(z-a[0])/(b[0]-a[0])
                        w,lo,hi,mid,k=(q+u*(r-q) for q,r in zip(a[1:],b[1:]))
                        radial=abs((abs(x)-mid)/w)**(2/k)+abs((2*y-lo-hi)/(hi-lo))**(2/k)
                        self.assertGreater(radial,1.,(key,v["name"],x,y,z))

    def test_installation_variants(self):
        prototype=self.layouts["F-20"]
        self.assertEqual({c["name"] for c in prototype["chambers"]},{"FWD","AFT-1","AFT-2","AFT-3","AFT-4"})
        self.assertFalse(prototype["wing"])
        schedule=prototype["tanks"][2]["sequence"]
        self.assertAlmostEqual(schedule["initial"],1500*.45359237)
        self.assertAlmostEqual(schedule["hold"],150*.45359237)
        self.assertEqual(schedule["mask"].bit_count(),4)
        a=self.layouts["F-5A"]["chambers"]
        by_name={c["name"]:c for c in a}
        self.assertEqual(by_name.keys(),{"DORSAL-FWD","CENTRE","DORSAL-AFT","AFT"})
        for upper,lower in (("DORSAL-FWD","CENTRE"),("DORSAL-AFT","AFT")):
            self.assertGreater(by_name[upper]["center"][1],by_name[lower]["center"][1])
        duct=next(c for c in self.layouts["J-8I"]["chambers"] if c["name"]=="FEED")
        self.assertLess(max(p[2] for p in duct["points"]),-.30)
        glider=self.layouts["Lightning-F6"]
        self.assertEqual(len([c for c in glider["panels"] if c["style"]=="flap"]),1)
        self.assertAlmostEqual(self.fleet["Lightning-F6"]["fuel_capacity_kg"],1251*4.54609*.79,delta=.001)
        self.assertAlmostEqual(glider["tanks"][2]["share"],535/1251,places=8)
        strat=self.layouts["B-52H"]
        self.assertEqual({x["name"] for x in strat["panels"]},{"ROOT","MAIN-IN","MAIN-OUT","OUTBOARD","EXT"})
        self.assertAlmostEqual(strat["tanks"][2]["share"],20908/48030,places=8)
        tf=self.layouts["Tu-154"]
        two=sum(x["volume"] for x in tf["panels"] if x["name"]=="2")
        self.assertAlmostEqual(two/tf["volume"][1],9500/14925,delta=.0005)
        tail=sum(c["volume"] for c in self.layouts["A340-313"]["chambers"] if c["style"]=="trim")
        self.assertAlmostEqual(tail/self.layouts["A340-313"]["volume"][2]*47582,6114,delta=.2)

    def test_outer_tanks(self):
        spec = self.fleet["J-8I"]
        layout = self.layouts["J-8I"]
        body = layout["tanks"][2]
        profile = body["receiver"]
        self.assertTrue(profile["overload"])
        extra = (1.-profile["share"])*body["share"]
        self.assertAlmostEqual(extra*spec["fuel_capacity_kg"], 620., delta=50.)
        for charge in (.05,.55,.75,1.-extra,1.):
            shares = fuel_tanks.partial(layout["tanks"],charge)
            loaded = charge*shares[2]
            self.assertAlmostEqual(max(0.,loaded-body["share"]*profile["share"]), max(0.,charge-1.+extra))
        self.assertAlmostEqual(fuel_tanks.reference_centre(spec,layout,.75),0.,delta=1.e-5)
        for k,expected,names in [("A340-313",3688/45528,{"OUTER"}),
                                 ("B-52H",(1153+700)/(6809+4899+1153+700),{"OUTBOARD","EXT"})]:
            with self.subTest(k=k):
                spec=self.fleet[k]
                layout=self.layouts[k]
                wing=layout["tanks"][1]
                b=wing["branch"]
                self.assertAlmostEqual(b["share"],expected,delta=.0001)
                outer=sum(p["volume"] for p in layout["panels"] if p["name"] in names)
                self.assertAlmostEqual(outer/wing["volume"],b["share"])
                for load in (0.,.05,.3,.49,.5,.75,1.):
                    m=fuel_tanks.partial(layout["tanks"],load)
                    self.assertAlmostEqual(sum(m),1.)
                    self.assertEqual(m[0],m[1])
                    for v,t in zip(m,layout["tanks"]):
                        self.assertLessEqual(load*v,t["share"]+1.e-9)
                self.assertAlmostEqual(fuel_tanks.reference_centre(spec,layout,.75),0.,delta=1.e-5)
        four=self.layouts["A340-313"]["panels"]
        self.assertEqual({p["name"] for p in four},{"FWD","AFT","ROOT","OUTER"})
        self.assertLess(max(p["back"] for p in four if p["name"]=="FWD"),
                        min(p["front"] for p in four if p["name"]=="AFT"))
        self.assertLess(max(p["outer"] for p in four),self.fleet["A340-313"]["plan"]["ribs"][-1][0]-2.)

    def test_paired_reservoirs(self):
        for key in ("F-2A","F-16C"):
            layout=self.layouts[key]
            body=layout["tanks"][2]
            profile=body["fuselage"]
            reservoirs=profile["rows"][:2]
            self.assertEqual([t["name"] for t in profile["rows"]],["FWD","AFT","F-2","F-1","A-1"])
            for bay in reservoirs:
                self.assertAlmostEqual(bay["volume"]*fuel_tanks.DENSITY,480.*.45359237)
            for part in (.01,.05,.10,.35,.75,1.):
                share=fuel_tanks.partial(layout["tanks"],part)
                kg=part*share[2]*self.fleet[key]["fuel_capacity_kg"]
                amounts=body_feed.contents(profile,kg)
                self.assertAlmostEqual(amounts[0],amounts[1])
                if any(amounts[2:]):self.assertAlmostEqual(amounts[0],reservoirs[0]["kg"])
                if share[0]>0.:self.assertAlmostEqual(kg,profile["limit"])
            self.assertAlmostEqual(fuel_tanks.reference_centre(self.fleet[key],layout,.75),0.,delta=1.e-5)

    def test_baffled_wings(self):
        for key in airframe_baseline.roster():
            model=self.fleet[key]
            layout=self.layouts[key]
            seam=model["plan"]["ribs"][model["plan"]["division"]][0]
            self.assertEqual(bool(layout["panels"]),bool(layout["wing"]))
            for panel in layout["panels"]:
                with self.subTest(model=key,section=panel["name"]):
                    self.assertTrue(panel["part"] in (4,6))
                    xs=[p[0] for p in panel["points"]]
                    if panel["part"]==4:self.assertLessEqual(max(xs),seam+.0001)
                    else:self.assertGreaterEqual(min(xs),seam-.0001)
                    self.assertGreater(panel["volume"],0.)
            for i,bay in enumerate(layout["wing"]+layout["root"]):
                panels=[p for p in layout["panels"] if p["bay"]==i]
                self.assertTrue(panels)
                for a,b in zip(panels,panels[1:]):
                    self.assertEqual(a["outer"],b["inner"])
                    self.assertLess(max(p[0] for p in a["points"]),min(p[0] for p in b["points"]))
                actual=sum(p["volume"] for p in panels)
                target=fuel_tanks.bay_volume(model["plan"]["ribs"],bay)
                self.assertAlmostEqual(actual,target,delta=max(target*.004,1.e-6))

    def test_moving_leading_edges(self):
        edges = [(1., 2., .115), (1.8, 2.8, .14)]
        bay = dict(zip(fuel_tanks.BAY, [1., 1.95, .1, .55, .5]))
        self.assertAlmostEqual(fuel_tanks.hinge_gap(edges, [bay]), -.04)
        fixed = fuel_tanks.clear_hinges(edges, bay)
        self.assertAlmostEqual(fuel_tanks.hinge_gap(edges, [fixed]), fuel_tanks.HINGE_CLEARANCE)
        ribs = [[1., 0., 2., 0., .2], [2., .5, 1.5, .05, .1]]
        self.assertAlmostEqual(fuel_tanks.bay_volume(ribs, fixed), fuel_tanks.bay_volume(ribs, bay), places=6)
        self.assertIsNone(fuel_tanks.hinge_gap(edges, [dict(bay, inner_m=.1, outer_m=1.)]))
        with self.assertRaises(ValueError):
            fuel_tanks.clear_hinges(edges, dict(bay, back=.15))

    def test_moving_trailing_edges(self):
        plan = dict(ribs=[[0., 0., 4., 0., .6], [4., 1., 3., .1, .3]], hinge=.72)
        bay = dict(zip(fuel_tanks.BAY, [.5, 3., .15, .72, .5]))
        fixed = cove.clear_coves(plan, bay)
        self.assertLess(fixed["back"], min(cove.cove_limit(plan["ribs"], .72, x) for x in (.5, 1.7, 3.)))
        self.assertAlmostEqual(fuel_tanks.bay_volume(plan["ribs"], fixed), fuel_tanks.bay_volume(plan["ribs"], bay), places=4)
        self.assertIs(cove.clear_coves(plan, fixed), fixed)
        # No rear wall of a drawn aircraft may stand in the cove of its flap.
        for name in fuel_tanks.wing_cells.plans():
            for bay in self.table[name].get("wing", [])+self.table[name].get("root", []):
                with self.subTest(aircraft=name, inner=bay["inner_m"]):
                    self.assertIs(cove.clear_coves(self.fleet[name]["plan"], bay), bay)

    def test_volume(self):
        for name, layout in self.layouts.items():
            spec = self.fleet[name]
            rated = fuel_tanks.rated_kg(spec)/fuel_tanks.DENSITY*1000.
            missing = sum(max(0., t["share"]*rated-1000.*t["volume"]) for t in layout["tanks"])
            with self.subTest(aircraft=name):
                self.assertLessEqual(missing, SHORT.get(name, 0.))
                self.assertEqual(self.table[name].get("short", 0), max(0, round(rated-1000.*sum(layout["volume"]))))
                self.assertEqual(spec["fuel_capacity_kg"], fuel_tanks.usable_kg(spec, layout))
                self.assertEqual("rated_fuel_capacity_kg" in spec, missing > 0.)
                for tank in layout["tanks"]:
                    self.assertLessEqual(spec["fuel_capacity_kg"]*tank["share"], tank["volume"]*fuel_tanks.DENSITY)

    def test_capacity_uses_limiting_tank_and_can_recover(self):
        # Twice the required total room can still leave one wing too small.
        spec = {"fuel_capacity_kg": 790.}
        wing = dict(share=.25, volume=.125)
        layout = {"tanks": [wing, wing.copy(), dict(share=.5, volume=2.)]}
        self.assertEqual(fuel_tanks.usable_kg(spec, layout), 395.)
        restricted = dict(fuel_capacity_kg=395., rated_fuel_capacity_kg=790.)
        wing["volume"] = .5
        self.assertEqual(fuel_tanks.usable_kg(restricted, layout), 395.)
        layout["tanks"][1]["volume"] = .5
        self.assertEqual(fuel_tanks.usable_kg(restricted, layout), 790.)

    def test_bay_integral_crosses_ribs(self):
        # Unit chord growing to two and back, thickness proportional to chord.
        ribs = [[0., 0., 1., 0., .1], [.25, 0., 2., 0., .2], [1., 0., 1., 0., .1]]
        bay = dict(zip(fuel_tanks.BAY, [0., 1., .2, .7, .8]))
        self.assertAlmostEqual(fuel_tanks.bay_volume(ribs, bay), .1*.5*.8*7./3.)

    def test_cells(self):
        """Boxes of one tank do not overlap, and stay clear of the equipment."""
        for name, layout in self.layouts.items():
            boxes = [(c, h) for _, c, h, _ in layout["cells"]]
            units = [(r[0], r[2], r[3]) for r in self.fits.get(name, []) if not r[0].startswith("tank")]
            with self.subTest(aircraft=name):
                for i, (c, h) in enumerate(boxes):
                    for q, g in boxes[:i]:
                        self.assertLess(min(a+b-abs(u-v) for u, v, a, b in zip(c, q, h, g)), 1e-3)
                    for key, q, g in units:
                        self.assertLess(min(a+b-abs(u-v) for u, v, a, b in zip(c, q, h, g)), 1e-3, key)

    def test_cabin_floor(self):
        """No fuel among or over the passengers. The floor of an airliner lies below the middle of its body."""
        for name, spec in self.fleet.items():
            if spec["role"] == "liner":
                for _, centre, half in self.table[name].get("cells", []):
                    self.assertLess(centre[1]+half[1], .1*spec["body_radius"], name)

    def test_round_body(self):
        """Types without a mesh: the cells stay in the body of revolution."""
        for name, layout in self.layouts.items():
            spec = self.fleet[name]
            if (ROOT/"data/shells"/(name+".json")).exists() or name == "F-5E":
                continue
            r = spec["body_radius"]
            for _, c, h, _ in layout["cells"]:
                with self.subTest(aircraft=name, cell=c):
                    corner = ((abs(c[0])+h[0])**2+(abs(c[1])+h[1])**2)**.5
                    self.assertLess(corner, 1.02*r)
                    self.assertGreater(c[2]-h[2], spec["nose_m"])
                    self.assertLess(c[2]+h[2], spec["nose_m"]+spec["length_m"])

    def test_mesh(self):
        """The meshes are not in the repository. Their check is recorded with the tanks that it saw."""
        seen = read("data/validation/tank-fit.json")
        drawn = {p.stem for p in (ROOT/"data/shells").glob("*.json")} | {"F-5E"}
        self.assertEqual(seen.keys(), drawn)
        for name, row in seen.items():
            with self.subTest(aircraft=name):
                self.assertEqual(row["tanks"], fuel_tanks.fingerprint(self.table[name]),
                                 "bake the model and run tools/tank_bays.py check")
                self.assertLessEqual(max(row["faults"].values(), default=0.), LIMIT)
                self.assertNotIn("leading edge", row["faults"])
                self.assertEqual(row["seen"], 0, "tank walls that can be seen from outside")

    def test_pumps(self):
        """The drawn and damaged pump bays are the ones that the feed system uses."""
        for name, rows in self.fits.items():
            listed = {r[0]: r[1:] for r in rows if r[0].startswith("tank")}
            if listed:
                with self.subTest(aircraft=name):
                    self.assertEqual(listed, {f"tank{i+1}": p for i, p in enumerate(self.layouts[name]["pumps"]) if p})


if __name__ == "__main__":
    unittest.main()
