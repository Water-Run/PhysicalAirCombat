# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
const GEO=preload("res://geo.gd")
const DISTRICT=preload("res://district.gd")
const ROAD=preload("res://shaders/road.gdshader")
var road:=ShaderMaterial.new()
var locations:Array=[]
var neighbours:Dictionary={}
var districts:Dictionary={}
var path:=""
var noise_tex:Texture2D
var compact:=false
var terrain:MeshInstance3D
var railway:=preload("res://railways.gd").new()
var lamps:=preload("res://road_lights.gd").new()
var crossings:=preload("res://bridge_markers.gd").new()
var mouths:=preload("res://road_portals.gd").new()
var decks:=preload("res://bridges.gd").new()
var islands:=preload("res://islets.gd").new()
const STREAM=preload("res://road_stream.gd")
var loader:STREAM
# Building pages come back several at a time and wait here for their turn.
var block_reader:=preload("res://page_reader.gd").new(clampi(OS.get_processor_count()/3,1,4),true)
var arrived:Array=[]
const INDEX=preload("res://district_index.gd")
# These jobs only read file headers. They never allocate graphics objects
# and do not keep a district node alive when the camera teleports.
var index_tasks:Dictionary={}
var indexes:Dictionary={}
var deferred_frames:=0
# Time one frame may spend looking for pages that came into range, in
# microseconds. Scans resume at the first deferred district. Reads and
# uploads retain their independent distance and view priorities.
const SCAN_US:=900
var scans_due:=0
var resume_scan:=""
var indexing:=true
var materials:=preload("res://urban_materials.gd").new()
var candidates:=[]
var last_anchor:=Vector2.INF
var last_eye:=Vector2.INF
var resident_eye:=Vector3.INF
var resident_origin:Array=[]
var resident_lens:=Vector2.ZERO
var landmarks:=preload("res://landmarks.gd").new()

func open(root:String,detail:Texture2D,low:bool,land:MeshInstance3D=null)->bool:
    path=root
    noise_tex=detail
    compact=low
    if OS.get_processor_count()>=4 and not OS.has_feature("web"):
        loader=preload("res://road_stream.gd").new()
    terrain=land
    road.shader=ROAD
    road.set_shader_parameter("grain",detail)
    road.set_shader_parameter("range_m",4510. if low else 11660.)
    add_child(landmarks)
    if not landmarks.open(root,detail,low,land):return false
    add_child(railway)
    if not railway.open(root,low):return false
    add_child(lamps)
    if not lamps.open(root,low):return false
    add_child(crossings)
    if not crossings.open(root,low):return false
    add_child(mouths)
    if not mouths.open(root,low,landmarks.replacements):return false
    add_child(decks)
    if not decks.open(root,compact):return false
    add_child(islands)
    if not islands.open(root,compact,detail):return false
    var places:=root+"/city/districts.json"
    if FileAccess.file_exists(places):
        locations=JSON.parse_string(FileAccess.get_file_as_string(places))
    else:
        locations=JSON.parse_string(FileAccess.get_file_as_string(root+"/city/regions.json"))
        locations.push_front({"key":"fuzhou","lat":26.057,"lon":119.31,"width":32000.,"height":24000.})
    for entry in locations:
        entry["radius"]=Vector2(entry.width,entry.height).length()*.5
        # Keep a margin for local curvature and the hysteresis of loaded
        # districts. Do not stat every file or project the whole map per frame.
        var r:float=entry.radius+26000.
        var dx:=r/95500.
        var dy:=r/110000.
        for i in range(floori((entry.lon-dx)*4.),floori((entry.lon+dx)*4.)+1):
            for j in range(floori((entry.lat-dy)*4.),floori((entry.lat+dy)*4.)+1):
                var key:=Vector2i(i,j)
                if not neighbours.has(key):neighbours[key]=[]
                neighbours[key].append(entry)
    return not locations.is_empty() and FileAccess.file_exists(root+"/city/"+locations[0].key+".roads")

func _directories()->void:
    for key in index_tasks.keys():
        var item:Dictionary=index_tasks[key]
        if not WorkerThreadPool.is_task_completed(item.id):continue
        var status:=WorkerThreadPool.wait_for_task_completion(item.id)
        index_tasks.erase(key)
        if status!=OK or not item.index.ready:
            push_error("Could not read civil district directory "+str(key))
            continue
        indexes[key]=item.index
    # Queue the nearest few metadata packets only. Stale packets contain
    # plain arrays and are dropped here, before creating a scene node.
    var needed:={}
    var lanes:=2 if compact else 3
    for entry in candidates:
        var key:String=entry[1]
        if districts.has(key):continue
        needed[key]=true
        if indexes.has(key) or index_tasks.has(key):continue
        if index_tasks.size()+indexes.size()>=lanes:continue
        var index:=INDEX.new(path,key,compact,railway.clearance.get(key,{}),
                            landmarks.replacements.get(key,{}))
        var id:=WorkerThreadPool.add_task(index.decode,false,"Civil district directory")
        if id>=0:
            index_tasks[key]={"id":id,"index":index}
        else:
            index.decode()
            indexes[key]=index
    for key in indexes.keys():
        if needed.has(key):continue
        indexes.erase(key)
    indexing=not needed.is_empty() or not index_tasks.is_empty()

func _scan(zones:Array[DISTRICT],eye:Vector3,allowance:=SCAN_US)->void:
    var first:=0
    if not resume_scan.is_empty():
        for i in zones.size():
            if zones[i].code==resume_scan:
                first=i
                break
    resume_scan=""
    scans_due=0
    var scanning:=0
    for i in zones.size():
        var zone:=zones[(first+i)%zones.size()]
        # Both indexes share the same turn. A large block scan must not
        # repeatedly defer the road scan in its own district.
        var may_scan:=i==0 or scanning<allowance
        zone.scan_buildings(may_scan)
        scanning+=zone.scan_us
        zone.scan_mesh(eye,may_scan)
        scanning+=zone.scan_us
        if zone.overdue:
            if scans_due==0:resume_scan=zone.code
            scans_due+=1

func sync(geo:GEO,air:Dictionary) -> void:
    if terrain==null:return
    var start:=Time.get_ticks_usec()
    terrain.ground_material.set_shader_parameter("room_use",air.get("room_use",Vector3.ONE))
    decks.sync(geo,air)
    landmarks.sync(geo,air)
    lamps.sync(geo,air,terrain)
    crossings.sync(geo,air)
    mouths.sync(geo,air,terrain)
    islands.sync(geo,air)
    if terrain!=null:islands.wet(terrain.ground_material)
    railway.sync(geo,air,terrain)
    var batch_budget:=5 if compact else 14
    var budget:=1 if compact else 3
    # The tangent origin is shared by the scenery, but a tower, replay or
    # orbit camera can be kilometres away from it. Only the eye selects
    # pages. Rotating the lens changes priority, never the resident set.
    var view:=get_viewport().get_camera_3d()
    var lens:=view.get_camera_transform() if view!=null else Transform3D.IDENTITY
    var eye:=lens.origin
    var horizontal:=Vector2(eye.x,eye.z)
    var focus:=-lens.basis.z if view!=null else Vector3.ZERO
    var angle:=deg_to_rad(view.fov)*.5 if view!=null else PI*.25
    var size:=get_viewport().get_visible_rect().size
    var aspect:=size.x/maxf(size.y,1.)
    var cone:=cos(atan(tan(angle)*sqrt(1.+aspect*aspect)))
    var lens_scale:=clampf(tan(angle)/tan(deg_to_rad(27.)),.12,1.) if view!=null else 1.
    # Project the maximum possible roof rise (2.67 m) in render pixels.
    # Keep the ridge until it is smaller than half a pixel.
    var focal:=.5*size.y*get_viewport().scaling_3d_scale/maxf(.001,tan(angle))
    var ridge_range:=5.34*focal if view!=null and view.projection==Camera3D.PROJECTION_PERSPECTIVE else 1.e8
    materials.set_shared(&"ridge_range",ridge_range)
    materials.set_shared(&"lens_scale",lens_scale)
    materials.set_shared(&"map_height",geo.alt)
    preload("res://town_shade.gd").houses([3290.,6210.,10500.] if compact else [6450.,12500.,22700.],1.-smoothstep(.20,1.,lens_scale))
    var anchor:=Vector2(geo.lon,geo.lat)
    if anchor!=last_anchor or horizontal.distance_squared_to(last_eye)>128.*128.:
        last_anchor=anchor
        last_eye=horizontal
        resident_eye=Vector3.INF
        indexing=true
        candidates.clear()
        var retained:={}
        var ll:=geo.geo(eye,false)
        for entry in neighbours.get(Vector2i(floori(ll[1]*4.),floori(ll[0]*4.)),[]):
            var cost:=geo.delta(entry.lat,entry.lon,geo.alt,false).distance_to(Vector3(eye.x,0.,eye.z))-float(entry.radius)
            if cost<(12600. if compact else 23600.):
                candidates.append([cost,entry.key])
                retained[entry.key]=true
            elif cost<=(15800. if compact else 25800.):retained[entry.key]=false
        # Do not hide and re-show the whole active subtree every frame.
        # Only a tile in the hysteresis ring remains resident but hidden.
        for key in districts.keys():
            if not retained.has(key):
                districts[key].queue_free()
                districts.erase(key)
            elif not retained[key]:districts[key].visible=false
        candidates.sort_custom(func(a,b):return a[0]<b[0])
    # The directory is already complete around this eye. Weather, lights,
    # other streamed layers and surface textures still update every frame.
    # A rebase, a new lens or a pending upload always bypasses the shortcut.
    var optics:=Vector2(lens_scale,ridge_range)
    if resident_origin==geo.origin and resident_lens==optics and eye.distance_squared_to(resident_eye)<24.*24.:
        _surfaces(geo,air)
        return
    var complete:=true
    if loader!=null:
        if indexing:_directories()
        # A large rail or landmark transition can consume the whole
        # scene-thread slice. Retain the warm mesh and allow one deferred
        # upload frame, then force the next packet to make progress.
        var busy:=Time.get_ticks_usec()-start>5700
        if not busy or deferred_frames>0:
            loader.drain(3 if compact else 5,3350 if compact else 3020)
            deferred_frames=0
        else:deferred_frames+=1
        # Reading and inflating a page now uses idle CPU cores. Permit
        # two more requests ahead of the upload budget to hide I/O.
        budget+=1 if compact else 2
    var deck_cover:=3180. if compact else 8380.
    for job in block_reader.collect(4):
        for i in job[0][1].size():arrived.append([job[0][0],job[0][1][i],job[1][i]])
    while not arrived.is_empty() and batch_budget>0:
        var item:Array=arrived.pop_front()
        var owner_:Node=item[0].get_ref()
        if not is_instance_valid(owner_) or owner_.is_queued_for_deletion():continue
        batch_budget-=owner_.install_blocks(item[1],item[2])
        if batch_budget>2 and Time.get_ticks_usec()-start>6000:batch_budget=2
    var birth:=1
    var zones:Array[DISTRICT]=[]
    for v in candidates:
        var key:String=v[1]
        if not districts.has(key) and birth>0 and (loader==null or indexes.has(key)):
            var region:=DISTRICT.new()
            region.loader=loader
            region.reader=block_reader if block_reader.threaded else null
            region.materials=materials
            region.rail_clearance=railway.clearance.get(key,{})
            region.replaced=landmarks.replacements.get(key,{})
            add_child(region)
            var index:INDEX=indexes.get(key)
            indexes.erase(key)
            if region.open(path,noise_tex,compact,key,road,terrain.provider,index):
                districts[key]=region
            else:
                region.queue_free()
                push_error("District page failed "+key)
            birth-=1
        if not districts.has(key):
            complete=false
            deck_cover=minf(deck_cover,maxf(0.,v[0]-160.))
            continue
        var zone:DISTRICT=districts[key]
        zone.sync(geo,air,eye,focus,cone,lens_scale,ridge_range)
        zones.append(zone)
    _scan(zones,eye)
    for zone in zones:
        # Real page selection remains metric. Spreading a particularly
        # costly submission over frames does not lower the visible range.
        if batch_budget>2 and Time.get_ticks_usec()-start>6000:batch_budget=2
        batch_budget-=zone.issue_buildings(batch_budget)
        budget-=zone.issue(zone.need,budget)
        if not zone.need.is_empty() or not zone.pending_blocks.is_empty():complete=false
        if deck_cover>0.:deck_cover=minf(deck_cover,zone.deck_coverage())
    # Finish the visible queues of every district before spending any
    # unused slots on the next pages along the camera's path.
    if complete and not indexing:
        for zone in zones:
            if budget<=0:break
            if zone.overdue or zone.approaching.is_empty():continue
            budget-=zone.issue(zone.approaching,budget)
    decks.material.set_shader_parameter("filled",deck_cover)
    if complete and scans_due==0 and arrived.is_empty() and block_reader.jobs.is_empty() and \
            (loader==null or (not indexing and loader.queue.is_empty())):
        resident_eye=eye
        resident_lens=optics
        resident_origin=geo.origin.duplicate()
    else:resident_eye=Vector3.INF
    _surfaces(geo,air)

func _surfaces(geo:GEO,air:Dictionary)->void:
    if not candidates.is_empty():
        road.set_shader_parameter("detailed",terrain.detailed)
        road.set_shader_parameter("light_grid",terrain.ground_material.get_shader_parameter("night_atlas"))
        road.set_shader_parameter("light_map",terrain.ground_material.get_shader_parameter("light_map"))
        for parameter in ["runway_origin","runway_axis","runway_dims"]:
            road.set_shader_parameter(parameter,terrain.ground_material.get_shader_parameter(parameter))
        road.set_shader_parameter("rim",float(terrain.size_m))
        road.set_shader_parameter("stride",16. if compact else 8.)
        road.set_shader_parameter("phase",geo.phase(65536.))
        road.set_shader_parameter("patch",Vector2(geo.lon-terrain.origin.x,geo.lat-terrain.origin.y))
        road.set_shader_parameter("scales",Vector2(geo.east_scale,geo.north_scale))
        road.set_shader_parameter("latitude_factor",tan(deg_to_rad(geo.lat))*.5*PI/180.)
        for key in ["night","extinction","haze"]:road.set_shader_parameter(key,air[key])
        var wet:float=air.surface_wetness.call(geo.lon,geo.lat) if air.has("surface_wetness") else 0.
        road.set_shader_parameter("rain",wet)
        materials.set_shared(&"known_region",terrain.get("landcover")!=null)
        if terrain.get("landcover")!=null:
            materials.set_shared(&"settlement_map",terrain.landcover)
            materials.set_shared(&"lot_height",terrain.detailed)
            materials.set_shared(&"datum",geo.alt)
            materials.set_shared(&"district_base",Vector2(terrain.origin))
            materials.set_shared(&"district_patch",Vector2(geo.lon-terrain.origin.x,geo.lat-terrain.origin.y))
            materials.set_shared(&"metres_per_degree",Vector2(geo.east_scale,geo.north_scale))
        materials.sample(tan(deg_to_rad(geo.lat))*.5*PI/(180.*geo.north_scale),air,wet)

func _exit_tree()->void:
    for packet in index_tasks.values():WorkerThreadPool.wait_for_task_completion(packet.id)
    index_tasks.clear()
    indexes.clear()
    if loader!=null:loader.close()
    block_reader.close()
    arrived.clear()

## Pages asked for or read but not in the scene yet. Zero once a still view
## is complete.
func arriving()->int:
    var n:=scans_due+block_reader.jobs.size()+arrived.size()
    for layer in [railway,lamps,mouths,decks,islands]:n+=layer.reader.jobs.size()
    for key in districts:
        if districts[key].visible:n+=districts[key].pending_blocks.size()
    return n
