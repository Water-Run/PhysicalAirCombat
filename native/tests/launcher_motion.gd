# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Follows the real start: emblem, launcher, music, the way into the
## simulator and its menu. Keeps small pictures with their time so that the
## transitions can be looked at one after the other.
##   godot --path native -s res://tests/launcher_motion.gd -- <folder>
const REG=preload("res://components/registry.gd")
const SOUND=preload("res://menu_sound.gd")
const GLASS=preload("res://glass.gd")
const LIST=preload("res://launcher/playlist.gd")
var folder:=""
var failed:=0
var film:Array=[]
var filming:=true
var began:=0
var longest:=0
var last:=0
var note:=""

func check(value:bool,why:String)->void:
    print("Motion ","ok    " if value else "FAIL  ",why)
    if not value:failed+=1

func _initialize()->void:run()

func _film()->void:
    var due:=0
    while filming:
        await RenderingServer.frame_post_draw
        var now:=Time.get_ticks_msec()
        if last>0 and now-last>longest:longest=now-last
        last=now
        if now<due or film.size()>=400:continue
        due=now+45
        var image:=root.get_texture().get_image()
        image.convert(Image.FORMAT_RGBA8)
        image.resize(640,roundi(640.*image.get_height()/image.get_width()),Image.INTERPOLATE_BILINEAR)
        film.append([now-began,note,image])
        last=Time.get_ticks_msec()

func _until(test:Callable,seconds:float)->bool:
    var limit:=Time.get_ticks_msec()+int(seconds*1000.)
    while Time.get_ticks_msec()<limit:
        if test.call():return true
        await process_frame
    return false

func _pause(seconds:float)->void:
    await create_timer(seconds).timeout

func _corner()->Color:
    await RenderingServer.frame_post_draw
    return root.get_texture().get_image().get_pixel(4,4)

func _loud(music:Node,id:String)->bool:
    return music.selected==id and music.primary>=0 and music.decks[music.primary].playing and music.decks[music.primary].get_meta("track")==id

func run()->void:
    folder=OS.get_cmdline_user_args()[0]
    DirAccess.make_dir_recursive_absolute(folder)
    var clear:=GLASS.available()
    print("Motion clear window available  ",clear)
    began=Time.get_ticks_msec()
    note="start"
    change_scene_to_file("res://launcher/launcher.tscn")
    await process_frame
    _film()
    await _until(func():return current_scene!=null and is_instance_valid(current_scene.get("mark")),10.)
    var view=current_scene
    if clear:check((await _corner()).a<.01,"only the emblem is drawn while the launcher loads")
    check(await _until(func():return view.opened,20.),"the launcher opens")
    print("Motion launcher ready after ",Time.get_ticks_msec()-began," ms")
    check((await _corner()).a>.99 and not root.transparent and not root.borderless,"the launcher has an ordinary window")
    var space:=DisplayServer.screen_get_usable_rect(root.current_screen)
    var middle:=Vector2i(Vector2(root.position)+Vector2(root.size)*.5-Vector2(space.get_center()))
    check(root.mode==Window.MODE_WINDOWED and space.encloses(Rect2i(root.position,root.size)) and middle.length()<40.,
        "the launcher is a window in the middle of the work space  %s at %s in %s"%[root.size,root.position,space])
    check(not is_instance_valid(view.mark),"the emblem has become the header")
    note="page"
    await _pause(1.2)
    # Music: by lot, off, named, and by lot again.
    var offered:=LIST.offered()
    # Any installed aircraft does, so that a computer with few of them can run this.
    var named:String="J-10A" if "J-10A" in offered else str(offered[0])
    var music:Node=view.music
    check(offered.size()>=18 or offered.size()==REG.entries("aircraft").filter(func(row):return row.state!=REG.State.MISSING and SOUND.TITLES.has(row.id)).size(),"installed themes  %d"%offered.size())
    check(view.playlist.playing in offered and _loud(music,view.playlist.playing),"a theme of an installed aircraft plays  %s, chosen %s, deck %d, %s"%[view.playlist.playing,music.selected,music.primary,music.decks.map(func(deck):return [deck.playing,deck.get_meta("track","")])])
    note="music"
    view.now.pressed.emit()
    await _pause(.5)
    check(is_instance_valid(view.panel),"the choice of music opens")
    view.panel.switch_.button_pressed=false
    await _pause(1.6)
    check(music.primary<0 and music.levels.max()<.01,"switched off means silence")
    view.panel.rows.filter(func(row):return row.id==named)[0].pressed.emit()
    await _pause(1.6)
    check(view.playlist.on and _loud(music,named),"a named aircraft plays")
    check(LIST.new().aircraft==named,"the name is kept")
    view.panel.rows[0].pressed.emit()
    check(LIST.new().aircraft.is_empty(),"back to chance")
    var before:String=view.playlist.playing
    view._skip()
    check(view.playlist.playing!=before and _loud(music,view.playlist.playing),"the next theme is another one")
    view.panel.close()
    await _pause(.4)
    # Selection, switch and filter change the page in place.
    note="choose"
    var body:Control=view.body
    var row:Control=view.rows.filter(func(item):return item.entry.id==named)[0]
    row.grab_focus()
    await _pause(1.4)
    note="switch"
    row.switched.emit()
    await _pause(.5)
    check(REG.state("aircraft",named)==REG.State.DISABLED and is_zero_approx(row.turn),"the switch turns off")
    note="filter"
    view.filters.tabs[2].pressed.emit()
    await _pause(.6)
    check(view.rows.filter(func(item):return item.visible).size()==REG.entries().filter(func(item):return item.state==REG.State.DISABLED).size(),"the filter leaves the disabled ones")
    row.switched.emit()
    await _pause(.6)
    check(not row.visible and view.nothing.visible,"a row that no longer fits leaves the list")
    view.filters.tabs[0].pressed.emit()
    await _pause(.6)
    check(view.rows.all(func(item):return item.visible) and view.body==body,"nothing was laid out anew")
    note="map"
    view.rows[0].grab_focus()
    await _pause(1.8)
    note="aircraft"
    view.rows.filter(func(item):return item.entry.id==named)[0].grab_focus()
    await _pause(2.2)
    var turned:float=view.preview.azimuth
    await _pause(1.5)
    if view.get_window().has_focus():check(absf(view.preview.azimuth-turned)>.01,"the aircraft turns by itself")
    # The page itself must move evenly.
    note="enter"
    check(not view.enter_button.disabled,"ready to enter")
    longest=0
    var theme:String=view.playlist.playing
    var pressed_at:=Time.get_ticks_msec()
    view.enter_button.pressed.emit()
    check(await _until(func():return current_scene!=null and current_scene!=view and current_scene.scene_file_path=="res://main.tscn",60.),"the simulator opens")
    var main=current_scene
    note="boot"
    print("Motion scene changed after ",Time.get_ticks_msec()-pressed_at," ms")
    check(main.menu_audio==music and _loud(music,theme),"the theme plays on")
    check(AudioServer.get_bus_index(&"LauncherMusic")<0,"no bus is left behind")
    if clear:
        check((await _corner()).a<.01,"only the emblem is drawn while the simulator loads")
        var screen:=DisplayServer.screen_get_usable_rect(root.current_screen)
        print("Motion loading window  ",root.size," of ",screen.size)
        check(root.size.x*root.size.y<screen.size.x*screen.size.y/8,"most of the desktop stays usable")
    check(await _until(func():return main.mode==main.State.MENU and not is_instance_valid(main.cover),90.),"the menu appears")
    print("Motion menu ready after ",Time.get_ticks_msec()-pressed_at," ms, longest frame ",longest," ms")
    check((await _corner()).a>.99 and not root.transparent and not root.borderless and not root.transparent_bg,"the simulator has an ordinary window")
    check(root.mouse_passthrough_polygon.is_empty(),"the whole window takes the mouse")
    check(root.mode==Window.MODE_MAXIMIZED,"the simulator fills the screen")
    check(not OS.low_processor_usage_mode,"the simulator draws at its own rate")
    check(_loud(music,main.selection.aircraft),"the menu plays its own aircraft")
    note="menu"
    await _pause(.5)
    filming=false
    await process_frame
    for i in film.size():film[i][2].save_png("%s/%03d-%s-%06d.png"%[folder,i,film[i][1],film[i][0]])
    print("Motion failures ",failed)
    quit(1 if failed>0 else 0)
