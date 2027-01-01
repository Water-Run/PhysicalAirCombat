# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## Colour-coded exhibit geometry. All distances are fractions of the
## painted object's bounds. Dimensions are illustrative and nonoperational.
const LAB=preload("res://detector_lab.gd")
var optics:StandardMaterial3D
var cell:StandardMaterial3D
var receiver:Node3D
var units:Array=[]
var unit_meshes:Array=[]
var last_loss:Array=[]
var selected_unit:=-1
var barrel_radius:=0.
var charge:MeshInstance3D
var nozzle:StandardMaterial3D
var focused:=false
var ink:=Color.WHITE
var length_m:=1.
var start:=0.
var cached:Dictionary={}
var fuel_coat:ShaderMaterial
var pipe:StandardMaterial3D
var drain_marker:StandardMaterial3D
var fuel_fill:=-1.
var fuel_level:=-1.
var transferring:=false
var leaking:=false

func _finish(html:String)->StandardMaterial3D:
    if not cached.has(html):
        var mat:=StandardMaterial3D.new()
        mat.albedo_color=Color(html)
        mat.metallic=.46
        mat.roughness=.35
        mat.emission_enabled=true
        mat.emission=Color(html)
        mat.emission_energy_multiplier=.19
        cached[html]=mat
    return cached[html]

func _shape(parent:Node3D,resource:PrimitiveMesh,mat:StandardMaterial3D,z:float)->MeshInstance3D:
    var part:=MeshInstance3D.new()
    resource.material=mat
    part.mesh=resource
    part.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    parent.add_child(part)
    if selected_unit>=0:unit_meshes[selected_unit].append(part)
    part.position.z=start+length_m*z
    return part

func _barrel(at:float,span:float,radius:float,mat:StandardMaterial3D,flare:=1.)->MeshInstance3D:
    var piece:=CylinderMesh.new()
    piece.radial_segments=32
    piece.rings=1
    piece.height=span*length_m
    piece.top_radius=radius*length_m
    piece.bottom_radius=piece.top_radius*flare
    var tube:=_shape(self,piece,mat,at)
    tube.rotation.x=PI*.5
    return tube

func _board(parent:Node3D,z:float,theta:float,radius:float,length_:float,width:float,paint:StandardMaterial3D)->void:
    var box:=BoxMesh.new()
    box.size=Vector3(.003,width,length_)*length_m
    var row:=_shape(parent,box,paint,z)
    row.rotation.z=theta
    row.position+=Vector3(cos(theta),sin(theta),0.)*length_m*radius

func build(id:int,extent:Array)->void:
    name="FunctionalGroups"
    length_m=extent[1][2]-extent[0][2]
    start=extent[0][2]
    var rim:=_finish("a6b8c9")
    var case_:=_finish("41566b")
    if id in preload("res://designations.gd").TANK_TYPES:
        _tank(extent,case_,rim)
        return
    # Suppress all detector parts in the two inert exhibits.
    if not LAB.MODELS.has(id):
        _barrel(.5,.795,.011,case_)
        for i in 9:_barrel(.16+.085*i,.012,.02,rim if i%2 else _finish("62ccb3"))
        for i in 5:_board(self,.5,TAU*i/5.,.017,.732,.004,rim)
        return
    var layout:=LAB.profile(id)
    if layout.is_empty():return
    ink=Color(LAB.MODELS[id][1])
    optics=_finish(LAB.MODELS[id][1])
    cell=_finish("f4bb55")
    var board:=_finish("b39afb")
    # The same five cylinders bound the mechanical test and this view.
    # Group sizes are a teaching fit to the dry exterior.
    units=layout.units
    barrel_radius=float(layout.radius)/length_m
    for i in units.size():unit_meshes.append([])
    var r:=_radius(0)
    selected_unit=0
    receiver=preload("res://receiver_head.gd").new()
    receiver.build(layout,ink)
    add_child(receiver)
    receiver.position.z=start+length_m*_at(0,.2)
    receiver.scale=Vector3.ONE*length_m*r/1.18
    _barrel(_at(0,.62),_length(0)*.72,r*.89,case_)
    for j in 4:_barrel(_at(0,.31+.21*j),.006,r,rim)
    selected_unit=1
    r=_radius(1)
    _barrel(_at(1,.5),_length(1)*.95,r*.43,case_)
    for i in 5:
        var rotation_:=TAU*i/5.
        _board(self,_at(1,.5),rotation_,r*.64,_length(1)*.93,r*.78,board)
        for j in 4:_board(self,_at(1,.16+.22*j),rotation_,r*.85,.012,r*.43,case_)
    selected_unit=2
    r=_radius(2)
    for j in 5:
        _barrel(_at(2,.1+.2*j),_length(2)*.17,r*.95,cell)
        _barrel(_at(2,.19+.2*j),_length(2)*.02,r,case_)
    selected_unit=3
    r=_radius(3)
    var orange:=_finish("dc8058")
    _barrel(_at(3,.5),_length(3)*.95,r*.87,case_)
    for j in 12:
        _board(self,_at(3,.5),TAU*j/12.,r*.87,_length(3)*.84,r*.36,orange)
    for u in [.04,.96]:_barrel(_at(3,u),_length(3)*.08,r,rim)
    selected_unit=4
    r=_radius(4)
    charge=_barrel(_at(4,.4),_length(4)*.79,r*.85,_finish("729bd5"))
    for z in [.01,.18,.58,.79,.89]:_barrel(_at(4,z),.006,r,rim)
    for i in 4:_board(self,_at(4,.4),i*PI*.5,r*.9,_length(4)*.78,.006,case_)
    nozzle=_finish("758294")
    _barrel(_at(4,.9),_length(4)*.18,r,nozzle,.7)
    _barrel(_at(4,.99),.006,r,rim)
    selected_unit=-1
    for mesh in receiver.find_children("*","MeshInstance3D",true,false):unit_meshes[0].append(mesh)

func _at(index:int,u:float)->float:
    return lerpf(float(units[index][0]),float(units[index][1]),u)

func _radius(index:int)->float:
    return barrel_radius*float(units[index][2])

func _length(index:int)->float:
    return float(units[index][1])-float(units[index][0])

func drive(remaining:float,power:float,wall_c:float)->void:
    if charge==null:return
    # An equivalent solid of constant length. Cross-sectional area,
    # hence occupied volume, follows the remaining inventory.
    var width:=sqrt(clampf(remaining,0.,1.))
    charge.visible=width>0. and not focused
    if charge.visible:charge.scale=Vector3(width,1.,width)
    var warm:=clampf((wall_c-35.)/450.,0.,1.)
    nozzle.emission=Color("692b22").lerp(Color("ff9852"),warm)
    nozzle.emission_energy_multiplier=.08+.94*warm+1.84*clampf(power,0.,1.)

func condition(loss:Array)->void:
    if unit_meshes.is_empty() or last_loss==loss:return
    last_loss=loss.duplicate()
    for k in unit_meshes.size():
        var strain:=clampf(float(loss[k]),0.,1.) if k<loss.size() else 0.
        for item:MeshInstance3D in unit_meshes[k]:
            if not item.has_meta("initial_override"):item.set_meta("initial_override",[item.material_override])
            if strain<=.0001:item.material_override=item.get_meta("initial_override")[0]
            elif strain>=1.:item.material_override=_finish("7d272a")
            else:item.material_override=_finish("ce7551")

func snapshot(entry:Dictionary)->void:
    if receiver==null or not visible:return
    var meter:Dictionary=entry.get("detector",{})
    receiver.show_frame(meter)
    var amount:=clampf(float(meter.get("charge",entry.get("battery",1.))),0.,1.)
    cell.emission_energy_multiplier=.06+.38*amount
    drive(entry.get("remaining",1.),entry.get("power",0.),entry.get("motorC",15.))
    condition(entry.get("unitLoss",[]))

func _tank(extent:Array,shell:StandardMaterial3D,metal:StandardMaterial3D)->void:
    var radius:=clampf(.32*(extent[1][0]-extent[0][0])/length_m,.033,.066)
    pipe=_finish("c69e62")
    drain_marker=_finish("9aafc3")
    fuel_coat=ShaderMaterial.new()
    fuel_coat.shader=preload("res://shaders/tank_section.gdshader")
    fuel_coat.set_shader_parameter("radius_m",radius*length_m)
    _barrel(.5,.56,radius,shell).material_override=fuel_coat
    _barrel(.164,.112,radius,shell,.4)
    _barrel(.836,.112,radius*.4,shell,2.5)
    for i in 5:_barrel(.225+.137*i,.009,radius*1.035,metal)
    _board(self,.49,PI*.5,radius*1.055,.61,.011,pipe)
    for u in [.37,.62]:
        var lug:=BoxMesh.new()
        lug.size=Vector3(.025,.034,.044)*length_m
        var hook:=_shape(self,lug,metal,u)
        hook.position.y=radius*length_m
    var drain:=CylinderMesh.new()
    drain.top_radius=.009*length_m
    drain.bottom_radius=drain.top_radius
    drain.height=.017*length_m
    _shape(self,drain,drain_marker,.53).position.y=-radius*length_m
    set_fuel_fraction(.5,0.,0.)

# Invert the area of the wetted circular segment. A quarter of the volume
# is not a quarter of the tank height. This gauge is fixed to tank axes
# and does not predict a moving free surface in a manoeuvre.
static func level_for_fraction(fraction:float)->float:
    if fraction<=0.:return -1.
    if fraction>=1.:return 1.
    if fraction==.5:return 0.
    var lo:=-1.
    var hi:=1.
    for i in 18:
        var h:=(lo+hi)*.5
        if acos(-h)+h*sqrt(1.-h*h)<fraction*PI:lo=h
        else:hi=h
    return (lo+hi)*.5

func set_fuel_fraction(fill:float,transfer_kg_s:float,leak_kg_s:float)->void:
    if fuel_coat==null or not is_finite(fill):return
    var fraction:=clampf(fill,0.,1.)
    if fraction!=fuel_fill:
        fuel_fill=fraction
        fuel_level=level_for_fraction(fraction)
        fuel_coat.set_shader_parameter("surface",fuel_level)
    var flow:=transfer_kg_s>0.
    if transferring!=flow:
        transferring=flow
        pipe.emission=Color("34deaf") if flow else Color("c69e62")
        pipe.emission_energy_multiplier=1.8 if flow else .19
    var loss:=leak_kg_s>0.
    if leaking!=loss:
        leaking=loss
        drain_marker.emission=Color("f96534") if loss else Color("9aafc3")
        drain_marker.emission_energy_multiplier=2.6 if loss else .19

func display(lab:LAB)->void:
    if optics==null or not visible:return
    if receiver!=null:receiver.show_sample(lab)
    optics.emission_energy_multiplier=.09+lab.signal_level*.92
    optics.albedo_color=ink if lab.running() else ink.darkened(.62)
    cell.emission_energy_multiplier=.06+.38*(lab.energy/lab.battery)

func focus_receiver(value:bool)->void:
    focused=value
    for part in get_children():part.visible=not focused or part==receiver
