# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## One detached island may own material on both sides of the root seam.
## Check the real renderer, including backward seeks and an empty truss.
const BAY=preload("res://bay.gd")
const FX=preload("res://effects.gd")
const MODEL="F-15C"
var bay:=BAY.new()
var fx:=FX.new()
var sim:RefCounted
var folder:String
var failed:=false
func _initialize():
    var args:=OS.get_cmdline_user_args()
    if DisplayServer.get_name()=="headless" or args.is_empty() or not args[0].is_valid_filename() or args[0] in [".",".."]:
        quit(2);return
    folder=ProjectSettings.globalize_path("res://../build/pictures/layers/")+args[0]+"/"
    if DirAccess.make_dir_recursive_absolute(folder)!=OK:quit(3);return
    root.add_child(bay)
    bay.add_child(fx)
    call_deferred("run")

func frame(key:String,sign_:int,inside:bool,outside:bool):
    var cam:=bay.camera
    var target:=Vector3(sign_*4.,.2,1.48)
    cam.set_orthogonal(6.,.02,35.)
    cam.look_at_from_position(target+Vector3.UP*12.,target,Vector3.FORWARD)
    cam.force_update_transform()
    bay.repaint()
    for i in 4:await RenderingServer.frame_post_draw
    var img:=bay.get_texture().get_image()
    if img==null or img.save_png(folder+key+"-"+str(sign_)+".png")!=OK:failed=true;return
    for probe in [[3.,inside],[5.24,outside]]:
        var pick:=Vector2i(cam.unproject_position(Vector3(sign_*probe[0],.25,2.2)))
        var solid:=0
        for x in range(pick.x-16,pick.x+16):
            for y in range(pick.y-16,pick.y+16):
                if img.get_pixel(x,y).a>.8:solid+=1
        print(key," side ",sign_," x ",probe[0]," occupancy ",solid)
        if (solid<1000 if probe[1] else solid>24):
            push_error("wrong fragment area "+key)
            failed=true

func run():
    var path:=ProjectSettings.globalize_path("res://../data")
    sim=ClassDB.instantiate("FlightRuntime")
    if sim==null or not sim.open(path):quit(4);return
    var data:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(path+"/fleet.json"))
    bay.resize_for(Vector2(880,660))
    bay.choose_backdrop(3)
    if not bay.inspect(sim,{"loadout":3,"fuel":.75},MODEL,0,data[MODEL],"guide"):quit(5);return
    var rig:=bay.rig
    var clean:PackedFloat32Array=sim.skin_field(0)
    rig.hide()
    for side in 2:
        var grid:=clean.duplicate()
        var cuts:Array=[]
        for i in range(5,50):
            cuts.append((i<<12)|4095)
            for j in 12:grid[4*((36+12*side+j)*64+i)+3]=1.
        rig.load_field(grid)
        var data_a:={"owner":0,"part":3+side,"serial":1,"panel":cuts,"pivot":[0.,0.,0.]}
        var data_b:={"owner":0,"part":5+side,"serial":2,"pivot":[0.,0.,0.]}
        var a:=fx._part(data_a,{0:rig})
        var b:=fx._part(data_b,{0:rig})
        b.hide()
        fx._update_piece(a,data_a)
        fx._update_piece(b,data_b)
        var sign_:=-1 if side==0 else 1
        await frame("island",sign_,true,true)
        data_a.panel=cuts.slice(0,20)
        fx._update_piece(a,data_a)
        await frame("inner",sign_,true,false)
        data_a.panel=cuts
        fx._update_piece(a,data_a)
        await frame("replay",sign_,true,true)
        a.hide()
        b.show()
        await frame("truss",sign_,false,false)
        a.free()
        b.free()
    bay.free()
    sim.close()
    await process_frame
    quit(1 if failed else 0)
