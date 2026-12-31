# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/land.gd"
## Fly towards a fixed point and back along the same line, and record what each
## scenery layer does to the picture. Every step changes the distance by 0.4 %,
## so a jump between two frames is a layer that appears, leaves or changes.
##   godot --path native -s res://tests/layer_steps.gd -- 2 <label> [site...]
## Writes build/pictures/<label>.jsonl for tools/layer_steps.py.
## Latitude, longitude, height of the target, course flown, height flown.
const SITES:={
    "fuzhou":[26.0050,119.3150,12.,200.,900.],
    "xiamen":[24.5600,118.1050,20.,300.,900.],
    "taipei":[25.0330,121.5300,30.,250.,1200.],
}
const RATIO:=1.004
const NEAR:=1400.
const FAR:=24000.
# Cells of 16 pixels around the fixed point, after four halvings of 1536 x 864.
const WINDOW:=Rect2i(30,22,36,12)
var log_file:FileAccess
var late:=0

func _settled()->bool:
    return land.worker==null and city.landmarks.settled and city.index_tasks.is_empty() and city.indexes.is_empty() and \
        (city.loader==null or city.loader.queue.is_empty()) and not city.indexing and city.arriving()==0

func _census()->Dictionary:
    var out:={}
    for root_node in [land,city,port]:
        for child in root_node.get_children():
            var label:="terrain" if root_node==land else "airport" if root_node==port else ""
            if label.is_empty():
                var script:Script=child.get_script()
                label=script.resource_path.get_file().get_basename() if script!=null else str(child.name)
            _count(child,label,out)
    return out

func _count(node:Node,label:String,out:Dictionary)->void:
    if node is Node3D and not node.visible:return
    if node is GeometryInstance3D:
        var far:float=node.visibility_range_end
        var d:float=(node.global_transform*node.get_aabb().get_center()).length()
        if (far<=0. or d<far+node.visibility_range_end_margin) and d>=node.visibility_range_begin:
            var n:=1
            if node is MultiMeshInstance3D and node.multimesh!=null:
                n=node.multimesh.instance_count if node.multimesh.visible_instance_count<0 else node.multimesh.visible_instance_count
            var row:Array=out.get_or_add(label,[0,0])
            row[0]+=1
            row[1]+=n
    for child in node.get_children():_count(child,label,out)

func _frame(at:Array,target:Array)->void:
    geo.set_origin(at)
    camera.look_at(geo.local(target,false),Vector3.UP)
    for i in 240:
        air.sync(geo,15.)
        land.sync(geo,0.,air.parameters)
        city.sync(geo,air.parameters)
        port.sync(geo,air.parameters)
        await RenderingServer.frame_post_draw
        if i>0 and _settled():return
    late+=1

func run()->void:
    var cli:=OS.get_cmdline_user_args()
    var label:String="layers" if cli.size()<2 else cli[1]
    var chosen:=cli.slice(2) if cli.size()>2 else PackedStringArray(SITES.keys())
    scene.use_taa=false
    DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
    log_file=FileAccess.open(base+label+".jsonl",FileAccess.WRITE)
    camera.position=Vector3.ZERO
    camera.fov=40.
    for hour in [14.3,21.]:
        air.setup({"weather":0,"weatherSeed":20,"day":20706,"hour":hour,"wind_east":0.,"wind_north":0.})
        for key in chosen:
            var s:Array=SITES[key]
            var target:=[s[0],s[1],s[2]]
            var ranges:=[]
            var d:=FAR
            while d>NEAR:
                ranges.append(d)
                d/=RATIO
            # A new hour or place needs a few frames before the lights settle.
            for i in 12:await _frame([s[0]-FAR*cos(deg_to_rad(s[3]))/110790.,s[1]-FAR*sin(deg_to_rad(s[3]))/(111320.*cos(deg_to_rad(s[0]))),s[4]],target)
            for way in ["in","out"]:
                for i in ranges.size():
                    var r:float=ranges[i if way=="in" else ranges.size()-1-i]
                    var at:=[s[0]-r*cos(deg_to_rad(s[3]))/110790.,s[1]-r*sin(deg_to_rad(s[3]))/(111320.*cos(deg_to_rad(s[0]))),s[4]]
                    await _frame(at,target)
                    var shot:=scene.get_texture().get_image()
                    shot.convert(Image.FORMAT_RGBF)
                    for i_half in 4:shot.shrink_x2()
                    shot=shot.get_region(WINDOW)
                    var tone:=[]
                    for v in shot.get_data().to_float32_array():tone.append(snappedf(v,.0001))
                    log_file.store_line(JSON.stringify({"site":key,"hour":hour,"way":way,"range":snappedf(r,.1),"layers":_census(),"tone":tone}))
            print("%s %s hour %.1f: %d steps each way, %d never settled"%[label,key,hour,ranges.size(),late])
    log_file.close()
    quit()
