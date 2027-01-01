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
    seed_phase=phase_for(code)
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

static func phase_for(code:int)->float:
    return float(code%31)*.127

# One optical fit for both presentations. The fuel and thrust are
# integrated upstream. The renderer cannot spend either of them.
static func apply_sample(jet:MeshInstance3D,aft:float,stream:Vector3,power:float,smoke:float,
        pressure:float,t:float,phase:float,display:=true,legacy_seed:=-1.,jet_sample:Array=[])->Vector2:
    var factor:=clampf(pow(101325./maxf(1000.,pressure),.22),.95,1.85)
    var jitter:=legacy_seed if legacy_seed>=0. else phase
    var measured:=jet_sample.size()>=4
    var depth:=float(jet_sample[0])*(1.+.048*sin(t*161.+jitter)+.025*sin(t*347.+phase)) if measured else (2.625+.305*sin(t*161.+jitter))*power*sqrt(factor)
    jet.visible=display and power>.005
    if jet.visible:
        var width:=float(jet_sample[1]) if measured else (.493+.19*smoke)*factor*sqrt(power)
        jet.basis=Basis(Quaternion(Vector3.BACK,stream)).scaled_local(Vector3(width,width,depth))
        jet.position=Vector3.BACK*aft+stream*(depth*.5)
        jet.set_instance_shader_parameter("motor",Vector4(power,t,factor,phase))
        jet.set_instance_shader_parameter("solids",clampf(smoke/maxf(.001,power),0.,1.) if measured else .68)
    return Vector2(depth,factor)

func sample(row:Array,pressure:float,jet_sample:Array=[])->void:
    var plume:=apply_sample(self,exit_z,Vector3.BACK,float(row[1]),float(row[3]),pressure,float(row[0]),seed_phase,true,-1.,jet_sample)
    expansion=plume.y
