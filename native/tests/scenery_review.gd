# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/land.gd"
## Reproducible full-scale scenery and guide captures. Run with
## -- 2 gallery ZSSM XMAA ZSQZ   or  -- 2 region <camera-file.json>
## No stored flight, UI state, multiplayer connection or live weather.

const STRIP=preload("res://airfield.gd")
var catalog:Array=[]
var all_ports:Array[Node3D]=[]
var records:Array=[]
var snapshots:=""
var current:=-1

func _initialize()->void:
    var archive:=OS.get_environment("PAC_SCENERY_DATA")
    if not archive.is_empty():data=archive
    super._initialize()

func _install(index:int)->void:
    if current==index:return
    for node in all_ports:
        scene.remove_child(node)
        node.queue_free()
    all_ports.clear()
    current=index
    airport=catalog[index]
    land.field=airport
    for i in catalog.size():
        var node:=STRIP.new()
        scene.add_child(node)
        node.open(catalog[i],air.surface,i==index)
        all_ports.append(node)

func _shot(label:String,point:Array,target:Array,settings:Dictionary)->bool:
    if not label.is_valid_filename() or label in ["..","."]:return false
    var weather:=int(settings.get("weather",0))
    var hour:=float(settings.get("hour",14.3))
    var day:=int(settings.get("day",20817))
    var seed:=int(settings.get("seed",7319))
    var focus:=GEO.new()
    focus.set_origin(point)
    geo.anchor_cell(point)
    camera.position=geo.local(point,false)
    camera.fov=float(settings.get("fov",46.))
    if target.is_empty():
        camera.rotation_degrees=Vector3(settings.pitch,-settings.heading,0.)
    else:
        camera.look_at(geo.local(target,false),Vector3.UP)
    var sky:={"weather":weather,"hour":hour,"day":day,"seed":seed,"runway":current}
    for part in ["wind_east","wind_north","temperature","pressure_msl"]:
        if settings.has(part):sky[part]=settings[part]
    air.setup(sky)
    var wait_start:=Time.get_ticks_usec()
    for i in 960:
        var status:=land.prepare_position(point)
        if status<0:return false
        if status==1:break
        if i==959:return false
        await process_frame
    var ready:=Time.get_ticks_usec()
    var sample_start:=ready
    var times:=[]
    var gpu:=PackedFloat64Array()
    var submit:=PackedFloat64Array()
    var count:=int(settings.get("samples",20))
    if count<1:return false
    var warmup:=int(settings.get("warmup",105))
    var now:=ready
    var archive:=label.ends_with("-model") or label.ends_with("-apron") or bool(settings.get("archive",false))
    var settle_budget:=480 if archive else 0
    var frame_wait:=0
    for i in warmup+count+settle_budget:
        var t:=float(settings.get("time",0.))
        air.sync(geo,t,focus)
        land.sync(geo,t,air.parameters)
        for node in all_ports:
            node.sync(geo,air.parameters)
            node.blow(air.physics,sky,t,camera.position)
            node.knock(settings.get("struck",[]))
        city.sync(geo,air.parameters)
        await RenderingServer.frame_post_draw
        now=Time.get_ticks_usec()
        if i>=warmup:
            if settle_budget and times.is_empty() and frame_wait<settle_budget and (
                    not city.landmarks.settled or not city.index_tasks.is_empty() or
                    not city.indexes.is_empty() or (city.loader!=null and not city.loader.queue.is_empty()) or city.arriving()>0):
                frame_wait+=1
            else:
                times.append((now-sample_start)*.001)
                var target_rid:=scene.get_viewport_rid()
                gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(target_rid))
                submit.append(RenderingServer.viewport_get_measured_render_time_cpu(target_rid))
        sample_start=now
        if times.size()>=count:break
    times.sort()
    gpu.sort()
    submit.sort()
    var frame:=scene.get_texture().get_image()
    if frame==null or frame.is_empty() or frame.save_png(snapshots+label+".png")!=OK:return false
    if archive:
        if frame.save_jpg(snapshots+label+".jpg",.947)!=OK:return false
    frame.resize(800,450,Image.INTERPOLATE_LANCZOS)
    if frame.save_jpg(snapshots+label+"-review.jpg",.91)!=OK:return false
    var record:={"file":label,"point":point,"target":target,"pitch":camera.rotation_degrees.x,
        "heading":fposmod(-camera.rotation_degrees.y,360.),"fov":camera.fov,"size":[scene.size.x,scene.size.y],
        "hour":hour,"day":day,"seed":seed,"weather":weather,"runway":current,"warmup":warmup,
        "settle_frames":frame_wait,"settled_landmarks":city.landmarks.settled,
        "directories":city.index_tasks.size()+city.indexes.size(),
        "page_ms":(ready-wait_start)*.001,"samples":count,"median_ms":times[count/2],
        "p95_ms":times[ceili(count*.95)-1],"max_ms":times[-1],
        "gpu":RenderingServer.get_video_adapter_name(),"districts":city.districts.size(),
        "gpu_ms":gpu[count/2],"gpu_p95_ms":gpu[ceili(count*.95)-1],
        "submit_ms":submit[count/2],"submit_p95_ms":submit[ceili(count*.95)-1],
        "video_mib":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)/1048576.,
        "textures_mib":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)/1048576.,
        "buffers_mib":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED)/1048576.,
        "landmarks":city.landmarks.live.size(),"draws":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)}
    if city.loader!=null:
        record["queue"]=city.loader.queue.size()
        record["failures"]=city.loader.failures
        if city.loader.failures:return false
    records.append(record)
    print("SCENERY ",JSON.stringify(record))
    return true

func _gallery(args:PackedStringArray)->bool:
    var wanted:=args.slice(2)
    var done:={}
    var index:=data+"/airfield-guide/photos.json"
    var photos:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(index)) if FileAccess.file_exists(index) else {}
    for i in catalog.size():
        var f:Dictionary=catalog[i]
        var id:String=f.id
        if done.has(id) or (not wanted.is_empty() and not wanted.has(id)):continue
        done[id]=true
        _install(i)
        # Gallery cameras are expressed in metres from the primary
        # runway. Reusing a shot does not depend on the current map origin.
        var span:=maxf(1230.,float(f.length))
        var defaults:={"local_eye":[span*.03,-span*.64,span*.33],
            "local_target":[span*.52,span*.06,5.],"hour":15.2,"fov":46.}
        for suffix:String in ["-model","-apron"]:
            var label:=id+suffix
            if suffix=="-apron" and not photos.has(label):continue
            var info:Dictionary=photos.get(label,{})
            var options:Dictionary=info.get("capture",defaults)
            var e:Array=options.local_eye
            var t:Array=options.local_target
            var eye:=GEO.field_location(f,e[0],e[1],e[2])
            var centre:=GEO.field_location(f,t[0],t[1],t[2])
            if not await _shot(label,eye,centre,options):return false
    for item in wanted:
        if not done.has(item):return false
    return not done.is_empty()

func run()->void:
    var args:=OS.get_cmdline_user_args()
    if args.size()<2:quit(2);return
    scene.size=Vector2i(1920,1080)
    RenderingServer.viewport_set_measure_render_time(scene.get_viewport_rid(),true)
    snapshots=base+"scenery/"
    var batch:=OS.get_environment("PAC_CAPTURE_BATCH")
    if not batch.is_empty():
        if not batch.is_valid_filename() or batch in [".",".."]:quit(2);return
        snapshots+=batch+"/"
    DirAccess.make_dir_recursive_absolute(snapshots)
    STRIP.install_approaches(data)
    catalog=JSON.parse_string(FileAccess.get_file_as_string(data+"/airfields.json"))
    scene.remove_child(port)
    port.queue_free()
    var ok:=false
    if args[1]=="gallery":
        ok=await _gallery(args)
    elif args[1]=="region" and args.size()>=3:
        var views:Array=JSON.parse_string(FileAccess.get_file_as_string(args[2]))
        ok=not views.is_empty()
        for view in views:
            _install(int(view.get("runway",0)))
            scene.size=Vector2i(int(view.get("width",1920)),int(view.get("height",1080)))
            var cam:Array=view.get("point",[])
            var target:Array=view.get("target",[])
            if view.has("local_eye"):
                var e:Array=view.local_eye
                var t:Array=view.local_target
                cam=GEO.field_location(airport,e[0],e[1],e[2])
                target=GEO.field_location(airport,t[0],t[1],t[2])
            if not await _shot(view.file,cam,target,view):
                ok=false
                break
    var index_file:=FileAccess.open(snapshots+"shots.json",FileAccess.WRITE)
    index_file.store_string(JSON.stringify(records,"\t"))
    index_file.close()
    quit(0 if ok else 1)
