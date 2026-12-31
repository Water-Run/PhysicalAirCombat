# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## The J-7G centre body must follow the simulator's jack at every Mach number
## and keep clear of the lip and the duct around it.
## Usage: godot --headless --path native -s res://tests/cone_travel.gd
const RIG:=preload("res://rig.gd")
const TRAVEL:=.24
var sim:RefCounted
var faults:=0

func _initialize()->void:
    sim=ClassDB.instantiate("FlightRuntime")
    if sim==null or not sim.open(ProjectSettings.globalize_path("res://../data")):quit(2);return
    call_deferred("run")

func fault(text:String)->void:
    push_error(text)
    faults+=1

func request(body:Dictionary)->Dictionary:
    var reply:Variant=JSON.parse_string(sim.exchange(JSON.stringify(body)))
    return reply if reply is Dictionary else {}

## Station, radius about the duct axis and quadrant of every triangle corner.
func corners(rig:Node3D,cone:Node3D,inside:bool,axis:Vector2)->PackedVector3Array:
    var out:=PackedVector3Array()
    for node in rig.find_children("*","MeshInstance3D",true,false):
        var part:MeshInstance3D=node
        if (part==cone or cone.is_ancestor_of(part))!=inside or part.mesh==null or not part.is_visible_in_tree():continue
        var pose:=rig.global_transform.affine_inverse()*part.global_transform
        for v in part.mesh.get_faces():
            var at:=pose*v
            var off:=Vector2(at.x,at.y)-axis
            out.append(Vector3(at.z,off.length(),(1 if off.x>0. else 0)+(2 if off.y>0. else 0)))
    return out

## Outer radius of the centre body at a station, straight between its rings.
func radius(rings:Array,z:float)->float:
    for i in range(1,rings.size()):
        if z>=rings[i-1].x and z<=rings[i].x:
            return lerpf(rings[i-1].y,rings[i].y,inverse_lerp(rings[i-1].x,rings[i].x,z))
    return 0.

func run()->void:
    var rig:=RIG.new()
    root.add_child(rig)
    if not rig.open("J-7G",false):
        fault("J-7G has no model");quit(1);return
    var cone:Node3D=null
    var base:=0.
    for action in rig.actuators:
        if action.label=="intake cone":
            cone=action.node
            base=cone.position.z
    if cone==null:
        fault("no centre body");quit(1);return
    var axis:=Vector2(cone.position.x,cone.position.y)
    var widest:={}
    for p in corners(rig,cone,true,axis):
        var slot:=roundi(p.x*200.)
        widest[slot]=maxf(float(widest.get(slot,0.)),p.y)
    var rings:=[]
    for slot in widest:rings.append(Vector2(slot*.005,widest[slot]))
    rings.sort_custom(func(a:Vector2,b:Vector2)->bool:return a.x<b.x)
    # Drop triangles that already reach into the body at rest. Those are the
    # arms that carry it, and they stay with the duct.
    var shell:=PackedVector3Array()
    var all:=corners(rig,cone,false,axis)
    var mounts:=0
    var mounts_from:=INF
    for i in range(0,all.size(),3):
        var buried:=false
        for k in 3:buried=buried or all[i+k].y<radius(rings,all[i+k].x)
        if buried:
            mounts+=1
            for k in 3:mounts_from=minf(mounts_from,all[i+k].x)
        else:shell.append_array(all.slice(i,i+3))
    # The lip is the foremost station where walls stand on all four sides.
    # The pressure boom ahead of it does not surround the body.
    var lip:=INF
    var walls:={}
    for p in all:
        if p.y>.25 and p.y<.6:
            var slot:=roundi(p.x/.02)
            walls[slot]=int(walls.get(slot,0))|(1<<int(p.z))
    for slot in walls:if walls[slot]==15:lip=minf(lip,slot*.02)
    print("lip %.3f, tip %.3f, %d mounting triangles from %.2f aft"%[lip,rings[0].x,mounts,mounts_from])
    var last:=INF
    # The test start accepts up to 470 m/s. Faster rows hold the jack where the
    # schedule has it, 0.16 m out for each Mach number above one.
    for mach in [.4,.9,1.1,1.3,1.5,1.7,1.9,2.05,2.2,2.35,2.5]:
        var config:={"scenario":0,"aircraft":"J-7G","sandbox":1,"weather":0,"physicsHz":540,
            "testHeight":11000.,"testSpeed":295.07*minf(mach,1.5),"testPower":1.}
        var frame:=request({"op":"start","config":config})
        if frame.get("ok",false):frame=request({"op":"frame","steps":540})
        if not frame.get("ok",false):
            fault("no flight at Mach %.2f: %s"%[mach,str(frame.get("error",""))]);continue
        if mach>1.5:frame.own.intake[0][0]=(mach-1.)*.16/TRAVEL
        rig.pose(frame.own,float(frame.state.time),frame.state)
        var jack:=float(frame.own.intake[0][0])
        var out:=base-cone.position.z
        var least:=INF
        var where:=0.
        var entry:=INF
        for p in shell:
            var solid:=radius(rings,p.x+out)
            if solid<=0.:continue
            if p.y-solid<least:
                least=p.y-solid
                where=p.x
            if absf(p.x-lip)<.06:entry=minf(entry,p.y-solid)
        print("Mach %.2f%s  jack %.3f  body out %.3f m  tip ahead of lip %.3f m  gap at lip %.3f m  least gap %.3f m at %.2f"%
            [mach if mach>1.5 else float(frame.state.mach)," (held)" if mach>1.5 else "",jack,out,lip-rings[0].x+out,entry,least,where])
        if absf(out-TRAVEL*jack)>.0015:fault("centre body is not at its jack")
        if least<=.005 or entry<=.05:fault("centre body touches the duct at Mach %.2f"%mach)
        if mach>1.2 and cone.position.z>=last-.0001:fault("centre body did not move out by Mach %.2f"%mach)
        last=cone.position.z
    print("cone travel ",("failed" if faults else "passed"))
    quit(1 if faults else 0)
