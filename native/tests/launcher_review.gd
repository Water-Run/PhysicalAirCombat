# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Real launcher pages at several window sizes, languages and themes. Uses
## the project's own assets, private component folders and made-up states.
##   godot --path native -s res://tests/launcher_review.gd -- <folder> [package.zip] [page...]
const REG=preload("res://components/registry.gd")
var folder:=""
var package:=""
var view:Control
var frame:SubViewport
var failed:=0

func check(value:bool,why:String)->void:
    if value:return
    failed+=1
    push_error("Launcher check failed  "+why)

func _initialize()->void:run()

func _open(language:String,palette:int,pixels:Vector2i)->void:
    if is_instance_valid(view):
        view.queue_free()
        await process_frame
    if frame!=null:
        frame.queue_free()
        frame=null
    var width:int=preload("res://launcher/launcher.gd").design_width(pixels,maxf(1.,pixels.x/1920.))
    # Off screen, as a desktop may be smaller than the size under review.
    frame=SubViewport.new()
    frame.size=pixels
    frame.size_2d_override=Vector2i(width,roundi(width*9./16.))
    frame.size_2d_override_stretch=true
    frame.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    root.add_child(frame)
    var scene=load("res://launcher/launcher.tscn").instantiate()
    scene.preferences={"palette":palette,"accent":0,"language":language,"localized_names":true,"naming":2}
    view=scene
    frame.add_child(view)
    view.size=frame.size_2d_override
    await process_frame

func _shot(name:String,frames:=6)->void:
    # The exterior arrives from a loader thread.
    for i in 240:
        await process_frame
        if view.preview.decoder==null and (view.preview.waiting.is_empty() or view.preview.rig!=null):break
    for i in frames:await RenderingServer.frame_post_draw
    var image:=frame.get_texture().get_image()
    image.save_png(folder+"/"+name+".png")
    _overflow(name)
    print("Launcher ",name,"  ",image.get_size())

# Text that no longer fits its box, or siblings that overlap.
func _overflow(name:String)->void:
    for item:Label in view.find_children("*","Label",true,false):
        if not item.is_visible_in_tree() or item.text.is_empty():continue
        if item.autowrap_mode!=TextServer.AUTOWRAP_OFF:
            var need:=item.get_line_count()*item.get_line_height()
            if need>item.size.y+2.:print("TIGHT ",name,"  ",item.text.left(60),"  lines ",item.get_line_count())
            continue
        var wide:=item.get_theme_font("font").get_string_size(item.text,HORIZONTAL_ALIGNMENT_LEFT,-1,item.get_theme_font_size("font_size")).x
        if wide>item.size.x+1.:print("CUT ",name,"  ",item.text.left(60),"  ",roundi(wide)," > ",roundi(item.size.x))

func run()->void:
    var args:=OS.get_cmdline_user_args()
    folder=args[0]
    package=args[1] if args.size()>1 else ""
    DirAccess.make_dir_recursive_absolute(folder)
    preload("res://launcher/launcher.gd").staged=true
    preload("res://motion.gd").frozen=true
    var stamp:=ProjectSettings.globalize_path("user://launcher-review-%d"%Time.get_ticks_usec())
    var base:={"roots":[stamp],"choices":stamp+"/choices.cfg","seals":stamp+"/seals.json"}
    DirAccess.make_dir_recursive_absolute(stamp)
    preload("res://launcher/playlist.gd").path=stamp+"/launcher.cfg"
    REG.configure(base)
    REG.ready()
    # The window it opens with: on every usual screen in the middle of the work
    # space, 16 by 9, and with room around it.
    const GLASS=preload("res://glass.gd")
    for screen in [[1366,728],[1920,1032],[2560,1392],[3840,2112],[3440,1392],[1920,1152]]:
        for scale in [1.,1.25,1.5,2.]:
            var usable:=Vector2i(screen[0],screen[1])
            var extent:=GLASS.middling(usable,scale)
            check(extent.x<=.9*usable.x+1. and extent.y<=.9*usable.y+1. and absf(extent.x/float(extent.y)-16./9.)<.01
                and extent.x>=mini(1152,roundi(.84*usable.x)),"window %s at %.2f is %s"%[usable,scale,extent])
    var sizes:={"810":Vector2i(1440,810),"720":Vector2i(1280,720),"900":Vector2i(1600,900),"1080":Vector2i(1920,1080)}
    for size in sizes:
        for language in ["zh_CN","en","ru"]:
            await _open(language,1 if language=="en" else 0,sizes[size])
            view._choose("aircraft/F-15C")
            await _shot("list-%s-%s"%[size,language])
    # The choice of music, open over the list.
    for language in ["zh_CN","en","ru"]:
        await _open(language,1 if language=="en" else 0,sizes["720"])
        view._choose("aircraft/F-15C")
        view._open_music()
        await _shot("music-"+language)
        view.panel.close()
    # Every component tells about itself, and a click leaves no frame.
    await _open("zh_CN",0,sizes["900"])
    var told:={}
    for item in view.rows:
        view._choose(item.entry.key)
        var words:=view.detail.get_node_or_null("About/Words") as Label
        check(words!=null and words.text.length()>50 and not told.has(words.text),"introduction of "+item.entry.key)
        if words!=null:told[words.text]=true
    check(told.size()>=20,"introductions of the fleet and the map")
    var line:Control=view.rows[2]
    for held in [true,false]:
        var click:=InputEventMouseButton.new()
        click.button_index=MOUSE_BUTTON_LEFT
        click.pressed=held
        click.position=line.get_global_rect().position+Vector2(200.,30.)
        click.global_position=click.position
        frame.push_input(click,true)
    await process_frame
    check(line.has_focus() and not line.has_focus(true),"frame after a click")
    var key:=InputEventAction.new()
    key.action="ui_down"
    key.pressed=true
    frame.push_input(key,true)
    await process_frame
    var next:=frame.gui_get_focus_owner()
    check(next!=null and next!=line and next.has_focus(true),"frame after a key")
    # Landscape page and mixed states.
    for id in ["J-12","Su-15TM"]:REG.set_enabled("aircraft",id,false)
    var lost:=REG.entry("aircraft","J-7G")
    lost.state=REG.State.MISSING
    lost.problem="files"
    lost.missing=PackedStringArray(["J-7G.pit.scn"])
    var none:=REG.entry("aircraft","An-22")
    none.state=REG.State.MISSING
    none.problem="absent"
    none.folder=stamp+"/nowhere"
    var several:=REG.entry("aircraft","Tu-154")
    several.state=REG.State.MISSING
    several.problem="files"
    several.missing=PackedStringArray(["Tu-154.scn","Tu-154.plan.res"])
    await _open("en",1,sizes["900"])
    view._choose("aircraft/Tu-154")
    await _shot("several-en")
    for language in ["zh_CN","ru"]:
        for palette in [0,1]:
            await _open(language,palette,sizes["900"])
            view._choose("landscape/strait")
            await _shot("landscape-%s-%d"%[language,palette])
            for field in ["MapArea","MapClimate","MapTerrain"]:
                var label:=view.detail.get_node_or_null(field) as Label
                check(label!=null and not label.text.is_empty(),language+" landscape "+field)
            view._choose("aircraft/J-7G")
            await _shot("missing-%s-%d"%[language,palette])
            view._choose("aircraft/An-22")
            await _shot("absent-%s-%d"%[language,palette])
    # Palette that follows daylight at the first airfield of the landscape.
    await _open("zh_TW",3,sizes["900"])
    view._choose("aircraft/F-CK-1A")
    await _shot("daylight-zh_TW")
    await _open("en",0,sizes["720"])
    view._choose("aircraft/F-CK-1A")
    await _shot("installed-en")
    # Nothing that can start a flight.
    for id in REG.enabled("aircraft"):
        if REG.entry("aircraft",id).seat=="pilot":REG.set_enabled("aircraft",id,false)
    for language in ["zh_CN","en","ru"]:
        await _open(language,0,sizes["720"])
        check(view.enter_button.disabled,"enter without a pilot seat")
        await _shot("no-pilot-"+language)
    REG.set_enabled("landscape","strait",false)
    for id in REG.enabled("aircraft"):REG.set_enabled("aircraft",id,false)
    await _open("de",1,sizes["720"])
    check(view.enter_button.disabled and view.footer.get_node("Reason").text.length()>20,"reasons for both kinds")
    await _shot("nothing-de")
    if not package.is_empty():await _import(stamp,base)
    REG.configure()
    print("Launcher review failures ",failed)
    quit(1 if failed>0 else 0)

func _import(stamp:String,base:Dictionary)->void:
    REG.configure(base)
    REG.refresh()
    for language in ["zh_CN","en","ru"]:
        await _open(language,0 if language!="en" else 1,Vector2i(1280,720))
        view.open_import("")
        await _shot("import-choose-"+language)
        view.open_import(package)
        await _shot("import-plan-"+language)
        view.open_import(stamp+"/none.zip")
        check(view.sheet.card.has_node("Error"),"missing package reported")
        await _shot("import-error-"+language)
        view.sheet._stuck({"error":"busy","detail":"F-20.scn"})
        await _shot("remove-stuck-"+language)
        view.sheet._close()
    await _open("zh_CN",0,Vector2i(1600,900))
    view.open_import(package)
    view.sheet._install()
    await _shot("import-running",1)
    while view.sheet.busy():await process_frame
    await _shot("import-done")
    view.sheet._close()
    await _shot("installed")
    view._ask_remove()
    await _shot("remove")
    check(view.get_viewport().gui_get_focus_owner().name=="Left","removal starts on cancel")
    view.sheet.card.get_node("Right").pressed.emit()
    await _shot("removed")
    check(DirAccess.get_directories_at(stamp+"/aircraft").is_empty(),"removed files")
