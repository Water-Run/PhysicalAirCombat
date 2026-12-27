# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Re-render a recorded pose in a neutral studio. No capture or tape is
## embedded. This diagnostic reads the recorded field, never today's solver.
const TAPE=preload("res://flight_tape.gd")
const STUDIO=preload("res://bay.gd")
var tape:=TAPE.new()
var studio:=STUDIO.new()
var simulator:RefCounted
var args:=OS.get_cmdline_user_args()
var root_data:=ProjectSettings.globalize_path("res://../data")

func _initialize()->void:
    if args.size()<3 or not tape.load_index(args[0]) or not args[1].is_valid_int():
        quit(2)
        return
    simulator=ClassDB.instantiate("FlightRuntime")
    if not simulator.open(root_data):quit(2);return
    root.add_child(studio)
    studio.size=Vector2i(1400,740)
    call_deferred("run")

func run()->void:
    var model:String=tape.header.config.aircraft
    var specs:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(root_data+"/fleet.json"))
    studio.choose_backdrop(2)
    if not studio.inspect(simulator,{"loadout":0},model,0,specs[model],"plan"):quit(3);return
    var dest:=ProjectSettings.globalize_path("res://../local/diagnostics/").path_join(args[2])
    if not args[2].is_valid_filename() or args[2] in [".",".."]:quit(2);return
    DirAccess.make_dir_recursive_absolute(dest)
    var first:=tape.at_tick(int(args[1]))
    var count:=clampi(int(args[3]),1,360) if args.size()>3 else 1
    for i in range(first,mini(first+count,tape.ticks.size())):
        var f:Dictionary=tape.result(i).frame
        var rig=studio.rig
        rig.restore_structure()
        rig.load_field(f.recorded_fields.get(int(f.slot),PackedFloat32Array()))
        rig.pose(f.own,f.tick/float(tape.header.hz),f.state)
        if i==first:
            print(model," frame ",f.tick," speed ",f.state.tas*3.6," elevation ",f.state.altitude," nz ",f.state.nz)
            for section in f.own.damage:
                print("member ",section.id," health ",section.health," voids ",section.get("lostSkin",0.))
        if args.size()>4:
            for component in args[4].split(","):
                var id:=int(component)
                if id>=0 and id<rig.parts.size() and is_instance_valid(rig.parts[id]):
                    rig.parts[id].hide()
        var views:=[
            [Vector3(-.24,.483,10.7),Vector3(0.,-.064,4.5),23.],
            [Vector3(-2.78,1.23,7.55),Vector3(-1.28,-.16,4.6),27.],
            [Vector3(.001,-.53,8.638),Vector3(0.,-.53,4.7),32.]]
        for n in views.size():
            if n and i!=first:break
            studio.camera.set_perspective(views[n][2],.016,175.)
            studio.camera.look_at_from_position(views[n][0],views[n][1])
            studio.repaint()
            for k in 3:await RenderingServer.frame_post_draw
            var output:= dest.path_join("%d-%d.png"%[f.tick,n])
            if studio.get_texture().get_image().save_png(output)!=OK:quit(3);return
    simulator.close()
    studio.queue_free()
    await process_frame
    quit(0)
