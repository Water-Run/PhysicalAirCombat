# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/city_lens.gd"
## A scripted camera path, independent of aircraft dynamics. Exercise LOD
## transitions and origin rebasing without stopping for page loads en route.
## godot --path native -s res://tests/lens_descent.gd -- 2 before
const STEPS:=480
var destination:AIRFIELD
var target:Array
var label:=""
var missing:=0

func _position(night:bool,t:float)->Array:
    if night:
        var distance:=lerpf(20000.,800.,t)
        return GEO.field_location(destination.state,-distance,0.,15.+distance*tan(deg_to_rad(3.)))
    # A moving high eye with a narrowing lens. The ground footprint shrinks
    # even though the perspective should resolve more detail on each roof.
    return [lerpf(26.055,26.016,t),lerpf(119.305,119.321,t),lerpf(10900.,650.,t)]

func _draw_view(night:bool,t:float)->void:
    var point:=_position(night,t)
    geo.anchor_cell(point)
    camera.position=geo.local(point,false)
    camera.look_at(geo.local(target,false),Vector3.UP)
    camera.fov=19. if night else lerpf(56.,25.,t)
    air.sync(geo,15.)
    land.sync(geo,15.,air.parameters)
    destination.sync(geo,air.parameters,land,camera.position,point)
    city.sync(geo,air.parameters)

func _ready_at(night:bool,t:float)->bool:
    var stable:=0
    for i in 1200:
        _draw_view(night,t)
        await RenderingServer.frame_post_draw
        stable=stable+1 if pending()==0 and not city.indexing else 0
        if stable>=48:return true
    return false

func _sample(path:String,index:int)->bool:
    var stem:=label+"-"+path+"-%03d"%index
    var counts:=coverage(stem)
    print("DESCENT ",path," ",index," ",JSON.stringify(counts))
    missing+=counts.missing
    if counts.runways<1 or counts.light_points<1 or counts.lots==0:return false
    var image:=scene.get_texture().get_image()
    return image.save_png(base+stem+".png")==OK

func _pass(night:bool)->bool:
    var name_:="approach" if night else "high"
    var start:=_position(night,0.)
    target=GEO.field_location(destination.state,0. if night else destination.state.length*.5)
    air.setup({"weather":0,"weatherSeed":20,"day":20706,"hour":19.5 if night else 14.,
        "wind_east":4.,"wind_north":-2.})
    var status:=land.prepare_position(start)
    for i in 900:
        if status!=0:break
        await process_frame
        status=land.prepare_position(start)
    if status!=1 or not await _ready_at(night,0.):return false
    if not _sample(name_,0):return false
    var lamps:=destination.get_node("Runway lighting") as MultiMeshInstance3D
    var points:=lamps.multimesh.instance_count
    var peak_pending:=0
    var rebases:=0
    for i in range(1,STEPS+1):
        var previous:=geo.origin
        _draw_view(night,float(i)/STEPS)
        if previous!=geo.origin:rebases+=1
        await RenderingServer.frame_post_draw
        peak_pending=maxi(peak_pending,pending())
        if not destination.strip.is_visible_in_tree() or not lamps.is_visible_in_tree() or \
                lamps.multimesh.instance_count!=points or not camera.is_position_in_frustum(geo.local(target,false)):
            push_error("%s: runway or lights lost at frame %d"%[name_,i])
            return false
        if i%(STEPS/4)==0 and not _sample(name_,i):return false
    if not await _ready_at(night,1.) or not _sample(name_,STEPS+1):return false
    print("DESCENT ",name_," frames ",STEPS," rebases ",rebases," peak_pending ",peak_pending," lamps ",points)
    return rebases>0 and city.landmarks.rejected.is_empty() and (city.loader==null or city.loader.failures==0)

func run()->void:
    var args:=OS.get_cmdline_user_args()
    label=args[1] if args.size()>1 else "descent"
    if not label.is_valid_filename() or DisplayServer.get_name()=="headless":
        quit(2)
        return
    DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
    Engine.max_fps=0
    destination=port
    if not await _pass(false):
        push_error("High descent failed")
        quit(3)
        return
    port.hide()
    var fields:Array=JSON.parse_string(FileAccess.get_file_as_string(data+"/airfields.json"))
    destination=AIRFIELD.new()
    scene.add_child(destination)
    destination.open(fields[1],air.surface,false)
    if not await _pass(true):
        push_error("Night approach failed")
        quit(4)
        return
    if missing:
        push_error("In-range building pages missing across descent samples: %d"%missing)
        quit(5)
        return
    quit()
