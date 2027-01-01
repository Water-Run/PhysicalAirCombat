# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Compare the actual PackedScenes at fixed scale. Example
## godot --path native -s res://tests/store_survey.gd -- before 16 35 F-15C
## Headless runs only measure meshes. No flight plan or save is written.
const RIG=preload("res://rig.gd")
const STAGE=preload("res://bay.gd")
const NAMES=preload("res://designations.gd")
var stage:STAGE
var folder:String
var failed:=false
var measured:={}

func _initialize()->void:
    run.call_deferred()

func fail(why:String)->void:
    push_error(why)
    failed=true

func shoot(label:String,origin:Vector3,view:Vector3,height:float)->void:
    stage.transparent_bg=false
    var camera:=stage.camera
    camera.keep_aspect=Camera3D.KEEP_HEIGHT
    camera.set_orthogonal(height,.01,80.)
    var up:=Vector3.FORWARD if absf(view.normalized().y)>.999 else Vector3.UP
    camera.look_at_from_position(origin+view.normalized()*20.,origin,up)
    stage.repaint()
    stage.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    for step in 4:await RenderingServer.frame_post_draw
    var picture:=stage.get_texture().get_image()
    if picture==null or picture.get_size()!=stage.size or picture.get_pixel(0,0).v<.01 or picture.save_png(folder+label+".png")!=OK:
        fail("Cannot save "+label)

# Intersect the baked shell with the suspension plane. Use the innermost
# positive crossing in each direction before taking a median, so fins,
# hoses and lugs do not become the diameter of the entire solid.
func slice_radii(shell:MeshInstance3D,pose:Transform3D,surface:int,radial:PackedFloat64Array)->void:
    var arrays:=shell.mesh.surface_get_arrays(surface)
    var mesh:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
    var indexes:PackedInt32Array=arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX]!=null else PackedInt32Array()
    var total:=indexes.size() if not indexes.is_empty() else mesh.size()
    for i in range(0,total,3):
        var a:=pose*mesh[i if indexes.is_empty() else indexes[i]]
        var b:=pose*mesh[i+1 if indexes.is_empty() else indexes[i+1]]
        var c:=pose*mesh[i+2 if indexes.is_empty() else indexes[i+2]]
        if (a.z>=0.)==(b.z>=0.):
            if (b.z>=0.)==(c.z>=0.):continue
            var tmp:=a
            a=c
            c=tmp
        elif (a.z>=0.)==(c.z>=0.):
            var tmp:=a
            a=b
            b=tmp
        var p:=a.lerp(b,a.z/(a.z-b.z))
        var q:=a.lerp(c,a.z/(a.z-c.z))
        var start:=Vector2(p.x,p.y)
        var edge:=Vector2(q.x,q.y)-start
        for j in radial.size():
            var dir:=Vector2.from_angle(TAU*float(j)/radial.size())
            var divisor:=dir.cross(edge)
            if absf(divisor)<1.e-10:continue
            var along:=start.cross(dir)/divisor
            var r:=start.cross(edge)/divisor
            if along>=-1.e-5 and along<=1.00001 and r>.002:radial[j]=minf(radial[j],r)

# A second independent measurement records a longitudinal profile.
# Intersect every triangle edge with evenly spaced transverse planes.
# Taking the greatest distance from the axis includes fins and brackets.
func profile(model:Node3D,low:float,high:float)->PackedFloat64Array:
    var radii:=PackedFloat64Array()
    const INTERVALS:=32
    radii.resize(INTERVALS-1)
    var step:=(high-low)/INTERVALS
    for shell:MeshInstance3D in model.get_meta("shells",[]):
        var pose:=shell.transform
        var parent:=shell.get_parent()
        while parent!=model:
            pose=parent.transform*pose
            parent=parent.get_parent()
        for surface in shell.mesh.get_surface_count():
            var arrays:=shell.mesh.surface_get_arrays(surface)
            var mesh:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
            var index:PackedInt32Array=arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX]!=null else PackedInt32Array()
            var count:=index.size() if not index.is_empty() else mesh.size()
            for j in range(0,count,3):
                for k in 3:
                    var u:=j+k
                    var v:=j+(k+1)%3
                    var left:=pose*mesh[u if index.is_empty() else index[u]]
                    var right:=pose*mesh[v if index.is_empty() else index[v]]
                    if absf(right.z-left.z)<1.e-7:continue
                    var start:=maxi(1,ceili((minf(left.z,right.z)-low)/step))
                    var stop:=mini(INTERVALS-1,floori((maxf(left.z,right.z)-low)/step))
                    for n in range(start,stop+1):
                        var cross:=left.lerp(right,(low+n*step-left.z)/(right.z-left.z))
                        radii[n-1]=maxf(radii[n-1],Vector2(cross.x,cross.y).length())
    return radii

func measure(code:int)->void:
    var model:=RIG.component(code)
    var lo:=Vector3.INF
    var hi:=-Vector3.INF
    var radius:=0.
    var vertices:=0
    var radial:=PackedFloat64Array()
    radial.resize(32)
    radial.fill(INF)
    for shell:MeshInstance3D in model.get_meta("shells",[]):
        var pose:=shell.transform
        var parent:=shell.get_parent()
        while parent!=model:
            pose=parent.transform*pose
            parent=parent.get_parent()
        for surface in shell.mesh.get_surface_count():
            slice_radii(shell,pose,surface,radial)
            for vertex:Vector3 in shell.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]:
                var point:=pose*vertex
                lo=lo.min(point)
                hi=hi.max(point)
                radius=maxf(radius,Vector2(point.x,point.y).length())
                vertices+=1
    if not vertices or not lo.is_finite() or not hi.is_finite():
        fail("Missing or invalid store "+str(code))
        model.free()
        return
    var key:="store-"+str(code)
    radial.sort()
    var waist:float=.5*(radial[15]+radial[16])
    if not is_finite(waist) or waist>radius:
        fail("Suspension section missing on "+key)
        waist=0.
    measured[key]={"radii":profile(model,lo.z,hi.z),"waist":waist,"length":hi.z-lo.z,"nose":-lo.z,"aft":hi.z,
        "width":hi.x-lo.x,"height":hi.y-lo.y,"half_side":maxf(maxf(hi.x,-lo.x),maxf(hi.y,-lo.y)),
        "span":2.*radius,"vertices":vertices}
    if stage:
        if stage.rig:stage.rig.hide()
        stage.add_child(model)
        stage.size=Vector2i(1600,410)
        var height:=maxf(1.14,(hi.z-lo.z)*.28)
        await shoot(key+"-side",Vector3.ZERO,Vector3.LEFT,height)
        await shoot(key+"-oblique",Vector3.ZERO,Vector3(-1.,.24,-.91),height)
        stage.size=Vector2i(560,560)
        await shoot(key+"-front",Vector3.ZERO,Vector3.FORWARD,maxf(.82,2.2*radius))
        await shoot(key+"-rear",Vector3.ZERO,Vector3.BACK,maxf(.82,2.2*radius))
    model.free()

func door_views(runtime:RefCounted,key:String,config:Dictionary)->void:
    # Follow the ordinary stand command from the fully retracted pose.
    # The camera samples both sides of the same tick before advancing.
    var packet:Dictionary=JSON.parse_string(runtime.exchange(JSON.stringify({"op":"stand","config":config})))
    for step in range(1,121):
        packet=JSON.parse_string(runtime.exchange('{"op":"stand","buttons":[["gear",1]],"steps":1}'))
        if not packet.get("ok",false):
            fail("Cannot move gear on "+key)
            return
        if step not in [83,87,120]:continue
        stage.rig.pose(packet.own,float(packet.tick)/120.,packet.state)
        measured[key+"-"+str(step)]={"gear":packet.own.legs,"mounts":packet.own.mounts}
        for side in [-1.,1.]:
            var label:="%s-%03d-%s-"%[key,step,"L" if side<0 else "R"]
            var offset:=Vector3(side*2.11,-.58,.84) if key=="F-5E" else Vector3(side*1.7,-.81,-.52)
            await shoot(label+"front",offset,Vector3(0.,-.06,-1.),1.83)
            await shoot(label+"oblique",offset,Vector3(side*.47,-.65,-1.),1.92)

func run()->void:
    var args:=OS.get_cmdline_user_args()
    if args.is_empty() or RegEx.create_from_string("^[A-Za-z0-9_-]+$").search(args[0])==null:
        quit(2)
        return
    folder=ProjectSettings.globalize_path("res://../local/store-survey/"+args[0]+"/")
    DirAccess.make_dir_recursive_absolute(folder)
    args.remove_at(0)
    var gear:=args.has("--motion")
    if gear:args.remove_at(args.find("--motion"))
    if args.is_empty():
        for code in range(2,NAMES.STORES.size()):args.append(str(code))
    if DisplayServer.get_name()!="headless":
        stage=STAGE.new()
        root.add_child(stage)
        stage.choose_backdrop(3)
        stage.component_lighting()
    var runtime:RefCounted
    for key in args:
        if key.is_valid_int():
            await measure(int(key))
            continue
        if not stage:
            fail("Aircraft views require a rendering device")
            break
        var data:=ProjectSettings.globalize_path("res://../data")
        if not runtime:
            runtime=ClassDB.instantiate("FlightRuntime")
            if not runtime or not runtime.open(data):
                fail("Flight runtime unavailable")
                break
        var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
        var config:={"aircraft":key,"loadout":0,"weather":0,"physicsHz":120}
        if gear and key=="F-5E":config.stations=[8,9,31,31,0,0]
        if gear and key=="F-15C":config.stations=[37,38,3,3,6,6,6,6]
        if not profiles.has(key) or not stage.inspect(runtime,config,key,0,profiles[key],"plan"):
            fail("Unknown aircraft "+key)
            continue
        stage.size=Vector2i(1600,1000)
        stage.rig.show()
        measured[key]=stage.frame.own.mounts.map(func(row):return row[0])
        var bounds:Array=stage.rig.asset.get_meta("extent")
        var length_m:=float(bounds[1][2])-float(bounds[0][2])
        await shoot(key+"-belly",stage.rig.framing_center,Vector3.DOWN,length_m*1.09)
        await shoot(key+"-rails",Vector3(0,-.5,0),Vector3(-.5,-1.,-.5),10.)
        if gear and key in ["F-5E","F-15C"]:await door_views(runtime,key,config)
    var file:=FileAccess.open(folder+"geometry.json",FileAccess.WRITE)
    if file:file.store_line(JSON.stringify(measured,"  ",true,true))
    else:fail("Cannot save measurements")
    if stage:stage.free()
    if runtime:runtime.close()
    print("Store survey ",measured.size()," subjects, failed=",failed)
    quit(1 if failed else 0)
