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
var ionized:=ShaderMaterial.new()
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
    ionized.shader=preload("res://shaders/discharge.gdshader")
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

func update_weather(frame:Dictionary,geo:GEO,eye:CAMERA,day:float,cloud:ShaderMaterial)->void:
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
        # Legacy tapes contain only the rain sample, not retained water.
        glass.set_shader_parameter("canopy",not frame.state.has("windscreen") and
            eye.inside() and float(frame.own.get("canopy",0.))<.1)
        glass.set_shader_parameter("light",.15+.85*day)
        glass.set_shader_parameter("clock_s",clock_s)
    if bolts.visible:strokes.clear_surfaces()
    bolts.hide()
    flash.hide()
    var strongest:=0.
    var source:=Vector4.ZERO
    for event in frame.get("lightning",[]):
        var age:=float(event.age)
        if age<0. or age>=.24 or event.channel.size()<2:continue
        var glow:=exp(-age*21.)
        var points:=PackedVector3Array()
        for p in event.channel:points.append(geo.local(p))
        # Pick a real point on the strongest visible channel for the local
        # light. Other discharges retain their own glowing filaments.
        var centre:=eye.global_position
        var distance2:=INF
        var nearest:=Vector3.ZERO
        var impact:=Vector3.ZERO
        for i in range(1,points.size()):
            var closest:=Geometry3D.get_closest_point_to_segment(centre,points[i-1],points[i])
            var q:=closest.distance_squared_to(centre)
            if q<distance2:
                nearest=closest
                distance2=q
                impact=points[maxi(0,i-3)]
        var gain:=glow/(1.+distance2/27040000.)
        if gain>strongest:
            strongest=gain
            source=Vector4(impact.x,impact.y,impact.z,gain)
            flash.position=nearest
            flash.light_energy=glow*3.2
            flash.visible=distance2<flash.omni_range*flash.omni_range
        # Adjacent spans share the same two edge vertices so the bright
        # core does not split into separate dashes at a kink.
        strokes.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP,ionized)
        var previous:=eye.global_basis.x
        for i in points.size():
            var axis:=points[mini(i+1,points.size()-1)]-points[maxi(0,i-1)]
            var ray:=centre-points[i]
            var side:=axis.cross(ray).normalized()
            if side.length_squared()<.5:side=previous
            if side.dot(previous)<0.:side=-side
            previous=side
            var width:=maxf(1.35,ray.length()*.0083)
            strokes.surface_set_color(Color(1.,1.,1.,glow))
            for edge in 2:
                strokes.surface_set_uv(Vector2(float(edge),0.))
                strokes.surface_add_vertex(points[i]+side*(width*(2.*edge-1.)))
        strokes.surface_end()
        bolts.show()
    # Always clear this on the first packet after the last flash, including
    # reverse seeks to a tick with no active discharge.
    cloud.set_shader_parameter("discharge",source)
