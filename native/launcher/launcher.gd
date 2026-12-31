# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## First scene of the program. Lists what is installed, switches it on or
## off and opens the simulator once a landscape and an aircraft with a
## pilot seat are enabled. The simulator never refers to anything in here.
const C=preload("res://carbon.gd")
const REG=preload("res://components/registry.gd")
const PACK=preload("res://components/package.gd")
const WORDS=preload("res://launcher/words.gd")
const NAMES=preload("res://designations.gd")
const MAPS=preload("res://map_packages.gd")
const ROW=preload("res://launcher/row.gd")
const PREVIEW=preload("res://launcher/preview.gd")
const SHEET=preload("res://launcher/sheet.gd")
const INSTALL=preload("res://installation.gd")
const SIMULATOR:="res://main.tscn"
# These only describe the window. Every other argument asks for something
# inside the simulator and must reach it without stopping here.
const WINDOW_FLAGS:=["--windowed","--mobile","--offline","--launcher"]
const HEAD:=57.
const FOOT:=76.
const EDGE:=32.
# Set by tests, which bring their own components and never leave the scene.
static var staged:=false
static var remembered:=""
static var thumbnails:Dictionary={}
var filter:=-1
var chosen:=""
var preferences:Dictionary={"palette":2,"accent":0}
var preview:PREVIEW
var body:Control
var list:ScrollContainer
var detail:Control
var footer:Control
var filters:Control
var enter_button:Button
var sheet:SHEET
var scroll:=0
var remark:=""
var checking:Thread
var system_light:=false

static func passes(arguments:PackedStringArray,display:String)->bool:
    if arguments.has("--launcher"):return false
    if display=="headless":return true
    return Array(arguments).any(func(item):return item not in WINDOW_FLAGS)

func _ready()->void:
    auto_translate_mode=Node.AUTO_TRANSLATE_MODE_DISABLED
    var arguments:=OS.get_cmdline_user_args()
    if not staged:
        # Scripted checks see the whole installation, players their choice.
        if not arguments.has("--qa"):
            INSTALL.upgrade_profile()
            PACK.recover(REG.search_roots())
            REG.follow_choices()
        if passes(arguments,DisplayServer.get_name()):
            _open_simulator()
            return
        if OS.has_feature("mobile"):REG.use_core(INSTALL.locate())
        _window(arguments)
        REG.refresh()
    _read_preferences()
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    get_window().files_dropped.connect(_dropped)
    preview=PREVIEW.new()
    chosen=remembered
    build()
    resized.connect(build,CONNECT_DEFERRED)

func _window(arguments:PackedStringArray)->void:
    if OS.has_feature("mobile") or arguments.has("--mobile"):return
    var window:=get_window()
    _density()
    window.size_changed.connect(_density,CONNECT_DEFERRED)
    if not arguments.has("--windowed"):window.mode=Window.MODE_MAXIMIZED

# The same design size as the simulator, so nothing jumps when it opens.
func _density()->void:
    if not is_inside_tree():return
    var window:=get_window()
    var ratio:=minf(window.size.x/1600.,window.size.y/900.)
    var width:=roundi(clampf(1600.*ratio,1600.,2000.)/16.)*16
    var design:=Vector2i(width,roundi(width*9./16.))
    if window.content_scale_size!=design:window.content_scale_size=design

func _read_preferences()->void:
    var store:=ConfigFile.new()
    if not staged and store.load("user://display.ini")==OK:
        for key in ["palette","accent","naming","language","localized_names","domestic_aliases","local_place_names"]:
            if store.has_section_key("flight",key):preferences[key]=store.get_value("flight",key)
    NAMES.configure(preferences)
    system_light=_light()
    C.apply_palette(system_light,int(preferences.accent))
    theme=C.theme()

func _light()->bool:
    match int(preferences.palette):
        1:return true
        2:return DisplayServer.is_dark_mode_supported() and not DisplayServer.is_dark_mode()
        3:
            var rows:Variant=JSON.parse_string(FileAccess.get_file_as_string(REG.ground()+"/airfields.json")) if not REG.ground().is_empty() else null
            if rows is Array and not rows.is_empty():return preload("res://ephemeris.gd").daylight_now(rows[0].lat,rows[0].lon)
    return false

func _process(_dt:float)->void:
    if int(preferences.palette)>=2 and Engine.get_process_frames()%60==0 and _light()!=system_light:
        system_light=not system_light
        C.apply_palette(system_light,int(preferences.accent))
        preview.restyle()
        build()

static func title_of(row:Dictionary)->String:
    if row.kind==REG.AIRCRAFT and NAMES.maker(row.id)!="":return NAMES.title(row.id)
    var names:Dictionary=row.name
    var language:=WORDS.UI.language
    if language=="zh_TW" and names.has("zh_CN") and not names.has("zh_TW"):return WORDS.UI.SCRIPT.convert(names.zh_CN,"zh_TW")
    return names.get(language,names.get("en",names.values()[0]))

static func note_of(row:Dictionary)->String:
    if row.kind==REG.AIRCRAFT:return NAMES.maker(row.id)
    if row.state==REG.State.MISSING:return row.name.get("en","")
    for map in MAPS.installed(row.folder):
        if map.id==row.id:return MAPS.extent(map)
    return ""

func ordered(kind:String)->Array:
    var rows:=REG.entries(kind).filter(func(row):return filter<0 or row.state==filter)
    # Flown types first, as they decide whether the simulator can start.
    rows.sort_custom(func(a,b):
        if (a.seat=="pilot")!=(b.seat=="pilot"):return a.seat=="pilot"
        return title_of(a).naturalnocasecmp_to(title_of(b))<0)
    return rows

func build()->void:
    if not is_inside_tree() or size.x<2.:return
    if is_instance_valid(list):scroll=list.scroll_vertical
    var focus:=get_viewport().gui_get_focus_owner()
    var focus_name:=focus.name if focus!=null and is_ancestor_of(focus) else &""
    if preview.get_parent()!=null:preview.get_parent().remove_child(preview)
    if is_instance_valid(body):
        remove_child(body)
        body.queue_free()
    body=Control.new()
    add_child(body)
    move_child(body,0)
    body.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    C.divider(body,0.,0.,size.x,size.y,C.BASE)
    if REG.entry(chosen.get_slice("/",0),chosen.get_slice("/",1)).is_empty():chosen=_first()
    _head()
    var split:=roundf(size.x*.55)
    _table(split)
    preview.position=Vector2(split+1.,HEAD)
    preview.size=Vector2(size.x-split-1.,_preview_height())
    body.add_child(preview)
    C.divider(body,split,HEAD,ROW.hair(self),size.y-HEAD-FOOT)
    detail=Control.new()
    C.place(body,detail,split+1.,HEAD,size.x-split-1.,size.y-HEAD-FOOT)
    detail.mouse_filter=Control.MOUSE_FILTER_IGNORE
    _details()
    footer=Control.new()
    C.place(body,footer,0.,size.y-FOOT,size.x,FOOT)
    _entry(split)
    var back:Control=body.find_child(focus_name,true,false) if not focus_name.is_empty() else null
    if is_instance_valid(sheet):return
    if back!=null and back.focus_mode!=Control.FOCUS_NONE:back.grab_focus()
    elif not enter_button.disabled:enter_button.grab_focus()
    elif body.find_child("Import",true,false)!=null:(body.find_child("Import",true,false) as Control).grab_focus()

func _first()->String:
    for kind in [REG.AIRCRAFT,REG.LANDSCAPE]:
        for row in ordered(kind):
            if row.state!=REG.State.MISSING:return row.key
    var all:=REG.entries()
    return all[0].key if not all.is_empty() else ""

func _head()->void:
    C.divider(body,0.,0.,size.x,HEAD-1.,C.PANEL)
    C.divider(body,0.,HEAD-1.,size.x,ROW.hair(self))
    var mark:=TextureRect.new()
    mark.texture=preload("res://aircombat.svg")
    mark.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    mark.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    C.place(body,mark,24.,11.,34.,34.)
    C.label(body,"PhysicalAirCombat",70.,8.,280.,40.,23,C.INK,1)
    var version:=C.label(body,str(ProjectSettings.get_setting("application/config/version")),size.x-430.,8.,240.,40.,16,C.MUTED,2)
    version.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    var quit:=C.button(body,WORDS.text("quit"),size.x-166.,4.,142.,48.,_quit,"ghost","close",17)
    quit.name="Quit"

func _columns(width:float)->Dictionary:
    var right:=width-EDGE
    return {"thumb":EDGE-8.,"name":EDGE+94.,"switch":right-52.,"state":right-216.,"size":right-344.,"seat":right-476.}

func _table(width:float)->void:
    var y:=HEAD+24.
    C.label(body,WORDS.say("title"),EDGE,y,360.,48.,34,C.INK,1)
    var add:=C.button(body,WORDS.say("import"),width-EDGE-196.,y,196.,48.,open_import.bind(""),"secondary","document--import",17)
    add.name="Import"
    y+=68.
    filters=Control.new()
    C.place(body,filters,EDGE,y,width-EDGE*2.,44.)
    var tally:={-1:0,REG.State.ENABLED:0,REG.State.DISABLED:0,REG.State.MISSING:0}
    for row in REG.entries():
        tally[-1]+=1
        tally[row.state]+=1
    var options:=[[-1,"all"],[REG.State.ENABLED,"enabled"],[REG.State.DISABLED,"disabled"],[REG.State.MISSING,"missing"]]
    var part:=floorf((width-EDGE*2.-3.)/4.)
    for i in 4:
        var pick:=C.button(filters,"%s  %d"%[WORDS.say(options[i][1]),tally[options[i][0]]],i*(part+1.),0.,part,44.,_filter.bind(options[i][0]),"selected" if filter==options[i][0] else "secondary","",16)
        pick.name="Filter%d"%i
        pick.alignment=HORIZONTAL_ALIGNMENT_LEFT
    y+=60.
    var at:=_columns(width)
    C.divider(body,0.,y,width,36.,C.LAYER)
    C.label(body,WORDS.say("name"),at.name,y,240.,36.,15,C.MUTED,1)
    C.label(body,WORDS.say("seat"),at.seat,y,at.size-at.seat-8.,36.,15,C.MUTED,1)
    C.label(body,WORDS.say("size"),at.size,y,at.state-at.size-28.,36.,15,C.MUTED,1).horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    C.label(body,WORDS.say("state"),at.state,y,160.,36.,15,C.MUTED,1)
    y+=36.
    list=ScrollContainer.new()
    list.name="List"
    list.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    list.follow_focus=true
    list.focus_mode=Control.FOCUS_NONE
    C.place(body,list,0.,y,width,size.y-FOOT-y)
    var content:=Control.new()
    content.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    list.add_child(content)
    var line:=0.
    for kind in [REG.LANDSCAPE,REG.AIRCRAFT]:
        var rows:=ordered(kind)
        if rows.is_empty():continue
        C.label(content,WORDS.say(kind),EDGE,line,300.,48.,17,C.INK,1)
        var active:=REG.enabled(kind).size()
        var sum:=C.label(content,WORDS.say("group_"+kind,[active,REG.readiness().pilots]),EDGE+300.,line,width-EDGE*2.-300.,48.,15,C.MUTED)
        sum.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
        line+=48.
        C.divider(content,0.,line-1.,width,ROW.hair(self))
        for row in rows:
            var item:=ROW.new()
            item.setup(row,title_of(row),note_of(row),_thumbnail(row),at)
            C.place(content,item,0.,line,width,ROW.HEIGHT)
            item.selected=row.key==chosen
            item.chosen.connect(_choose.bind(row.key))
            item.switched.connect(_switch.bind(row.key))
            line+=ROW.HEIGHT
    if line==0.:C.label(content,WORDS.say("nothing"),EDGE,24.,width-EDGE*2.,48.,17,C.MUTED)
    content.custom_minimum_size.y=line+24.
    _restore_scroll.call_deferred(list)

func _restore_scroll(view:ScrollContainer)->void:
    if is_instance_valid(view) and view.is_inside_tree():view.scroll_vertical=scroll

func _thumbnail(row:Dictionary)->Texture2D:
    if row.kind!=REG.AIRCRAFT or row.problem=="unsafe":return null
    var path:String=row.folder+"/"+row.manifest.roles.plan
    if thumbnails.has(path+row.version):return thumbnails[path+row.version]
    if not ResourceLoader.exists(path):return null
    # The drawing is many times larger than its place in a row.
    var image:Image=(load(path) as Texture2D).get_image()
    if image.is_compressed():image.decompress()
    image.convert(Image.FORMAT_RGBA8)
    image.clear_mipmaps()
    while image.get_width()>400:image.resize(image.get_width()/2,maxi(1,image.get_height()/2),Image.INTERPOLATE_BILINEAR)
    image.generate_mipmaps()
    thumbnails[path+row.version]=ImageTexture.create_from_image(image)
    return thumbnails[path+row.version]

func _filter(value:int)->void:
    if filter==value:return
    filter=value
    scroll=0
    list.scroll_vertical=0
    build()

func _choose(key:String)->void:
    if key==chosen:return
    chosen=key
    remembered=key
    remark=""
    for item in list.find_children("Row_*","Control",true,false):
        var on:bool=item.entry.key==key
        if item.selected!=on:
            item.selected=on
            item.queue_redraw()
    _details()

func _switch(key:String)->void:
    var row:=REG.entry(key.get_slice("/",0),key.get_slice("/",1))
    remark="" if REG.set_enabled(row.kind,row.id,row.state!=REG.State.ENABLED)==OK else WORDS.say("save_failed")
    build()

func current()->Dictionary:
    return REG.entry(chosen.get_slice("/",0),chosen.get_slice("/",1))

func _preview_height()->float:
    return size.y-HEAD-FOOT-322.

func _details()->void:
    for child in detail.get_children():
        detail.remove_child(child)
        child.queue_free()
    var row:=current()
    if row.is_empty():return
    preview.show_entry(row)
    var width:=detail.size.x
    var top:=_preview_height()
    var shade:=TextureRect.new()
    shade.texture=preload("res://module_card.gd").gradient(Color(C.BASE,0.),Color(C.BASE,.94))
    shade.stretch_mode=TextureRect.STRETCH_SCALE
    shade.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    shade.mouse_filter=Control.MOUSE_FILTER_IGNORE
    # Terrain under the title is too busy to read against.
    if row.kind==REG.LANDSCAPE:
        C.place(detail,shade,0.,top-200.,width,92.)
        C.divider(detail,0.,top-108.,width,108.,Color(C.BASE,.94))
    else:shade.free()
    var name_:=title_of(row)
    var px:=44
    while px>26 and C.font(1).get_string_size(name_,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>width-EDGE*2.:px-=2
    var kind:=C.label(detail,WORDS.say("one_"+row.kind),EDGE,top-104.,width-EDGE*2.,28.,17,C.PALE,1)
    kind.name="Kind"
    C.label(detail,name_,EDGE,top-78.,width-EDGE*2.,60.,px,C.INK,1).name="Title"
    C.divider(detail,0.,top,width,ROW.hair(self))
    var facts:=[[WORDS.say("state"),ROW.state_text(row)],[WORDS.say("version"),row.version],[WORDS.say("room"),String.humanize_size(row.bytes)]]
    if row.kind==REG.AIRCRAFT:facts.append([WORDS.say("seat"),WORDS.say("seat_pilot" if row.seat=="pilot" else "ai")])
    elif row.state!=REG.State.MISSING:facts.append([WORDS.say("airfields"),str(preview.map_fields.size())])
    var limit:String=row.manifest.core.get("max","")
    facts.append([WORDS.say("core"),WORDS.say("core_from",[row.manifest.core.min]) if limit.is_empty() else WORDS.say("core_range",[row.manifest.core.min,limit])])
    if row.state!=REG.State.MISSING:
        facts.append([WORDS.say("origin"),WORDS.say("bundled" if row.origin=="bundled" else "local")])
    var third:=floorf((width-EDGE*2.)/3.)
    for i in facts.size():
        var x:=EDGE+third*(i%3)
        var y:=top+20.+66.*floorf(i/3.)
        C.label(detail,facts[i][0],x,y,third-16.,22.,15,C.MUTED)
        var value:=C.label(detail,facts[i][1],x,y+23.,third-16.,28.,18,ROW.state_ink(row) if i==0 else C.INK,1 if i==0 else 0)
        value.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
        value.tooltip_text=facts[i][1]
        value.mouse_filter=Control.MOUSE_FILTER_PASS
    var message:=remark if not remark.is_empty() else WORDS.problem(row) if not row.problem.is_empty() else WORDS.say("bundled_note") if row.origin=="bundled" else str(PACK.receipt(row).get("label",""))
    if not message.is_empty():
        var words:=C.label(detail,message,EDGE,top+158.,width-EDGE*2.,64.,16,C.WARN if not row.problem.is_empty() and row.problem!="absent" else C.MUTED)
        words.name="Message"
        words.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        words.vertical_alignment=VERTICAL_ALIGNMENT_TOP
        words.max_lines_visible=3
    var y:=top+238.
    if row.state==REG.State.MISSING or row.problem=="unsafe":
        C.button(detail,WORDS.say("import"),EDGE,y,224.,48.,open_import.bind(""),"secondary","document--import",17).name="Repair"
    elif row.origin=="installed":
        var verify:=C.button(detail,WORDS.say("verify"),EDGE,y,224.,48.,_verify,"secondary","checkmark",17)
        verify.name="Verify"
        verify.disabled=checking!=null
    if row.removable:C.button(detail,WORDS.say("remove"),EDGE+236.,y,190.,48.,_ask_remove,"ghost","trash-can",17).name="Remove"

func _entry(split:float)->void:
    C.divider(footer,0.,0.,size.x,FOOT,C.PANEL)
    C.divider(footer,0.,0.,size.x,ROW.hair(self))
    var verdict:=REG.readiness()
    var icon:=TextureRect.new()
    icon.texture=C.icon("checkmark--filled" if verdict.ready else "warning--alt")
    icon.modulate=C.GOOD if verdict.ready else C.WARN
    icon.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    C.place(footer,icon,EDGE,26.,24.,24.)
    var room:=split-EDGE*2.-40.
    C.label(footer,WORDS.say("ready" if verdict.ready else "not_ready"),EDGE+40.,10.,room,28.,18,C.INK,1)
    var text:String=WORDS.say("ready_counts",[verdict.landscapes,verdict.aircraft,verdict.pilots]) if verdict.ready else WORDS.needs(verdict.lacks).replace("\n","  ")
    var reason:=C.label(footer,text,EDGE+40.,37.,room,28.,16,C.MUTED)
    reason.name="Reason"
    reason.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    reason.tooltip_text=text
    reason.mouse_filter=Control.MOUSE_FILTER_PASS
    var px:=16
    while px>13 and C.font().get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>room:
        px-=1
        reason.add_theme_font_size_override("font_size",px)
    enter_button=C.button(footer,WORDS.say("enter"),split+1.,0.,size.x-split-1.,FOOT,enter,"primary","arrow--right",23)
    enter_button.name="Enter"
    enter_button.alignment=HORIZONTAL_ALIGNMENT_LEFT
    enter_button.icon_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    enter_button.disabled=not verdict.ready
    enter_button.focus_mode=Control.FOCUS_ALL if verdict.ready else Control.FOCUS_NONE
    enter_button.tooltip_text="" if verdict.ready else text
    for state in ["normal","hover","pressed","disabled","focus"]:
        var box:=enter_button.get_theme_stylebox(state).duplicate() as StyleBoxFlat
        box.content_margin_left=EDGE
        box.content_margin_right=EDGE
        enter_button.add_theme_stylebox_override(state,box)

func enter()->void:
    # Files may have gone since the list was drawn.
    REG.refresh()
    if not REG.readiness().ready:
        build()
        return
    _open_simulator()

func _open_simulator()->void:
    if staged:return
    get_tree().change_scene_to_file.call_deferred(SIMULATOR)

func _verify()->void:
    var row:=current()
    remark=WORDS.say("verifying",[title_of(row)])
    checking=Thread.new()
    checking.start(func():
        var result:=PACK.verify(row.kind,row.id)
        _verified.call_deferred(row,result))
    _details()

func _verified(row:Dictionary,result:Dictionary)->void:
    checking.wait_to_finish()
    checking=null
    if chosen==row.key:
        remark=WORDS.say("verify_ok",[row.manifest.files.size()]) if result.ok else WORDS.say("verify_bad",[result.damaged.size()])
    _details()

func _open_sheet()->SHEET:
    if is_instance_valid(sheet):sheet.queue_free()
    sheet=SHEET.new()
    sheet.name="Sheet"
    sheet.origin=get_viewport().gui_get_focus_owner()
    add_child(sheet)
    sheet.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    sheet.closed.connect(_sheet_closed)
    return sheet

func _sheet_closed(key:String)->void:
    var back:Control=sheet.origin
    var place:=back.name if is_instance_valid(back) else &""
    sheet.hide()
    sheet.queue_free()
    sheet=null
    if not key.is_empty():
        chosen=key
        filter=-1
    remark=""
    # The files under the preview may be different ones now.
    preview.waiting=""
    preview.map_id=""
    build()
    var control:Control=body.find_child(place,true,false) if not place.is_empty() else null
    if control!=null and control.focus_mode!=Control.FOCUS_NONE:control.grab_focus()

func open_import(path:String)->void:
    if is_instance_valid(sheet) and sheet.busy():return
    _open_sheet().choose(path)

func _ask_remove()->void:
    preview._drop()
    _open_sheet().confirm_removal(current(),title_of(current()))

func _dropped(files:PackedStringArray)->void:
    if not files.is_empty():open_import(files[0])

func _quit()->void:
    if is_instance_valid(sheet) and sheet.busy():
        sheet.stop(func():get_tree().quit())
        return
    get_tree().quit()

func _notification(what:int)->void:
    if what==NOTIFICATION_WM_CLOSE_REQUEST and is_instance_valid(sheet) and sheet.busy():sheet.stop(func():get_tree().quit())

func _exit_tree()->void:
    if checking!=null:checking.wait_to_finish()
    if is_instance_valid(preview) and preview.get_parent()==null:preview.free()
