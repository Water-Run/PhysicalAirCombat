# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Deterministic camera sequence. Use the same renderer and resolution for each comparison.
const MAP=preload("res://navmap.gd")
const FLAGS=preload("res://chart_overlays.gd")
const GEO=preload("res://geo.gd")
var view:=MAP.new()
var tag:=""
var samples:=40

func _initialize()->void:
    call_deferred("_run")

func picture(which:String)->void:
    if DisplayServer.get_name()=="headless":return
    var folder:=ProjectSettings.globalize_path("res://../build/pictures/transport/")
    DirAccess.make_dir_recursive_absolute(folder)
    root.get_texture().get_image().get_region(Rect2i(Vector2i.ZERO,Vector2i(view.size))).save_png(folder+tag+"-"+which+".png")

func next_picture()->void:
    if DisplayServer.get_name()=="headless":await process_frame
    else:await RenderingServer.frame_post_draw

func trace(label:String,layer:int,span:float,travel:bool,zoom:=false)->void:
    var started:=Time.get_ticks_usec()
    if label=="ground":
        view.sync({"state":{},"atlas_only":true,"selected_runway":0})
    elif label=="names":
        FLAGS.configure({"places":true,"stations":true})
    elif label=="switch":
        FLAGS.configure({"bus":false,"metro":false})
    elif label=="restore":
        FLAGS.configure({"bus":true,"metro":true})
    view.layer(layer)
    view.overview=false
    view.span=span if span>0. else view.overview_span()
    if span<=0.:view.show_all()
    else:view.recenter()
    var origin:=view.offset
    var dispatched:=Time.get_ticks_usec()
    await next_picture()
    var opened:=Time.get_ticks_usec()
    var slowest:=opened-started
    var tick:=opened
    var loading:=0
    while not view.transport_ready():
        await next_picture()
        loading+=1
        var t:=Time.get_ticks_usec()
        slowest=maxi(slowest,t-tick)
        tick=t
        if t-started>15000000:
            push_error("transport did not finish")
            quit(2)
            return
    if loading:
        print("SETTLED ",label," frames ",loading," elapsed %.2f longest %.2f ms"%[(tick-started)*.001,slowest*.001])
    var durations:Array[float]=[]
    var oldest:=tick
    for i in samples+3:
        if zoom:
            view.zoom_at(.94 if i%20<10 else 1./.94,view.size*Vector2(.42,.55))
        elif travel:
            view.overview=false
            view.offset=origin+Vector2(2.7*i,-.86*i)
            view.refresh()
        else:view.refresh()
        await next_picture()
        var now:=Time.get_ticks_usec()
        if i>=3:durations.append((now-oldest)*.001)
        oldest=now
    durations.sort()
    var stalls:=durations.filter(func(ms):return ms>33.333).size()
    print("CHART ",label," input %.2f open %.2f ready %.2f longest %.2f median %.2f p95 %.2f p99 %.2f worst %.2f over33 %d labels %d"%[
        (dispatched-started)*.001,(opened-started)*.001,(tick-started)*.001,slowest*.001,
        durations[ceili(samples*.5)-1],durations[ceili(samples*.95)-1],durations[ceili(samples*.99)-1],durations.back(),stalls,view.overlay.visible_labels])
    picture(label)

func _run()->void:
    root.content_scale_mode=Window.CONTENT_SCALE_MODE_DISABLED
    DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
    var args:=OS.get_cmdline_user_args()
    if args.size():tag=args[0]
    if args.size()>1:samples=maxi(8,int(args[1]))
    var source:=ProjectSettings.globalize_path("res://../data")
    var atlas:RefCounted=ClassDB.instantiate("FlightAtlas")
    if not atlas.open(source):quit(2);return
    var image:=GEO.overview_image(atlas.overview(),GEO.atlas_cells(source))
    root.add_child(view)
    view.embedded=true
    view.size=Vector2(1440.,810.)
    var geo:=GEO.new()
    geo.set_origin([26.077495,119.291821,0.])
    view.source_root=source
    view.open(ImageTexture.create_from_image(image),JSON.parse_string(FileAccess.get_file_as_string(source+"/airfields.json")),geo)
    view.enable_overlays()
    # Time the very first refresh as well. Parsing the place and station
    # lists before starting the stopwatch would hide the cost of enabling them.
    FLAGS.configure({"places":false,"stations":false})
    for i in 4:await next_picture()
    await trace("ground",0,0.,true)
    await trace("first_transport",5,0.,false)
    await trace("names",5,0.,false)
    await trace("overview",5,0.,false)
    await trace("region",5,550000.,true)
    await trace("city",5,56000.,true)
    await trace("zoom",5,56000.,false,true)
    await trace("switch",5,56000.,false)
    await trace("restore",5,56000.,false)
    await trace("local",5,12600.,true)
    await trace("terrain",0,56000.,true)
    await trace("reopen",5,56000.,true)
    await trace("return",5,0.,true)
    quit()
