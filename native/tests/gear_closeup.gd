# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Close-up frames of one landing-gear bay at chosen travel values, for the
## frame-by-frame crossing review. The regular motion scan frames the whole
## airframe, which is too far away to judge door edges, bay liners and tyres.
## godot --path native -s res://tests/gear_closeup.gd -- <ID> [options]
##   --gear 0,.25,.5,.75,1   ordered targets, including reversals
##   --focus x,y,z           bay centre in body axes (default 0,-2,3)
##   --span metres           framing size around the focus (default 6)
##   --views below,side,rear,top,low34,front34   camera presets (default below,side,rear,top)
##   --inspect n             pass-through to rig.inspect() (default 0)
##   --pedal -1..1           yaw input on the stand, logs actual nose angle
##   --eye x,y,z             one more view named eye, from this point in body axes
##   --up x,y,z              which way is up in that view (default 0,1,0)
##   --fov degrees           vertical field of view (default 35)
##   --loadout 0..3          stores carried (default 0)
##   --livery n              paint scheme (default 0)
##   --brake 0..1            travel of the airbrake, moved after the gear (default 0)
##   --size w,h              picture size (default 1040,650)
##   --tag name              file name stem (default gear)
##   --shadow 0|1            override the stage lights
##   --hide-dark 1           diagnostic only, writes a separate masked series
## Writes <ID>-<tag>-g<travel*100>-<view>.png next to the motion scan.
const STUDIO=preload("res://bay.gd")
const SWEEP=preload("res://tests/gear_sweep.gd")
const VIEWS=["below","side","rear","top","low34","front34","high34","high","aft"]
var stage:=STUDIO.new()
var data:=ProjectSettings.globalize_path("res://../data")
var folder:=ProjectSettings.globalize_path("res://../build/pictures/motion/")
var sim:RefCounted
var model:=""
var focus:=Vector3(0.,-2.,3.)
var span:=6.
var views:=["below","side","rear","top"]
var tag:="gear"
var inspect:=0
var pedal:=0.
var shadow:=-1
var hide_dark:=0
var eye:=Vector3.INF
var up:=Vector3.UP
var fov:=35.
var loadout:=0
var livery:=0
var brake:=0.
var failed:=false

func _initialize()->void:
    if DirAccess.make_dir_recursive_absolute(folder)!=OK:quit(2);return
    sim=ClassDB.instantiate("FlightRuntime")
    if sim==null or not sim.open(data):quit(2);return
    root.add_child(stage)
    stage.size=Vector2i(1040,650)
    call_deferred("run")

func shot(label:String,from:Vector3,aim:Vector3,top:=Vector3.UP)->void:
    stage.camera.set_perspective(fov,.016,170.)
    stage.camera.look_at_from_position(from,aim,top)
    stage.repaint()
    for i in 3:await RenderingServer.frame_post_draw
    if stage.get_texture().get_image().save_png(folder+model+"-"+tag+"-"+label+".png")!=OK:
        push_error("save "+label)
        failed=true

func _floats(text:String)->Array:
    var values:=[]
    for value in text.split(","):
        if not value.is_valid_float() or not is_finite(float(value)):return []
        values.append(float(value))
    return values

## Hold the airbrake switch until the petals reach the wanted travel.
func extend_brake(packet:Dictionary)->Dictionary:
    var request:=JSON.stringify({"op":"stand","axes":{"yaw":pedal,"pitch":0.,"roll":0.},"buttons":[["airbrake",1.]],"steps":1})
    for _guard in 6000:
        if float(packet.own.surfaces[5])>=brake-.0005:return packet
        var next:Variant=JSON.parse_string(sim.exchange(request))
        if not (next is Dictionary) or not next.get("ok",false):break
        packet=next
    push_error(model+" airbrake stalled at "+str(packet.own.surfaces[5]))
    return {}

func run()->void:
    stage.choose_backdrop(2)
    var args:=OS.get_cmdline_user_args()
    var models:=PackedStringArray()
    var targets:Array=[]
    var i:=0
    while i<args.size():
        var a:String=args[i]
        if not a.begins_with("--"):
            models.append(a);i+=1;continue
        if i+1>=args.size():quit(2);return
        if a=="--gear":
            targets=_floats(args[i+1])
            if targets.is_empty() or targets.min()<0. or targets.max()>1.:quit(2);return
        elif a=="--focus":
            var f:Array=_floats(args[i+1])
            if f.size()!=3:quit(2);return
            focus=Vector3(f[0],f[1],f[2])
        elif a=="--span":
            span=float(args[i+1])
            if not args[i+1].is_valid_float() or span<=0. or not is_finite(span):quit(2);return
        elif a=="--views":
            views=[] if args[i+1]=="none" else Array(args[i+1].split(","))
            for v in views:
                if not VIEWS.has(v):quit(2);return
        elif a=="--inspect":
            inspect=int(args[i+1])
            if not args[i+1].is_valid_int() or inspect<0 or inspect>6:quit(2);return
        elif a=="--pedal":
            pedal=float(args[i+1])
            if not args[i+1].is_valid_float() or not is_finite(pedal) or absf(pedal)>1.:quit(2);return
        elif a=="--shadow" or a=="--hide-dark":
            if args[i+1] not in ["0","1"]:quit(2);return
            if a=="--shadow":shadow=int(args[i+1])
            else:hide_dark=int(args[i+1])
        elif a in ["--eye","--up","--size"]:
            var f:Array=_floats(args[i+1])
            if f.size()!=(2 if a=="--size" else 3):quit(2);return
            if a=="--eye":eye=Vector3(f[0],f[1],f[2])
            elif a=="--up":up=Vector3(f[0],f[1],f[2])
            else:stage.size=Vector2i(int(f[0]),int(f[1]))
        elif a=="--fov":
            fov=float(args[i+1])
            if fov<1. or fov>120.:quit(2);return
        elif a=="--brake":
            brake=float(args[i+1])
            if not args[i+1].is_valid_float() or brake<0. or brake>1.:quit(2);return
        elif a=="--loadout" or a=="--livery":
            if not args[i+1].is_valid_int():quit(2);return
            if a=="--loadout":loadout=int(args[i+1])
            else:livery=int(args[i+1])
        elif a=="--tag":
            tag=args[i+1]
            if not tag.is_valid_filename():quit(2);return
        else:
            push_error("Unknown gear_closeup option "+a)
            quit(2);return
        i+=2
    if models.is_empty():models=PackedStringArray(["A340-313"])
    if targets.is_empty():targets=[0.,.25,.5,.75,1.]
    if hide_dark>0:tag+="-masked"
    if pedal!=0.:tag+="-pedal"+str(pedal)
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    var s:=span
    for id in models:
        model=id
        if not profiles.has(model) or not stage.inspect(sim,{"loadout":loadout,"livery":livery},model,0,profiles[model],"plan"):quit(3);return
        if stage.frame.own.id!=model:quit(3);return
        stage.rig.inspect(inspect)
        if shadow>=0:
            for light in stage._lights:light.shadow_enabled=shadow>0
        if hide_dark>0:
            var hidden:=0
            for body in stage.rig.shells:
                var coat:ShaderMaterial=body.get_surface_override_material(0)
                if coat==null:continue
                var pig:Vector3=coat.get_shader_parameter("pigment")
                if pig.x+pig.y+pig.z<0.06:
                    body.visible=false;hidden+=1
            print("hidden dark meshes ",hidden)
        var outboard:=1. if focus.x>=0. else -1.
        var t:=SWEEP.seek(sim,model,stage.frame,0.)
        if t.is_empty():quit(4);return
        var labels:={}
        for target in targets:
            t=SWEEP.seek(sim,model,t,float(target),Callable(),pedal)
            if t.is_empty():quit(4);return
            if brake>0.:t=extend_brake(t)
            if t.is_empty():quit(4);return
            stage.rig.load_field(sim.skin_field(0))
            stage.rig.pose(t.own,float(t.state.time),t.state)
            var k:String="g%03d"%int(round(float(t.own.gear)*100.))
            if labels.has(k):k+="-s%03d"%labels.size()
            labels[k]=true
            if eye.is_finite():await shot(k+"-eye",eye,focus,up)
            for v in views:
                if v=="below":await shot(k+"-below",focus+Vector3(s*.12,-s*1.3,-s*.3),focus)
                if v=="side":await shot(k+"-side",focus+Vector3(outboard*s*1.3,-s*.3,0.),focus)
                if v=="rear":await shot(k+"-rear",focus+Vector3(outboard*s*.15,-s*.35,s*1.3),focus)
                if v=="top":await shot(k+"-top",focus+Vector3(0.,s*1.3,s*.02),focus)
                if v=="low34":await shot(k+"-low34",focus+Vector3(outboard*s*.8,-s*.9,s*.75),focus)
                if v=="front34":await shot(k+"-front34",focus+Vector3(outboard*s*.7,-s*.6,-s*.9),focus)
                if v=="high34":await shot(k+"-high34",focus+Vector3(outboard*s*.7,s*.9,-s*.6),focus)
                if v=="high":await shot(k+"-high",focus+Vector3(outboard*s*.45,s*1.1,s*.25),focus)
                if v=="aft":await shot(k+"-aft",focus+Vector3(outboard*s*.25,-s*.2,s*1.3),focus)
            print(model," ",k," travel ",t.own.gear," pedal ",pedal," noseSteer rad ",t.own.get("noseSteer","legacy"))
    stage.free()
    sim.close()
    await process_frame
    quit(1 if failed else 0)
