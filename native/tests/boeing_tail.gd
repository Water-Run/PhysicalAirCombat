# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/stand.gd"
## Compare support and elevator rotations with the measured actuator state.
const MODEL="B737-800"
var rig:RIG

func request(msg:Dictionary)->Dictionary:
    var p:Dictionary=JSON.parse_string(simulator.exchange(JSON.stringify(msg)))
    if not p.get("ok",false):push_error("B737-800 missing flight result");quit(4)
    return p

func pose(p:Dictionary)->void:
    rig.load_field(simulator.skin_field(0))
    rig.pose(p.own,p.state.time,p.state)

func shoot()->void:
    var tag:="tail" if models.is_empty() else models[0]
    if not tag.is_valid_filename():quit(2);return
    base+=tag+"/"
    DirAccess.make_dir_recursive_absolute(base)
    simulator=ClassDB.instantiate("FlightRuntime")
    if not simulator.open(ProjectSettings.globalize_path("res://../data")):quit(2);return
    rig=RIG.new()
    stage.add_child(rig)
    if not rig.open(MODEL,false):quit(3);return
    var cfg:={"aircraft":MODEL,"loadout":3,"fuel":.75,"assist":false,"weather":0,"seed":2046}
    var f:=request({"op":"stand","config":cfg,"steps":16})
    pose(f)

    var count:=0
    var incidence:=0.
    for mode in ["neutral","pull","push","trim","combined","rudder"]:
        var pitch:=.92 if mode in ["pull","combined"] else -.92 if mode=="push" else 0.
        var yaw:=.9 if mode=="rudder" else 0.
        var offset:=1. if mode in ["trim","combined"] else 0.
        for i in (48 if mode in ["trim","rudder"] else 3):
            f=request({"op":"stand","steps":48,"axes":{"pitch":pitch,"yaw":yaw},"buttons":[["trim",offset]]})
            pose(f)
            var angle:float=f.own.tailIncidence
            if absf(angle-incidence)>.00165:push_error("trim jumped");quit(4);return
            incidence=angle
            if (mode in ["neutral","push","pull"] and angle!=0.) or (mode=="combined" and absf(angle)<.07):
                push_error("elevator and stabilizer not independent");quit(5);return
            for side in 2:
                var tail:Node3D=rig.parts[9+side]
                var servo:Node3D
                for item in tail.get_children():
                    if item.get_meta("label","")=="stabilator":servo=item
                if servo==null or not tail.get_meta("carries_elevator",false):
                    push_error("missing elevator");quit(6);return
                var hinge:=RIG.vec(servo.get_meta("axis")).normalized()
                var pin:=RIG.vec(tail.get_meta("motion").trim_pivot)
                var solved:=Basis(hinge,float(f.own.servos[side][3]))
                # Bending turns the surface about its root rib. The rib itself
                # stays on the fuselage and the tip moves by the solved travel.
                var bend:Transform3D=rig._tail_bend(f.own,-1 if side==0 else 1)
                var fixed:=bend.basis*Basis(Vector3.RIGHT,angle)
                var d:Vector3=tail.transform*pin-bend*pin
                var root:Array=rig.TAIL_PROFILES.root_rib(MODEL)
                var out:=-1. if side==0 else 1.
                var rib:=Vector3(out*root[0],root[1],pin.z)
                var tip:=rib+Vector3(out*root[2],0.,0.)
                if (bend*rib-rib).length()>.00001 or absf((bend*tip-tip).y-float(f.own.tailBend[side]))>.0005:
                    push_error("tail root left the fuselage");quit(9);return
                if not tail.basis.is_equal_approx(fixed) or not servo.basis.is_equal_approx(solved) or d.length()>.00001:
                    push_error("visual pivot error");quit(7);return
                if i>=2 and absf(pitch)>.5 and float(f.own.servos[side][3])*pitch>-.25:
                    push_error("wrong elevator sign");quit(8);return
                count+=1
        print(mode," incidence ",rad_to_deg(f.own.tailIncidence)," elevator ",rad_to_deg(f.own.servos[0][3])," rudder ",rad_to_deg(f.own.servos[0][4]))
        if DisplayServer.get_name()!="headless" and not models.is_empty():
            await snap(mode,Vector3(-11.,4.35,26.2),Vector3(-3.7,1.57,17.98),29.)
            await snap(mode+"-side",Vector3(-34.,1.51,16.6),Vector3(0.,1.51,16.63),14.,5.54)
    print("Boeing controls ",count," physical carrier and elevator positions")
    rig.free()
    simulator.close()
    quit()
