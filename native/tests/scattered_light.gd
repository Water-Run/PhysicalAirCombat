# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Run on Forward+ to also measure the production cloud shader. A constant
## column isolates drop dispersion and the two legs of the light path.
const SKY=preload("res://sky_light.gd")
const RAIN=preload("res://precipitation.gd")
const SCALE=preload("res://upscaling.gd")
var failed:=false
var checks:=0

func check(ok:bool,label:String)->void:
    checks+=1
    if not ok:
        failed=true
        push_error(label)

func _initialize()->void:
    call_deferred("run")

func run()->void:
    var noon:=SKY.transmission(1.,0.)
    var low:=SKY.transmission(.05,0.)
    var high:=SKY.transmission(.05,8000.)
    check(noon.is_equal_approx(Vector3.ONE),"noon reference")
    check(low.x>low.y and low.y>low.z and low.z>0. and low.x<high.x and high.x<1.,"slant attenuation")
    var previous:=0.
    for i in 101:
        var t:=SKY.transmission(i*.01,250.).y
        check(t>=previous and t<=1.,"vertical transmission")
        previous=t
    var api:RefCounted=ClassDB.instantiate("FlightRuntime")
    for r in [0.,.2,3.,40.]:
        var drops:Dictionary=api.drops(r,1.12)
        var still:=RAIN.incident(drops,Vector3.ZERO,Vector3.ZERO)
        var speed:=Vector3(120.,0.,0.)
        var moving:=RAIN.incident(drops,speed,Vector3.ZERO)
        check(absf(still.y*3600.-r)<.0001,"conservation of vertical rain flux")
        check(RAIN.incident(drops,speed,speed).is_equal_approx(still),"relative airspeed")
        check(is_equal_approx(moving.x,-RAIN.incident(drops,-speed,Vector3.ZERO).x),"mirrored incidence")
    for method in ["mobile","gl_compatibility","forward_plus"]:
        for factor in [.67,1.,1.15]:
            for k in 3:
                var mode:=SCALE.mode(k,factor,method)
                var active:bool=method=="forward_plus" and factor<1.
                check((mode==Viewport.SCALING_3D_MODE_FSR2)==(active and k==2),"temporal selection")
                check((mode==Viewport.SCALING_3D_MODE_FSR)==(active and k==1),"spatial selection")
    if DisplayServer.get_name()!="headless" and RenderingServer.get_current_rendering_method()=="forward_plus":
        await graphics()
    print("Optics checks ",checks," OK ",not failed)
    quit(1 if failed else 0)

func solid(c:Color)->Image:
    var im:=Image.create_empty(4,4,false,Image.FORMAT_RGBA8)
    im.fill(c)
    return im

func volume(value:Color)->ImageTexture3D:
    var tex:=ImageTexture3D.new()
    var im:=solid(value)
    tex.create(Image.FORMAT_RGBA8,4,4,4,false,[im,im,im,im])
    return tex

func capture(view:SubViewport)->Image:
    for i in 3:await RenderingServer.frame_post_draw
    return view.get_texture().get_image()

func peak(im:Image,channel:int)->int:
    var best:=-1
    var maximum:=.01
    for y in im.get_height():
        var v:float=im.get_pixel(im.get_width()/2,y)[channel]
        if v>maximum:
            best=y
            maximum=v
    return best

func graphics()->void:
    var view:=SubViewport.new()
    view.size=Vector2i(384,384)
    view.own_world_3d=true
    view.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    root.add_child(view)
    var eye:=Camera3D.new()
    view.add_child(eye)
    eye.fov=12.
    eye.rotation_degrees.x=21.
    eye.far=80000.
    eye.environment=Environment.new()
    eye.environment.background_mode=Environment.BG_COLOR
    eye.environment.background_color=Color.BLACK
    var quad:=QuadMesh.new()
    quad.size=Vector2(2.,2.)
    var box:=MeshInstance3D.new()
    box.mesh=quad
    box.extra_cull_margin=16000.
    view.add_child(box)
    var mat:=ShaderMaterial.new()
    mat.shader=preload("res://shaders/clouds.gdshader")
    box.material_override=mat
    var params:={"quality":2.,"showers":true,"altitude":250.,"rain_base":1300.,"cloud_top":4600.,
        "sunlight":Vector3.BACK.rotated(Vector3.LEFT,deg_to_rad(20.)),
        "humidity":1.,"dryness":.12,"coverage_scale":1.,"solar_gate":1.,"extinction":.00004,
        "optical":ImageTexture.create_from_image(solid(Color(0.,0.,0.,0.))),
        "volume":volume(Color.BLACK),"climate":ImageTexture.create_from_image(solid(Color(.255,.3,.8,.06)))}
    for key in params:mat.set_shader_parameter(key,params[key])
    var lit:=await capture(view)
    for k in 3:
        var row:=peak(lit,k)
        var ray:=eye.project_ray_normal(Vector2(192.,row+.5))
        var angle:=rad_to_deg(ray.angle_to(-params.sunlight))
        print("Primary bow ",k," peak ",angle)
        check(row>=0 and absf(angle-[42.36,41.55,40.65][k])<.23,"antisolar dispersion")
    mat.set_shader_parameter("volume",volume(Color.WHITE))
    check(peak(await capture(view),0)<0,"shadowed rain")
    mat.set_shader_parameter("volume",params.volume)
    mat.set_shader_parameter("solar_gate",0.)
    check(peak(await capture(view),0)<0,"sunset gate")
    mat.set_shader_parameter("solar_gate",1.)
    mat.set_shader_parameter("showers",false)
    check(peak(await capture(view),0)<0,"dry column")
    mat.set_shader_parameter("sunlight",-eye.basis.z)
    check(peak(await capture(view),0)>=0,"forward scattering")
    mat.set_shader_parameter("extinction",0.)
    check(peak(await capture(view),0)<0,"no scatterers")
    mat.set_shader_parameter("extinction",params.extinction)
    mat.set_shader_parameter("sunlight",params.sunlight)
    mat.set_shader_parameter("showers",true)
    var stop:=MeshInstance3D.new()
    stop.mesh=BoxMesh.new()
    stop.position=Vector3.FORWARD*.75
    eye.add_child(stop)
    check(peak(await capture(view),0)<0,"near opaque occluder")
    SCALE.apply(view,{"upscaler":2,"resolution":.67},2)
    check(view.scaling_3d_mode==Viewport.SCALING_3D_MODE_FSR2 and not view.use_taa,"no second TAA")
    SCALE.apply(view,{"upscaler":2,"resolution":1.},2)
    check(view.scaling_3d_mode==Viewport.SCALING_3D_MODE_BILINEAR and view.use_taa,"restore native TAA")
    view.free()
