# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Exercise the installed aircraft and the actual per-instance materials.
## With graphics enabled, retain the selected model's three gear positions.
const RIG=preload("res://rig.gd")
const BAY=preload("res://bay.gd")
const SWEEP=preload("res://tests/gear_sweep.gd")
const PARAMETERS:=["reference","skeleton","paint","grain","member","rib_count","ribs","rails","outlet",
    "rigid_link","under_skin","hinge_u","structure_active","openings_only","finish_age","rain_flux"]
var bay:=BAY.new()
var path:=ProjectSettings.globalize_path("res://../data")
var api:RefCounted
var failed:=false
var folder:String
var checks:=0
var first_error:=false
var render:=false

func _initialize()->void:
    api=ClassDB.instantiate("FlightRuntime")
    if api==null or not api.open(path):quit(2);return
    root.add_child(bay)
    call_deferred("run")

func check(ok:bool,reason:String)->void:
    checks+=1
    if ok:return
    if not first_error:push_error(bay.subject+" "+reason)
    failed=true
    first_error=true

func read_states()->Dictionary:
    var result:={}
    for row in bay.rig.surfaces.values():
        for mesh:MeshInstance3D in row:
            var coat:=mesh.get_surface_override_material(0) as ShaderMaterial
            if coat==null or coat.shader!=RIG.SKIN:continue
            var values:=[]
            for param in PARAMETERS:values.append(coat.get_shader_parameter(param))
            result[mesh]=values
    return result

func verify(states:Dictionary,mode:int)->void:
    var wheels:=0
    var plates:=0
    var pistons:=0
    var skins:=0
    for mesh in states:
        var mat:ShaderMaterial=mesh.get_surface_override_material(0)
        for i in PARAMETERS.size():
            check(mat.get_shader_parameter(PARAMETERS[i])==states[mesh][i],
                "lost "+PARAMETERS[i]+" in mode "+str(mode)+" on "+str(mesh.name))
        if mode!=5:
            check(mat.shader==RIG.SKIN,"did not restore the standard shader on "+str(mesh.name))
            continue
        var n:Node3D=mesh
        var role:=""
        while n!=bay.rig.asset:
            var label:String=n.get_meta("label","")
            # Door plates below a rotating strut are skin. Stop at the
            # nearest role, before reaching the supporting mechanism.
            if label in ["wheel","gear swing","oleo","front fan","station","crew member","seated crew","ejection seat","landing fixture",
                    "hinged door","sliding door","inner leaf","forward leaf","door plate","meeting strip","axle fairing","wheel fairing"]:
                role=label
                break
            n=n.get_parent()
        var part:=int(mesh.get_meta("part",-1))
        if mesh.get_meta("inside_part",false):
            check(mat.shader==RIG.SKIN,"internal part faded")
        elif role in ["hinged door","sliding door","inner leaf","forward leaf","door plate","meeting strip","axle fairing","wheel fairing"]:
            check(mat.shader==RIG.transparent_skin,"opaque hatch "+str(mesh.get_path()))
            plates+=1
        elif not role.is_empty():
            check(mat.shader==RIG.SKIN,"mechanism faded "+role)
            if role=="wheel":wheels+=1
            if role in ["gear swing","oleo"]:pistons+=1
        elif part in [0,1,2,3,4,5,6] and mat.shader==RIG.transparent_skin:
            skins+=1
    if mode==5:
        check(wheels>0 and plates>0 and pistons>0 and skins>0,"missing material role")
        print(bay.subject," skins ",skins," door surfaces ",plates," wheel surfaces ",wheels," support surfaces ",pistons)

func shoot(tag:String,aim:Vector3,offset:Vector3,fov:float)->void:
    if not render:return
    bay.camera.set_perspective(fov,.012,240.)
    bay.camera.look_at_from_position(aim+offset,aim)
    bay.camera.force_update_transform()
    bay.repaint()
    for _delay in 4:await RenderingServer.frame_post_draw
    var file:=folder+bay.subject+"-"+tag+".png"
    check(bay.get_texture().get_image().save_png(file)==OK,"save "+tag)

func run()->void:
    var args:=OS.get_cmdline_user_args()
    render=DisplayServer.get_name()!="headless"
    if render:
        if args.is_empty() or not args[0].is_valid_filename() or args[0] in [".",".."]:quit(2);return
        folder=ProjectSettings.globalize_path("res://../build/pictures/layers/")+args[0]+"/"
        args.remove_at(0)
        if DirAccess.make_dir_recursive_absolute(folder)!=OK:quit(2);return
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(path+"/fleet.json"))
    if args.is_empty():
        for key in profiles:
            if key!="F-5E" and ResourceLoader.exists("res://generated/"+key+".scn"):args.append(key)
    bay.resize_for(Vector2(1360,850))
    bay.choose_backdrop(2)
    for id in args:
        first_error=false
        if not bay.inspect(api,{"fuel":.75,"loadout":0},id,0,profiles[id],"guide"):
            check(false,"cannot load model "+id)
            continue
        var rig:=bay.rig
        var shot:=bay.frame
        if not render:
            rig.set_rain_flux(Vector3.UP*.001,0.)
            for coat in rig.shell_coats:
                check(coat.get_shader_parameter("rain_flux")==rig.rain_field,"missing rain input")
            rig.set_rain_flux(Vector3.ZERO,0.)
            check(rig.rain_sample.get_pixel(0,0)==Color(0.,0.,0.,0.),"wet after dry seek")
        var states:=read_states()
        check(states.size()>24,"insufficient exterior coverage")
        var focal:=rig.framing_center+Vector3.DOWN*.04*bay.major
        var direction:=Vector3(.813,-.196,-.946)*bay.major
        await shoot("standard",focal,direction,31.)
        var seen:={}
        for mode in [5,6,4,0,5,0]:
            rig.inspect(mode)
            rig.pose(shot.own,shot.state.time,shot.state)
            if render:
                await shoot(("repeat-" if seen.has(mode) else "mode-")+str(mode),focal,direction,31.)
                if mode==5 and id=="F-CK-1A" and not seen.has(mode):
                    await shoot("bay",Vector3(.928,-.288,.73),Vector3(3.4,-2.179,-2.047),35.)
                seen[mode]=true
            verify(states,mode)
        if render:
            rig.inspect(5)
            for fraction in [.47,1.]:
                shot=SWEEP.seek(api,id,shot,fraction)
                if shot.is_empty():check(false,"gear sweep");break
                rig.load_field(api.skin_field(0))
                rig.pose(shot.own,shot.state.time,shot.state)
                await shoot("gear-%02d"%roundi(100*fraction),focal,direction,31.)
                verify(states,5)
            rig.inspect(0)
            verify(states,0)
        await process_frame
    print(args.size()," airframes / ",checks," checks")
    bay.free()
    api.close()
    await process_frame
    quit(1 if failed else 0)
