# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## These parameters describe a view of the world, not one municipality.
## Keep them local to a City instance, independent of other viewports.
const WALL=preload("res://shaders/city.gdshader")
const BLOCK=preload("res://shaders/building.gdshader")
var unit:=BoxMesh.new()
var flat_unit:=BoxMesh.new()
var wall:=ShaderMaterial.new()
var bands:Array[ShaderMaterial]=[]
var uploaded:={}

func setup(detail:Texture2D,reach:float,limits:Array)->void:
    if not bands.is_empty():return
    # One ridge row. Low-rise houses can slope the roof without a
    # second render layer or a new instance for every roof.
    unit.subdivide_depth=1
    wall.shader=WALL
    wall.set_shader_parameter("grain",detail)
    wall.set_shader_parameter("view_range",reach)
    for tier in limits.size():
        var radius:float=limits[tier]
        var material:=ShaderMaterial.new()
        material.shader=BLOCK
        material.set_shader_parameter("grain",detail)
        material.set_shader_parameter("fade_start",float(radius)*.79)
        material.set_shader_parameter("fade_end",float(radius))
        material.set_shader_parameter("zoom_reach",extra_range(radius,limits[2]))
        bands.append(material)
    # A caller may publish terrain textures before the first district
    # streams. Deliver those values to the new bands exactly once.
    for key in uploaded:_upload(key,uploaded[key])

static func extra_range(radius:float,limit:float)->float:
    # Stay inside the existing district directory, including on mobile.
    return minf(limit-radius,minf(radius*.36,2400.))

func _upload(key:StringName,value:Variant)->void:
    if key not in [&"wet",&"lot_height",&"datum",&"ridge_range"]:wall.set_shader_parameter(key,value)
    for material in bands:material.set_shader_parameter(key,value)

func set_shared(key:StringName,value:Variant)->void:
    if uploaded.has(key) and uploaded[key]==value:return
    uploaded[key]=value
    if not bands.is_empty():_upload(key,value)

func sample(convergence:float,air:Dictionary,wet:float)->void:
    if bands.is_empty():return
    set_shared(&"convergence",convergence)
    set_shared(&"wet",wet)
    set_shared(&"room_use",air.get("room_use",Vector3.ONE))
    for key in [&"night",&"extinction",&"haze"]:set_shared(key,air[key])
