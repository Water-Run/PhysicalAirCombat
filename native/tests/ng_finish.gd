# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/boeing_tail.gd"
## Wing-bearing kinematics, rear bulkhead and integral fuel cells.
func shoot()->void:
    base+="ng-finish/"
    DirAccess.make_dir_recursive_absolute(base)
    simulator=ClassDB.instantiate("FlightRuntime")
    if not simulator.open(ProjectSettings.globalize_path("res://../data")):quit(2);return
    rig=RIG.new()
    stage.add_child(rig)
    preload("res://tests/every_seat.gd").unlock()
    if not rig.open(MODEL,true):quit(3);return
    var f:=request({"op":"stand","config":{"aircraft":MODEL,"loadout":3,"fuel":.75,"assist":false,"weather":0},"steps":16})
    pose(f)
    var empty:=[]
    for i in 2:
        var rail:=[]
        for j in 66:rail.append(0)
        empty.append(rail)
    var sample:Dictionary=f.own.duplicate(true)
    for offset in [0,350,-150,0]:
        sample.rails=empty.duplicate(true)
        for station in 11:
            for edge in 2:sample.rails[0][station*6+3*edge+1]=offset
        rig.pose(sample,0.,f.state)
        for side in 2:
            var pod:Node3D=rig.parts[7+side]
            var expected:Vector3=Vector3.UP*(offset*.0001 if side==0 else 0.)
            if not pod.has_meta("pylon_station") or pod.position.distance_to(expected)>.00001 or not pod.basis.is_equal_approx(Basis.IDENTITY):
                push_error("Pylon displacement "+str([side,expected,pod.position,pod.get_meta("pylon_station",0.)]))
                quit(4);return
    for k in 11:
        for edge in 2:sample.rails[0][6*k+edge*3+1]=100*k+edge*280
    rig.pose(sample,0.,f.state)
    var bent:Transform3D=rig.parts[7].transform
    rig.pose(sample,0.,f.state)
    if bent.basis.is_equal_approx(Basis.IDENTITY) or not bent.is_equal_approx(rig.parts[7].transform) or not is_equal_approx(bent.basis.determinant(),1.):
        push_error("Pylon attitude or cumulative drift");quit(5);return
    pose(f)
    print("NG bearings OK ",rig.parts[7].get_meta("pylon_station")," / ",rig.parts[8].get_meta("pylon_station")," eye ",rig.eye)
    if DisplayServer.get_name()!="headless":
        rig.inspect(5)
        await snap("cells",Vector3(0.,38.,1.4),Vector3(0.,0.,1.4),33.,21.5)
        rig.inspect(0)
        await snap("pylon",Vector3(-13.,-2.6,-9.3),Vector3(-4.83,-1.,-1.8),30.)
        rig.inside(true)
        for side in [-1,1]:
            var eye:=Vector3(absf(rig.eye.x)*side,rig.eye.y,rig.eye.z)
            await snap("aft"+str(side),eye,eye+Vector3(.61*side,-.02,1.),68.)
        await snap("forward",rig.eye,rig.eye+Vector3(.16,-.178,-1.),58.)
    rig.queue_free()
    await process_frame
    quit(0)
