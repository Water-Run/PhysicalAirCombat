# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://coastal_batches.gd"
const ROCK=preload("res://shaders/islet.gdshader")
const SURF=preload("res://shaders/islet_surf.gdshader")
const BAND:=30. # metres of water around the rock that surf can whiten
var surf:=ShaderMaterial.new()

func open(root:String,low:bool,detail:Texture2D)->bool:
    var path:=root+"/city/islets.shore"
    if not SHARDS.installed(path):return true
    distance=25500. if low else 51200.
    material.shader=ROCK
    material.set_shader_parameter("grain",detail)
    surf.shader=SURF
    surf.set_shader_parameter("grain",detail)
    return _directory(path,36)

func _pages(file:FileAccess)->int:
    if file.get_buffer(4).get_string_from_ascii()!="SI01":return -1
    var cells:=int(file.get_32())
    if file.get_32()!=int(PITCH):return -1
    for expected in [119.31,26.057,100069.349705,110788.866478]:
        if file.get_double()!=expected:return -1
    return cells

func _builder()->Callable:return _hull

static func _hull(page:Array)->ArrayMesh:
    var n:int=page[2]
    var file:=FileAccess.open(page[0],FileAccess.READ)
    if file==null:return null
    file.seek(page[1])
    var raw:=var_to_bytes(PackedVector3Array())
    raw.encode_u32(4,n*3)
    raw.append_array(file.get_buffer(n*36))
    var arrays:=[]
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX]=bytes_to_var(raw)
    var hull:=ArrayMesh.new()
    hull.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
    var band:=_shore(arrays[Mesh.ARRAY_VERTEX])
    if not band.is_empty():hull.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,band)
    return hull

## A strip of water along every edge where the rock meets the sea. Corners share
## one direction, so that the strip closes around the rock.
static func _shore(rock:PackedVector3Array)->Array:
    var waterline:={}
    for i in range(0,rock.size(),3):
        for k in 3:
            var a:=rock[i+k]
            var b:=rock[i+(k+1)%3]
            var top:=rock[i+(k+2)%3]
            if a.y>.001 or b.y>.001 or top.y<=.001:continue
            var side:=Vector3(b.z-a.z,0.,a.x-b.x)
            if side.length_squared()<1e-6:continue
            if side.dot(top-a)>0.:side=-side
            var first:=Vector2i(roundi(a.x*50.),roundi(a.z*50.))
            var second:=Vector2i(roundi(b.x*50.),roundi(b.z*50.))
            var line:=[first,second] if first<second else [second,first]
            # Rock on both sides is a crease, not a shore.
            waterline[line]=[] if waterline.has(line) else [first,a,second,b,side.normalized()]
    var ends:={}
    var outward:=PackedVector3Array()
    var at:=PackedVector3Array()
    var edges:=PackedInt32Array()
    for edge in waterline.values():
        if edge.is_empty():continue
        for k in [0,2]:
            if not ends.has(edge[k]):
                ends[edge[k]]=at.size()
                at.append(Vector3(edge[k+1].x,0.,edge[k+1].z))
                outward.append(Vector3.ZERO)
            outward[ends[edge[k]]]+=edge[4]
            edges.append(ends[edge[k]])
    if edges.is_empty():return []
    var n:=at.size()
    var points:=at.duplicate()
    var normals:=PackedVector3Array()
    var away:=PackedVector2Array()
    for i in n:
        # The mean of two sides leaves each at this cosine.
        var reach:=clampf(2./maxf(.01,outward[i].length()),1.,1.6)
        outward[i]=outward[i].normalized() if outward[i].length_squared()>1e-6 else Vector3.RIGHT
        normals.append(outward[i])
        away.append(Vector2.ZERO)
        points.append(at[i]+outward[i]*BAND*reach)
    normals.append_array(outward)
    for i in n:away.append(Vector2(BAND,0.))
    var faces:=PackedInt32Array()
    for i in range(0,edges.size(),2):
        var a:=edges[i]
        var b:=edges[i+1]
        faces.append_array([a,b,b+n,a,b+n,a+n])
    var out:=[]
    out.resize(Mesh.ARRAY_MAX)
    out[Mesh.ARRAY_VERTEX]=points
    out[Mesh.ARRAY_NORMAL]=normals
    out[Mesh.ARRAY_TEX_UV]=away
    out[Mesh.ARRAY_INDEX]=faces
    return out

func _place(key:Vector2i,hull:ArrayMesh)->void:
    var node:=MeshInstance3D.new()
    node.position=Vector3((key.x+.5)*PITCH,0.,(key.y+.5)*PITCH)
    node.mesh=hull
    node.set_surface_override_material(0,material)
    if hull.get_surface_count()>1:node.set_surface_override_material(1,surf)
    node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
    node.visibility_range_end=distance+10500.
    node.extra_cull_margin=460.
    add_child(node)
    count+=int(directory[key][1])
    loaded[key]=node

## The surf reads the same sea as the ground around it.
func wet(water:ShaderMaterial)->void:
    if total==0:return
    for key in ["has_waters","water_flow","water_mix","sea_state","shore_map","sea_map","ripple_axis",
            "sim_clock","patch","scales","latitude_factor"]:
        surf.set_shader_parameter(key,water.get_shader_parameter(key))

func sync(geo:RefCounted,air:Dictionary)->void:
    if total==0:return
    super.sync(geo,air)
    for key in ["night","extinction","haze"]:
        surf.set_shader_parameter(key,material.get_shader_parameter(key))
    surf.set_shader_parameter("meridians",material.get_shader_parameter("convergence"))
    surf.set_shader_parameter("phase",geo.phase(65536.))
    material.set_shader_parameter("origin_height",geo.alt)
    material.set_shader_parameter("phase",geo.phase(65536.))
