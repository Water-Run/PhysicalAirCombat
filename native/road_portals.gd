# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## Details on the existing rail and highway portal fittings. Each entry
## binds one physical lintel to its two jambs. The roadway is not extended
## over the ridge and the heightfield is not excavated.
const GEO=preload("res://geo.gd")
const SURFACE=preload("res://shaders/road_portal.gdshader")
const METRES=Vector2(100120.,110790.)
const PITCH:=12000.
var source:FileAccess
const READER=preload("res://page_reader.gd")
var reader:=READER.new()
var directory:={}
var loaded:={}
var pending:Array=[]
var last:=Vector2.INF
var material:=ShaderMaterial.new()
var profile:ArrayMesh
var visible_range:=18000.
var total:=0
var count:=0

# Local x is distance along the road. Vertex y is a fraction of clear
# height, z a fraction of half-width. A separate channel adds fixed trim.
func _quad(st:SurfaceTool,kind:int,points:Array)->void:
    var uv:=[Vector2(0,0),Vector2(1,0),Vector2(1,1),Vector2(0,1)]
    for i in [0,1,2,2,3,0]:
        var v:Array=points[i]
        st.set_uv(uv[i])
        st.set_uv2(Vector2(kind,v[3]))
        st.set_normal(Vector3(-1,0,0))
        st.add_vertex(Vector3(v[0],v[1],v[2]))

func _shape()->ArrayMesh:
    var st:=SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    # A view-dependent recess within the frame. Do not add an obstacle
    # across the existing opening or reconstruct a buried track.
    _quad(st,0,[[-.92,0.,-1.,0.],[-.92,0.,1.,0.],[-.92,1.,1.,0.],[-.92,1.,-1.,0.]])
    _quad(st,1,[[-1.172,1.,-1.,0.],[-1.172,1.,1.,0.],[-1.172,1.,1.,.72],[-1.172,1.,-1.,.72]])
    for side in [-1.,1.]:
        _quad(st,2,[[-1.12,0.,side,0.],[-1.12,0.,side*1.04,0.],
            [-1.12,1.,side*1.04,0.],[-1.12,1.,side,0.]])
        _quad(st,3,[[-3.9,0.,side,.06],[-1.03,0.,side,.06],
            [-1.03,0.,side,1.69],[-3.9,0.,side,1.69]])
        _quad(st,4,[[-1.20,1.,side*.65,.05],[-1.20,1.,side*.87,.05],
            [-1.20,1.,side*.87,.43],[-1.20,1.,side*.65,.43]])
        for i in 6:
            var a:=float(i)/6.
            var b:=float(i+1)/6.
            # Splayed retaining cheeks close the sloping edge of the
            # cutting. No triangle crosses the clear span.
            _quad(st,6,[[a,0.,side,0.],[b,0.,side,0.],[b,1.,side,0.],[a,1.,side,0.]])
    # Backfill blends into the local hillside behind the lintel. Values
    # in each row are fractions of the cap width and approach length.
    # It is a visual seam over the height field, never part of the bore.
    var rows:=[0.,.045,.12,.23,.43,.67,.83,1.]
    var lateral:=[-1.,-.89,-.78,-.69,-.57,-.45,-.34,0.,.34,.45,.57,.69,.78,.89,1.]
    for i in rows.size()-1:
        var a:float=rows[i]
        var b:float=rows[i+1]
        for j in lateral.size()-1:
            var u:float=lateral[j]
            var v:float=lateral[j+1]
            _quad(st,5,[[a,0.,u,0.],[a,0.,v,0.],[b,0.,v,0.],[b,0.,u,0.]])
    return st.commit()

func _underground(root:String,replacements:Dictionary)->bool:
    var path:=root+"/city/tunnel-junctions.json"
    if not FileAccess.file_exists(path):return true
    var cuts:Variant=JSON.parse_string(FileAccess.get_file_as_string(path))
    if not cuts is Dictionary or int(cuts.get("format",0))!=1:return false
    if not cuts.get("pages") is Array or not cuts.get("zones") is Dictionary or not cuts.get("nodes") is Array:return false
    var num:=0
    var supports:=0
    for page in cuts.pages:
        if not page is Dictionary or page.cell.size()!=2:return false
        var key:=Vector2i(int(page.cell[0]),int(page.cell[1]))
        if not directory.has(key) or directory[key].size()!=2:return false
        var entry:Array=directory[key]
        if int(page.count)!=entry[1]:return false
        var last:=-1
        for index in page.skip:
            if int(index)<=last or int(index)>=entry[1]:return false
            last=int(index)
        num+=page.skip.size()
        if page.skip.size()==entry[1]:directory.erase(key)
        else:entry.append(PackedInt32Array(page.skip))
    for key in cuts.zones:
        var area:Dictionary=cuts.zones[key]
        var info:Dictionary=replacements.get(key,{"count":int(area.count),"skip":[],"walls":{}})
        if int(info.count)!=int(area.count):return false
        var last:=-1
        for index in area.skip:
            if int(index)<=last or int(index)>=int(area.count):return false
            last=int(index)
            var slot:int=info.skip.bsearch(last)
            if slot==info.skip.size() or int(info.skip[slot])!=last:info.skip.insert(slot,last)
            supports+=1
        replacements[key]=info
    if num!=cuts.nodes.size() or supports!=7*num:return false
    total-=num
    return true


func open(root:String,compact:bool,replacements:Dictionary)->bool:
    var path:=root+"/city/portals.batches"
    if not FileAccess.file_exists(path):return true
    source=FileAccess.open(path,FileAccess.READ)
    if source==null or source.get_buffer(4).get_string_from_ascii()!="TP01":return false
    var pages:=int(source.get_32())
    if pages<=0 or pages>10000:return false
    for i in pages:
        var key:=Vector2i(source.get_32(),source.get_32())
        var n:=int(source.get_32())
        if n<1 or n>=65000 or directory.has(key) or source.get_position()+64*n>source.get_length():return false
        directory[key]=[source.get_position(),n]
        total+=n
        source.seek(source.get_position()+n*64)
    if not _underground(root,replacements):return false
    profile=_shape()
    visible_range=8500. if compact else 18000.
    material.shader=SURFACE
    material.set_shader_parameter("reach",visible_range)
    return source.get_position()==source.get_length()

func _exit_tree()->void:reader.close()

static func _read(path:String,entry:Array)->PackedFloat32Array:
    var file:=FileAccess.open(path,FileAccess.READ)
    if file==null:return PackedFloat32Array()
    file.seek(entry[0])
    var raw:=file.get_buffer(int(entry[1])*64)
    if entry.size()>2:
        # Skip only the identified interior records. Preserve the file
        # offsets and order of the remaining instances across all pages.
        var packed:=PackedByteArray()
        var start:=0
        for index in entry[2]:
            var end:=64*int(index)
            packed.append_array(raw.slice(start,end))
            start=end+64
        packed.append_array(raw.slice(start))
        raw=packed
    return raw.to_float32_array()

func _place(key:Vector2i,values:PackedFloat32Array)->void:
    if loaded.has(key):return
    var batch:=MultiMesh.new()
    batch.transform_format=MultiMesh.TRANSFORM_3D
    batch.use_custom_data=true
    batch.mesh=profile
    batch.instance_count=values.size()/16
    batch.buffer=values
    var node:=MultiMeshInstance3D.new()
    node.name="Tunnel_%d_%d"%[key.x,key.y]
    node.position=Vector3((key.x+.5)*PITCH,0.,(key.y+.5)*PITCH)
    node.multimesh=batch
    node.extra_cull_margin=26.
    node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    node.material_override=material
    add_child(node)
    loaded[key]=node
    count+=batch.instance_count

func sync(geo:GEO,air:Dictionary,land:MeshInstance3D)->void:
    if source==null:return
    var here:=Vector2(geo.world_x,geo.world_z)
    scale=Vector3(geo.east_scale/METRES.x,1.,geo.north_scale/METRES.y)
    position=Vector3(-here.x*scale.x,-geo.alt,-here.y*scale.z)
    material.set_shader_parameter("convergence",tan(deg_to_rad(geo.lat))*.5*PI/(180.*geo.north_scale))
    material.set_shader_parameter("ground",land.detailed)
    material.set_shader_parameter("satellite",land.far_color)
    material.set_shader_parameter("grain",land.ground_material.get_shader_parameter("grain"))
    material.set_shader_parameter("origin",Vector2(geo.lon-land.origin.x,geo.lat-land.origin.y))
    material.set_shader_parameter("scales",Vector2(geo.east_scale,geo.north_scale))
    material.set_shader_parameter("altitude",geo.alt)
    material.set_shader_parameter("sun",air.get("sunlight",Vector3.UP))
    for key in ["night","extinction","haze"]:material.set_shader_parameter(key,air[key])
    var opening:=0
    if last.distance_to(here)>1600.:
        if not last.is_finite():opening=8
        last=here
        pending.clear()
        for key in loaded.keys():
            if here.distance_to((Vector2(key)+Vector2(.5,.5))*PITCH)>visible_range+15100.:
                loaded[key].queue_free()
                count-=loaded[key].multimesh.instance_count
                loaded.erase(key)
        var center:=Vector2i((here/PITCH).floor())
        var radius:=ceili((visible_range+11000.)/PITCH)
        for i in range(center.x-radius,center.x+radius+1):
            for j in range(center.y-radius,center.y+radius+1):
                var key:=Vector2i(i,j)
                if loaded.has(key) or not directory.has(key) or reader.holds(key):continue
                var d:=here.distance_to((Vector2(key)+Vector2(.5,.5))*PITCH)
                if d<visible_range+11000.:pending.append([d,key])
        pending.sort_custom(func(a,b):return a[0]>b[0])
    for page in reader.collect(2):_place(page[0],page[1])
    for i in mini(pending.size(),opening):
        var key:Vector2i=pending.pop_back()[1]
        _place(key,_read(source.get_path(),directory[key]))
    while not pending.is_empty() and not reader.full():
        var key:Vector2i=pending.pop_back()[1]
        reader.ask(key,_read.bind(source.get_path(),directory[key]))
