# SPDX-License-Identifier: GPL-3.0-or-later
"""Offline coaxial propeller fit for the NK-12MA/AV-90 simulation.

Use the modeller's blade stations (radius fraction, chord m, thickness
ratio, twist degrees, sweep m). A common ideal reduction gear locks row
speeds. Opposite handedness cancels the net torque on a healthy mounting.
This is a paired actuator-disc approximation, not measured blade polars.
"""
import json
import math
from pathlib import Path


class Pair:
    def __init__(self, spec):
        src=json.loads((Path(__file__).resolve().parents[1]/"data/av90.json").read_text("utf8"))
        diameter=src["diameter_m"]
        assert spec["diameter_m"]==diameter and spec["blades"]==2*src["row_blades"]
        self.rings=[]
        mass_area=moment=0.
        self.stock=[]
        # Unit diameter, one revolution per second, unit density. CT and
        # CP are then the axial force and power, respectively.
        for a,b in zip(src["stations"],src["stations"][1:]):
            x,chord,thickness,twist,_=[.5*(u+v) for u,v in zip(a,b)]
            area=.5*(b[0]-a[0])*chord/diameter
            stock=thickness*chord*area
            mass_area+=stock
            self.stock.append((stock,x))
            moment+=stock*(.5*diameter*x)**2
            if x>.24:
                self.rings.append((math.pi*x,area*src["row_blades"],math.radians(twist),thickness))
        outside=src["outer_mass_share"]
        self.stock=[(area*src["mass_kg"]*outside/(mass_area*spec["blades"]),x) for area,x in self.stock]
        self.inertia=src["mass_kg"]*(outside*moment/mass_area+(1.-outside)*.34**2)
        self.coupling=src["axial_gap_m"]/math.hypot(.5*diameter,src["axial_gap_m"])
        self.cache={}

    def row(self, axial, pitch):
        thrust=power=0.
        for speed,area,twist,thickness in self.rings:
            angle=math.atan2(axial,speed)
            incidence=pitch+twist-angle+math.radians(1.7)
            lift=1.70*math.tanh(3.44*incidence)*max(.0,math.cos(incidence))
            drag=.011+.18*thickness**2+.036*lift**2+.87*math.sin(incidence)**2
            q=.5*area*math.hypot(speed,axial)
            thrust+=q*(speed*lift-axial*drag)
            power+=q*speed*(axial*lift+speed*drag)
        return thrust,power

    def loads(self, advance, setting):
        key=(advance,setting)
        if key in self.cache:
            return self.cache[key]
        induced=0.
        pitch=math.radians(setting)
        for _ in range(18):
            # Shared wake: the aft row sees more induced velocity. Count
            # mass flux through one projected disc, never two full areas.
            f=self.row(advance+induced*(1.-.5*self.coupling),pitch)
            b=self.row(advance+induced*(1.+.5*self.coupling),pitch)
            thrust=f[0]+b[0]
            flow=advance*abs(advance)+8.*thrust/math.pi
            velocity=.5*(math.copysign(math.sqrt(abs(flow)),flow)-advance)
            induced+=.36*(velocity-induced)
        # Off-design drag and hub losses. The stagnating or reverse-flow
        # branch is bounded for trim, deep stall and a feathered windmill.
        power=f[1]+b[1]+.004
        if thrust>0. and advance>=0.:
            power=max(power,thrust*(advance+max(0.,induced)))
        self.cache[key]=(thrust,power)
        return self.cache[key]
