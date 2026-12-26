# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Shared draw batches. Each instance retains size, variation and material class.
var transforms:Array[Transform3D]=[]
var parameters:Array[Color]=[]
var paints:Array[Color]=[]

func block(center:Vector3,dimensions:Vector3,color:Color,style:=5.,turn:=Basis.IDENTITY) -> void:
    transforms.append(Transform3D(turn.scaled_local(dimensions),center))
    parameters.append(Color(dimensions.x,dimensions.y,dimensions.z,style))
    paints.append(color)

func light(center:Vector3,diameter:float,color:Color,brightness:=1.,slope:=0.) -> void:
    transforms.append(Transform3D(Basis.IDENTITY,center))
    parameters.append(Color(diameter,1. if slope>0. else 0.,slope,brightness))
    paints.append(color)

func compile(parent:Node3D,name_:String,geometry:Mesh,material:Material,cast:=true) -> MultiMeshInstance3D:
    var data:=MultiMesh.new()
    data.transform_format=MultiMesh.TRANSFORM_3D
    data.use_colors=true
    data.use_custom_data=true
    data.mesh=geometry
    data.instance_count=transforms.size()
    for i in transforms.size():
        data.set_instance_transform(i,transforms[i])
        data.set_instance_color(i,paints[i])
        data.set_instance_custom_data(i,parameters[i])
    var batch:=MultiMeshInstance3D.new()
    batch.name=name_
    batch.multimesh=data
    batch.material_override=material
    batch.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    batch.extra_cull_margin=24.
    parent.add_child(batch)
    return batch
