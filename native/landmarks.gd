# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## Authored municipal sites use the district tangent plane. Geometry
## streams with the observer, while physical solids remain independent of
## visibility and of the graphics quality setting.
const GEO=preload("res://geo.gd")
const SIGN_FONT=preload("res://fonts/NotoSansSC.ttf")
const SURFACE=preload("res://shaders/landmark.gdshader")
const LOD_SURFACE=preload("res://shaders/landmark_mix.gdshader")
var material:=ShaderMaterial.new()
var crossfade:=ShaderMaterial.new()
var handover:Dictionary={}
var last_eye:=Vector3.INF
var lens_gain:=1.
var look:=Vector3.ZERO
var cone_cos:=0.
var replacements:Dictionary={}
const SHARDS=preload("res://shards.gd")
# Model archives in shard order. Offsets in the index refer to one of them.
var archive:=PackedStringArray()
var housing:=PackedStringArray()
var sizes:Dictionary={}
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
    archive=_archives(root+"/city/landmarks.lmk","LM01",int(book.get("bytes",-1)))
    if archive.is_empty():return false
    if book.sites.any(func(site):return site.get("housing",false)):
        housing=_archives(root+"/city/communities.lmk","CH01",int(book.get("housing_bytes",-1)))
        if housing.is_empty():return false
    compact=low
    lanes=1 if compact or OS.get_processor_count()<5 else 3
    land=terrain
    material.shader=SURFACE
    material.set_shader_parameter("grain",grain)
    crossfade.shader=LOD_SURFACE
    crossfade.set_shader_parameter("grain",grain)
    replacements=book.zones
    for entry in book.sites:
        var length:int=sizes.get(site_archive(entry),0)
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

func _archives(path:String,tag:String,expected:int)->PackedStringArray:
    var out:=PackedStringArray()
    for row in SHARDS.list(path):
        var stream:=FileAccess.open(row.path,FileAccess.READ)
        var size_:int=row.bytes if row.bytes>=0 else expected
        if stream==null or stream.get_length()!=size_ or stream.get_buffer(4).get_string_from_ascii()!=tag:return []
        sizes[row.path]=size_
        out.append(row.path)
    return out

func site_archive(site:Dictionary)->String:
    var parts:=housing if site.get("housing",false) else archive
    var index:=int(site.get("housing_part" if site.get("housing",false) else "part",0))
    return parts[index] if index>=0 and index<parts.size() else ""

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
    var path:=site_archive(site)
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
    var previous:MeshInstance3D=live.get(site.key)
    var node:=MeshInstance3D.new()
    node.name="Site_"+str(site.key)+("_near" if close else "_far")
    node.extra_cull_margin=56.
    node.material_override=material
    live[site.key]=node
    add_child(node)
    node.mesh=mesh
    if previous!=null:
        # A partial upload never removes the previous geometry. Keep
        # both only within a short band and discard the unused copy.
        handover[site.key]={"high":node if close else previous,"low":previous if close else node,
            "weight":0. if close else 1.,"radius":float(site.radius),
            "reach":float(site.near)*(.57 if compact else 1.)}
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
    # The coarse mesh casts as well in the shadowed part of the scene.
    # Switching off its caster produced bright flicker through the trees.
    var casts:=not compact and (close or float(site.near)*.9<3350.)
    node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON if casts else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _retire_pair(key:String)->void:
    var pair:Dictionary=handover[key]
    var active:MeshInstance3D=live[key]
    var spare:MeshInstance3D=pair.low if active==pair.high else pair.high
    spare.hide()
    spare.queue_free()
    handover.erase(key)

func _in_view(offset:Vector3,radius:float)->bool:
    return look==Vector3.ZERO or offset.dot(look)+radius>=offset.length()*cone_cos

func _gain(offset:Vector3,radius:float)->float:
    if lens_gain==1.:return 1.
    # Taper the extra detail across the overscan margin so panning does
    # not switch the skyline at the edge of the frame.
    var edge:=(offset.dot(look)+radius)/maxf(1.,offset.length())-cone_cos
    return lerpf(1.,lens_gain,smoothstep(-.13,-.015,edge))

func _transition(eye:Vector3)->void:
    # For a given observer and scene the blend is a function of metres,
    # including while scrubbing a paused replay. A late page gets a short
    # catch-up ramp instead of replacing the whole block on one frame.
    for key in handover.keys():
        var pair:Dictionary=handover[key]
        var low:MeshInstance3D=pair.low
        var high:MeshInstance3D=pair.high
        var d:float=eye.distance_to(high.position)-pair.radius
        var reach:float=pair.reach*_gain(high.position-eye,pair.radius)
        var target:=1.-smoothstep(reach*.92,reach*1.17,d)
        # A teleport that already left the retention band must not
        # briefly show an obsolete mesh on seek or at a new start point.
        var outside:=d<reach*.78 or d>reach*1.31
        var w:=target if outside else move_toward(float(pair.weight),target,.135)
        pair.weight=w
        # A paused camera and a pair parked at an endpoint need neither
        # another material assignment nor another global parameter update.
        if pair.get("applied",-1.)==w:
            if outside:_retire_pair(key)
            continue
        pair.applied=w
        live[key]=high if w>.5 else low
        if w<=.0001 or w>=.9999:
            var main:MeshInstance3D=live[key]
            var spare:MeshInstance3D=high if main==low else low
            spare.hide()
            main.material_override=material
            main.show()
            if outside:_retire_pair(key)
        else:
            for node:MeshInstance3D in [high,low]:
                node.show()
                node.material_override=crossfade
                node.set_instance_shader_parameter("lod_mix",Vector2(w,1. if node==high else 0.))

func sync(geo:GEO,air:Dictionary)->void:
    if archive.is_empty() or land==null:return
    var view:=get_viewport().get_camera_3d()
    var pose:=view.get_camera_transform() if view!=null else Transform3D.IDENTITY
    var eye:=pose.origin
    var dir:=-pose.basis.z if view!=null else Vector3.ZERO
    var zoom:=tan(deg_to_rad(view.fov)*.5) if view!=null else 1.
    var gain:=clampf(tan(deg_to_rad(27.))/maxf(.001,zoom),1.,1.35 if compact else 1.9)
    var size:=get_viewport().get_visible_rect().size
    var aspect:=size.x/maxf(size.y,1.)
    var cone:=cos(atan(zoom*sqrt(1.+aspect*aspect)))
    var turned:=dir.distance_squared_to(look)>.006 or absf(gain-lens_gain)>.06 or absf(cone-cone_cos)>.025
    if not settled or turned or last_origin!=geo.origin or last_eye.distance_squared_to(eye)>26.*26.:
        look=dir
        lens_gain=gain
        cone_cos=cone
        _refresh(geo,eye)
    if live.is_empty():return
    if not handover.is_empty():_transition(eye)
    # The sky and sun advance while the local origin can remain unchanged.
    _sky(material,geo,air)
    if not handover.is_empty():_sky(crossfade,geo,air)

func _sky(surface:ShaderMaterial,geo:GEO,air:Dictionary)->void:
    surface.set_shader_parameter("detailed",land.detailed)
    surface.set_shader_parameter("breeze",air.get("breeze",Vector2.ZERO))
    surface.set_shader_parameter("sim_clock",float(air.get("clock_s",0.)))
    surface.set_shader_parameter("room_use",air.get("room_use",Vector3.ONE))
    surface.set_shader_parameter("patch",Vector2(geo.lon-land.origin.x,geo.lat-land.origin.y))
    surface.set_shader_parameter("wet",float(air.surface_wetness.call(geo.lon,geo.lat)) if air.has("surface_wetness") else 0.)
    for key in ["night","extinction","haze"]:surface.set_shader_parameter(key,air[key])

func _refresh(geo:GEO,eye:Vector3)->void:
    last_origin=geo.origin.duplicate()
    last_eye=eye
    var ll:=geo.geo(eye,false)
    var bucket:=Vector2i(floori(ll[1]*4.),floori(ll[0]*4.))
    if not nearby.has(bucket) and live.is_empty() and pending_jobs.is_empty():
        settled=true
        return
    var retained:={}
    var targets:={}
    var pending:=[]
    for s in nearby.get(bucket,[]):
        var pos:=geo.delta(s.lat,s.lon,s.base,false)
        var offset:=pos-eye
        var d:=Vector2(offset.x,offset.z).length()
        if d>s.end:continue
        retained[s.key]=pos
        if handover.has(s.key):continue
        var node=live.get(s.key)
        var reach:=float(s.near)*(.57 if compact else 1.)*_gain(offset,s.radius)
        # Request the opposite mesh just before reaching the blend band.
        if node!=null:reach*=.86 if node.get_meta("close") else 1.23
        var close:=offset.length()<reach+float(s.radius)
        targets[s.key]=close
        if pending_jobs.has(s.key) or rejected.has(s.key):continue
        if node==null or close!=node.get_meta("close"):
            var score:=offset.length()-float(s.radius)
            if score>1800. and not _in_view(offset,s.radius):score+=12500.
            pending.append([score,s,close])
    for key in live.keys():
        if not retained.has(key):
            if handover.has(key):_retire_pair(key)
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
    for key in handover:
        handover[key].low.position=retained[key]
        handover[key].high.position=retained[key]
    _datum(material,geo)
    if not handover.is_empty():_datum(crossfade,geo)

func _datum(surface:ShaderMaterial,geo:GEO)->void:
    surface.set_shader_parameter("rim",float(land.size_m))
    surface.set_shader_parameter("stride",16. if compact else 8.)
    surface.set_shader_parameter("bed_phase",geo.phase(65536.))
    surface.set_shader_parameter("scales",Vector2(geo.east_scale,geo.north_scale))
    surface.set_shader_parameter("latitude_factor",tan(deg_to_rad(geo.lat))*.5*PI/180.)
    surface.set_shader_parameter("origin_height",geo.alt)
