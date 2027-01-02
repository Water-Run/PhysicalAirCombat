# SPDX-License-Identifier: GPL-3.0-or-later
"""Original estimated aircraft family polars and mechanical definitions.
All aerodynamic data in this module are simulation fits. Dimension rows
and engine metadata are separate from the editable normalized polars.
"""
import csv
from pathlib import Path
import math
import json

DATA=Path(__file__).resolve().parents[1]/"data"
PLAYERS=("F-20","MiG-29A","F-15C","J-7G","J-10A","J-8I","F-CK-1A","H-6N","J-12","B737-800","B-52H","Mirage-2000-5","Su-15TM","Lightning-F6")
SWEEP={"F-14B":48., "F-111F":53.5, "MiG-23MLD":54., "MiG-27K":54., "Tu-22M3":45., "B-1B":52.5,
       "Su-17M4":33., "Su-22M4":33.}
FINS={"eagle","tomcat","warthog","foxbat","foxhound","blackbird","nighthawk","flanker","fulcrum","albatross","hornet","antei"}
NO_TAIL={"mirage","firebird","charger","blackbird","nighthawk"}
PILOT_EYE={"B737-800":[-15.251,-.443,.677],"F-5A":[-2.744,0.,.796],"F-15C":[-6.355,0,1.361],"J-12":[-3.083,0.,.72],"J-7G":[-3.134,0,.891],"J-10A":[-4.862,0,.971],
           "J-8I":[-6.338,0,1.056],"F-CK-1A":[-3.677,0,.636]}
# Positive lift is up. The negative-alpha and post-stall branches are
# independent. Curves are continuous beyond 90 degrees for departures.
# Nose and main strut from full extension to full compression, in metres.
# Airbus, A320 Aircraft Characteristics, figures 2-9-0-991-015 and -011:
# https://mediaassets.airbus.com/pm_38_916_916266-iujedqawwy.pdf
# F-15C nose, fitted: ten photographs put the axle 0.32 m lower in flight than on
# the ground, give or take 0.04. The lower limit is 84% of this stroke. None is
# published. Zero leaves the leg to strut_stroke() in gear.hpp.
# Middle of the tail cone end over the middle of the body, where a planning
# manual gives it. A320: APU exhaust 5.20 m and body 2.43 to 6.58 m on jacks.
TAIL_END={"A320-214":.695}
STROKES={"A320-214":[.43,.4699],"F-15C":[.333,0.]}
PLAYER_AERO={
 "Su-15TM":dict(
    # Late double delta. Integrate both panels through the buried centre
    # section for the 4.648 m reference chord. These are clean fitted
    # polars. Powered flap lift is solved from the two live bleed lines.
    lift=[(-180,0),(-137,.52),(-90,0),(-47,-.688),(-32,-.779),(-24,-.901),
          (-18,-.943),(-12,-.681),(-6,-.313),(0,.038),(4,.288),(8,.552),(12,.806),
          (15,.995),(18,1.127),(20,1.194),(21.6,1.214),(24,1.163),(29,.983),
          (36,.895),(47,.773),(64,.476),(90,0),(136,-.52),(180,0)],
    pitch_moment=[(-180,0),(-90,.113),(-46,.176),(-23,.136),(-12,.077),(-6,.047),
                  (0,.016),(5,-.013),(11,-.047),(17,-.085),(21,-.119),
                  (26,-.161),(37,-.203),(84,-.084),(180,0)],
    pitch_power=.254,roll_power=.069,yaw_power=.051,induced_factor=.1555,
    inertia_kg_m2=[16220.,184270.,197540.],chord_m=4.770349,full_flap_deg=45.),
 "Mirage-2000-5":dict(
    # Delta-wing family fit, not the stock RDI-C coefficient or an
    # operational envelope. Pitch and roll share the two trailing hinges.
    lift=[(-180,0),(-143,.511),(-90,0),(-48,-.721),(-27,-.893),(-18,-.934),
          (-11,-.647),(-5,-.28),(0,.044),(4,.303),(8,.573),(11,.772),(15,1.006),
          (18,1.182),(21,1.326),(24,1.41),(25.2,1.43),(28,1.372),(32,1.234),
          (39,1.045),(48,.893),(61,.621),(85,.126),(90,0),(133,-.62),(180,0)],
    pitch_moment=[(-180,0),(-91,.128),(-41,.207),(-23,.115),(-10,.052),(0,.008),
                  (7,-.018),(16,-.041),(23,-.069),(27,-.091),(37,-.187),
                  (49,-.219),(85,-.121),(180,0)],
    pitch_power=.185,roll_power=.082,yaw_power=.048,induced_factor=.152,
    inertia_kg_m2=[7254.,53561.,59448.],chord_m=4.682,full_flap_deg=25.),
 "F-15C":dict(
    lift=[(-180,0),(-130,.62),(-90,0),(-49,-.73),(-30,-.893),(-20,-1.04),(-12,-.817),
          (-6,-.354),(0,.086),(4,.396),(8,.699),(13,1.034),(18,1.298),(22,1.451),(25,1.51),
          (28,1.469),(32,1.327),(38,1.087),(46,.939),(62,.733),(88,.054),(90,0),(140,-.65),(180,0)],
    pitch_moment=[(-180,0),(-86,.14),(-32,.192),(-18,.123),(-6,.044),(0,.009),(7,-.024),
                  (14,-.059),(21,-.078),(28,-.098),(36,-.167),(51,-.226),(99,-.079),(180,0)],
    pitch_power=.312,roll_power=.085,yaw_power=.059,induced_factor=.115,
    inertia_kg_m2=[36300,165100,187900],chord_m=4.847),
 "J-7G":dict(
    lift=[(-180,0),(-140,.45),(-90,0),(-51,-.715),(-32,-.782),(-20,-.898),(-10,-.57),
          (-5,-.251),(0,.058),(4,.303),(9,.591),(13,.804),(18,1.105),(21,1.231),(23,1.292),
          (26,1.246),(29,1.156),(36,.942),(42,.814),(60,.662),(90,0),(126,-.647),(180,0)],
    pitch_moment=[(-180,0),(-88,.121),(-40,.174),(-18,.104),(-7,.049),(0,.012),(6,-.021),
                  (12,-.051),(19,-.091),(24,-.144),(32,-.191),(53,-.204),(90,-.094),(180,0)],
    pitch_power=.243,roll_power=.072,yaw_power=.046,induced_factor=.147,
    inertia_kg_m2=[5950,53950,58610],chord_m=3.658),
 "F-CK-1A":dict(
    # Independent fitted lift and trim curves. The low-alpha slope
    # includes the finite swept wing. The post-stall branch is a game fit.
    lift=[(-180,0),(-138,.548),(-92,.026),(-90,0),(-52,-.663),(-31,-.821),(-18,-.959),
          (-11,-.661),(-6,-.344),(0,.078),(4,.355),(8,.637),(12,.883),(16,1.103),
          (20,1.315),(24,1.44),(27,1.346),(31,1.16),(37,.951),(49,.802),(90,0),(140,-.564),(180,0)],
    pitch_moment=[(-180,0),(-90,.102),(-40,.183),(-26,.144),(-11,.07),(0,.011),
                  (8,-.031),(15,-.063),(23,-.097),(29,-.132),(43,-.214),(92,-.108),(180,0)],
    pitch_power=.283,roll_power=.083,yaw_power=.052,induced_factor=.112,
    inertia_kg_m2=[7810.,52250.,58920.],chord_m=2.924,full_flap_deg=22.),
 "J-10A":dict(
    lift=[(-180,0),(-144,.465),(-90,0),(-51,-.748),(-36,-.86),(-24,-.97),(-12,-.764),
          (-5,-.317),(0,.055),(4,.334),(8,.63),(12,.901),(16,1.16),(20,1.362),(24,1.495),
          (26,1.526),(30,1.44),(34,1.302),(41,1.085),(58,.757),(90,0),(137,-.572),(180,0)],
    pitch_moment=[(-180,0),(-89,.13),(-38,.18),(-21,.084),(-9,.021),(0,.005),
                  (6,-.008),(13,-.024),(17,-.033),(24,-.045),(28,-.086),(34,-.141),(48,-.234),(90,-.093),(180,0)],
    pitch_power=.296,roll_power=.092,yaw_power=.051,induced_factor=.137,
    inertia_kg_m2=[11620,77540,85810],chord_m=4.19)
}

def planform(a):
    """Estimate a rib stack from measured span, root, taper and sweep.

    The quarter chord of the mean aerodynamic chord is placed near the
    design CG. Profiles with separate station drawings override this fit.
    """
    b=a["span_m"]*.5
    x=a["body_radius"]*(1.58 if a["form"] in FINS else 1.02)
    if a["sweep_delta"]: x=b*.267
    length=b-x
    taper=a["taper"]
    root=a["root_chord"]
    swing=math.tan(math.radians(a["wing_sweep"]))*length
    ybar=(1.+2.*taper)/(3.*(1.+taper))
    origin=-swing*ybar-.25*a["chord_m"]
    high=a["form"] in {"highwing","warthog","bear","albatross","corsair","flogger"}
    large=a["role"] in {"transport","liner","bomber"}
    rise=.079 if a["role"]=="liner" else -.046 if high else .021
    if a["form"] in ("peacemaker","stratofortress","stratojet"):rise=.012
    plane=a["body_radius"]*(.546 if high else -.414 if large else -.084)
    ribs=[]
    for t in (0.,.163,.363,.546,.721,.852,.974,1.):
        front=origin+t*swing
        chord=root*(1.-(1.-taper)*t)
        if a["form"]=="phantom" and t>.637:
            base=(t-.637)*length*.197
        else:base=0.
        depth=max(.042,chord*(.113 if large else .061)*(1.-.159*t))
        ribs.append([round(v,6) for v in (x+t*length,front,front+chord,plane+rise*length*t+base,depth)])
    return dict(division=4 if large else 3,hinge=.741,ribs=ribs)


def read(file):
    with (DATA/file).open(encoding='utf8',newline='') as source:
        for values in csv.DictReader(source):
            for k,value in values.items():
                if k not in ("id","drive","form","role","engines","variant"):values[k]=float(value or 0)
            yield values


def jet_maps(spec):
    bypass=spec["bypass"]
    augmented=spec["wet_kn"]>spec["dry_kn"]+.01
    high=spec["id"] in ("J58-P4","RD36-51A","R15BD-300","D30F6")
    speeds=(0,.31,.59,.78,.9,1.04,1.27,1.6,2.13,2.65,3.1,3.5)
    ratio=min(1.,bypass/5.5)
    def table(wet):
        out=[]
        response=1. if wet and augmented else 0.
        for m in speeds:
            intake=(1.-.235*m*(1.+ratio)+m*m*.225/(1.+ratio)+.119*m*response)
            if not high:
                intake/=1.+max(.0,m-1.04)**1.64*(.361 if augmented else .665)+.348*max(0.,m-1.738)**2
            else:
                intake/=1.+.217*max(0.,m-1.13)**1.83+1.12*max(0.,m-2.87)**2
            lapse=[1.,.782,.569,.376,.217,.128,.055]
            row=[m]
            for j,scale in enumerate(lapse):
                ram=1.+(.104+response*.022)*min(m,2.5)*j*(1.-.748*ratio)
                row.append(round(max(0.,intake*scale*ram),5))
            out.append(row)
        return out
    spec.update(idle_n1=27 if bypass>2 else 36,
                idle_n2=58,mil=table(False),wet=table(True))


def unit_fit(spec,point,index):
    label={"display_name":spec["display_name"]} if "display_name" in spec else {}
    if spec.get("paired"):
        label.update(paired=True)
    return {"id":spec.get("id",""),**label,"drive":spec.get("drive","jet"),"point":list(point),
            "aug":spec.get("wet_kn",0)>spec.get("dry_kn",0)+.01,
            "rated_kw":spec.get("shaft_kw",0.),"rpm":spec.get("prop_rpm",0.),
            "diameter":spec.get("diameter_m",0.),"blades":int(spec.get("blades",0)),
            # A matched jet pair shares a rotor design, even when its nacelles
            # are mirrored. Retain counter-rotation on the propeller drives.
            "ratio":spec.get("ratio",1.),"sense":spec.get("fan_sense",1) if spec.get("drive","jet")=="jet"
                    else (-1 if spec.get("paired") else 1 if index%2==0 else -1)}


def generate(original,power):
    for name,spec in power.items():
        spec.update(id=name,drive="jet",dry_kn=spec["mil_kn"])
    for name,profile in original.items():
        pos=profile["engine_offsets_m"]
        profile["role"]="fighter"
        profile["form"]="fulcrum" if name=="MiG-29A" else "tiger"
        profile["engines"]=[unit_fit(power[profile["engine"]],(pos[0],pos[1]*side,pos[2]),i)
                         for i,side in enumerate((0,) if profile["engine_count"]==1 else (-1,1))]
        profile["speed"]=230.
        profile["player"]=name in PLAYERS
        profile["sweep_delta"]=0.
    for spec in read("powerplants.csv"):
        if spec["id"]=="R13-300":
            spec.update(display_name="Tumansky R-13-300")
        if spec["id"]=="NK12MA":
            spec.update(display_name="Kuznetsov NK-12MA / AV-90",paired=True)
        if spec["id"]=="Spey511-5":
            spec["display_name"]="Rolls-Royce Spey 511-5 (RB.163-25)"
        if spec["id"]=="Avon301R":
            spec["display_name"]="Rolls-Royce Avon 301R"
        if spec["id"]=="D30KU154-II":
            spec["display_name"]="Soloviev D-30KU-154 II"
        if spec["drive"]=="jet":
            spec["mil_kn"]=spec["dry_kn"]
            jet_maps(spec)
            if spec["id"]=="R13-300":
                spec.update(idle_n1=34.,idle_n2=57.5)
        power[spec["id"]]=spec
    rows=list(read("fleet.csv"))
    count_before=len(original)
    for r in rows:
        name=r["id"]
        if name in original:raise ValueError(f"Duplicate aircraft id {name}")
        engines=[]
        for mounting in r["engines"].split("|"):
            engine,xyz=mounting.split("@")
            right,aft,up=map(float,xyz.split(":"))
            for side in ((0.,) if right==0 else (-1.,1.)):
                engines.append(unit_fit(power[engine],(aft,right*side,up),len(engines)))
        span,length,area,dry=r["span"],r["length"],r["area"],r["empty"]
        count=len(engines)
        liner=r["role"] in ("transport","liner")
        big=r["role"] in ("transport","liner","bomber")
        delta=r["form"] in NO_TAIL or "fishbed" in r["form"] or "finback" in r["form"]
        chord=area/span*1.133
        aspect=span*span/area
        induced=round(1./(math.pi*aspect*(.843 if liner else .796 if big else .747)),5)
        jx=dry*(span*(.152 if big else .137))**2
        jy=dry*(length*(.249 if big else .208))**2
        jz=jy*.967+jx*.897
        crit,clmax=r["critical"],r["clmax"]
        baseline=.194 if liner else .14 if big else .048 if delta else .093
        slope=min(.11,1.18*(clmax-baseline)/crit)
        lift=[(-180,0),(-138,.569),(-90,0),(-46,-.747),(-27,-.89),(-16,-.977),
              (-8,round(baseline-slope*8,5)),(0,baseline),(4,round(baseline+slope*4,5)),
              (crit*.641,round(.774*clmax,5)),(crit*.863,round(.948*clmax,5)),(crit,clmax),
              (crit+4,round(.82*clmax,5)),(crit+10,round(.674*clmax,5)),(46,.817),(66,.53),(90,0),
              (133,-.561),(180,0)]
        # Level static balance about the reference mass centre. The B-52's two
        # main pairs straddle it, so its forward pair carries almost half.
        main=r["wheelbase"]*r["nose_load"]
        nose=-length*r["nose"]
        eye=PILOT_EYE.get(name,[nose+length*(.097 if big else .272),0.,r["body"]*(.39 if big else 1.281)])
        profile=dict(name=r["variant"],form=r["form"],role=r["role"],player=name in PLAYERS,
            length_m=length,span_m=span,area_m2=area,chord_m=round(chord,4),engine_count=count,
            mass_empty_equipped_kg=dry,fuel_capacity_kg=r["fuel"],eye_m=eye,nose_m=round(nose,5),
            contact_m=[r["gear"],round(main-r["wheelbase"],4),round(main,4),r["track"]],
            limit_g=r["g"],critical_aoa_deg=crit,
            inertia_kg_m2=[round(n,1) for n in (jx,jy,jz)],engines=engines,speed=r["speed"],
            full_flap_deg=39 if big else 32,roll_power=.043 if big else .075,
            pitch_power=.291 if big else .22 if delta else .257,yaw_power=.051 if big else .044,
            parasite_cd=r["cd0"],induced_factor=induced,lift=lift,wing_sweep=r["sweep"],
            sweep_delta=SWEEP.get(name,0.),body_radius=r["body"],root_chord=r["root"],taper=r["taper"],
            fin_height=r["fin"],pitch_moment=[(-180,0),(-90,.113),(-40,.229),(-17,.116),
            (-8,.066),(0,.008),(8,-.043),(16,-.086),(24,-.136),(36,-.221),(75,-.098),(180,0)])
        if name=="F-5A":
            # NASA NTRS 19750004862, three-view of the instrumented test aircraft.
            profile.update(nose_m=-8.342,contact_m=[1.596,-3.938,.748,1.684],
                           chord_m=2.356,full_flap_deg=25.)
        if name=="F-CK-1A":
            # Production A: twin side intakes and a close main-wheel track.
            # Coordinates measured from the in-game reference, in metres.
            profile.update(contact_m=[1.689,-4.344,.802,.986],nose_m=-8.469)
        if name=="J-8I":
            # The stated overall length includes the low pitot boom. The
            # physical annular lip and the tail tip are separate stations.
            # Wheelbase, airfoil and body inertias remain visual/FDM fits.
            profile.update(contact_m=[1.965,-6.057,1.203,1.886],chord_m=5.704,
                           inertia_kg_m2=[16780.,162300.,173900.])
        if name=="Mirage-2000-5":
            profile.update(contact_m=[2.157,-4.229,.811,1.735],nose_m=-8.155)
        if name=="Lightning-F6":
            # The long forward pressure head sets the nominal overall length.
            # The nose gear is a free caster and both mains fold aft and out.
            profile.update(contact_m=[2.328,-4.412,.823,2.065],nose_m=-9.129,
                           chord_m=4.159,full_flap_deg=28.,
                           inertia_kg_m2=[16412.,112620.,121980.])
        if name=="Su-15TM":
            profile.update(contact_m=[2.085884,-4.983,.877,2.465],nose_m=-13.592,
                           pressure_volume_m3=1.824)
        if name in ("Lightning-F6","Mirage-2000-5","Su-15TM"):
            shell=json.loads((DATA/"shells"/(name+".json")).read_text(encoding="utf8"))
            for engine,case in zip(engines,shell["engineCases"],strict=True):
                assert case[0]<case[1]<=engine["point"][0] and case[2]>0.
                engine["case_m"]=case
                if "engineReference" in shell:
                    reference=shell["engineReference"]
                    assert reference["dry_kg"]>0. and reference["air_kg_s"]>0. and reference["pressure_ratio"]>1.
                    engine["core"]=reference
        if name=="An-22":
            # Mean chord is integrated from the same station list as the
            # wing mesh. The static polar targets a clean L/D around 13.
            cabin=json.loads((DATA/"shells"/(name+".json")).read_text(encoding="utf8"))
            profile.update(nose_m=-23.07,contact_m=[4.675,-15.35,1.92,3.975],
                           chord_m=5.93473,full_flap_deg=35.,
                           pitch_power=.268,roll_power=.039,yaw_power=.058,
                           induced_factor=.0441,crew_eyes=cabin["crewEyes"],
                           tailplane_fins=cabin["tailplaneFins"],fixed_landing_lights=cabin["fixedLandingLights"],
                           pressure_volume_m3=cabin["pressureVolumeM3"],
                           inertia_kg_m2=[11172000.,18510000.,27343000.],
                           lift=[(-180,0.),(-135,.64),(-90,0.),(-46,-.804),(-25,-.932),
                                 (-16,-1.07),(-11,-.804),(-7,-.437),(-4,-.153),
                                 (0,.228),(4,.626),(8,1.035),(11,1.333),(13.4,1.548),
                                 (15.7,1.659),(17.5,1.577),(20.,1.366),(25.,1.177),
                                 (33.,1.021),(45.,.878),(65.,.487),(90.,0.),(144.,-.57),(180.,0.)],
                           pitch_moment=[(-180,0.),(-95,.112),(-36,.181),(-18,.168),
                                         (-9,.101),(0,.032),(5,-.004),(11,-.058),
                                         (16,-.107),(24,-.167),(36,-.22),(81,-.1),(180.,0.)])
        if name in ("Trident-1E","Tu-154","H-6N","B-52H","Lightning-F6","Mirage-2000-5","An-22","Su-15TM"):
            shell=json.loads((DATA/"shells"/(name+".json")).read_text(encoding="utf8"))
            x,y,z=shell["eye"]
            dy,dz=shell.get("deckShiftYZ",(0.,0.))
            profile["eye_m"]=[z+dz,x,y+dy]
            if "crewEyes" in shell:
                if "crewYawDeg" in shell:assert len(shell["crewYawDeg"])==1+len(shell["crewEyes"])
                profile["crew_eyes"]=[[sx,sy+dy,sz+dz] for sx,sy,sz in shell["crewEyes"]]
        if name=="Tu-154":profile["full_flap_deg"]=45.
        if name in ("H-6N","B737-800","B-52H"):profile["navigation_only"]=True
        profile.update(PLAYER_AERO.get(name,{}))
        original[name]=profile
    # Heights over the ground were taken from parked aircraft. The struts hang
    # lower by their static travel.
    travel=json.loads((DATA/"strut-travel.json").read_text(encoding="utf8"))
    assert set(travel)==set(original)
    for name,a in original.items():
        row=travel[name]
        a["reference_compression_m"]=row["static_m"]
        a["box_height_m"]=row["box_m"]
        a["contact_m"]=[round(row["parked_m"]+row["static_m"],6),*a["contact_m"][1:]]
        if name in STROKES:a["strut_stroke_m"]=STROKES[name]
        if name in TAIL_END:a["tail_end_m"]=TAIL_END[name]
    stations=json.loads((DATA/"planforms.json").read_text(encoding="utf8"))
    service=json.loads((DATA/"service.json").read_text(encoding="utf8"))
    devices=json.loads((DATA/"high-lift.json").read_text(encoding="utf8"))["types"]
    spoilers=json.loads((DATA/"spoilers.json").read_text(encoding="utf8"))["types"]
    # Written by tests/high_lift.cpp from the strip solution, for the editors.
    polar=json.loads((DATA/"high-lift-polar.json").read_text(encoding="utf8"))
    for name,a in original.items():
        a["flap_lift"]=polar[name]
        # Elevons move to their own stops. Every other type takes its flap
        # angle from the installed geometry.
        if devices[name]["flap"]:a["full_flap_deg"]=devices[name]["flap"]["deg"]
        if name in service:a["service"]=service[name]
        a["plan"]=stations[name] if name in stations else planform(a)
        leaves=spoilers.get(name,{})
        if name in stations and not leaves.get("aileron",True):
            # The modeler hangs these panels from the ribs.
            first=leaves["panels"][0]
            assert all(leaf["chord"]==first["chord"] and leaf["roll"]==first["roll"] for leaf in leaves["panels"])
            strip={"front":first["chord"][0],"rear":first["chord"][1],"limit_deg":float(first["roll"]),
                   "panels":[leaf["span"] for leaf in leaves["panels"]]}
            a["plan"]={key:value for k,v in a["plan"].items()
                       for key,value in ((("spoiler",strip),(k,v)) if k=="ribs" else ((k,v),))}
        wing=a["plan"]
        ribs=wing["ribs"]
        assert 0<wing["division"]<len(ribs)-1 and len(ribs)<=10 and len(a["lift"])<=32
        assert all(q[0]>p[0] for p,q in zip(ribs,ribs[1:]))
        assert all(f<t and depth>0 for _,f,t,_,depth in ribs)
    assert len(original)==count_before+len(rows) and set(PLAYERS)<=set(original)
    return original,power
