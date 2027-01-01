# SPDX-License-Identifier: GPL-3.0-or-later
extends MeshInstance3D
## A single read-only exhibit of the in-flight exhaust shader. Its clock
## is the selected sample, so dragging back restores the same plume.
const EXHAUST=preload("res://shaders/exhaust.gdshader")
static var grain:Texture2D
var exit_z:=0.
var seed_phase:=0.
var expansion:=1.

func setup(code:int,aft:float)->void:
    name="MotorExhaust"
    exit_z=aft
    seed_phase=float(code%31)*.127
    if grain==null:
        var noise:=FastNoiseLite.new()
        noise.seed=13217
        noise.frequency=.071
        noise.fractal_octaves=4
        var pixels:=noise.get_seamless_image(128,128)
        pixels.generate_mipmaps()
        grain=ImageTexture.create_from_image(pixels)
    var paint:=ShaderMaterial.new()
    paint.shader=EXHAUST
    paint.set_shader_parameter("turbulent",grain)
    paint.render_priority=-35
    material_override=paint
    mesh=BoxMesh.new()
    cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    hide()

func sample(row:Array,pressure:float)->void:
    var power:=float(row[1])
    var smoke:=float(row[3])
    var t:=float(row[0])
    expansion=clampf(pow(101325./maxf(1000.,pressure),.22),.95,1.85)
    visible=power>.005
    if not visible:return
    var width:=(.493+.19*smoke)*expansion*sqrt(power)
    var depth:=(2.625+.305*sin(t*161.+seed_phase))*power*sqrt(expansion)
    scale=Vector3(width,width,depth)
    position.z=exit_z+.5*depth
    set_instance_shader_parameter("motor",Vector4(power,t,expansion,seed_phase))
