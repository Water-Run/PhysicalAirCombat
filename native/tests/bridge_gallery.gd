# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/land.gd"

var tag:String
var target:=GEO.new()
var seconds:=0.
var had_error:=false

func _initialize()->void:
    var params:=OS.get_cmdline_user_args()
    if params.has("candidate"):data=ProjectSettings.globalize_path("res://../civil-lab/data")
    super._initialize()

func shot(name_:String,point:Array,angle:float,down:float,distance_m:float,
        fov:float,frames:int=15,solar:float=13.5)->void:
    geo.anchor_cell(point)
    target.set_origin(point)
    var status:=land.prepare_position(point)
    for j in 1200:
        if status!=0:break
        await process_frame
        status=land.prepare_position(point)
    if status!=1:
        push_error("Plate unavailable "+name_)
        had_error=true
        return
    air.setup({"weather":0,"hour":solar,"seed":8101028})
    camera.rotation_degrees=Vector3(-down,-angle,0.)
    camera.fov=fov
    camera.position=geo.local(point,false)+camera.basis.z*distance_m
    for j in frames:
        seconds+=1./60.
        air.sync(geo,seconds,target)
        land.sync(geo,seconds,air.parameters)
        city.sync(geo,air.parameters)
        await RenderingServer.frame_post_draw
    if scene.get_texture().get_image().save_png(base+tag+"-"+name_+".png")!=OK:had_error=true
    print(name_," eye ",geo.geo(camera.position,false)," sites ",city.landmarks.live.size(),
        " draws ",RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))

func run()->void:
    var params:=OS.get_cmdline_user_args()
    tag=params[1] if params.size()>1 else "bridge"
    if not tag.is_valid_filename() or tag in [".",".."]:quit(3);return
    base+=tag+"/"
    DirAccess.make_dir_recursive_absolute(base)
    scene.size=Vector2i(1200,688)
    camera.near=.085
    var dock:=[26.0757403,119.226106825,10.9]
    if params.has("zhongzhou"):
        var plaza:=[26.05070,119.30825,9.9]
        var court:=[26.05112,119.30915,16.4]
        await shot("river",court,114.,27.,505.,46.,68,13.6)
        await shot("plaza",plaza,99.,41.,241.,49.,15,13.6)
        await shot("corridor",plaza,151.,12.,167.,48.,18,14.)
        await shot("over",court,12.,79.,397.,50.,16,13.9)
        await shot("east",court,285.,16.,453.,41.,15,16.2)
        await shot("span",[26.0526402,119.3070865,16.2],76.,18.,503.,40.,19,13.8)
        await shot("twilight",court,39.,17.,421.,48.,19,19.1)
    if params.has("hongtang"):
        var tower:=[26.07713830,119.22353268,36.2]
        await shot("approach",tower,289.,21.,659.,47.,78,14.6)
        await shot("suspension",tower,343.,12.,327.,41.,19,13.1)
        await shot("tower",tower,256.,6.4,168.,37.,19,12.7)
        await shot("portal",[26.07713830,119.22353268,34.],255.75,-3.48,151.,41.,18,13.6)
        await shot("beam",[26.07746150,119.22498861,19.],171.,-4.95,127.,38.,17,15.4)
        await shot("east-bank",[26.07788005,119.22680958,18.],316.,26.,227.,47.,17,12.8)
        await shot("merge",[26.0776791,119.2262164,19.55],341.,41.,218.,51.,19,12.5)
        await shot("entry",[26.0776339,119.2254691,21.3],164.,22.,174.,44.,18,15.1)
        await shot("slip",[26.0776658,119.2267713,20.4],289.,55.,146.,48.,18,14.)
        await shot("west-bank",[26.07483811,119.21360967,19.],93.,16.,367.,48.,18,13.5)
        await shot("aerial",[26.08135,119.2347,849.],239.7,31.,41.,37.,21,16.5)
        await shot("light",tower,294.,14.,605.,41.,18,20.)
        await shot("far",tower,309.,26.,2600.,35.,18,14.6)
    if params.has("temple"):
        await shot("temple",dock,278.,28.,95.,34.,70)
        if not city.landmarks.live.has("fuzhou_jinshan_temple"):
            push_error("Temple missing")
            had_error=true
        await shot("pier",dock,246.,16.,72.,35.,19)
        await shot("courtyard",dock,22.,71.,77.,38.,18)
        await shot("terrace",dock,105.,18.,95.,38.,16)
        await shot("islet",dock,238.,43.,305.,49.,22)
        await shot("crossing",[26.08135,119.2347,849.],239.7,31.,41.,37.,24,16.5)
    if params.has("islands"):
        scene.size=Vector2i(1062,611)
        await shot("kinmen",[24.4346,118.3185,410.],87.,51.,.0,64.,42,13.)
        await shot("matsu",[26.15186,119.9292,749.],87.,48.,.0,64.,42,13.)
        await shot("taiwan",[25.069,121.473,910.],87.,62.,.0,64.,44,13.)
    quit(1 if had_error else 0)
