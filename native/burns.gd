# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
const FIRE=preload("res://shaders/pool.gdshader")
var shared:=ShaderMaterial.new()
var active:Dictionary={}
var terrain:ShaderMaterial
var limit:=4
var marked:=false

func setup(volume:Texture3D,surface:ShaderMaterial,quality:int)->void:
    shared.shader=FIRE
    shared.render_priority=-31
    shared.set_shader_parameter("eddies",volume)
    shared.set_shader_parameter("resolution",12 if quality==0 else 21 if quality==1 else 29)
    terrain=surface
    limit=2 if quality==0 else 5

func _add_source()->MeshInstance3D:
    var mesh:=MeshInstance3D.new()
    var hull:=BoxMesh.new()
    hull.size=Vector3(3.25,4.5,2.5)
    var arrays:=hull.get_mesh_arrays()
    var points:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
    for k in points.size():points[k]+=Vector3(.375,1.75,0.)
    arrays[Mesh.ARRAY_VERTEX]=points
    var volume:=ArrayMesh.new()
    volume.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
    mesh.mesh=volume
    mesh.material_override=shared
    mesh.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(mesh)
    return mesh

static func tilt(wind:Vector3,span:float,strength:float)->Vector2:
    var breeze:=Vector2(wind.x,wind.z)
    var updraft:=sqrt(9.80665*maxf(.01,span)*(.5+strength))
    return breeze/sqrt(breeze.length_squared()+updraft*updraft)

func sync(packet:Dictionary,geo:RefCounted)->void:
    var groups:Array=packet.get("wreckage",[])
    var sites:PackedFloat64Array=packet.get("burnSites",PackedFloat64Array())
    if not marked and groups.is_empty() and sites.is_empty():return
    var wind:Array=packet.get("state",{}).get("wind",[0.,0.,0.])
    var breeze:=Vector3(wind[1],wind[2],-wind[0])
    var marks:=[]
    for i in range(0,sites.size()-9,10):
        var point:Vector3=geo.delta(sites[i+1],sites[i+2],sites[i+3])+Vector3(sites[i+4],sites[i+5],sites[i+6])
        if point.length_squared()>7500.*7500.:continue
        var radius:=sites[i+7]
        var strength:=sites[i+8]
        marks.append([int(sites[i]),point,radius,strength,sites[i+9],radius*strength])
    for group in groups:
        if group.get("rangeOnly",false):continue
        var pos:Vector3=geo.local(group.at)
        for m in group.get("marks",[]):
            var point:=pos+Vector3(m[1],m[2],m[3])
            if point.length_squared()>7500.*7500.:continue
            var key:=int(group.id)*64+int(m[0])
            var factor:=float(m[4])*float(m[5])
            marks.append([key,point,float(m[4]),float(m[5]),float(group.age),factor])
    marks.sort_custom(func(a,b):return a[5]+a[2]*.21>b[5]+b[2]*.21)
    var areas:=PackedVector4Array()
    areas.resize(12)
    var seen:={}
    for j in mini(marks.size(),12):
        var mark:Array=marks[j]
        var key:int=mark[0]
        var pos:Vector3=mark[1]
        var radius:float=mark[2]
        var strength:float=mark[3]
        areas[j]=Vector4(pos.x,pos.z,radius,strength)
        if seen.size()>=limit or strength<.054:continue
        seen[key]=true
        if not active.has(key):active[key]=_add_source()
        var item:MeshInstance3D=active[key]
        var span:=radius*(.72+strength*.52)
        var lean:=tilt(breeze,span,strength)
        var shear:=Basis(Vector3.RIGHT,Vector3(lean.x,1.,lean.y),Vector3.BACK)
        item.transform=Transform3D(shear.scaled(Vector3.ONE*span),pos)
        item.set_instance_shader_parameter("tilt",lean)
        item.set_instance_shader_parameter("fire",Vector4(mark[4],span,strength,float(key%31)*.137))
    for key in active.keys():
        if not seen.has(key):
            active[key].queue_free()
            active.erase(key)
    marked=not marks.is_empty()
    terrain.set_shader_parameter("burn_count",mini(12,marks.size()))
    terrain.set_shader_parameter("burns",areas)
