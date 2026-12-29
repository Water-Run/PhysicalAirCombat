# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## Authored municipal sites use the district tangent plane. Geometry
## streams with the observer, while physical solids remain independent of
## visibility and of the graphics quality setting.
const GEO=preload("res://geo.gd")
const SIGN_FONT=preload("res://fonts/NotoSansSC.ttf")
const SURFACE=preload("res://shaders/landmark.gdshader")
var material:=ShaderMaterial.new()
var replacements:Dictionary={}
var archive:=""
var housing:=""
var pending_jobs:Dictionary={}
var rejected:Dictionary={}
var nearby:Dictionary={}
var live:Dictionary={}
var compact:=false
var lanes:=1
var last_origin:Array=[]
var settled:=false
var land:MeshInstance3D
var loaded_bytes:=0
var loads:=0
var anchors:=0

func open(root:String,grain:Texture2D,low:bool,terrain:MeshInstance3D)->bool:
    var path:=root+"/city/landmarks.json"
    if not FileAccess.file_exists(path):return true
    var book:Variant=JSON.parse_string(FileAccess.get_file_as_string(path))
    if not book is Dictionary or book.get("format",0)!=1:return false
    archive=root+"/city/landmarks.lmk"
    var stream:=FileAccess.open(archive,FileAccess.READ)
    if not stream or stream.get_length()!=int(book.bytes) or stream.get_buffer(4).get_string_from_ascii()!="LM01":return false
    var housing_size:=int(book.get("housing_bytes",0))
    if housing_size>0:
        housing=root+"/city/communities.lmk"
        var dwellings:=FileAccess.open(housing,FileAccess.READ)
        if not dwellings or dwellings.get_length()!=housing_size or dwellings.get_buffer(4).get_string_from_ascii()!="CH01":return false
    compact=low
    lanes=1 if compact or OS.get_processor_count()<5 else 3
    land=terrain
    material.shader=SURFACE
    material.set_shader_parameter("grain",grain)
    replacements=book.zones
    for entry in book.sites:
        var length:=housing_size if entry.get("housing",false) else stream.get_length()
        # The files store offsets rather than scene resource paths.
        # Reject malformed ranges before allocating decompression buffers.
        for level in ["low","high"]:
            var series:Array=entry[level]
            if series.is_empty():return false
            if not series[0] is Array:series=[series]
            if series.size()>128:return false
            for record in series:
                if record.size()!=4:return false
                var at:=int(record[0])
                var bytes:=int(record[1])
                var nv:=int(record[2])
                var ni:=int(record[3])
                if at<4 or bytes<1 or at+bytes>length or nv<3 or ni<3 or ni%3!=0 or nv>600000 or ni>1200000:return false
            entry[level]=series
        var radius:float=minf(entry.far,13900. if compact else 31500.)+entry.radius
        entry["end"]=radius
        var dx:=radius/94500.
        var dz:=radius/110000.
        for x in range(floori((entry.lon-dx)*4.),floori((entry.lon+dx)*4.)+1):
            for z in range(floori((entry.lat-dz)*4.),floori((entry.lat+dz)*4.)+1):
                var k:=Vector2i(x,z)
                if not nearby.has(k):nearby[k]=[]
                nearby[k].append(entry)
        anchors+=1
    return true

static func _read_array(raw:PackedByteArray,offset:int,n:int,bytes:int,shape):
    var header:=var_to_bytes(shape)
    header.encode_u32(4,n)
    header.append_array(raw.slice(offset,offset+n*bytes))
    return bytes_to_var(header)

static func _prepare(file_name:String,series:Array,result:Array)->void:
    # Each worker owns its stream cursor and returns immutable arrays.
    # All mesh resources, uploads and nodes stay on the main thread.
    var source:=FileAccess.open(file_name,FileAccess.READ)
    if source==null:return
    var packed:=[]
    for desc in series:
        var n:=int(desc[2])
        var size_:=n*56+int(desc[3])*4
        source.seek(int(desc[0]))
        var raw:=source.get_buffer(int(desc[1])).decompress(size_,FileAccess.COMPRESSION_DEFLATE)
        if raw.size()!=size_:return
        var arrays:=[]
        arrays.resize(Mesh.ARRAY_MAX)
        arrays[Mesh.ARRAY_VERTEX]=_read_array(raw,0,n,12,PackedVector3Array())
        arrays[Mesh.ARRAY_NORMAL]=_read_array(raw,n*12,n,12,PackedVector3Array())
        arrays[Mesh.ARRAY_TEX_UV]=_read_array(raw,n*24,n,8,PackedVector2Array())
        arrays[Mesh.ARRAY_TEX_UV2]=_read_array(raw,n*32,n,8,PackedVector2Array())
        arrays[Mesh.ARRAY_COLOR]=_read_array(raw,n*40,n,16,PackedColorArray())
        arrays[Mesh.ARRAY_INDEX]=raw.slice(n*56).to_int32_array()
        packed.append(arrays)
    source.close()
    result[0]=packed

func _request(site:Dictionary,close:bool)->void:
    var slot:=[null]
    var desc:Array=site.high if close else site.low
    var path:=housing if site.get("housing",false) else archive
    var task:=WorkerThreadPool.add_task(_prepare.bind(path,desc,slot),false,"Decode landmark "+str(site.key))
    pending_jobs[site.key]={"slot":slot,"id":task,"close":close,"site":site}

func _drain(targets:Dictionary)->void:
    # Keep the old LOD visible until all batches have been uploaded.
    # A seek may invalidate work in flight. Drain those completions
    # without attaching a single obsolete surface to the live tree.
    var start:=Time.get_ticks_usec()
    for key in pending_jobs.keys():
        var job:Dictionary=pending_jobs[key]
        if job.id>=0:
            if not WorkerThreadPool.is_task_completed(job.id):continue
            var status:=WorkerThreadPool.wait_for_task_completion(job.id)
            job.id=-1
            if status!=OK or job.slot[0]==null:
                pending_jobs.erase(key)
                rejected[key]=true
                push_error("Landmark decode failed "+str(key))
                continue
            job.mesh=ArrayMesh.new()
        if not targets.has(key) or targets[key]!=job.close:
            pending_jobs.erase(key)
            continue
        var mesh:ArrayMesh=job.mesh
        var batch:Array=job.slot[0]
        while not batch.is_empty():
            var arrays:Array=batch.pop_back()
            var before:=mesh.get_surface_count()
            mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
            if mesh.get_surface_count()!=before+1:
                rejected[key]=true
                pending_jobs.erase(key)
                push_error("Invalid landmark surface at "+str(key))
                return
            loaded_bytes+=arrays[Mesh.ARRAY_VERTEX].size()*56+arrays[Mesh.ARRAY_INDEX].size()*4
            if Time.get_ticks_usec()-start>=1350 and not batch.is_empty():return
        pending_jobs.erase(key)
        _attach(job.site,job.close,mesh)
        if Time.get_ticks_usec()-start>=1350:return

func _exit_tree()->void:
    for job in pending_jobs.values():
        if job.id>=0:WorkerThreadPool.wait_for_task_completion(job.id)
    pending_jobs.clear()

func _attach(site:Dictionary,close:bool,mesh:ArrayMesh)->void:
    loads+=1
    var node=live.get(site.key)
    if node==null:
        node=MeshInstance3D.new()
        node.name="Site_"+str(site.key)
        node.extra_cull_margin=56.
        node.material_override=material
        live[site.key]=node
        add_child(node)
    node.mesh=mesh
    for child in node.get_children():
        node.remove_child(child)
        child.queue_free()
    if close:
        # Raised station names face the forecourt. Their depth-tested
        # letters share the standard licensed Chinese font with the UI.
        for sign_ in site.get("labels",[]):
            var letters:=Label3D.new()
            letters.font=SIGN_FONT
            letters.text=sign_.text
            letters.font_size=96
            letters.pixel_size=float(sign_.h)/96.
            letters.position=Vector3(sign_.p[0],sign_.p[1],sign_.p[2])
            letters.rotation.y=-float(sign_.yaw)
            letters.outline_size=3
            letters.outline_modulate=Color.from_string(sign_.ink,Color.WHITE).darkened(.08)
            letters.alpha_cut=Label3D.ALPHA_CUT_DISCARD
            letters.modulate=Color.from_string(sign_.ink,Color.WHITE)
            letters.double_sided=false
            letters.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            letters.visibility_range_end=clampf(float(sign_.h)*330.,280.,2500.)
            node.add_child(letters)
    node.set_meta("close",close)
    node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON if close and not compact else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func sync(geo:GEO,air:Dictionary)->void:
    if archive.is_empty() or land==null:return
    if not settled or last_origin!=geo.origin:
        _refresh(geo)
    if live.is_empty():return
    # The sky and sun advance while the local origin can remain unchanged.
    material.set_shader_parameter("detailed",land.detailed)
    material.set_shader_parameter("breeze",air.get("breeze",Vector2.ZERO))
    material.set_shader_parameter("sim_clock",float(air.get("clock_s",0.)))
    material.set_shader_parameter("patch",Vector2(geo.lon-land.origin.x,geo.lat-land.origin.y))
    material.set_shader_parameter("wet",float(air.surface_wetness.call(geo.lon,geo.lat)) if air.has("surface_wetness") else 0.)
    for key in ["night","extinction","haze"]:material.set_shader_parameter(key,air[key])

func _refresh(geo:GEO)->void:
    last_origin=geo.origin.duplicate()
    var bucket:=Vector2i(floori(geo.lon*4.),floori(geo.lat*4.))
    if not nearby.has(bucket) and live.is_empty() and pending_jobs.is_empty():
        settled=true
        return
    var retained:={}
    var targets:={}
    var pending:=[]
    for s in nearby.get(bucket,[]):
        var pos:=geo.delta(s.lat,s.lon,s.base,false)
        var d:=Vector2(pos.x,pos.z).length()
        if d>s.end:continue
        retained[s.key]=pos
        var node=live.get(s.key)
        var reach:=float(s.near)*(.57 if compact else 1.)
        if node!=null and node.get_meta("close"):reach*=1.18
        var close:=pos.length()<reach+float(s.radius)
        targets[s.key]=close
        if pending_jobs.has(s.key) or rejected.has(s.key):continue
        if node==null or close!=node.get_meta("close"):pending.append([pos.length()-float(s.radius),s,close])
    for key in live.keys():
        if not retained.has(key):
            live[key].hide()
            live[key].queue_free()
            live.erase(key)
    var had_jobs:=not pending_jobs.is_empty()
    if had_jobs:_drain(targets)
    var budget:=lanes-pending_jobs.size()
    if budget>0 and not pending.is_empty():
        pending.sort_custom(func(a,b):return a[0]<b[0])
        for job in pending:
            _request(job[1],job[2])
            budget-=1
            if budget==0:break
    settled=not had_jobs and pending.is_empty()
    if live.is_empty():return
    for key in live:live[key].position=retained[key]
    material.set_shader_parameter("rim",float(land.size_m))
    material.set_shader_parameter("stride",16. if compact else 8.)
    material.set_shader_parameter("bed_phase",geo.phase(65536.))
    material.set_shader_parameter("scales",Vector2(geo.east_scale,geo.north_scale))
    material.set_shader_parameter("latitude_factor",tan(deg_to_rad(geo.lat))*.5*PI/180.)
    material.set_shader_parameter("origin_height",geo.alt)
