# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Walks from the launcher into a flight with key events, on whatever
## components this copy of the project has. WALK_OUT receives the pictures.
##   WALK_AIRCRAFT  type to fly, empty stops at the menu
##   WALK_ABSENT    types that must not be offered, separated by commas
##   WALK_BLOCKED   1 when the launcher must refuse to open the simulator
##   WALK_DIRECT    1 opens the simulator without the launcher
##   WALK_REPLAY    a recording to open from the menu
const REG=preload("res://components/registry.gd")
var out:=OS.get_environment("WALK_OUT")
var failed:=0

func check(value:bool,why:String)->void:
    print("Walk ","ok    " if value else "FAIL  ",why)
    if not value:failed+=1

func _initialize()->void:walk()

func _tap(key:Key,shift:=false)->void:
    for down in [true,false]:
        var event:=InputEventKey.new()
        event.keycode=key
        event.physical_keycode=key
        event.shift_pressed=shift
        event.pressed=down
        Input.parse_input_event(event)
        await process_frame

func _shot(name:String)->void:
    for i in 4:await RenderingServer.frame_post_draw
    root.get_texture().get_image().save_png(out+"-"+name+".png")

func _until(test:Callable,seconds:float)->bool:
    var limit:=Time.get_ticks_msec()+int(seconds*1000.)
    while Time.get_ticks_msec()<limit:
        if test.call():return true
        await process_frame
    return false

func _finish()->void:
    print("Walk failures ",failed)
    quit(1 if failed>0 else 0)

func walk()->void:
    var direct:=OS.get_environment("WALK_DIRECT")=="1"
    var blocked:=OS.get_environment("WALK_BLOCKED")=="1"
    if direct:REG.follow_choices()
    change_scene_to_file("res://main.tscn" if direct else "res://launcher/launcher.tscn")
    await process_frame
    await process_frame
    if not direct:
        var launcher=current_scene
        check(launcher.scene_file_path.ends_with("launcher.tscn"),"starts in the launcher")
        for i in 40:await process_frame
        await _shot("launcher")
        check(launcher.enter_button.disabled==blocked,"enter button matches the installed set")
        if blocked:
            launcher.enter()
            for i in 5:await process_frame
            check(current_scene==launcher,"a blocked launcher stays")
            print("Walk reason  ",launcher.footer.get_node("Reason").text)
            _finish()
            return
        # Switch one row off and on again from the keyboard.
        var rows:Array=launcher.list.find_children("Row_aircraft*","Control",true,false)
        for gone:Control in rows.filter(func(item):return item.entry.state==REG.State.MISSING).slice(-1):
            var absent:String=gone.entry.id
            gone.grab_focus()
            await _tap(KEY_SPACE)
            check(REG.entry("aircraft",absent).state==REG.State.MISSING,"space leaves absent "+absent+" alone")
        var row:Control=launcher.list.find_children("Row_aircraft*","Control",true,false).filter(func(item):return item.entry.state==REG.State.ENABLED)[-1]
        var key:String=row.entry.key
        row.grab_focus()
        await _tap(KEY_SPACE)
        check(REG.entry("aircraft",key.get_slice("/",1)).state==REG.State.DISABLED,"space switches "+key+" off")
        check(root.gui_get_focus_owner()!=null and root.gui_get_focus_owner().name==row.name if is_instance_valid(row) else root.gui_get_focus_owner()!=null,"focus stays on the row")
        await _tap(KEY_SPACE)
        check(REG.entry("aircraft",key.get_slice("/",1)).state==REG.State.ENABLED,"space switches "+key+" on")
        launcher.enter_button.grab_focus()
        await _tap(KEY_ENTER)
        check(await _until(func():return current_scene!=null and current_scene.scene_file_path=="res://main.tscn",20.),"enter opens the simulator")
    var main=current_scene
    if direct and blocked:
        check(await _until(func():return is_instance_valid(main.cover) and main.cover.find_children("*","Button",true,false).size()==2,20.),"explains what is missing")
        await _shot("needs")
        await _tap(KEY_ENTER)
        check(await _until(func():return current_scene!=null and current_scene.scene_file_path.ends_with("launcher.tscn"),20.),"offers the launcher")
        _finish()
        return
    check(await _until(func():return main.mode==main.State.MENU and not is_instance_valid(main.cover),70.),"reaches the menu")
    for i in 30:await process_frame
    await _shot("menu")
    print("Walk pilots  ",main.home.aircraft_options)
    print("Walk selected  ",main.selection.aircraft,"  ",main.selection.wingman,"  ",main.selection.opponent)
    for id in OS.get_environment("WALK_ABSENT").split(",",false):
        check(id not in main.home.aircraft_options and id not in main.models,id+" is not offered")
    # Every page of the menu draws with this set of components.
    for section in [1,2,3,5,6,9,4,0]:
        main.home._navigate(section)
        for i in 12:await process_frame
        check(main.home.section==section and main.mode==main.State.MENU,"page "+main.home.TABS[section])
        if section in [4,6]:await _shot("page%d"%section)
    var replay:=OS.get_environment("WALK_REPLAY")
    if not replay.is_empty():
        main._load_replay(replay)
        for i in 20:await process_frame
        check(main.mode==main.State.MENU,"a recording with an absent aircraft returns to the menu")
        check(is_instance_valid(main.banner),"and says why")
        await _shot("replay")
    var id:=OS.get_environment("WALK_AIRCRAFT")
    if not id.is_empty():
        main.selection.aircraft=id
        main.home.launch.emit()
        check(await _until(func():return main.mode==main.State.LOCAL,70.),id+" takes the field")
        var first:float=main.frame.get("state",{}).get("time",0.)
        await _until(func():return main.frame.get("state",{}).get("time",0.)>first+4.,40.)
        check(main.frame.get("state",{}).get("time",0.)>first+4. and main.frame.own.id==id,"the simulation runs")
        print("Walk exterior  ",REG.exterior(id))
        await _shot("flight")
    _finish()
