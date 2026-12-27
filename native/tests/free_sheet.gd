# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Use the actual solver, recorder and broken-skin renderer. Select a sheet
## by measured coverage, then compare a later seek with the initial state.
const TAPE=preload("res://flight_tape.gd")
const RIG=preload("res://rig.gd")
const FX=preload("res://effects.gd")
const GEO=preload("res://geo.gd")
var output:=ProjectSettings.globalize_path("res://../build/pictures/")
var rig:=RIG.new()
var fx:=FX.new()
var stage:=SubViewport.new()
var geo:=GEO.new()
var camera:=Camera3D.new()
var craft:="J-12"
var bank:=46.
var errors:=0

func check(ok:bool,why:String)->void:
    if not ok:
        push_error(why)
        errors+=1

func _initialize()->void:
    var args:=OS.get_cmdline_user_args()
    if not args.is_empty():craft=args[0]
    if args.size()>1:bank=float(args[1])
    DirAccess.make_dir_recursive_absolute(output)
    stage.size=Vector2i(1180,700)
    stage.own_world_3d=true
    stage.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    stage.msaa_3d=Viewport.MSAA_4X
    root.add_child(stage)
    stage.add_child(rig)
    stage.add_child(fx)
    fx.open(null,2)
    stage.add_child(camera)
    camera.current=true
    camera.environment=Environment.new()
    camera.environment.background_mode=Environment.BG_COLOR
    camera.environment.background_color=Color("334353")
    camera.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
    camera.environment.ambient_light_color=Color.WHITE
    camera.environment.ambient_light_energy=.7
    var light:=DirectionalLight3D.new()
    stage.add_child(light)
    light.rotation_degrees=Vector3(-54,21,2)
    if not rig.open(craft):quit(2);return
    call_deferred("run")

func count(panel:Array)->int:
    var n:=0
    for row in panel:
        for j in 12:n+=(int(row)>>j)&1
    return n

func run()->void:
    var sim:RefCounted=ClassDB.instantiate("FlightRuntime")
    var tape:=TAPE.new()
    if not sim.open(ProjectSettings.globalize_path("res://../data")):quit(2);return
    var config:={"aircraft":craft,"scenario":0,"runway":0,"weather":0,"assist":false,
        "assistLevel":0,"physicsHz":360,"loadout":3,"fuel":.75,"hour":11.,"sandbox":1,
        "testHeight":26.,"testSpeed":142.,"testSink":23.,"testBank":bank,"testPitch":-13.}
    var start:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"start","config":config})))
    if not start.ok or not tape.begin(config,"free_sheet",false,"user://free-sheet","",360):quit(3);return
    var request:={"op":"frame","steps":1,"archive":true,"packedDebris":true}
    var cmd:=JSON.stringify(request)
    var best:=0
    var samples:={}
    var track:=-1
    var previous:=0
    for i in 480:
        var raw:String=sim.exchange(cmd)
        var state:Dictionary=JSON.parse_string(raw)
        if state.has("siteCount"):state["burnSites"]=sim.burn_sites()
        tape.capture(state,raw,sim,request)
        for part in state.debris:
            if not part.has("panel"):continue
            var n:=count(part.panel)
            if n>best:
                best=n
                previous=n
                samples.clear()
                track=int(part.serial)
            if int(part.serial)!=track:continue
            check(n<=previous,"reappearing plates in continuous simulation")
            previous=n
            samples[i]=part
    tape.finish()
    sim.close()
    print("Free sheet ",craft," id ",track," from ",best," to ",previous," material cells")
    if track<0 or samples.size()<2:quit(4);return
    var changed:=previous<best
    var replay:=TAPE.new()
    if not replay.load_index(tape.template+".acr"):quit(5);return
    var first:int=samples.keys().front()
    var last:int=samples.keys().back()
    var images:={}
    var size_m:=maxf(.35,1.77*Vector3(samples[first].half[0],samples[first].half[1],samples[first].half[2]).length())
    for i in [last,first,last]:
        var f:Dictionary=replay.result(i).frame
        var sample:Dictionary=samples[i]
        var rows:Array=f.debris.filter(func(d):return int(d.serial)==track)
        if rows.size()!=1:quit(6);return
        var part:Dictionary=rows.front()
        check(part.panel==sample.panel and part.panelRails==sample.panelRails,"membership or bending changed on seek")
        geo.set_origin(part.position)
        rig.load_field(f.recorded_fields.get(int(f.slot),PackedFloat32Array()))
        rig.pose(f.own,f.tick/360.,f.state)
        rig.visible=false
        fx._pieces({"debris":rows},geo,{int(f.slot):rig})
        var obj:Node3D=fx.fragments[track]
        var mesh:Node3D=obj.get_child(0)
        if not mesh.has_meta("detached_field"):quit(7);return
        var tex:ImageTexture=mesh.get_meta("detached_field")
        var field:=tex.get_image()
        var actual:=0
        var row:=36+12*((int(part.part)-3)%2)
        for x in 50:
            for y in 12:
                if field.get_pixel(x,row+y).a<1.:actual+=1
        check(actual==count(part.panel),"rendered support differs from surviving cells")
        camera.set_orthogonal(size_m,.01,120.)
        camera.look_at_from_position(obj.global_transform*Vector3(1.,8.,3.),obj.global_position,obj.global_basis*Vector3.FORWARD)
        for j in 6:await RenderingServer.frame_post_draw
        var photo:=stage.get_texture().get_image()
        var solid:=0
        var sky:=photo.get_pixel(0,0)
        for y in range(0,photo.get_height(),6):
            for x in range(0,photo.get_width(),6):
                if photo.get_pixel(x,y)!=sky:solid+=1
        check(solid>250,"no visible detached surface in the test viewport")
        if images.has(i):
            check(photo.get_data()==images[i],"same tick rendered differently after seek")
            if changed:check(images[first]!=images[last],"secondary contact did not change the rendered sheet")
        else:
            images[i]=photo.get_data()
            var shot:=output+"sheet-"+craft+"-"+str(roundi(bank))+("-first" if i==first else "-last")+".png"
            check(photo.save_png(shot)==OK,"cannot save test frame")
        print("Replay ",f.tick," sheet ",actual," cells ",part.mass," kg")
    fx._pieces({"debris":[]},geo,{})
    stage.queue_free()
    await process_frame
    print("Free sheet verification errors ",errors)
    quit(errors)
