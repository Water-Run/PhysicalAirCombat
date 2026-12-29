# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## Persistent, camera-centred instance grids. Each cell chooses its position
## in a geographic plane, so changing the floating origin cannot move a tree.
const LEAVES=preload("res://shaders/woodland.gdshader")
var surfaces:Array[ShaderMaterial]=[]
var stands:Array[MultiMeshInstance3D]=[]
var limits:=PackedFloat32Array()
var previous_map:Texture2D
var road_map:Texture2D

func _form(builder:SurfaceTool,profile:Array,sides:int,wood:bool,centre:Vector2,lean:float)->void:
    # Independent flat rings give the trunks and crowns different normals.
    var vertices:Array[Vector3]=[]
    var normals:Array[Vector3]=[]
    for k in profile.size():
        var sample:Vector2=profile[k]
        for i in sides:
            var a:float=TAU*i/sides+.19*k
            var lobe:=1. if wood else .92+.15*sin(3.*a+.71*k)+.094*cos(2.*a-1.1*k)
            var x:=cos(a)*sample.x*lobe+centre.x+lean*sample.y
            var z:=sin(a)*sample.x*lobe+centre.y
            var y:=sample.y+(.0 if wood else .17*sample.x*sin(a*4.+k*.418))
            vertices.append(Vector3(x,y,z))
            normals.append(Vector3(cos(a),0. if wood else (float(k)/float(profile.size()-1)-.43)*2.56,sin(a)).normalized())
    for k in range(1,profile.size()):
        for i in sides:
            var a:=(k-1)*sides+i
            var b:=(k-1)*sides+(i+1)%sides
            for slot in [a,b,a+sides,b,b+sides,a+sides]:
                builder.set_normal(normals[slot])
                builder.set_uv(Vector2(1. if wood else 0.,vertices[slot].y))
                builder.add_vertex(vertices[slot])

func _tree(nearby:bool)->ArrayMesh:
    var builder:=SurfaceTool.new()
    builder.begin(Mesh.PRIMITIVE_TRIANGLES)
    if nearby:
        _form(builder,[Vector2(.022,-.182),Vector2(.009,.57)],5,true,Vector2.ZERO,.029)
        _form(builder,[Vector2(.07,.26),Vector2(.314,.41),Vector2(.361,.618),
            Vector2(.205,.902),Vector2(.005,1.)],7,false,Vector2.ZERO,.031)
        _form(builder,[Vector2(.021,.31),Vector2(.219,.52),Vector2(.128,.713),Vector2(.002,.784)],
            5,false,Vector2(-.163,.135),.003)
        _form(builder,[Vector2(.039,.376),Vector2(.181,.54),Vector2(.128,.81),Vector2(.003,.87)],
            5,false,Vector2(.183,-.119),-.017)
    else:
        _form(builder,[Vector2(.029,-.165),Vector2(.017,.533)],3,true,Vector2.ZERO,.013)
        _form(builder,[Vector2(.05,.21),Vector2(.421,.51),Vector2(.331,.742),Vector2(.012,1.)],
            5,false,Vector2.ZERO,.056)
        _form(builder,[Vector2(.061,.24),Vector2(.199,.44),Vector2(.008,.72)],
            4,false,Vector2(-.219,.10),.013)
    builder.index()
    return builder.commit()

func setup(low:bool)->void:
    name="Woodland"
    for layer in 2:
        var close:=layer==0
        # Exactly one of four children survives in the coarse lattice.
        # Keep the number of submitted vertices bounded at both qualities.
        var dim:=80 if close else 124
        var spacing:=8.25 if close else 16.5
        if low:
            dim=58 if close else 80
            spacing*=1.36
        var multimesh:=MultiMesh.new()
        multimesh.transform_format=MultiMesh.TRANSFORM_3D
        multimesh.mesh=_tree(close)
        multimesh.instance_count=dim*dim
        var ids:=PackedFloat32Array()
        ids.resize(dim*dim*12)
        for idx in dim*dim:
            ids[12*idx]=1.
            ids[12*idx+5]=1.
            ids[12*idx+10]=1.
        multimesh.buffer=ids
        var patch:=MultiMeshInstance3D.new()
        patch.name="Grove" if close else "Canopy"
        patch.multimesh=multimesh
        patch.custom_aabb=AABB(Vector3(-3800.,-5200.,-3800.),Vector3(7600.,10400.,7600.))
        patch.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON if close and not low else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        var mat:=ShaderMaterial.new()
        mat.shader=LEAVES
        mat.set_shader_parameter("cells",dim)
        mat.set_shader_parameter("spacing",spacing)
        mat.set_shader_parameter("nearby",close)
        var limit:=(dim*.5-2.)*spacing
        mat.set_shader_parameter("limit",limit)
        mat.set_shader_parameter("seam",limit if close else limits[0])
        limits.append(limit)
        patch.material_override=mat
        surfaces.append(mat)
        stands.append(patch)
        add_child(patch)

func sync(terrain:Node,geo:RefCounted)->void:
    var base:ShaderMaterial=terrain.ground_material
    var changed:bool=previous_map!=terrain.landcover
    var streets:Texture2D=base.get_shader_parameter("local_streets")
    var moved:=road_map!=streets
    if changed:previous_map=terrain.landcover
    if moved:road_map=streets
    var eye:=terrain.get_viewport().get_camera_3d() as Camera3D
    var height:float=geo.alt+(eye.global_position.y if eye!=null else 0.)
    var local_ground:float=terrain.provider.elevation(geo.lat,geo.lon)
    for i in surfaces.size():
        var mat:ShaderMaterial=surfaces[i]
        if changed:
            for key in ["detailed","landcover","rivers","water_map","grain","satellite","streets","city_origin"]:
                mat.set_shader_parameter(key,base.get_shader_parameter(key))
        if changed or moved:
            mat.set_shader_parameter("local_streets",streets)
            mat.set_shader_parameter("littoral",base.get_shader_parameter("littoral"))
            mat.set_shader_parameter("tree_clearance",terrain.tree_clearance)
            mat.set_shader_parameter("grounds",base.get_shader_parameter("grounds"))
            mat.set_shader_parameter("has_grounds",base.get_shader_parameter("has_grounds"))
        for key in ["street_map","patch","haze","extinction","origin_height","scales","latitude_factor",
                    "runway_origin","runway_dims","runway_axis","sim_clock","breeze","night","sunlight"]:
            mat.set_shader_parameter(key,base.get_shader_parameter(key))
        mat.set_shader_parameter("grid_origin",Vector2(geo.world_x,geo.world_z))
        # Avoid submitting whole stands while well above the highest
        # terrain. The shader fades the crowns into ground cover first.
        stands[i].visible=previous_map!=null and height<local_ground+2.5*limits[i]+256.
