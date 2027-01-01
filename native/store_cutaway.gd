# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## Colour-coded exhibit geometry. All distances are fractions of the
## painted object's bounds. Dimensions are illustrative and nonoperational.
const LAB=preload("res://detector_lab.gd")
var optics:StandardMaterial3D
var cell:StandardMaterial3D
var dial:Node3D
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
    ink=Color(LAB.MODELS[id][1])
    optics=_finish(LAB.MODELS[id][1])
    cell=_finish("f4bb55")
    var board:=_finish("b39afb")
    var radius:=.017 if id in [6,7,15,16,26,30,35,37,38,39,42] else .014
    # Outer attachment bands, a lens or receiver exhibit and a rotating
    # indicator in the aperture colour used by the instrument graph.
    _barrel(.188,.112,radius*.91,case_)
    _barrel(.114,.042,radius*.84,optics,.57)
    for z in [.14,.187,.219,.251]:_barrel(z,.007,radius,rim)
    if LAB.MODELS[id][2]==6:
        # Imaging exhibit. Fixed detector array in place of a wheel.
        for x in range(-2,3):
            for y in range(-2,3):
                var chip:=BoxMesh.new()
                chip.size=Vector3(.0035,.0035,.001)*length_m
                var pixel:=_shape(self,chip,optics,.14)
                pixel.position+=Vector3(x,y,0.)*.004*length_m
    elif not LAB.radio_type(id):
        dial=Node3D.new()
        add_child(dial)
        for i in 4:_board(dial,.164,TAU*i/4.,radius*.94,.023,.009,optics)
    else:
        for i in 7:_barrel(.15+i*.009,.004,radius*.97,optics)
    _barrel(.327,.133,radius*.41,case_)
    for i in 5:
        var rotation_:=TAU*i/5.
        _board(self,.326,rotation_,radius*.67,.124,.013,board)
        for j in 4:_board(self,.284+.028*j,rotation_,radius*.81,.012,.006,case_)
    for j in 5:
        _barrel(.415+.027*j,.022,radius*.83,cell)
        _barrel(.428+.027*j,.003,radius*.88,case_)
    _barrel(.711,.31,radius*.94,_finish("748ba2"))
    for z in [.552,.61,.764,.847,.884]:_barrel(z,.008,radius*1.035,rim)
    for i in 4:_board(self,.709,i*PI*.5,radius*.93,.274,.006,case_)
    _barrel(.898,.078,radius*1.09,case_,.7)
    _barrel(.934,.008,radius*1.14,rim)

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
    if dial!=null:dial.rotation.z=lab.phase
    optics.emission_energy_multiplier=.09+lab.signal_level*.92
    optics.albedo_color=ink if lab.running() else ink.darkened(.62)
    cell.emission_energy_multiplier=.06+.38*(lab.energy/240.)
