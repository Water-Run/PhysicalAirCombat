# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## RR02 stores one instance per track chord. Wheel-level geometry is
## shared, and only pages within the camera's range are uploaded.
const GEO=preload("res://geo.gd")
const PITCH:=4000.
const METRES:=Vector2(100120.,110790.)
const TRACK=preload("res://shaders/railway.gdshader")
const BED:=0
const BRIDGE:=1
const PIER:=2
const MAST:=3
const PLATFORM:=4
var clearance:Dictionary={}
var catalog:={}
var loaded:={}
var todo:Array=[]
const SHARDS=preload("res://shards.gd")
const READER=preload("res://page_reader.gd")
var reader:=READER.new()
var source:=SHARDS.new()
var materials:Dictionary={}
var meshes:Dictionary={}
var low:=false
var last:=Vector2.INF
var radius:=31500.
var instances:=0

# UV records the cross-track coordinate and the normalized station. UV2
# preserves the original level so the shader can conform to the terrain.
func _panel(st:SurfaceTool,kind:float,l:Vector2,r:Vector2)->void:
    var n:=Vector3(l.y-r.y,r.x-l.x,0.).normalized()
    for bit in [0,1,2,2,1,3]:
        var pt:=l if (bit&1)==0 else r
        var end:=float(bit>>1)
        st.set_normal(n)
        st.set_uv(Vector2(pt.x,end))
        st.set_uv2(Vector2(kind,pt.y))
        st.add_vertex(Vector3(pt.x,pt.y,end))

func _beam(st:SurfaceTool,x:float,w:float,lo:float,hi:float,kind:float)->void:
    var edge:=[Vector2(x-w,lo),Vector2(x-w,hi),Vector2(x+w,hi),Vector2(x+w,lo)]
    for i in 4:_panel(st,kind,edge[i],edge[(i+1)%4])

func _shape(mode:int,gauge:float,inner:float)->ArrayMesh:
    var st:=SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    if mode==PIER or mode==MAST:
        # Normalized box with its bottom at the start of the instance.
        var box:=BoxMesh.new()
        box.size=Vector3.ONE
        st.append_from(box,0,Transform3D(Basis.IDENTITY,Vector3.UP*.5))
        if mode==MAST:
            var beam:=BoxMesh.new()
            beam.size=Vector3(15.7,.018,.65)
            st.append_from(beam,0,Transform3D(Basis.IDENTITY,Vector3(-7.38,.964,0.)))
            var strap:=BoxMesh.new()
            strap.size=Vector3(1.3,.075,.8)
            st.append_from(strap,0,Transform3D(Basis.IDENTITY,Vector3(-13.11,.931,0.)))
    elif mode==PLATFORM:
        _beam(st,0.,1.,-1.05,0.,3.)
    else:
        if mode==BRIDGE:
            _beam(st,0.,2.08,-1.09,-.18,2.)
        for side in [-1.,1.]:
            var foot:=-.18 if mode==BRIDGE else -.32
            _panel(st,2.,Vector2(1.48*side,0.),Vector2(2.08*side,foot))
        # Use the same rail centrelines as contact, including a shared
        # rail on a dual-gauge line. Render head, web and foot separately.
        var offsets:Array[float]=[-gauge*.5,gauge*.5]
        if inner>0.:offsets.append(inner-gauge*.5)
        for offset in offsets:
            _beam(st,offset,.033,.04,.173,1.)
            _beam(st,offset,.049,.153,.192,1.)
            _beam(st,offset,.071,0.,.04,1.)
        _panel(st,0.,Vector2(-1.48,0.),Vector2(1.48,0.))
        _beam(st,0.,.011,5.435,5.465,4.)
    return st.commit()

func open(root:String,compact:bool)->bool:
    var path:=root+"/city/railways.rls"
    if not SHARDS.installed(path):return true
    var margins:=root+"/city/rail-clearance.json"
    if FileAccess.file_exists(margins):
        var parsed:Variant=JSON.parse_string(FileAccess.get_file_as_string(margins))
        if not parsed is Dictionary:return false
        clearance=parsed
    if not source.open(path):return false
    low=compact
    radius=14900. if low else 31500.
    for shard in source.paths.size():
        var file:=source.at(shard)
        if file==null or not _pages(file,shard):return false
    return true

func _pages(file:FileAccess,shard:int)->bool:
    file.seek(0)
    var tag:=file.get_buffer(4).get_string_from_ascii()
    if tag not in ["RR01","RR02"]:return false
    var size_:=file.get_32()
    if size_>120000:return false
    for i in size_:
        var key:=Vector2i(file.get_32(),file.get_32())
        var flags:=int(file.get_32())
        var kind:=(flags&7) if tag=="RR02" else flags
        var n:=int(file.get_32())
        if kind>4 or n<1 or n>250000 or file.get_position()+64*n>file.get_length():return false
        var profile:=flags&~24
        var gauge:=((flags>>8)&4095) if tag=="RR02" else 1435
        var inner:=flags>>20
        if kind<2 and (gauge<450 or gauge>2000 or (inner>0 and (inner<450 or inner>=gauge))):return false
        if not materials.has(profile):
            var material:=ShaderMaterial.new()
            material.shader=TRACK
            material.set_shader_parameter("feature",kind)
            material.set_shader_parameter("reach",radius)
            material.set_shader_parameter("half_gauge",gauge*.0005)
            material.set_shader_parameter("inner_gauge",inner*.001)
            materials[profile]=material
            meshes[profile]=_shape(kind,gauge*.001,inner*.001)
        if not catalog.has(key):catalog[key]=[]
        catalog[key].append([file.get_position(),n,profile,(flags>>3)&3,shard])
        file.seek(file.get_position()+64*n)
    return file.get_position()==file.get_length()

func _exit_tree()->void:reader.close()

func _parts(key:Vector2i)->Array:
    var out:=[]
    for page in catalog[key]:out.append([source.paths[page[4]],page[0],page[1]])
    return out

static func _read(parts:Array)->Array:
    var out:=[]
    for part in parts:
        var file:=FileAccess.open(part[0],FileAccess.READ)
        if file==null:return []
        file.seek(part[1])
        out.append(file.get_buffer(64*int(part[2])).to_float32_array())
    return out

func _place(key:Vector2i,parts:Array)->void:
    if loaded.has(key):return
    if parts.size()!=catalog[key].size():
        push_error("Could not read a railway page")
        return
    var tile:=Node3D.new()
    tile.name="Track_%d_%d"%[key.x,key.y]
    tile.position=Vector3((key.x+.5)*PITCH,0.,(key.y+.5)*PITCH)
    add_child(tile)
    loaded[key]=tile
    for i in parts.size():
        var page:Array=catalog[key][i]
        var profile:int=page[2]
        var kind:=profile&7
        var mm:=MultiMesh.new()
        mm.transform_format=MultiMesh.TRANSFORM_3D
        mm.use_custom_data=true
        mm.mesh=meshes[profile]
        mm.instance_count=page[1]
        mm.buffer=parts[i]
        instances+=mm.instance_count
        var item:=MultiMeshInstance3D.new()
        item.multimesh=mm
        item.material_override=materials[profile]
        item.extra_cull_margin=28.
        item.visibility_range_end=(7400. if kind==MAST else radius)+3200.
        item.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON if kind==PIER or kind==BRIDGE else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        tile.add_child(item)

func sync(geo:GEO,air:Dictionary,land:MeshInstance3D)->void:
    if catalog.is_empty():return
    var here:=Vector2(geo.world_x,geo.world_z)
    scale=Vector3(geo.east_scale/METRES.x,1.,geo.north_scale/METRES.y)
    position=Vector3(-here.x*scale.x,-geo.alt,-here.y*scale.z)
    var opening:=0
    if last.distance_to(here)>1350.:
        if not last.is_finite():opening=18
        last=here
        todo.clear()
        for key in loaded.keys():
            var d:float=((Vector2(key)+Vector2(.5,.5))*PITCH-here).length()
            if d<radius+6350.:continue
            for item in loaded[key].get_children():instances-=item.multimesh.instance_count
            loaded[key].queue_free()
            loaded.erase(key)
        var origin:=Vector2i((here/PITCH).floor())
        var extent:=ceili(radius/PITCH)+1
        for i in range(-extent,extent+1):
            for j in range(-extent,extent+1):
                var key:=origin+Vector2i(i,j)
                if not catalog.has(key) or loaded.has(key) or reader.holds(key):continue
                var d:=((Vector2(key)+Vector2(.5,.5))*PITCH-here).length()
                if d<radius+4200.:todo.append([key,d])
        todo.sort_custom(func(a,b):return a[1]>b[1])
    for page in reader.collect(3):_place(page[0],page[1])
    for i in mini(todo.size(),opening):
        var key:Vector2i=todo.pop_back()[0]
        _place(key,_read(_parts(key)))
    while not todo.is_empty() and not reader.full():
        var key:Vector2i=todo.pop_back()[0]
        reader.ask(key,_read.bind(_parts(key)))
    for mat in materials.values():
        mat.set_shader_parameter("terrain_grid",land.detailed)
        mat.set_shader_parameter("patch",Vector2(geo.lon-land.origin.x,geo.lat-land.origin.y))
        mat.set_shader_parameter("scales",Vector2(geo.east_scale,geo.north_scale))
        mat.set_shader_parameter("latitude_factor",tan(deg_to_rad(geo.lat))*.5*PI/180.)
        mat.set_shader_parameter("phase",geo.phase(65536.))
        mat.set_shader_parameter("altitude",geo.alt)
        mat.set_shader_parameter("step_size",16. if low else 8.)
        mat.set_shader_parameter("rim",float(land.size_m))
        for key in ["night","extinction","haze"]:mat.set_shader_parameter(key,air[key])
