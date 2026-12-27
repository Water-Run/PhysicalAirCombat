# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## Render only the sampled rainfall and the actual discharge polylines.
## No local random clock: rewinding to a tick restores the same pattern.
const GEO=preload("res://geo.gd")
const CAMERA=preload("res://camera.gd")
var rain:=MeshInstance3D.new()
var glass:=ShaderMaterial.new()
var bolts:=MeshInstance3D.new()
var strokes:=ImmediateMesh.new()
var ionized:=StandardMaterial3D.new()
var flash:=OmniLight3D.new()

func _ready()->void:
    rain.mesh=QuadMesh.new()
    rain.ignore_occlusion_culling=true
    rain.extra_cull_margin=16384.
    rain.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    glass.shader=preload("res://shaders/precipitation.gdshader")
    glass.render_priority=89
    rain.material_override=glass
    rain.hide()
    add_child(rain)
    ionized.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
    ionized.vertex_color_use_as_albedo=true
    ionized.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
    ionized.cull_mode=BaseMaterial3D.CULL_DISABLED
    ionized.render_priority=-80
    bolts.mesh=strokes
    bolts.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    bolts.hide()
    add_child(bolts)
    flash.light_color=Color("c2d3ff")
    flash.omni_range=6200.
    flash.shadow_enabled=false
    flash.hide()
    add_child(flash)

func update_weather(frame:Dictionary,geo:GEO,eye:CAMERA,day:float)->void:
    var clock_s:=float(frame.tick)/maxf(1.,float(frame.get("hz",120.)))
    var sample:Dictionary=frame.state.get("atmosphere",{})
    var amount:=float(sample.get("rain",0.))
    rain.visible=amount>.045
    if rain.visible:
        var wind:Array=frame.state.wind
        var v:=Vector3(wind[1],wind[2]-7.,-wind[0])-eye.receiver_velocity
        rain.global_position=eye.global_position
        glass.set_shader_parameter("flow",eye.global_basis.transposed()*v)
        glass.set_shader_parameter("intensity",1.-exp(-.096*amount))
        glass.set_shader_parameter("canopy",eye.inside() and float(frame.own.get("canopy",0.))<.1)
        glass.set_shader_parameter("light",.15+.85*day)
        glass.set_shader_parameter("clock_s",clock_s)
    if bolts.visible:strokes.clear_surfaces()
    bolts.hide()
    flash.hide()
    var closest:=INF
    for event in frame.get("lightning",[]):
        var age:=float(event.age)
        if age<0. or age>=.24 or event.channel.size()<2:continue
        var glow:=exp(-age*21.)
        var previous:=geo.local(event.channel.front())
        strokes.surface_begin(Mesh.PRIMITIVE_TRIANGLES,ionized)
        for i in range(1,event.channel.size()):
            var current:=geo.local(event.channel[i])
            var line:=current-previous
            var direction:=eye.global_position-(current+previous)*.5
            var cross_section:=line.cross(direction).normalized()
            var r:=maxf(.105,direction.length()*.00052)
            if direction.length_squared()<closest:
                closest=direction.length_squared()
                flash.position=(current+previous)*.5
                flash.light_energy=glow*2.45
                flash.visible=closest<flash.omni_range*flash.omni_range
            strokes.surface_set_color(Color(1.7,2.22,4.35,glow))
            for vertex in [previous-cross_section*r,previous+cross_section*r,current+cross_section*r,
                           previous-cross_section*r,current+cross_section*r,current-cross_section*r]:
                strokes.surface_add_vertex(vertex)
            previous=current
        strokes.surface_end()
        bolts.show()
