# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## A section of the actual baked shell. Cut each triangle in the store frame
## once, at separation or replay seek. Never edit the shared PackedScene.

static func _clip(source:Mesh,pose:Transform3D,cut:float,fore:bool)->ArrayMesh:
    var result:=ArrayMesh.new()
    for surface in source.get_surface_count():
        var original:=source.surface_get_arrays(surface)
        var positions:PackedVector3Array=original[Mesh.ARRAY_VERTEX]
        var normals:PackedVector3Array=original[Mesh.ARRAY_NORMAL]
        var coords:PackedVector2Array=original[Mesh.ARRAY_TEX_UV]
        var colors:PackedColorArray=original[Mesh.ARRAY_COLOR]
        var indices:PackedInt32Array=original[Mesh.ARRAY_INDEX]
        var sign_:float=1. if fore else -1.
        var distances:=PackedFloat64Array()
        var map:=PackedInt32Array()
        var v:=PackedVector3Array()
        var n:=PackedVector3Array()
        var uv:=PackedVector2Array()
        var ink:=PackedColorArray()
        var out:=PackedInt32Array()
        for i in positions.size():
            var depth:float=sign_*((pose*positions[i]).z-cut)
            distances.append(depth)
            if depth>0.:
                map.append(-1)
                continue
            map.append(v.size())
            v.append(positions[i])
            n.append(normals[i])
            uv.append(coords[i])
            ink.append(colors[i])
        if v.is_empty():continue
        for i in range(0,indices.size(),3):
            var a:=indices[i]
            var b:=indices[i+1]
            var c:=indices[i+2]
            if map[a]<0 and map[b]<0 and map[c]<0:continue
            if map[a]>=0 and map[b]>=0 and map[c]>=0:
                out.append(map[a])
                out.append(map[b])
                out.append(map[c])
                continue
            var polygon:=PackedInt32Array()
            for k in 3:
                var left:=indices[i+k]
                var right:=indices[i+(k+1)%3]
                if map[left]>=0:polygon.append(map[left])
                if distances[left]*distances[right]>=0.:continue
                var t:=distances[left]/(distances[left]-distances[right])
                polygon.append(v.size())
                v.append(positions[left].lerp(positions[right],t))
                n.append(normals[left].lerp(normals[right],t).normalized())
                uv.append(coords[left].lerp(coords[right],t))
                ink.append(colors[left].lerp(colors[right],t))
            for k in range(2,polygon.size()):
                out.append(polygon[0])
                out.append(polygon[k-1])
                out.append(polygon[k])
        if out.is_empty():continue
        var arrays:=[]
        arrays.resize(Mesh.ARRAY_MAX)
        arrays[Mesh.ARRAY_VERTEX]=v
        arrays[Mesh.ARRAY_NORMAL]=n
        arrays[Mesh.ARRAY_TEX_UV]=uv
        arrays[Mesh.ARRAY_COLOR]=ink
        arrays[Mesh.ARRAY_INDEX]=out
        result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
        result.surface_set_material(result.get_surface_count()-1,source.surface_get_material(surface))
    return result

static func _section(source:Mesh,pose:Transform3D,cut:float,fore:bool,device:RefCounted)->ArrayMesh:
    if device==null:return _clip(source,pose,cut,fore)
    var result:=ArrayMesh.new()
    for surface in source.get_surface_count():
        var original:=source.surface_get_arrays(surface)
        var raw:=[original[Mesh.ARRAY_VERTEX],original[Mesh.ARRAY_NORMAL],original[Mesh.ARRAY_TEX_UV],
            original[Mesh.ARRAY_COLOR],original[Mesh.ARRAY_INDEX]]
        var section:Array=device.trim(raw,pose,cut,fore)
        if section.is_empty():continue
        var arrays:=[]
        arrays.resize(Mesh.ARRAY_MAX)
        arrays[Mesh.ARRAY_VERTEX]=section[0]
        arrays[Mesh.ARRAY_NORMAL]=section[1]
        arrays[Mesh.ARRAY_TEX_UV]=section[2]
        arrays[Mesh.ARRAY_COLOR]=section[3]
        arrays[Mesh.ARRAY_INDEX]=section[4]
        result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
        result.surface_set_material(result.get_surface_count()-1,source.surface_get_material(surface))
    return result

static var wall_material:StandardMaterial3D

# Use only complete rings cut out of the original triangles. A missing
# sector means an open profile; it must not turn into a solid disc.
static func _rim(item:Node3D,shape:PackedFloat32Array,cut:float,fore:bool,span:float)->void:
    if shape.size()<3 or shape.has(0.):return
    var front:=Vector3.BACK if fore else Vector3.FORWARD
    var points:=PackedVector3Array()
    var normals:=PackedVector3Array()
    var colours:=PackedColorArray()
    var indices:=PackedInt32Array()
    var n:=shape.size()
    for k in n:
        var ray:=Vector2.from_angle(TAU*float(k)/n)
        var radial:=Vector3(ray.x,ray.y,0.)
        var r:=shape[k]
        var depth:=minf(span*.25,r*.42)
        var centre:=Vector3(0.,0.,cut)
        var s:=int(points.size())
        var j:=(s+4)%(n*4)
        points.append(centre+radial*r)
        points.append(centre+radial*r*.906)
        points.append(centre+radial*r*.887-front*(depth*.093))
        points.append(centre+radial*r*.854-front*depth)
        normals.append(front)
        normals.append(front)
        normals.append(-radial)
        normals.append(-radial)
        colours.append(Color("727d86"))
        colours.append(Color("c3c7c6"))
        colours.append(Color("495464"))
        colours.append(Color("20262d"))
        for row in 3:
            var a:=s+row
            var b:=j+row
            indices.append_array(PackedInt32Array([a,b,a+1,a+1,b,b+1]))
    var arrays:=[]
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX]=points
    arrays[Mesh.ARRAY_NORMAL]=normals
    arrays[Mesh.ARRAY_COLOR]=colours
    arrays[Mesh.ARRAY_INDEX]=indices
    var mesh:=ArrayMesh.new()
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
    if wall_material==null:
        wall_material=StandardMaterial3D.new()
        wall_material.vertex_color_use_as_albedo=true
        wall_material.cull_mode=BaseMaterial3D.CULL_DISABLED
        wall_material.metallic=.61
        wall_material.roughness=.55
    mesh.surface_set_material(0,wall_material)
    var ring:=MeshInstance3D.new()
    ring.mesh=mesh
    ring.name="TornRim"
    ring.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    item.add_child(ring)

static func trim(item:Node3D,bounds:Array,offset:float)->void:
    if bounds.size()!=2 or bounds[0]>=bounds[1]:return
    # The centre of the forward section always lies forward of the datum.
    var fore:=offset<0.
    var cut:=float(bounds[1 if fore else 0])
    var device:RefCounted=ClassDB.instantiate("FlightStoreSection") if ClassDB.class_exists("FlightStoreSection") else null
    var shells:Array=[]
    for shell:MeshInstance3D in item.get_meta("shells",[]):
        var pose:=shell.transform
        var parent:=shell.get_parent()
        while parent!=item:
            pose=parent.transform*pose
            parent=parent.get_parent()
        var clipped:=_section(shell.mesh,pose,cut,fore,device)
        if clipped.get_surface_count()>0:
            shell.mesh=clipped
            shells.append(shell)
        else:
            shell.hide()
    if device!=null:_rim(item,device.contour(),cut,fore,float(bounds[1])-float(bounds[0]))
    item.set_meta("shells",shells)
    item.set_meta("store_slice",true)
