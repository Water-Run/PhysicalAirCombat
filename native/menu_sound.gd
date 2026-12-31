# SPDX-License-Identifier: GPL-3.0-or-later
extends Node
## UI and navigation cues never enter the aircraft's acoustic model.
const ROOT:="res://menu_audio/"
const VOLUME:={"focus":.14,"choose":.41,"confirm":.57,"return":.43,"denied":.42,"connect":.42,
    "unplug":.53,"arm":.32,"pause":.44}
const TITLES:={"F-20":"Pacific Run","MiG-29A":"Cold Ramp","F-15C":"High Sun","J-7G":"Delta Dawn",
    "J-10A":"Updraft",
    "J-8I":"White Spear",
    "F-CK-1A":"Island Current",
    "B737-800":"Min River Morning",
    "F-5A":"Glass Arrow",
    "J-12":"Little Gale",
    "Trident-1E":"Silver Meridian",
    "Tu-154":"Snowlight",
    "A340-313":"Over the Pole",
    "H-6N":"River and Sea",
    "B-52H":"Stratosphere",
    "Lightning-F6":"North Sea Cumulus",
    "Mirage-2000-5":"Ligne d’azur",
    "An-22":"Northern Cargo"}
# The original lobby composition was also used for the H-6N.
# Keep its own player selection even when sharing the encoded stream.
const LOBBY:="lobby"
# The theme that plays while the simulator opens. The launcher leaves its
# player here, so the music does not break off between two scenes.
static var handed:Node
var decks:Array[AudioStreamPlayer]=[]
var primary:=-1
var selected:=""
var levels:=[0.,0.,0.]
var clicks:Array[AudioStreamPlayer]=[]
var samples:Dictionary={}
var audio_pointer:=0
var duck_target:=1.
var current_music:=0.
var music_gain:=.25
var cue_gain:=.50
var last_ring:=-1000
var last_action:=-1000
var duck:=1.
var in_menu:=false
var quiet_focus_until:=0

func _ready()->void:
    for i in 3:
        var player:=AudioStreamPlayer.new()
        player.volume_db=-80.
        add_child(player)
        decks.append(player)
    for i in 6:
        var channel:=AudioStreamPlayer.new()
        add_child(channel)
        clicks.append(channel)
    for key in VOLUME:
        samples[key]=load(ROOT+key+".wav")
    get_tree().node_added.connect(_attached)
    Input.joy_connection_changed.connect(_device)

static func take()->Node:
    var player:=handed
    handed=null
    return player if is_instance_valid(player) else new()

func apply(options:Dictionary)->void:
    music_gain=clampf(options.get("bgm",.25),0.,1.)
    cue_gain=clampf(options.get("ui_gain",.5),0.,1.)

func _device(_id:int,connected:bool)->void:
    cue("connect" if connected else "unplug")

func _attached(object:Node)->void:
    if object is BaseButton and not object.has_meta("audible_ui"):
        object.set_meta("audible_ui",true)
        object.mouse_entered.connect(_focus.bind(object))
        object.focus_entered.connect(_focus.bind(object))
        object.button_down.connect(_activate.bind(object))
        if object is OptionButton:
            object.item_selected.connect(_select)
    if object is LineEdit:
        object.focus_entered.connect(_focus.bind(object))

func _focus(control:Control)->void:
    var now:=Time.get_ticks_msec()
    if now<quiet_focus_until or now-last_ring<91 or now-last_action<122:return
    if OS.has_feature("mobile") or not control.is_visible_in_tree():return
    if control is BaseButton and control.disabled:return
    last_ring=now
    cue("focus")

func _select(_value:int)->void:
    cue("choose")

func _activate(control:BaseButton)->void:
    if control.disabled:
        cue("denied")
        return
    var key:String=control.get_meta("cue","choose" if in_menu else "arm")
    if control is OptionButton:key="arm"
    cue(key)

func cue(kind:String)->void:
    if not samples.has(kind) or cue_gain<.0001:return
    if kind!="focus":
        last_action=Time.get_ticks_msec()
        quiet_focus_until=last_action+173
    var voice:=clicks[audio_pointer]
    audio_pointer=(audio_pointer+1)%clicks.size()
    voice.stream=samples[kind]
    voice.volume_db=linear_to_db(float(VOLUME[kind])*cue_gain)
    voice.play()
    if kind in ["confirm","denied","connect","unplug"]:duck_target=.62

func choose(key:String)->void:
    if key!=LOBBY and not TITLES.has(key):return
    in_menu=true
    quiet_focus_until=Time.get_ticks_msec()+236
    if key==selected and primary>=0:return
    selected=key
    for i in decks.size():
        if decks[i].playing and decks[i].get_meta("track","")==key:
            primary=i
            return
    var next:=0
    for i in decks.size():
        if levels[i]<levels[next]:next=i
    var file:="H-6N" if key==LOBBY else key
    var sound:AudioStreamOggVorbis=load(ROOT+file+".ogg")
    sound.loop=true
    decks[next].volume_db=-80.
    decks[next].stream=sound
    decks[next].set_meta("track",key)
    levels[next]=0.
    primary=next
    decks[next].play()

# Fades the music out. Cues stay as they are.
func rest()->void:
    selected=""
    primary=-1

# Seconds until the current theme starts over.
func remaining()->float:
    if primary<0 or not decks[primary].playing:return INF
    return decks[primary].stream.get_length()-decks[primary].get_playback_position()

func route(bus:StringName)->void:
    for player in decks:player.bus=bus

func enter_flight()->void:
    in_menu=false
    selected=""
    primary=-1
    quiet_focus_until=Time.get_ticks_msec()+721

func _process(dt:float)->void:
    # Keep the original per-airframe compositions. Follow UI transients
    # with a short attack and slower release; fast browsing can have three
    # crossfades at once, so normalize by the sum of squared gains.
    duck=lerpf(duck,duck_target,1.-exp(-dt*(63. if duck>duck_target else 6.)))
    duck_target=move_toward(duck_target,1.,dt*1.37)
    current_music=lerpf(current_music,music_gain,1.-exp(-dt*16.))
    if music_gain==0.:current_music=0.
    var energy:=0.
    for i in decks.size():
        if not decks[i].playing:continue
        var rise:=1./1.275
        var fall:=1./1.275 if in_menu else 1./.446
        levels[i]=move_toward(levels[i],1. if i==primary else 0.,dt*(rise if i==primary else fall))
        var gain:=sin(float(levels[i])*PI*.5)
        energy+=gain*gain
        if i!=primary and levels[i]<=0.:
            decks[i].stop()
    var master:=current_music*duck*.77/sqrt(maxf(1.,energy))
    if get_tree().get_first_node_in_group("engine_audition")!=null:master*=.07
    for i in decks.size():
        if decks[i].playing:
            var strength:=sin(float(levels[i])*PI*.5)*master
            decks[i].volume_db=linear_to_db(maxf(.00001,strength))

func flush()->void:
    in_menu=false
    primary=-1
    selected=""
    for player in decks:
        player.stop()
        player.stream=null
    for player in clicks:
        player.stop()
        player.stream=null
    samples.clear()
