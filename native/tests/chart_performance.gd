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

func trace(label:String,layer:int,span:float,travel:bool)->void:
    var started:=Time.get_ticks_usec()
    view.layer(layer)
    view.overview=false
    view.span=span if span>0. else view.overview_span()
    if span<=0.:view.show_all()
    else:view.recenter()
    var origin:=view.offset
    await RenderingServer.frame_post_draw
    var opened:=Time.get_ticks_usec()
    var slowest:=opened-started
    var tick:=opened
    var loading:=0
    while not view.transport_ready():
        await RenderingServer.frame_post_draw
        loading+=1
        var t:=Time.get_ticks_usec()
        slowest=maxi(slowest,t-tick)
        tick=t
        if loading>480:
            push_error("transport did not finish")
            quit(2)
            return
    if loading:
        print("SETTLED ",label," frames ",loading," elapsed %.2f longest %.2f ms"%[(tick-started)*.001,slowest*.001])
    var durations:Array[float]=[]
    var oldest:=opened
    for i in samples+3:
        if travel:
            view.overview=false
            view.offset=origin+Vector2(2.7*i,-.86*i)
        view.refresh()
        await RenderingServer.frame_post_draw
        var now:=Time.get_ticks_usec()
        if i>=3:durations.append((now-oldest)*.001)
        oldest=now
    durations.sort()
    print("CHART ",label," open %.2f median %.2f p95 %.2f worst %.2f labels %d"%[
        (opened-started)*.001,durations[samples/2],durations[int(samples*.95)],durations.back(),view.overlay.visible_labels])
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
    FLAGS.configure({"places":true,"stations":true})
    view.sync({"state":{},"atlas_only":true,"selected_runway":0})
    for i in 4:await RenderingServer.frame_post_draw
    await trace("ground",0,0.,true)
    await trace("overview",5,0.,false)
    await trace("region",5,550000.,true)
    await trace("city",5,56000.,true)
    await trace("local",5,12600.,true)
    await trace("return",5,0.,true)
    quit()
