# SPDX-License-Identifier: GPL-3.0-or-later
"""Shaft engine/propeller input for FlightGear's native JSBSim models.

The vane maps are dimensionless fits for the simulator. They are not
manufacturer tests. Airborne equilibrium is found by the native adapter.
"""
from math import pi, atan, tanh, degrees
from xml.etree import ElementTree as ET
from paired_rotor import Pair


def child(node,tag,val=None,unit=None,**attrs):
    if unit:attrs["unit"]=unit
    e=ET.SubElement(node,tag,attrs)
    if val is not None:e.text=format(val,".9g") if isinstance(val,(int,float)) else val
    return e


def internal(element,name,columns,rows,callback):
    t=child(element,"table",name=name,type="internal")
    lines=["          "+" ".join(map(str,columns))]
    for row in rows:
        lines.append("       "+str(row)+"   "+" ".join(format(callback(row,c),".8g") for c in columns))
    child(t,"tableData","\n"+"\n".join(lines)+"\n      ")


def piston(spec):
    e=ET.Element('piston_engine',name=spec["id"])
    hp=spec["shaft_kw"]/.745699872
    for row in [
        ("minmp",8.1,"INHG"),("maxmp",29.7,"INHG"),("man-press-lag",.204),
        ("displacement",4362.5,"IN3"),("maxhp",hp,"HP"),("cycles",4),("idlerpm",591),
        ("maxrpm",2700),("minthrottle",.062),("maxthrottle",1.),("volumetric-efficiency",.886),
        ("compression-ratio",6.7),("bore",5.75,"IN"),("stroke",6.,"IN"),("cylinders",28),
        ("cylinder-head-mass",3.377,"KG"),("ram-air-factor",.62),("cooling-factor",.98),
        ("starter-rpm",645),("starter-torque",2940),("numboostspeeds",1),
        ("ratedboost1",13.57,"PSI"),("ratedpower1",hp,"HP"),("ratedrpm1",2700),
        ("ratedaltitude1",13900.,"FT"),("boost-loss-factor",.041)]:
        child(e,*row)
    return e


def turbo(spec):
    hp=spec["shaft_kw"]/.745699872
    rpm=spec["prop_rpm"]*spec["ratio"]
    e=ET.Element('turboprop_engine',name=spec["id"])
    for name,value in [("idlen1",52),("maxn1",100),("maxpower",hp),("psfc",spec["tsfc"]),
        ("n1idle_max_delay",1.44),("startern1",27.5),("maxstartingtime",36),
        ("betarangeend",24),("reversemaxpower",44),("itt_delay",1.9)]:
        child(e,name,value)
    factor=child(e,"function",name="EnginePowerVC")
    table=child(factor,"table")
    child(table,"independentVar","position/h-sl-ft",lookup="row")
    child(table,"tableData","\n    0 1.0\n    12000 0.97\n    25000 0.854\n    36000 0.696\n    51000 0.421\n    ")
    if spec.get("paired"):
        # FGTurboProp uses *engine* RPM and US hp. Limit available torque
        # as the heavy pair accelerates. The small intercept starts the
        # shaft at rest without an instantaneous full-power impulse.
        internal(e,"EnginePowerRPM_N1",[0,15,30,52,65,80,90,100,108],
            [0,rpm*.015,rpm*.35,rpm*.72,rpm*.943,rpm,rpm*1.18],
            lambda r,n:hp*(.053*(n/52)**2 if n<52 else .053+.947*((n-52)/48)**1.42)*
                      min(1.,.001+1.062*r/rpm)*(1.-.33*max(0.,r/rpm-1.)))
        # JSBSim divides the nominal PSFC by this fitted schedule. Match
        # the published take-off and cruise consumptions in metric hp.
        t=child(e,"table",name="CombustionEfficiency_N1",type="internal")
        child(t,"tableData","\n        0 .39\n       52 .45\n       65 .82\n       80 1.27\n"
              "       88 1.39\n       92 1.349\n       96 1.18\n      100 1.0\n      108 .94\n      ")
    else:
        internal(e,"EnginePowerRPM_N1",[0,15,30,52,65,80,90,100,108],
            [0,rpm*.38,rpm*.7,rpm,rpm*1.18],
            lambda r,n:hp*(.061*(n/52)**2 if n<52 else .061+.939*((n-52)/48)**1.45)*
                          (.572+.428*min(1.,r/rpm))*(1.-.127*max(0.,r/rpm-1.)))
    internal(e,"ITT_N1",[0,1],[0,16,30,52,70,90,100,108],
        lambda n,running:(n*.91 if not running else 161.+n*5.73))
    return e


def disk(spec):
    e=ET.Element("propeller",name="AC-"+spec["id"],version="1.1")
    diameter=spec["diameter_m"]
    rpm=spec["prop_rpm"]
    pair=Pair(spec) if spec.get("paired") else None
    inertia=pair.inertia if pair else (diameter/5.79)**4*1038.*(spec["blades"]/3.)**.684
    for row in [
        ("ixx",inertia/1.35581795,"SLUG*FT2"),("diameter",diameter/.3048,"FT"),
        ("numblades",spec["blades"]),("gearratio",spec["ratio"]),("minpitch",8.),
        ("maxpitch",84.),("minrpm",rpm*.526),("maxrpm",rpm),("constspeed",1)]:
        child(e,*row)
    ratio=spec["shaft_kw"]*1000/(1.225*(rpm/60)**3*diameter**5)
    # Resolve thrust and absorbed power from advance ratio and blade
    # setting. Negative C_P permits a windmilling shaft at low pitch.
    def thrust(j,theta):
        inflow=degrees(atan(j/(pi*.736)))
        incidence=theta-inflow-2.84
        peak=.98*ratio**.641
        feather=max(.029,min(1.,(84-theta)/21.))
        return peak*tanh(incidence/17.2)*feather
    def power(j,theta):
        t=thrust(j,theta)
        idle=(.005+.0163*ratio)*(1.+.345*j*j)
        blade_loss=.736*abs(t)**1.5
        return (idle+blade_loss+max(0.,j)*t/.893) if t>0 else idle+max(.0,j)*t*.747
    index=[-.6,-.1,0,.3,.55,.84,1.1,1.4,1.75,2,2.25,2.6,3.,3.45,3.9,4.5,5.8,8.,14.]
    columns=[8,13,18,23,28,33,38,43,48,53,58,63,69,77,84]
    if pair:
        index=[-.6,-.2,0,.1,.2,.35,.55,.74,.95,1.15,1.35,1.55,1.75,1.95,
               2.05,2.15,2.25,2.4,2.6,2.85,3.15,3.6,4.,4.5,5.5,6.6,8.,11.,14.]
        columns=list(range(8,85,2))
        internal(e,"C_THRUST",columns,index,lambda j,theta:pair.loads(j,theta)[0])
        internal(e,"C_POWER",columns,index,lambda j,theta:pair.loads(j,theta)[1])
    else:
        internal(e,"C_THRUST",columns,index,thrust)
        internal(e,"C_POWER",columns,index,power)
    return e
