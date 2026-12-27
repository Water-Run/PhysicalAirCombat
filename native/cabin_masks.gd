# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## One set of instanced masks per pressure cabin. The ceiling fixtures
## come from the aircraft model. Never infer rows from the aircraft ID.
var fixtures:Array=[]
var hoses:MultiMesh
var cups:MultiMesh
var rims:MultiMesh
var bags:MultiMesh
var deployed:=0

func _batch(shape:PrimitiveMesh,capacity:int,paint:Color)->MultiMesh:
    var material:=StandardMaterial3D.new()
    material.albedo_color=paint
    material.roughness=.57
    shape.material=material
    var field:=MultiMesh.new()
    field.transform_format=MultiMesh.TRANSFORM_3D
    field.mesh=shape
    field.instance_count=capacity
    field.visible_instance_count=0
    var instance:=MultiMeshInstance3D.new()
    instance.multimesh=field
    instance.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(instance)
    return field

func _tube(a:float,b:float,h:float)->CylinderMesh:
    var shape:=CylinderMesh.new()
    shape.top_radius=a
    shape.bottom_radius=b
    shape.height=h
    shape.rings=1
    shape.radial_segments=12
    return shape

func setup(anchors:Array)->void:
    var capacity:=0
    for node in anchors:
        var count:=int(node.get_meta("slot",3))
        capacity+=count
        var relative:=Transform3D.IDENTITY
        var element:Node3D=node
        while element!=get_parent():
            relative=element.transform*relative
            element=element.get_parent()
        fixtures.append([relative.origin,int(node.get_meta("part",0)),count])
    hoses=_batch(_tube(.004,.004,1.),capacity,Color("efe6d8"))
    cups=_batch(_tube(.021,.062,.082),capacity,Color("ffbd25"))
    rims=_batch(_tube(.063,.064,.013),capacity,Color("e17c0c"))
    var shape:=SphereMesh.new()
    shape.radius=.033
    shape.height=.142
    shape.radial_segments=10
    shape.rings=5
    bags=_batch(shape,capacity,Color("e6e9e9"))

func _attached(point:Vector3,id:int,data:PackedFloat32Array)->bool:
    if data.size()!=16384:return true
    var start:=id*256
    var origin:=Vector3(data[start],data[start+1],data[start+2])
    var h:=Vector3(data[start+4],data[start+5],data[start+6])
    if h.x<=0. or h.y<=0. or h.z<=0.:return false
    var uvw:Vector3=((point-origin)/h*.5+Vector3.ONE*.5).clamp(Vector3.ZERO,Vector3.ONE*.99999)
    var axis:=int(data[start+3])
    var at:=start+4*(52+int(uvw[axis]*12.))+int(uvw[(axis+1)%3]*4.)
    return ((int(data[at])>>(int(uvw[(axis+2)%3]*4.)*4))&15)!=15

func update(packet:Dictionary,data:PackedFloat32Array,broken:Dictionary)->void:
    var value:Array=packet.get("maskDrop",[0.,0.,0.])
    var drop:=Vector3(value[0],value[1],value[2])
    visible=packet.get("oxygenMasks",false) and drop.length_squared()>.004
    deployed=0
    if visible:
        for row in fixtures:
            var base:Vector3=row[0]
            if broken.has(row[1]) or not _attached(base,row[1],data):continue
            for j in row[2]:
                var span:=float(j)-.5*float(row[2]-1)
                var top:=base+Vector3(.074*span,0.,0.)
                var cord:=drop+Vector3(.14*span,0.,-.06)*drop.length()
                var low:=top+cord
                var upright:=Basis(Quaternion(Vector3.UP,-cord.normalized()))
                var rod:=upright.scaled_local(Vector3(1.,cord.length(),1.))
                hoses.set_instance_transform(deployed,Transform3D(rod,top+cord*.5))
                bags.set_instance_transform(deployed,Transform3D(upright,low+upright.y*.074))
                cups.set_instance_transform(deployed,Transform3D(upright,low-upright.y*.041))
                rims.set_instance_transform(deployed,Transform3D(upright,low-upright.y*.082))
                deployed+=1
    for field in [hoses,bags,cups,rims]:field.visible_instance_count=deployed
