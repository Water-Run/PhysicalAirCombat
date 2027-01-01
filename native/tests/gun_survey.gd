# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Optical comparison in the aircraft material frame. This is an
## offline measurement; nothing here participates in a sortie.
const STAGE=preload("res://bay.gd")
const RIG=preload("res://rig.gd")
# Centre of the survey window, viewing direction, picture height.
const VIEWS:={
    "F-20":[Vector3(0.,.15,-5.55),Vector3(-1.,.45,-.28),1.32],
    "F-15C":[Vector3(1.86,.48,-4.25),Vector3(1.,1.24,-1.45),2.55],
    "MiG-29A":[Vector3(-.9,.51,-4.96),Vector3(-.08,1.,.02),2.09],
    "F-CK-1A":[Vector3(-.88,.4,-2.89),Vector3(-1.,.25,-.34),1.9],
    "J-7G":[Vector3(.32,-.49,-2.9),Vector3(1.,-.56,-.41),1.4],
    "J-12":[Vector3(-.546,-.2045,-2.711),Vector3(-1.,-.15,-1.),1.4],
    "J-10A":[Vector3(-.69,-.54,-2.43),Vector3(-.6,-1.,-.54),2.65],
    "F-5A":[Vector3(0.,.11,-5.6),Vector3(-.82,.59,-.31),1.42],
    "Mirage-2000-5":[Vector3(-.79,-.5,-2.3),Vector3(-.25,-1.,-.39),2.55]}
var hall:STAGE
var folder:String
var failed:=false

func _initialize()->void:
    _run.call_deferred()

func _shot(id:String,look:Vector3,at:Vector3,height:float,up:=Vector3.UP)->void:
    var camera:=hall.camera
    camera.keep_aspect=Camera3D.KEEP_HEIGHT
    camera.set_orthogonal(height,.04,85.)
    camera.look_at_from_position(at+look.normalized()*25.,at,up)
    hall.repaint()
    hall.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    for i in 3:await RenderingServer.frame_post_draw
    var shot:=hall.get_texture().get_image()
    if shot==null or shot.get_size()!=hall.size or shot.save_png(folder+id+".png")!=OK:
        push_error("Cannot save "+id)
        failed=true

func _samples(rig:RIG,at:Vector3)->Dictionary:
    var planes:Array=[]
    var down:=at.y<0.
    for id in rig.surfaces:
        if id<0 or id>12:continue
        for item:MeshInstance3D in rig.surfaces[id]:
            if item.get_meta("inside_part",false) or not item.is_visible_in_tree():continue
            var pose:=rig.global_transform.affine_inverse()*item.global_transform
            var bounds:AABB=pose*item.get_aabb()
            var range_:Rect2=Rect2(bounds.position.x,bounds.position.z,bounds.size.x,bounds.size.z)
            if not range_.intersects(Rect2(at.x-.57,at.z-1.44,1.14,2.88)):continue
            var tri:=item.mesh.generate_triangle_mesh()
            if tri:planes.append([id,pose,pose.affine_inverse(),range_.grow(.0001),tri])
    var values:=PackedFloat32Array()
    var members:=PackedInt32Array()
    var step:=.025
    var sign_:float=-1. if down else 1.
    const X:=45
    const Z:=115
    var x0:=at.x-.5*step*(X-1)
    var z0:=at.z-.5*step*(Z-1)
    for j in Z:
        for i in X:
            var p:=Vector3(x0+i*step,4.*sign_,z0+j*step)
            var depth:=INF
            var part:=-1
            for plane in planes:
                if not plane[3].has_point(Vector2(p.x,p.z)):continue
                var inv:Transform3D=plane[2]
                var ray:=(inv.basis*Vector3.DOWN*sign_).normalized()
                var hit:Dictionary=plane[4].intersect_ray(inv*p,ray)
                if hit.is_empty():continue
                var local:Vector3=plane[1]*hit.position
                var distance:=absf(p.y-local.y)
                if distance<depth:
                    part=plane[0]
                    depth=distance
            values.append(snappedf((4.-depth)*sign_,.0001) if part>=0 else 0.)
            members.append(part)
    return {"x":x0,"z":z0,"width":X,"depth":Z,"step":step,"surface":values,"part":members}

func _run()->void:
    var args:=OS.get_cmdline_user_args()
    if args.is_empty() or not args[0].is_valid_filename():
        quit(2)
        return
    folder=ProjectSettings.globalize_path("res://../local/store-survey/")+args[0]+"/"
    DirAccess.make_dir_recursive_absolute(folder)
    args.remove_at(0)
    if args.is_empty():args.append_array(VIEWS.keys())
    var data:=ProjectSettings.globalize_path("res://../data")
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    var runtime:RefCounted=ClassDB.instantiate("FlightRuntime")
    if not runtime.open(data):quit(2);return
    hall=STAGE.new()
    root.add_child(hall)
    hall.choose_backdrop(3)
    hall.component_lighting()
    var scans:={}
    for id in args:
        if not VIEWS.has(id) or not profiles.has(id):
            failed=true
            continue
        var config:={"aircraft":id,"loadout":3,"weather":0,"physicsHz":120}
        if not hall.inspect(runtime,config,id,0,profiles[id],"plan"):
            failed=true
            continue
        hall.rig.show()
        hall.size=Vector2i(1152,720)
        var spec:Array=VIEWS[id]
        var centre:Vector3=spec[0]
        var below:=centre.y<0.
        var forward:Vector3=Vector3.RIGHT if id=="MiG-29A" else Vector3.UP
        await _shot(id+"-overall",spec[1],hall.rig.framing_center,profiles[id].length_m*.68,forward)
        await _shot(id+"-quarter",spec[1],centre,spec[2],forward)
        await _shot(id+"-section",Vector3.DOWN if below else Vector3.UP,centre,spec[2],Vector3.RIGHT)
        await _shot(id+"-front",Vector3.FORWARD+Vector3.UP*(-.11 if below else .11),centre,spec[2])
        # Close-ups share the signed, body-frame reference used by
        # the installed gun. Preserve the overview seats for comparison.
        var fit:Dictionary=JSON.parse_string(runtime.exchange(JSON.stringify({"op":"loadout","config":config})))
        if fit.get("ok",false) and not fit.get("guns",[]).is_empty():
            var port:=RIG.vec(fit.guns[0].muzzle)
            var aim:=port+Vector3.BACK*.19
            var view:=Vector3(spec[1])
            if id=="J-10A":view=Vector3(-1.,-.48,-.18)
            await _shot(id+"-port",view,aim,.82,forward)
            await _shot(id+"-aperture",Vector3.DOWN if below else Vector3.UP,aim,.78,Vector3.RIGHT)
        scans[id]=_samples(hall.rig,centre)
        print("Gun port survey ",id)
    var file:=FileAccess.open(folder+"muzzles.json",FileAccess.WRITE)
    if file:file.store_line(JSON.stringify(scans))
    else:failed=true
    hall.free()
    runtime.close()
    quit(1 if failed else 0)
