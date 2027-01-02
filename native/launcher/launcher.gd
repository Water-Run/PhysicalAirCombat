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
const PARTS=preload("res://launcher/parts.gd")
const ROW=preload("res://launcher/row.gd")
const PREVIEW=preload("res://launcher/preview.gd")
const SHEET=preload("res://launcher/sheet.gd")
const TABS=preload("res://launcher/tabs.gd")
const NOW=preload("res://launcher/now_playing.gd")
const MUSIC=preload("res://launcher/music_panel.gd")
const LIST=preload("res://launcher/playlist.gd")
const SOUND=preload("res://menu_sound.gd")
const MOTION=preload("res://motion.gd")
const MARK=preload("res://startup_mark.gd")
const GLASS=preload("res://glass.gd")
const STORY=preload("res://wiki_history.gd")
const INSTALL=preload("res://installation.gd")
const SIMULATOR:="res://main.tscn"
# These only describe the window. Every other argument asks for something
# inside the simulator and must reach it without stopping here.
const WINDOW_FLAGS:=["--windowed","--maximized","--mobile","--offline","--launcher"]
const HEAD:=57.
const FOOT:=76.
const EDGE:=32.
const FACTS:=300.
const SECTION:=48.
const BUS:=&"LauncherMusic"
const STATES:=[-1,REG.State.ENABLED,REG.State.DISABLED,REG.State.MISSING]
# Octave groups of the four bars, in hertz.
const BANDS:=[[45.,170.],[170.,640.],[640.,2400.],[2400.,9000.]]
# Set by tests, which bring their own components and never leave the scene.
static var staged:=false
static var remembered:=""
var filter:=-1
var chosen:=""
var preferences:Dictionary={"palette":2,"accent":0}
var preview:PREVIEW
var backdrop:ColorRect
var body:Control
var list:ScrollContainer
var detail:Control
var footer:Control
var filters:TABS
var rows:Array[ROW]=[]
var sections:Dictionary={}
var content:Control
var nothing:Label
var crest:Array[Control]=[]
var now:NOW
var panel:MUSIC
var enter_button:Button
var sheet:SHEET
var scroll:=0
var remark:=""
var checking:Thread
var system_light:=false
# The page is there and takes input.
var opened:=false
var entering:=false
var mark:MARK
var music:SOUND
var playlist:LIST
var analyser:AudioEffectSpectrumAnalyzerInstance
var levels:=PackedFloat32Array([.1,.1,.1,.1])
var rng:=RandomNumberGenerator.new()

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
            GLASS.solid(get_window())
            _open_simulator()
            return
        if OS.has_feature("mobile"):REG.use_core(INSTALL.locate())
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    if not OS.has_feature("mobile"):get_window().size_changed.connect(_density,CONNECT_DEFERRED)
    rng.randomize()
    if staged:
        _read_preferences()
        playlist=LIST.new()
        _compose()
        opened=true
        return
    _begin(arguments)

# Emblem and name on the bare desktop while the components are read, then
# the page unfolds from them.
func _begin(arguments:PackedStringArray)->void:
    var window:=get_window()
    var clear:=GLASS.available()
    _density()
    if clear:GLASS.clear(window)
    else:_window(arguments)
    mark=MARK.new()
    mark.ground=0. if clear else 1.
    mark.progress=.35
    mark.z_index=200
    add_child(mark)
    # Drawn before the first long step, not after it.
    for i in 2:await get_tree().process_frame
    REG.refresh()
    _read_preferences()
    # A window that follows the display needs no more frames than it shows.
    if DisplayServer.get_name()!="headless":DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
    playlist=LIST.new()
    playlist.next(rng)
    if remembered.is_empty() and playlist.on and not playlist.playing.is_empty():remembered=REG.AIRCRAFT+"/"+playlist.playing
    music=SOUND.new()
    music.name="MenuSound"
    get_tree().root.add_child(music)
    mark.progress=1.
    while not mark.filled and not MOTION.still():await get_tree().process_frame
    if clear:
        # The small window goes away empty and comes back in full size.
        await _dim_mark(0.)
        GLASS.spread(window,_whole(arguments))
        for i in 2:await get_tree().process_frame
        _dim_mark(1.)
        await mark.fade_ground(1.)
        GLASS.solid(window,_whole(arguments))
        for i in 2:await get_tree().process_frame
        GLASS.mend(window)
    _compose()
    _listen()
    _hear()
    await _unfold()
    opened=true
    OS.low_processor_usage_mode=true
    # The simulator's scripts and textures load while the player looks
    # around, so entering does not have to wait for all of them.
    ResourceLoader.load_threaded_request(SIMULATOR)

func _dim_mark(to:float)->Signal:
    var from:=mark.modulate.a if to<1. else 0.
    MOTION.run(mark,&"dim",func(t:float):
        for item:Control in [mark.emblem,mark.word,mark.halo]:item.modulate.a=lerpf(from,to,t),MOTION.QUICK)
    return get_tree().create_timer(0. if MOTION.still() else MOTION.QUICK+.02).timeout

func _compose()->void:
    backdrop=ColorRect.new()
    C.full(self,backdrop)
    move_child(backdrop,0)
    get_window().files_dropped.connect(_dropped)
    preview=PREVIEW.new()
    chosen=remembered
    build()
    resized.connect(build,CONNECT_DEFERRED)

# The mark travels to its place in the header while the page arrives:
# list from the left, aircraft from the right, the way in from below.
func _unfold()->void:
    if MOTION.still():
        _drop_mark()
        return
    for item in crest:item.modulate.a=0.
    mark.lifted=true
    preview.held_still=true
    var top:=list.scroll_vertical
    var line:=0
    for item:Control in content.get_children():
        if not item.visible or item.position.y+item.size.y<top or item.position.y>top+list.size.y:continue
        _arrive(item,Vector2(-18.,0.),.03*line)
        line+=1
    _arrive(filters,Vector2(-18.,0.),0.)
    _arrive(preview,Vector2(26.,0.),.06)
    _arrive(detail,Vector2(0.,14.),.14)
    _arrive(footer,Vector2(0.,FOOT*.5),.10)
    await mark.travel(1.)
    _drop_mark()
    preview.held_still=false

func _arrive(item:Control,from:Vector2,delay:float)->void:
    var home:=item.position
    item.modulate.a=0.
    item.position=home+from
    MOTION.run(item,&"arrive",func(t:float):
        item.modulate.a=t
        item.position=home+from*(1.-t),MOTION.LONG,MOTION.ENTRANCE,delay)

func _drop_mark()->void:
    for item in crest:item.modulate.a=1.
    if is_instance_valid(mark):mark.queue_free()
    mark=null

# The way back: everything but the mark goes, then the window as well.
func _fold()->void:
    if is_instance_valid(panel):panel.close()
    OS.low_processor_usage_mode=false
    if ResourceLoader.load_threaded_get_status(SIMULATOR)==ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:ResourceLoader.load_threaded_request(SIMULATOR)
    mark=MARK.new()
    mark.docked=1.
    mark.lifted=true
    mark.z_index=200
    add_child(mark)
    for item in crest:item.modulate.a=0.
    preview.held_still=true
    MOTION.run(body,&"leave",func(t:float):body.modulate.a=1.-t,MOTION.SHORT,MOTION.EXIT)
    await mark.travel(0.)
    mark.lifted=false
    body.hide()
    var window:=get_window()
    if GLASS.available():
        GLASS.clear(window)
        for i in 2:await get_tree().process_frame
        await mark.fade_ground(0.)
        GLASS.gather(window,mark.area(),mark.extent())
    while ResourceLoader.load_threaded_get_status(SIMULATOR)==ResourceLoader.THREAD_LOAD_IN_PROGRESS:await get_tree().process_frame

func _whole(arguments:PackedStringArray)->bool:
    return arguments.has("--maximized") and not OS.has_feature("mobile") and not arguments.has("--mobile")

func _window(arguments:PackedStringArray)->void:
    var window:=get_window()
    if _whole(arguments):window.mode=Window.MODE_MAXIMIZED
    elif DisplayServer.get_name()!="headless" and not OS.has_feature("mobile") and not arguments.has("--mobile"):GLASS.centre(window)
    _density()

static func design_width(pixels:Vector2i,scale:float)->int:
    return roundi(clampf(minf(pixels.x,pixels.y*16./9.)/scale,1440.,2000.)/16.)*16

# One design pixel is one of the desktop at its own scale, within what the page
# needs. In a small window nothing gets smaller than elsewhere on the desktop.
func _density()->void:
    if not is_inside_tree():return
    var window:=get_window()
    var width:=design_width(window.size,GLASS.desktop_scale(window.current_screen))
    var design:=Vector2i(width,roundi(width*9./16.))
    if window.content_scale_size!=design:window.content_scale_size=design

func _read_preferences()->void:
    var store:=ConfigFile.new()
    if not staged and store.load("user://display.ini")==OK:
        for key in ["palette","accent","naming","language","localized_names","domestic_aliases","local_place_names","ui_gain","units"]:
            if store.has_section_key("flight",key):preferences[key]=store.get_value("flight",key)
    NAMES.configure(preferences)
    system_light=_light()
    C.apply_palette(system_light,int(preferences.accent))
    theme=C.theme()

# Music has its own bus while the launcher is open. The bars in the header
# read it, and nothing of this stays behind in the simulator.
func _listen()->void:
    if DisplayServer.get_name()=="headless" or AudioServer.get_bus_index(BUS)>=0:return
    AudioServer.add_bus()
    var at:=AudioServer.bus_count-1
    AudioServer.set_bus_name(at,BUS)
    var meter:=AudioEffectSpectrumAnalyzer.new()
    meter.buffer_length=.1
    meter.fft_size=AudioEffectSpectrumAnalyzer.FFT_SIZE_1024
    AudioServer.add_bus_effect(at,meter)
    analyser=AudioServer.get_bus_effect_instance(at,0) as AudioEffectSpectrumAnalyzerInstance
    music.route(BUS)

func _stop_listening()->void:
    analyser=null
    if is_instance_valid(music):music.route(&"Master")
    var at:=AudioServer.get_bus_index(BUS)
    if at>0:AudioServer.remove_bus(at)

# Brings what is heard and what is shown in line with the choice.
func _hear()->void:
    var asked:=playlist.aircraft if not playlist.random() else ""
    if playlist.playing.is_empty() or playlist.playing not in LIST.offered() or (not asked.is_empty() and playlist.playing!=asked):playlist.next(rng)
    var id:=playlist.playing if playlist.on else ""
    if is_instance_valid(music):
        music.apply({"bgm":playlist.volume,"ui_gain":float(preferences.get("ui_gain",.5))})
        if id.is_empty():music.rest()
        else:music.choose(id)
    if is_instance_valid(now):
        var row:=REG.entry(REG.AIRCRAFT,id) if not id.is_empty() else {}
        now.show_track(SOUND.TITLES.get(id,""),NAMES.short_name(id) if not row.is_empty() else "",WORDS.say("music_off"))
    if is_instance_valid(panel):panel._show()

func _skip()->void:
    playlist.next(rng)
    _hear()

func _follow_music(dt:float)->void:
    if not is_instance_valid(music) or entering:return
    var away:=get_window().mode==Window.MODE_MINIMIZED
    music.music_gain=0. if away or not playlist.on else playlist.volume
    # By lot, a theme gives way to the next one just before it starts over.
    if playlist.on and playlist.random() and music.remaining()<1.3 and LIST.offered().size()>1:_skip()
    if analyser==null or away or not get_window().has_focus():return
    var gain:=maxf(.01,music.current_music*.77)
    for i in 4:
        var heard:=analyser.get_magnitude_for_frequency_range(BANDS[i][0],BANDS[i][1]).length()/gain
        var aim:=clampf(inverse_lerp(-58.,-16.,linear_to_db(maxf(1e-6,heard))),.1,1.)
        levels[i]=lerpf(levels[i],aim,1.-exp(-dt*(26. if aim>levels[i] else 7.)))
    if is_instance_valid(now) and not now.title.is_empty():now.follow(levels)
    if is_instance_valid(panel):panel.follow(levels)

func _open_music()->void:
    if is_instance_valid(panel):
        panel.close()
        return
    panel=MUSIC.new()
    panel.name="Music"
    panel.list=playlist
    for id in LIST.offered():
        var row:=REG.entry(REG.AIRCRAFT,id)
        panel.fleet[id]=[title_of(row),PARTS.outline(row,400)]
    add_child(panel)
    panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    panel.changed.connect(func():
        _hear()
        _theme_mark())
    panel.skipped.connect(_skip)
    panel.closed.connect(_close_music)
    panel.open(Vector2(now.position.x+now.size.x,HEAD),size.y-HEAD-FOOT-8.)
    now.opened=true
    now.queue_redraw()

func _close_music()->void:
    var old:=panel
    panel=null
    now.opened=false
    now.queue_redraw()
    PARTS.focus(now)
    _dismiss(old)

# Fades out what is already no longer part of the page.
func _dismiss(item:Control)->void:
    if MOTION.still():
        item.queue_free()
        return
    item.mouse_filter=Control.MOUSE_FILTER_IGNORE
    item.set_process_unhandled_key_input(false)
    for control:Control in item.find_children("*","Control",true,false):
        control.mouse_filter=Control.MOUSE_FILTER_IGNORE
        control.focus_mode=Control.FOCUS_NONE
    MOTION.run(item,&"dismiss",func(t:float):
        item.modulate.a=1.-t
        if t>=1.:item.queue_free(),MOTION.QUICK,MOTION.EXIT)

func _light()->bool:
    match int(preferences.palette):
        1:return true
        2:return DisplayServer.is_dark_mode_supported() and not DisplayServer.is_dark_mode()
        3:
            var rows:Variant=JSON.parse_string(FileAccess.get_file_as_string(REG.ground()+"/airfields.json")) if not REG.ground().is_empty() else null
            if rows is Array and not rows.is_empty():return preload("res://ephemeris.gd").daylight_now(rows[0].lat,rows[0].lon)
    return false

func _input(event:InputEvent)->void:PARTS.heed(event)

func _process(dt:float)->void:
    if not opened:return
    _follow_music(dt)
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
    var listed:=REG.entries(kind)
    # Flown types first, as they decide whether the simulator can start.
    listed.sort_custom(func(a,b):
        if (a.seat=="pilot")!=(b.seat=="pilot"):return a.seat=="pilot"
        return title_of(a).naturalnocasecmp_to(title_of(b))<0)
    return listed

# Lays the whole page out: at the start, in another size or colour, and
# after components came or went. Everything else changes in place.
func build()->void:
    if not is_inside_tree() or size.x<2. or entering:return
    if is_instance_valid(panel):
        panel.queue_free()
        panel=null
    backdrop.color=C.BASE
    if is_instance_valid(list):scroll=list.scroll_vertical
    var focus:=get_viewport().gui_get_focus_owner()
    var focus_name:=focus.name if focus!=null and is_ancestor_of(focus) else &""
    if preview.get_parent()!=null:preview.get_parent().remove_child(preview)
    if is_instance_valid(body):
        remove_child(body)
        body.queue_free()
    body=Control.new()
    add_child(body)
    move_child(body,1)
    body.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    if REG.entry(chosen.get_slice("/",0),chosen.get_slice("/",1)).is_empty():chosen=_first()
    _head()
    var split:=roundf(size.x*.55)
    _table(split)
    preview.position=Vector2(split+1.,HEAD)
    preview.size=Vector2(size.x-split-1.,_preview_height())
    body.add_child(preview)
    C.divider(body,split,HEAD,PARTS.hair(self),size.y-HEAD-FOOT)
    detail=Control.new()
    C.place(body,detail,split+1.,HEAD,size.x-split-1.,size.y-HEAD-FOOT)
    detail.mouse_filter=Control.MOUSE_FILTER_IGNORE
    _details()
    footer=Control.new()
    C.place(body,footer,0.,size.y-FOOT,size.x,FOOT)
    _entry(split)
    _hear()
    var back:Control=body.find_child(focus_name,true,false) if not focus_name.is_empty() else null
    if is_instance_valid(sheet):return
    if back!=null and back.focus_mode!=Control.FOCUS_NONE:PARTS.focus(back)
    elif not enter_button.disabled:PARTS.focus(enter_button)
    elif body.find_child("Import",true,false)!=null:PARTS.focus((body.find_child("Import",true,false) as Control))

func _first()->String:
    for kind in [REG.AIRCRAFT,REG.LANDSCAPE]:
        for row in ordered(kind):
            if row.state!=REG.State.MISSING:return row.key
    var all:=REG.entries()
    return all[0].key if not all.is_empty() else ""

func _head()->void:
    C.divider(body,0.,0.,size.x,HEAD-1.,C.PANEL)
    C.divider(body,0.,HEAD-1.,size.x,PARTS.hair(self))
    var emblem:=TextureRect.new()
    emblem.texture=preload("res://aircombat.svg")
    emblem.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    emblem.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    emblem.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    C.place(body,emblem,24.,11.,34.,34.)
    crest.assign([emblem,C.label(body,"PhysicalAirCombat",70.,8.,280.,40.,23,C.INK,1)])
    var quit_width:=PARTS.natural(WORDS.text("quit"),17)
    var version:=C.label(body,str(ProjectSettings.get_setting("application/config/version")),size.x-quit_width-276.,8.,240.,40.,16,C.MUTED,2)
    version.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    PARTS.action(body,WORDS.text("quit"),size.x-quit_width-EDGE+13.,4.,0.,48.,_quit,"ghost","close").name="Quit"
    now=NOW.new()
    now.name="Now"
    var right:=size.x-quit_width-36.-maxf(150.,C.font(2).get_string_size(version.text,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x+44.)
    C.place(body,now,right-NOW.WIDE,4.,NOW.WIDE,48.)
    now.pressed.connect(_open_music)

func _columns(width:float)->Dictionary:
    var right:=width-EDGE
    var at:={"thumb":EDGE-8.,"name":EDGE+94.,"version":right-542.,"seat":right-419.,
        "size":right-307.,"state":right-184.,"switch":right-52.}
    # The version also stands beside the picture. A narrow window gives its place
    # to the name.
    if width<860.:at.version=at.seat
    return at

func _table(width:float)->void:
    var y:=HEAD+24.
    C.label(body,WORDS.say("title"),EDGE,y,360.,48.,34,C.INK,1)
    PARTS.action(body,WORDS.say("import"),width-EDGE-196.,y,196.,48.,open_import.bind(""),"secondary","document--import").name="Import"
    y+=68.
    filters=TABS.new()
    filters.name="Filters"
    C.place(body,filters,EDGE,y,width-EDGE*2.,44.)
    filters.fill([WORDS.say("all"),WORDS.say("enabled"),WORDS.say("disabled"),WORDS.say("missing")],STATES.find(filter))
    filters.picked.connect(func(index:int):_filter(STATES[index]))
    y+=60.
    var at:=_columns(width)
    C.divider(body,0.,y,width,36.,C.LAYER)
    C.label(body,WORDS.say("name"),at.name,y,at.version-at.name-8.,36.,15,C.MUTED,1)
    if at.version<at.seat:C.label(body,WORDS.say("version"),at.version,y,at.seat-at.version-8.,36.,15,C.MUTED,1)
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
    content=Control.new()
    content.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    list.add_child(content)
    rows.clear()
    sections.clear()
    for kind in [REG.LANDSCAPE,REG.AIRCRAFT]:
        var head:=Control.new()
        head.name="Section_"+kind
        head.mouse_filter=Control.MOUSE_FILTER_IGNORE
        C.place(content,head,0.,0.,width,SECTION)
        C.label(head,WORDS.say(kind),EDGE,0.,300.,SECTION,17,C.INK,1)
        var sum:=C.label(head,"",EDGE+300.,0.,width-EDGE*2.-300.,SECTION,15,C.MUTED)
        sum.name="Sum"
        sum.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
        C.divider(head,0.,SECTION-1.,width,PARTS.hair(self))
        sections[kind]=head
        for row in ordered(kind):
            var item:=ROW.new()
            item.setup(row,title_of(row),note_of(row),PARTS.outline(row,400),at)
            C.place(content,item,0.,0.,width,ROW.HEIGHT)
            item.mark(row.key==chosen,true)
            item.chosen.connect(_choose.bind(row.key))
            item.switched.connect(_switch.bind(row.key))
            rows.append(item)
    nothing=C.label(content,WORDS.say("nothing"),EDGE,24.,width-EDGE*2.,48.,17,C.MUTED)
    _tally(true)
    _arrange(false)
    _restore_scroll.call_deferred(list)

func _restore_scroll(view:ScrollContainer)->void:
    if not is_instance_valid(view) or not view.is_inside_tree():return
    view.scroll_vertical=scroll
    if opened:return
    # The first page may open on an aircraft further down.
    for item in rows:
        if item.selected and item.position.y+item.size.y>view.size.y:view.scroll_vertical=int(item.position.y-view.size.y*.5)

func _tally(at_once:=false)->void:
    var tally:={-1:0,REG.State.ENABLED:0,REG.State.DISABLED:0,REG.State.MISSING:0}
    for row in REG.entries():
        tally[-1]+=1
        tally[row.state]+=1
    filters.count(STATES.map(func(state):return tally[state]),at_once)
    for kind in sections:
        (sections[kind].get_node("Sum") as Label).text=WORDS.say("group_"+kind,[REG.enabled(kind).size(),REG.readiness().pilots])

# Gives every row that passes the filter its place. The others leave.
func _arrange(moving:=true)->void:
    var line:=0.
    for kind in sections:
        var members:=rows.filter(func(item):return item.entry.kind==kind)
        var kept:=members.filter(func(item):return filter<0 or item.entry.state==filter)
        _shift(sections[kind],line,not kept.is_empty(),moving)
        if not kept.is_empty():line+=SECTION
        for item in members:
            var seen:bool=item in kept
            item.focus_mode=Control.FOCUS_ALL if seen else Control.FOCUS_NONE
            item.mouse_filter=Control.MOUSE_FILTER_PASS if seen else Control.MOUSE_FILTER_IGNORE
            _shift(item,line,seen,moving)
            if seen:line+=ROW.HEIGHT
    _shift(nothing,24.,line==0.,moving)
    content.custom_minimum_size.y=line+24.

func _shift(item:Control,y:float,seen:bool,moving:bool)->void:
    if not moving or MOTION.still():
        MOTION.stop(item,&"shift")
        item.visible=seen
        item.modulate.a=1.
        item.position.y=y
        return
    if not seen and not item.visible:return
    var from:=item.position.y if item.visible else y
    var pale:=item.modulate.a if item.visible else 0.
    item.show()
    MOTION.run(item,&"shift",func(t:float):
        if seen:item.position.y=lerpf(from,y,t)
        item.modulate.a=lerpf(pale,1. if seen else 0.,t)
        if t>=1. and not seen:item.hide(),MOTION.MEDIUM if seen else MOTION.QUICK)

func _filter(value:int)->void:
    if filter==value:return
    filter=value
    filters.choose(STATES.find(value))
    list.scroll_vertical=0
    _arrange()

func _choose(key:String)->void:
    if key==chosen:return
    chosen=key
    remembered=key
    remark=""
    for item in rows:item.mark(item.entry.key==key)
    _details(true)

func _switch(key:String)->void:
    var row:=REG.entry(key.get_slice("/",0),key.get_slice("/",1))
    remark="" if REG.set_enabled(row.kind,row.id,row.state!=REG.State.ENABLED)==OK else WORDS.say("save_failed")
    if is_instance_valid(music):music.cue("choose")
    _update()

# One switch can change other components that depend on it.
func _update()->void:
    var held:Control=get_viewport().gui_get_focus_owner()
    var line:=rows.find(held)
    for item in rows:item.sync()
    _tally()
    _arrange()
    _details()
    _verdict()
    if line<0 or held.focus_mode!=Control.FOCUS_NONE:return
    # The row has left the list. Its neighbour takes the focus.
    var after:=rows.slice(line)+rows.slice(0,line)
    for item:Control in after:
        if item.focus_mode!=Control.FOCUS_NONE:
            PARTS.focus(item)
            return
    PARTS.focus(filters.tabs[filters.chosen])

func current()->Dictionary:
    return REG.entry(chosen.get_slice("/",0),chosen.get_slice("/",1))

func _preview_height()->float:
    return size.y-HEAD-FOOT-FACTS

func _details(turned:=false)->void:
    for child in detail.get_children():
        detail.remove_child(child)
        child.queue_free()
    var row:=current()
    if row.is_empty():return
    preview.show_entry(row)
    var width:=detail.size.x
    const INFO=preload("res://map_info.gd")
    var geography:bool=row.kind==REG.LANDSCAPE and row.state!=REG.State.MISSING and not preview.map_about.is_empty()
    var top:=_preview_height()-(INFO.HEIGHT if geography else 0.)
    preview.size.y=top
    var shade:=TextureRect.new()
    shade.texture=preload("res://module_card.gd").gradient(Color(C.BASE,0.),Color(C.BASE,.94))
    shade.stretch_mode=TextureRect.STRETCH_SCALE
    shade.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    shade.mouse_filter=Control.MOUSE_FILTER_IGNORE
    # Terrain under the title is too busy to read against. Below an
    # aircraft only the marks on the floor have to stand back.
    if row.kind==REG.LANDSCAPE:
        C.place(detail,shade,0.,top-200.,width,92.)
        C.divider(detail,0.,top-108.,width,108.,Color(C.BASE,.94))
    else:
        shade.texture=preload("res://module_card.gd").gradient(Color(C.CANVAS,0.),Color(C.CANVAS,.9))
        C.place(detail,shade,0.,top-150.,width,150.)
    var name_:=title_of(row)
    var px:=44
    while px>26 and C.font(1).get_string_size(name_,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>width-EDGE*2.:px-=2
    var kind:=C.label(detail,WORDS.say("one_"+row.kind),EDGE,top-104.,width-EDGE*2.,28.,17,C.PALE,1)
    kind.name="Kind"
    C.label(detail,name_,EDGE,top-78.,width-EDGE*2.,60.,px,C.INK,1).name="Title"
    C.divider(detail,0.,top,width,PARTS.hair(self))
    if geography:
        INFO.panel(detail,preview.map_about,EDGE,top,width-2.*EDGE,"",int(preferences.get("units",0)))
        top+=INFO.HEIGHT
    var facts:=[[WORDS.say("state"),ROW.state_text(row)],[WORDS.say("version"),row.version],[WORDS.say("room"),String.humanize_size(row.bytes)]]
    if row.kind==REG.AIRCRAFT:facts.append([WORDS.say("seat"),WORDS.say("seat_pilot" if row.seat=="pilot" else "ai")])
    elif row.state!=REG.State.MISSING:facts.append([WORDS.say("airfields"),str(preview.map_fields.size())])
    var limit:String=row.manifest.core.get("max","")
    var core:=WORDS.say("core_from",[row.manifest.core.min]) if limit.is_empty() else WORDS.say("core_range",[row.manifest.core.min,limit])
    if row.kind==REG.LANDSCAPE or row.state==REG.State.MISSING:facts.append([WORDS.say("core"),core])
    if row.state!=REG.State.MISSING:
        facts.append([WORDS.say("origin"),WORDS.say("bundled" if row.origin=="bundled" else "local")])
    var third:=floorf((width-EDGE*2.)/3.)
    for i in facts.size():
        var x:=EDGE+third*(i%3)
        var y:=top+20.+66.*floorf(i/3.)
        C.label(detail,facts[i][0],x,y,third-16.,22.,15,C.MUTED)
        var value:=C.label(detail,facts[i][1],x,y+23.,third-16.,28.,18,ROW.state_ink(row) if i==0 else C.INK,1 if i==0 else 0)
        value.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
        value.tooltip_text=facts[i][1] if i!=1 else WORDS.say("core")+"  "+core
        value.mouse_filter=Control.MOUSE_FILTER_PASS
    var message:=remark if not remark.is_empty() else WORDS.problem(row) if not row.problem.is_empty() else WORDS.say("bundled_note") if row.origin=="bundled" else str(PACK.receipt(row).get("label",""))
    if not message.is_empty():
        var words:=C.label(detail,message,EDGE,top+158.,width-EDGE*2.,64.,16,C.WARN if not row.problem.is_empty() and row.problem!="absent" else C.MUTED)
        words.name="Message"
        words.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        words.vertical_alignment=VERTICAL_ALIGNMENT_TOP
        words.max_lines_visible=3
    if row.kind==REG.AIRCRAFT and row.state!=REG.State.MISSING:_theme(row.id,EDGE+third*2.,top+86.,third)
    var y:=top+230.
    if row.state==REG.State.MISSING or row.problem=="unsafe":
        PARTS.action(detail,WORDS.say("import"),EDGE,y,224.,48.,open_import.bind(""),"secondary","document--import").name="Repair"
    elif row.origin=="installed":
        var verify:=PARTS.action(detail,WORDS.say("verify"),EDGE,y,224.,48.,_verify,"secondary","checkmark")
        verify.name="Verify"
        verify.disabled=checking!=null
    if row.removable:PARTS.action(detail,WORDS.say("remove"),EDGE+236.,y,0.,48.,_ask_remove,"ghost","trash-can").name="Remove"
    # Beside the buttons, where there are any.
    var free:bool=detail.get_node_or_null("Repair")==null and detail.get_node_or_null("Verify")==null and not row.removable
    _about(row,EDGE+(0. if free else 372. if row.removable else 244.),top+(196. if free else 222.),free)
    if turned and opened:
        for item:Control in detail.get_children():
            if item!=shade:MOTION.appear(item,MOTION.SHORT)

# The aircraft's own theme. One click makes it the launcher's.
func _theme(id:String,x:float,y:float,width:float)->void:
    C.label(detail,WORDS.say("theme"),x,y,width-16.,22.,15,C.MUTED)
    if not SOUND.TITLES.has(id):
        C.label(detail,WORDS.say("no_theme"),x,y+23.,width-16.,28.,18,C.MUTED)
        return
    var pick:=C.button(detail,SOUND.TITLES[id],x-7.,y+21.,minf(width+4.,C.font().get_string_size(SOUND.TITLES[id],HORIZONTAL_ALIGNMENT_LEFT,-1,18).x+50.),32.,func():
        playlist.aircraft="" if playlist.aircraft==id and playlist.on else id
        playlist.on=true
        playlist.save()
        _hear()
        _theme_mark(),"inline","volume--up",18)
    pick.name="Theme"
    pick.set_meta("id",id)
    pick.alignment=HORIZONTAL_ALIGNMENT_LEFT
    pick.icon_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    PARTS.soften(pick)
    _theme_mark()

func _theme_mark()->void:
    var pick:=detail.get_node_or_null("Theme") as Button
    if pick==null:return
    var used:bool=playlist.on and playlist.aircraft==pick.get_meta("id")
    pick.icon=C.icon("checkmark--filled" if used else "volume--up")
    pick.tooltip_text=WORDS.say("theme_used" if used else "theme_use")

# What this component is, in two or three sentences. A package can bring its own
# words as "about", by language. The bundled types open with their history.
static func about(row:Dictionary)->Array:
    var language:=WORDS.UI.language
    var own:Variant=row.manifest.get("about")
    if own is Dictionary and not own.is_empty():
        if language=="zh_TW" and own.has("zh_CN") and not own.has("zh_TW"):return ["",WORDS.UI.SCRIPT.convert(str(own.zh_CN),"zh_TW")]
        return ["",str(own.get(language,own.get("en",own.values()[0])))]
    if row.kind!=REG.AIRCRAFT:return []
    var story:=STORY.aircraft(row.id,language)
    return story[0] if not story.is_empty() else []

func _about(row:Dictionary,x:float,y:float,headed:bool)->void:
    var text:=about(row)
    var room:=detail.size.y-y-14.
    if text.is_empty():return
    var box:=Control.new()
    box.name="About"
    box.mouse_filter=Control.MOUSE_FILTER_IGNORE
    C.place(detail,box,x,y,detail.size.x-EDGE-x,room)
    var head:=0. if str(text[0]).is_empty() or not headed else 25.
    C.divider(box,0.,2.,2.,room-4.,C.PALE)
    if head>0.:C.label(box,text[0],16.,0.,box.size.x-16.,22.,15,C.PALE,1).name="Head"
    var px:=16
    while px>13 and C.font().get_multiline_string_size(text[1],HORIZONTAL_ALIGNMENT_LEFT,box.size.x-16.,px).y>(room-head):px-=1
    var words:=C.label(box,text[1],16.,head,box.size.x-16.,room-head,px,C.MUTED)
    words.name="Words"
    words.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    words.vertical_alignment=VERTICAL_ALIGNMENT_TOP
    words.max_lines_visible=maxi(1,floori((room-head+2.)/words.get_line_height()))
    words.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    words.tooltip_text=text[1]
    words.mouse_filter=Control.MOUSE_FILTER_PASS

func _entry(split:float)->void:
    C.divider(footer,0.,0.,size.x,FOOT,C.PANEL)
    C.divider(footer,0.,0.,size.x,PARTS.hair(self))
    var icon:=TextureRect.new()
    icon.name="Sign"
    icon.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    C.place(footer,icon,EDGE,26.,24.,24.)
    var room:=split-EDGE*2.-40.
    C.label(footer,"",EDGE+40.,10.,room,28.,18,C.INK,1).name="Verdict"
    var reason:=C.label(footer,"",EDGE+40.,37.,room,28.,16,C.MUTED)
    reason.name="Reason"
    reason.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    reason.mouse_filter=Control.MOUSE_FILTER_PASS
    enter_button=PARTS.action(footer,WORDS.say("enter"),split+1.,0.,size.x-split-1.,FOOT,enter,"primary","",23)
    enter_button.name="Enter"
    enter_button.set_meta("cue","confirm")
    for state in ["normal","hover","pressed","disabled","focus"]:
        var box:=enter_button.get_theme_stylebox(state).duplicate() as StyleBoxFlat
        box.content_margin_left=EDGE
        box.content_margin_right=EDGE
        enter_button.add_theme_stylebox_override(state,box)
    var arrow:=TextureRect.new()
    arrow.name="Arrow"
    arrow.texture=C.icon("arrow--right")
    arrow.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    arrow.mouse_filter=Control.MOUSE_FILTER_IGNORE
    var rest:=enter_button.size.x-EDGE-24.
    C.place(enter_button,arrow,rest,FOOT*.5-12.,24.,24.)
    var lean:=func(on:bool):
        if enter_button.disabled:return
        var from:=arrow.position.x
        MOTION.run(arrow,&"lean",func(t:float):arrow.position.x=lerpf(from,rest+(8. if on else 0.),t),MOTION.SHORT)
    enter_button.mouse_entered.connect(lean.bind(true))
    enter_button.mouse_exited.connect(lean.bind(false))
    _verdict(true)

func _verdict(at_once:=false)->void:
    var verdict:=REG.readiness()
    var sign_:=footer.get_node("Sign") as TextureRect
    var title:=footer.get_node("Verdict") as Label
    var reason:=footer.get_node("Reason") as Label
    var turned:bool=enter_button.disabled==verdict.ready
    sign_.texture=C.icon("checkmark--filled" if verdict.ready else "warning--alt")
    sign_.modulate=C.GOOD if verdict.ready else C.WARN
    title.text=WORDS.say("ready" if verdict.ready else "not_ready")
    var text:String=WORDS.say("ready_counts",[verdict.landscapes,verdict.aircraft,verdict.pilots]) if verdict.ready else WORDS.needs(verdict.lacks).replace("\n","  ")
    reason.text=text
    reason.tooltip_text=text
    var px:=16
    while px>13 and C.font().get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>reason.size.x:px-=1
    reason.add_theme_font_size_override("font_size",px)
    enter_button.disabled=not verdict.ready
    enter_button.focus_mode=Control.FOCUS_ALL if verdict.ready else Control.FOCUS_NONE
    enter_button.tooltip_text="" if verdict.ready else text
    (enter_button.get_node("Arrow") as TextureRect).modulate=Color.WHITE if verdict.ready else enter_button.get_theme_color("font_disabled_color")
    if turned and not at_once:
        for item:CanvasItem in [title,reason]:MOTION.appear(item,MOTION.MEDIUM)

func enter()->void:
    if entering:return
    # Files may have gone since the list was drawn.
    REG.refresh()
    if not REG.readiness().ready:
        build()
        return
    if staged:return
    entering=true
    await _fold()
    _stop_listening()
    if is_instance_valid(music):SOUND.handed=music
    music=null
    _open_simulator()

func _open_simulator()->void:
    if staged:return
    if ResourceLoader.load_threaded_get_status(SIMULATOR)==ResourceLoader.THREAD_LOAD_LOADED:
        get_tree().change_scene_to_packed.call_deferred(ResourceLoader.load_threaded_get(SIMULATOR))
    else:get_tree().change_scene_to_file.call_deferred(SIMULATOR)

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
        remark=WORDS.say("verify_ok",[row.manifest.files.size()]) if result.ok else WORDS.count("verify_bad",result.damaged.size(),[result.damaged.size()])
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
    var old:=sheet
    sheet=null
    _dismiss(old)
    if not key.is_empty():
        chosen=key
        filter=-1
    remark=""
    # The files under the preview may be different ones now.
    preview.waiting=""
    preview.map_id=""
    build()
    var control:Control=body.find_child(place,true,false) if not place.is_empty() else null
    if control!=null and control.focus_mode!=Control.FOCUS_NONE:PARTS.focus(control)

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
    if not staged:OS.low_processor_usage_mode=false
    if is_instance_valid(music):
        _stop_listening()
        music.queue_free()
    if is_instance_valid(preview) and preview.get_parent()==null:preview.free()
