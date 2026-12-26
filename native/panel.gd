# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## Gauges are rigid needles rotating behind separate cover glass, plus one
## offscreen atlas for the two flight instruments and powered CRT surfaces.

const SCREENS = preload("res://screens.gd")
const REGIONS = {"primary":Vector4(0,0,1,2./3.),"powerplant":Vector4(0,2./3.,.5,1./3.),
    "alerts":Vector4(.5,2./3.,.5,118./1536.)}
var mig:=false
var sheet:SubViewport
var instrument:Control
var asset:Node3D
var needles:Array[Dictionary]=[]
var moving:Array[Dictionary]=[]
var backlit:Array[MeshInstance3D]=[]
var indicators:Array[MeshInstance3D]=[]
var clock:=-1.
var drawn:=-1.
var pointer_meshes:Array[ArrayMesh]=[]
var power:=false

func open(model:String) -> void:
    mig=model=="MiG-29A"
    sheet=SubViewport.new()
    sheet.size=Vector2i(1024,1536)
    sheet.disable_3d=true
    sheet.render_target_update_mode=SubViewport.UPDATE_DISABLED
    sheet.transparent_bg=false
    add_child(sheet)
    instrument=SCREENS.new()
    instrument.russian=mig
    instrument.size=Vector2(sheet.size)
    sheet.add_child(instrument)
    var pack:PackedScene=load("res://generated/"+model+".pit.scn")
    asset=pack.instantiate()
    add_child(asset)
    pointer_meshes=[_build_needle(false),_build_needle(true)]
    _scan(asset)

func _scan(node:Node3D) -> void:
    var tag:=str(node.get_meta("label",""))
    var mat:=str(node.get_meta("surface",""))
    if node is VisualInstance3D:
        node.layers=4
    if tag in ["throttle lever","stick pivot","rudder pedal","undercarriage lever","canopy arch"]:
        moving.append({"label":tag,"node":node,"base":node.transform})
    if mat in REGIONS and node is MeshInstance3D:
        var shader:ShaderMaterial=node.get_active_material(0)
        shader.set_shader_parameter("screen_tex",sheet.get_texture())
        shader.set_shader_parameter("screen_rect",REGIONS[mat])
    if mat in ["engraving","legend"] and node is MeshInstance3D:
        backlit.append(node)
    if mat=="green lights":
        indicators.append(node)
    for child in node.get_children():
        if child is Node3D:
            _scan(child)
    if node.has_meta("pointers"):
        for dial in node.get_meta("pointers"):
            _needle(node,dial,false)
            if dial.dual:
                _needle(node,dial,true)

func _build_needle(short:bool) -> ArrayMesh:
    var tool:=SurfaceTool.new()
    tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    var outline:=[Vector2(-.031,-.19),Vector2(-.042,.536),Vector2(-.022,.832),Vector2(0,.926),
        Vector2(.022,.832),Vector2(.042,.536),Vector2(.031,-.19)]
    var mat:=StandardMaterial3D.new()
    mat.albedo_color=Color("eba342") if short else Color("fff3dc")
    mat.metallic=.16
    mat.roughness=.43
    mat.emission_enabled=true
    mat.emission=mat.albedo_color
    mat.emission_energy_multiplier=.24
    mat.cull_mode=BaseMaterial3D.CULL_DISABLED
    tool.set_material(mat)
    for i in range(1,outline.size()-1):
        for j in [0,i,i+1]:
            tool.set_normal(Vector3.BACK)
            tool.add_vertex(Vector3(outline[j].x,outline[j].y,0))
    return tool.commit()

func _needle(parent:Node3D,d:Dictionary,minor:bool) -> void:
    var needle:=MeshInstance3D.new()
    parent.add_child(needle)
    needle.layers=4
    needle.name="Hand_"+d.key+("_short" if minor else "")
    needle.mesh=pointer_meshes[int(minor)]
    needle.position=Vector3(d.x,d.y,d.z+(.00033 if minor else 0.))
    needle.scale=Vector3(d.r*(1.38 if minor else 1.),d.r*(.68 if minor else 1.),1.)
    needle.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    needles.append({"node":needle,"dial":d,"minor":minor,"angle":0.})

func value(d:Dictionary,s:Dictionary,pose_:Dictionary,minor:bool) -> float:
    var key:String=d.key
    if not d.mech and not s.powered:
        return d.lo
    match key:
        "ias": return s.cas*(.036 if mig else .0194384)
        "alt": return 5.+s.altitude*(.01 if mig else .0328084)*(.1 if minor else 1.)
        "vsi": return s.climb*(.1 if mig else .19685)
        "aoa": return s.alpha
        "g": return s.nz
        "fuel": return s.fuel*(.01 if mig else .022046)
        "flaps": return pose_.surfaces[4]*(25. if mig else 40.)
        "volts": return s.volts
        "radalt": return s.agl*(.01 if mig else .00328084)
        "mach": return s.mach*10.
        "clock": return 30.+s.time/(1. if minor else 60.)
    var index:=mini(1 if key.ends_with("1") else 0,s.engines.size()-1)
    var engine:Dictionary=s.engines[index]
    if key.begins_with("rpm"):return engine.n2
    if key.begins_with("egt"):return engine.egt*.01
    if key.begins_with("oil"):return engine.oil
    if key.begins_with("hyd"):return s.pressure[index]*(210. if mig else 30.)
    if key.begins_with("flow"):return engine.flow*(.001 if mig else .0022046)
    return d.lo

func pose(s:Dictionary,p:Dictionary) -> void:
    var step:float=clampf(s.time-clock,0.,.25)
    var sync:bool=clock<0. or s.time<clock or s.time-clock>.32
    for hand in needles:
        var d:Dictionary=hand.dial
        var raw:float=(value(d,s,p,hand.minor)-d.lo)/(d.hi-d.lo)
        var f:=fposmod(raw,1.) if d.cyclic else clampf(raw,0.,1.)
        var angle:float=(.5-f)*deg_to_rad(d.sweep)
        var response:=7.9 if d.key=="vsi" else (18. if d.mech else 12.6)
        var ratio:=1.-exp(-response*step)
        if sync:
            hand.angle=angle
        elif d.cyclic:
            hand.angle=lerp_angle(hand.angle,angle,ratio)
        else:
            hand.angle=lerpf(hand.angle,angle,ratio)
        hand.node.rotation.z=hand.angle
    clock=s.time
    for part in moving:
        var base:Transform3D=part.base
        var node:Node3D=part.node
        match part.label:
            "stick pivot": node.rotation=Vector3(s.axes[1]*.266,0.,-s.axes[0]*.284)
            "throttle lever": node.rotation.x=.454-s.throttle*.93
            "rudder pedal":
                node.position.z=base.origin.z-.037*s.axes[2]*signf(base.origin.x)
                node.rotation.x=-.31*s.brake
            "undercarriage lever": node.rotation.x=(p.gear-1.)*1.06
            "canopy arch": node.rotation.x=.72*p.canopy
    if sync or power!=s.powered:
        power=s.powered
        for node in backlit:
            node.set_instance_shader_parameter("hot",Vector4(0,0,0,.36 if power else 0.))
    if sync or clock-drawn>=1./32.:
        for node in indicators:
            var color:=Vector4(0,0,0,0)
            if power and p.gear>.04:
                color=Vector4(.041,1.25,.29,0.) if p.gear>.986 else Vector4(1.43,.28,.032,0.)
            node.set_instance_shader_parameter("hot",color)
        instrument.s=s
        instrument.p=p
        instrument.queue_redraw()
        sheet.render_target_update_mode=SubViewport.UPDATE_ONCE
        drawn=clock
