# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## Compact road fittings. Each page provides the post positions and tangent
## from the original road chords. One lit mesh per visible 2.4 km cell,
## with no individual nodes, point lights, shadow maps or collision hulls.
const GEO=preload("res://geo.gd")
const SURFACE=preload("res://shaders/road_lights.gdshader")
const EXTENT:=2400.
const SCALE:=Vector2(100120.,110790.)
const QUAD:=[Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1)]
const SHARDS=preload("res://shards.gd")
const READER=preload("res://page_reader.gd")
var reader:=READER.new()
var source:=SHARDS.new()
var directory:={}
var loaded:={}
var pending:Array=[]
var last:=Vector2.INF
var shader:=ShaderMaterial.new()
var fixture:ArrayMesh
var reach:=3300.
var total:=0
var count:=0

func _beam(st:SurfaceTool,a:Vector3,b:Vector3,radius:float,kind:int)->void:
    st.set_normal(Vector3.UP if a==b else (b-a).normalized())
    st.set_uv2(Vector2(radius,kind))
    for i in [0,1,2,2,3,0]:
        var uv:Vector2=QUAD[i]
        st.set_uv(uv)
        st.add_vertex(a if uv.y<0. else b)

func open(root:String,compact:bool)->bool:
    var path:=root+"/city/roadlights.batches"
    if not SHARDS.installed(path):return true
    if not source.open(path):return false
    for shard in source.paths.size():
        var file:=source.at(shard)
        if file==null:return false
        file.seek(0)
        if file.get_buffer(4).get_string_from_ascii()!="RL01":return false
        var n:=int(file.get_32())
        if n<1 or n>150000:return false
        for i in n:
            var key:=Vector2i(file.get_32(),file.get_32())
            var count_:=int(file.get_32())
            var bytes:=int(file.get_32())
            if count_<1 or count_>24000 or directory.has(key) or bytes>count_*64+2048:return false
            directory[key]=[file.get_position(),count_,bytes,shard]
            total+=count_
            file.seek(file.get_position()+bytes)
        if file.get_position()!=file.get_length():return false
    var st:=SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    var top:=Vector3(0.,10.,0.)
    var lamp:=Vector3(1.63,10.416,0.)
    _beam(st,Vector3(0.,-.24,0.),top,.081,0)
    _beam(st,top,lamp,.05,1)
    _beam(st,lamp-Vector3(.4,0.,0.),lamp+Vector3(.38,-.035,0.),.102,2)
    _beam(st,lamp,lamp,.29,3)
    fixture=st.commit()
    reach=1620. if compact else 3300.
    shader.shader=SURFACE
    # This is world geometry even though the lamp halo uses alpha.
    # Resolve the cloud column over it, as for runway lights.
    shader.render_priority=-90
    shader.set_shader_parameter("reach",reach)
    return true

func _exit_tree()->void:reader.close()

func _page(key:Vector2i)->Array:
    var entry:Array=directory[key]
    return [source.paths[entry[3]],entry[0],entry[1],entry[2]]

static func _read(page:Array)->PackedFloat32Array:
    var file:=FileAccess.open(page[0],FileAccess.READ)
    if file==null:return PackedFloat32Array()
    file.seek(page[1])
    return file.get_buffer(page[3]).decompress(int(page[2])*64,FileAccess.COMPRESSION_DEFLATE).to_float32_array()

func _place(key:Vector2i,values:PackedFloat32Array)->void:
    if loaded.has(key):return
    var n:int=directory[key][1]
    if values.size()!=n*16:
        push_error("Damaged road-light page")
        return
    var batch:=MultiMesh.new()
    batch.transform_format=MultiMesh.TRANSFORM_3D
    batch.use_custom_data=true
    batch.mesh=fixture
    batch.instance_count=n
    batch.buffer=values
    var item:=MultiMeshInstance3D.new()
    item.name="Kerb_%d_%d"%[key.x,key.y]
    item.multimesh=batch
    item.material_override=shader
    item.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    item.position=Vector3((key.x+.5)*EXTENT,0.,(key.y+.5)*EXTENT)
    item.extra_cull_margin=27.
    item.visibility_range_end=reach+1820.
    add_child(item)
    loaded[key]=item
    count+=n

func sync(geo:GEO,air:Dictionary,land:MeshInstance3D)->void:
    if directory.is_empty():return
    # At cruise the terrain atlas and averaged shoulder profiles supply
    # the lighting. No post data needs to be decoded.
    visible=geo.alt<reach+4100.
    if not visible:return
    var eye:=Vector2(geo.world_x,geo.world_z)
    scale=Vector3(geo.east_scale/SCALE.x,1.,geo.north_scale/SCALE.y)
    position=Vector3(-eye.x*scale.x,-geo.alt,-eye.y*scale.z)
    shader.set_shader_parameter("convergence",tan(deg_to_rad(geo.lat))*.5*PI/(180.*geo.north_scale))
    shader.set_shader_parameter("ground",land.detailed)
    shader.set_shader_parameter("origin",Vector2(geo.lon-land.origin.x,geo.lat-land.origin.y))
    shader.set_shader_parameter("scales",Vector2(geo.east_scale,geo.north_scale))
    shader.set_shader_parameter("altitude",geo.alt)
    for key in ["night","extinction","haze"]:shader.set_shader_parameter(key,air[key])
    var opening:=0
    if last.distance_squared_to(eye)>400.*400.:
        if not last.is_finite():opening=6
        last=eye
        pending.clear()
        for key in loaded.keys():
            if eye.distance_to((Vector2(key)+Vector2(.5,.5))*EXTENT)>reach+3250.:
                loaded[key].queue_free()
                count-=directory[key][1]
                loaded.erase(key)
        var c:=Vector2i((eye/EXTENT).floor())
        for x in range(c.x-3,c.x+4):
            for z in range(c.y-3,c.y+4):
                var key:=Vector2i(x,z)
                if not directory.has(key) or loaded.has(key) or reader.holds(key):continue
                var d:=eye.distance_to((Vector2(key)+Vector2(.5,.5))*EXTENT)
                if d<reach+2380.:pending.append([d,key])
        pending.sort_custom(func(a,b):return a[0]>b[0])
    for page in reader.collect(2):_place(page[0],page[1])
    for i in mini(pending.size(),opening):
        var key:Vector2i=pending.pop_back()[1]
        _place(key,_read(_page(key)))
    while not pending.is_empty() and not reader.full():
        var key:Vector2i=pending.pop_back()[1]
        reader.ask(key,_read.bind(_page(key)))
