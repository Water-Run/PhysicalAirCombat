# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## GPU sky test. Move the source, never the glow. One side of the map
## contains a 4.7 × 10 km settlement, the other is empty.
const AIR=preload("res://atmosphere.gd")
const GEO=preload("res://geo.gd")
const AREA:=Rect2(118.5,26.5,1.,-1.)
var scene:=SubViewport.new()
var eye:=Camera3D.new()
var sky:=AIR.new()
var geo:=GEO.new()
var failed:=false

func _initialize()->void:
    call_deferred("run")

func sources(east:bool,level:float)->Texture2D:
    var img:=Image.create_empty(256,256,false,Image.FORMAT_RG8)
    img.fill(Color.BLACK)
    img.fill_rect(Rect2i(132 if east else 112,75,12,23),Color(level,.45*level,0.))
    img.generate_mipmaps()
    return ImageTexture.create_from_image(img)

func measure(page:Texture2D,height:float,hour:float,shift:=0.)->Vector2:
    sky.bind_city_page(page,AREA)
    sky.hour=hour
    geo.set_origin([26.,119.+shift/100120.,height])
    var actual:=GEO.new()
    actual.set_origin([26.,119.,height])
    eye.position=geo.local(actual.origin)
    eye.force_update_transform()
    sky.sync(geo,0.,actual)
    for i in 5:await RenderingServer.frame_post_draw
    var frame:=scene.get_texture().get_image()
    var levels:=Vector2.ZERO
    for x in range(236,336,2):
        for y in range(83,139,2):
            levels.x+=frame.get_pixel(383-x,y).r
            levels.y+=frame.get_pixel(x,y).r
    return levels/(50.*28.)

func check(ok:bool,label:String)->void:
    if not ok:
        failed=true
        push_error(label)

func run()->void:
    if DisplayServer.get_name()=="headless":
        push_error("City glow requires a graphics device")
        quit(2)
        return
    scene.size=Vector2i(384,216)
    scene.own_world_3d=true
    scene.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    root.add_child(scene)
    scene.add_child(eye)
    scene.add_child(sky)
    eye.fov=30.
    eye.rotation_degrees.x=8.
    if not sky.open(ProjectSettings.globalize_path("res://../data"),2):
        quit(2)
        return
    sky.setup({"weather":0,"day":20796,"hour":21.3})
    var dark:=await measure(null,300.,21.3)
    var blank:=await measure(sources(false,0.),300.,21.3)
    var right:=await measure(sources(true,1.),300.,21.3)
    var left:=await measure(sources(false,1.),300.,21.3)
    var shifted:=await measure(sources(true,1.),300.,21.3,512.)
    var high:=await measure(sources(true,1.),9800.,21.3)
    var late:=await measure(sources(true,1.),300.,2.5)
    var noon:=await measure(sources(true,1.),300.,12.)
    var noon_dark:=await measure(null,300.,12.)
    var stop:=MeshInstance3D.new()
    stop.mesh=BoxMesh.new()
    var black:=StandardMaterial3D.new()
    black.albedo_color=Color.BLACK
    black.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
    stop.material_override=black
    eye.add_child(stop)
    stop.position=Vector3.FORWARD*.8
    var blocked:=await measure(sources(true,1.),300.,21.3)
    print("Sky red, west/east   empty ",dark," east ",right," west ",left,
        " shift ",shifted," high ",high," late ",late," noon delta ",noon-noon_dark)
    check(dark.distance_to(blank)<.001,"empty map emits light")
    check(right.y>right.x+.015 and left.x>left.y+.015,"light must follow the town")
    check(absf((right.y-dark.y)-(left.x-dark.x))<.01,"east/west symmetry")
    check(right.distance_to(shifted)<.003,"position changed on origin rebase")
    check(high.y<right.y-.01,"above aerosol layer")
    check(late.y<right.y-.003,"overnight occupancy")
    check(noon.distance_to(noon_dark)<.001,"light leaking into daytime")
    check(blocked.length()<.005,"glow through a near opaque surface")
    scene.free()
    quit(1 if failed else 0)
