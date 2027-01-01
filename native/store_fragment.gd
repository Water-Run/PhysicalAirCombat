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

static func trim(item:Node3D,bounds:Array,offset:float)->void:
    if bounds.size()!=2 or bounds[0]>=bounds[1]:return
    # The centre of the forward section always lies forward of the datum.
    var fore:=offset<0.
    var cut:=float(bounds[1 if fore else 0])
    var shells:Array=[]
    for shell:MeshInstance3D in item.get_meta("shells",[]):
        var pose:=shell.transform
        var parent:=shell.get_parent()
        while parent!=item:
            pose=parent.transform*pose
            parent=parent.get_parent()
        var clipped:=_clip(shell.mesh,pose,cut,fore)
        if clipped.get_surface_count()>0:
            shell.mesh=clipped
            shells.append(shell)
        else:
            shell.hide()
    item.set_meta("shells",shells)
    item.set_meta("store_slice",true)
