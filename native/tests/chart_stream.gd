# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## All three charts can share a load even when its first requester exits.
const VIEW=preload("res://navmap.gd")
const GEO=preload("res://geo.gd")
const FLAGS=preload("res://chart_overlays.gd")
const JOBS=preload("res://chart_jobs.gd")
var failed:=false
var source:=""
var probes:=0

func _initialize()->void:
    call_deferred("_run")

func expect(ok:bool,why:String)->void:
    if ok:return
    failed=true
    push_error(why)

func open_chart()->VIEW:
    var view:=VIEW.new()
    var geo:=GEO.new()
    geo.set_origin([26.077495,119.291821,0.])
    root.add_child(view)
    view.size=Vector2(1440.,810.)
    view.source_root=source
    view.embedded=true
    view.open(ImageTexture.create_from_image(Image.create(2,2,false,Image.FORMAT_RGBA8)),[],geo)
    view.enable_overlays()
    view.layer(5)
    view.sync({"state":{},"atlas_only":true})
    return view

func visible(rows:Array,geo:GEO,origin:Vector2,size:Vector2,scale:float)->Array:
    var screen:=Rect2(Vector2.ZERO,size)
    var hits:=[]
    for row in rows:
        var at:=origin+Vector2((row[1]-geo.lon)*geo.east_scale,(geo.lat-row[0])*geo.north_scale)*scale
        if screen.has_point(at):hits.append(row)
    return hits

func compare_stops(network:RefCounted)->void:
    var geo:=GEO.new()
    # Compare against an exhaustive scan, including screen edges and both
    # sides of the half-degree cell boundary. Preserve the order of ties.
    expect(not network.stops.is_empty(),"missing stop list")
    for point in [[26.077495,119.291821,0.],[22.50,114.,0.],[25.,121.5,0.],[24.48,118.085,0.]]:
        geo.set_origin(point)
        for size in [Vector2(1440.,810.),Vector2(372.,512.)]:
            for span in [1600.,12600.,56000.,87000.,235000.,520000.]:
                for pan in [Vector2.ZERO,Vector2(1.3,-.4),Vector2(-120.,73.)]:
                    var scale:float=size.y/span
                    var origin:Vector2=size*.5+pan
                    var selected:Array=network._nearby(geo,origin,size,scale)
                    var wanted:=visible(network.stops,geo,origin,size,scale)
                    expect(visible(selected,geo,origin,size,scale)==wanted,"stop selection or priority changed")
                    probes+=1

func compare_rectangles()->void:
    var boxes:=FLAGS.LabelBoxes.new()
    var reserved:Array[Rect2]=[Rect2(5.,-48.,51.,96.),Rect2(24.,144.,380.,23.)]
    for i in 120:
        reserved.append(Rect2((i*137)%1117,(i*73)%810,13+i%122,12+i%17))
    for rect in reserved:boxes.append(rect)
    for i in 2048:
        var probe:=Rect2((i*191)%1200-20.,(i*47)%940-96.,1.+i%97,6.+i%65)
        var hit:=false
        for prior:Rect2 in reserved:
            if prior.intersects(probe):
                hit=true
                break
        expect(boxes.occupied(probe)==hit,"screen band missed a label")
    expect(not boxes.occupied(Rect2(5.,-58.,30.,10.)),"touching edges should not overlap")

func _run()->void:
    compare_rectangles()
    source=ProjectSettings.globalize_path("res://../data")
    FLAGS.configure({"places":true,"stations":true})
    var first:=open_chart()
    var work:=JOBS.jobs.duplicate()
    expect(work.size()==6 and not first.transport_ready(),"opening joined the layer jobs")
    var second:=open_chart()
    first.free()
    var third:=open_chart()
    expect(JOBS.jobs==work,"closing or reopening a view duplicated or joined a job")
    FLAGS.configure({"places":false,"stations":false})
    second.layer(0)
    FLAGS.configure({"places":true,"stations":true})
    second.layer(5)
    var until:=Time.get_ticks_msec()+15000
    while (not second.transport_ready() or not third.transport_ready()) and Time.get_ticks_msec()<until:
        await process_frame
    expect(JOBS.jobs.is_empty() and second.transport_ready() and third.transport_ready(),"unfinished layer")
    expect(FLAGS.loaded_from==source and not FLAGS.catalogue.is_empty(),"empty shared place index")
    expect(second.chart.get_shader_parameter("relief")==third.chart.get_shader_parameter("relief"),"duplicate relief")
    for key in ["rail_map","road_map","public_map"]:
        var a:RefCounted=second.get(key)
        var b:RefCounted=third.get(key)
        expect(a.cache==b.cache and not a.pages.is_empty(),"missing or duplicate meshes")
        expect(a.last_upload==b.last_upload and a.last_upload>0,"lost shared upload")
    compare_stops(second.rail_map)
    compare_stops(second.road_map)
    second.free()
    third.free()
    var again:=open_chart()
    expect(again.transport_ready() and JOBS.jobs.is_empty(),"warm view reloaded data")
    again.free()
    print("TEST chart stream ",probes," stop comparisons, passed ",not failed)
    quit(int(failed))
