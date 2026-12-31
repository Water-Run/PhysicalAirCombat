# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## The modal steps around the installer: choose a package, see what it will
## do, watch the copy, read the outcome. Also asks before a removal.
const C=preload("res://carbon.gd")
const REG=preload("res://components/registry.gd")
const PACK=preload("res://components/package.gd")
const SOURCE=preload("res://components/source.gd")
const WORDS=preload("res://launcher/words.gd")
const PARTS=preload("res://launcher/parts.gd")
const WIDE:=760.
signal closed(key:String)
var origin:Control
var card:Control
var job:RefCounted
var offered:Dictionary={}
var bar:ColorRect
var progress:Label
var changed:=""
var after_stop:Callable
var dialog:FileDialog

func _ready()->void:
    z_index=100
    mouse_filter=Control.MOUSE_FILTER_STOP
    auto_translate_mode=Node.AUTO_TRANSLATE_MODE_DISABLED
    var scrim:=ColorRect.new()
    scrim.color=Color("090b108c")
    C.full(self,scrim)
    resized.connect(_centre)

func busy()->bool:return job!=null

func _page(title:String,height:float)->void:
    if is_instance_valid(card):
        remove_child(card)
        card.queue_free()
    card=Control.new()
    card.name="Card"
    add_child(card)
    card.size=Vector2(WIDE,height)
    C.divider(card,0.,0.,WIDE,height,C.PANEL)
    var head:=C.label(card,title,EDGE,18.,WIDE-120.,44.,26,C.INK,1)
    head.name="Heading"
    head.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    _centre()

const EDGE:=28.

func _centre()->void:
    if is_instance_valid(card):card.position=((size-card.size)*.5).floor()

func _text(value:String,y:float,height:float,ink:=C.MUTED,px:=17)->Label:
    var words:=C.label(card,value,EDGE,y,WIDE-EDGE*2.,height,px,ink)
    words.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    words.vertical_alignment=VERTICAL_ALIGNMENT_TOP
    return words

# Carbon places two equal buttons along the lower edge, the main one right.
func _buttons(left:String,left_call:Callable,right:="",right_call:=Callable(),kind:="primary")->void:
    var y:=card.size.y-64.
    var half:=WIDE*.5
    var a:=C.button(card,left,0. if not right.is_empty() else half,y,half,64.,left_call,"secondary","",18)
    a.name="Left"
    a.alignment=HORIZONTAL_ALIGNMENT_LEFT
    var all:Array[Button]=[a]
    if not right.is_empty():
        var b:=C.button(card,right,half,y,half,64.,right_call,kind,"",18)
        b.name="Right"
        b.alignment=HORIZONTAL_ALIGNMENT_LEFT
        all.append(b)
    for button in card.find_children("*","Button",true,false):
        if button not in all:all.push_front(button)
    for i in all.size():
        all[i].focus_next=all[i].get_path_to(all[(i+1)%all.size()])
        all[i].focus_previous=all[i].get_path_to(all[(i-1+all.size())%all.size()])
        for side in ["left","top"]:all[i].set("focus_neighbor_"+side,all[i].focus_previous)
        for side in ["right","bottom"]:all[i].set("focus_neighbor_"+side,all[i].focus_next)
    # A destructive step never starts under the return key.
    (all[-1] if kind!="danger" else a).grab_focus()

func _close()->void:
    if job==null:closed.emit(changed)

func _unhandled_key_input(event:InputEvent)->void:
    if event.is_action_pressed("ui_cancel"):
        get_viewport().set_input_as_handled()
        if job==null:_close()
        else:job.cancel()

func choose(path:="")->void:
    if not path.is_empty():
        offer(path)
        return
    _page(WORDS.say("import"),318.)
    _text(WORDS.say("i_lead"),76.,84.)
    PARTS.action(card,WORDS.say("i_file"),EDGE,172.,240.,48.,_browse.bind(false),"secondary","document--import").name="File"
    PARTS.action(card,WORDS.say("i_folder"),EDGE+252.,172.,240.,48.,_browse.bind(true),"secondary","folder").name="Folder"
    _buttons(WORDS.say("cancel"),_close)
    (card.get_node("File") as Control).grab_focus()

func _browse(folder:bool)->void:
    if is_instance_valid(dialog):dialog.queue_free()
    dialog=FileDialog.new()
    dialog.access=FileDialog.ACCESS_FILESYSTEM
    dialog.use_native_dialog=true
    dialog.file_mode=FileDialog.FILE_MODE_OPEN_DIR if folder else FileDialog.FILE_MODE_OPEN_FILE
    dialog.title=WORDS.say("i_folder" if folder else "i_file")
    if not folder:dialog.filters=PackedStringArray(["*.zip"])
    dialog.file_selected.connect(offer)
    dialog.dir_selected.connect(offer)
    add_child(dialog)
    dialog.popup_centered(Vector2i(960,640))

func offer(path:String)->void:
    offered=PACK.plan(SOURCE.local(path))
    offered["path"]=path
    if not offered.ok:
        _failure(offered)
        return
    var m:Dictionary=offered.manifest
    var row:={"kind":m.kind,"id":m.id,"name":m.name,"state":REG.State.MISSING}
    _page(preload("res://launcher/launcher.gd").title_of(row),548.)
    var change:=WORDS.say("a_"+offered.action,[offered.replaces])
    var precedence:="" if not offered.over_bundled else WORDS.say("a_bundled_wins",[offered.replaces]) if offered.action=="older" else WORDS.say("a_over")
    var facts:=[["i_kind",WORDS.say("one_"+m.kind)+("  ·  "+WORDS.say("pilot" if m.seat=="pilot" else "ai") if m.has("seat") else "")],["version",m.version],["room",String.humanize_size(int(m.bytes))],["i_packed",String.humanize_size(offered.packed)],
        ["origin",WORDS.say("local")+"  "+offered.source],["i_license",", ".join(PackedStringArray(m.licenses))],["i_target",offered.root],["i_change",change]]
    var y:=76.
    for item in facts:
        C.label(card,WORDS.say(item[0]),EDGE,y,206.,40.,16,C.MUTED)
        var value:=C.label(card,item[1],EDGE+214.,y,WIDE-EDGE*2.-214.,40.,17,C.INK)
        value.name=item[0]
        value.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
        # The end of a path says more than its beginning.
        if item[0]=="i_target":
            while value.text.length()>8 and C.font().get_string_size(value.text,HORIZONTAL_ALIGNMENT_LEFT,-1,17).x>value.size.x:value.text="…"+value.text.substr(2)
        value.tooltip_text=item[1]
        value.mouse_filter=Control.MOUSE_FILTER_PASS
        C.divider(card,EDGE,y+41.,WIDE-EDGE*2.,PARTS.hair(self))
        y+=42.
    if not precedence.is_empty():_text(precedence,y+10.,50.,C.MUTED,16).name="Precedence"
    _buttons(WORDS.say("cancel"),_close,WORDS.say("install"),_install)

func _install()->void:
    _page(card.get_node("Heading").text,236.)
    progress=_text("",82.,30.)
    C.divider(card,EDGE,122.,WIDE-EDGE*2.,8.,C.FIELD)
    bar=C.divider(card,EDGE,122.,0.,8.,C.PALE)
    _buttons(WORDS.say("cancel"),func():job.cancel())
    job=PACK.new()
    job.finished.connect(_finished)
    job.start(SOURCE.local(offered.path),offered.root)

func _process(_dt:float)->void:
    if job==null or not is_instance_valid(progress):return
    var total:=maxi(1,job.total_bytes)
    progress.text=WORDS.say("i_copy",[String.humanize_size(job.done_bytes),String.humanize_size(int(offered.manifest.bytes))])
    bar.size.x=(WIDE-EDGE*2.)*clampf(float(job.done_bytes)/total,0.,1.)

func stop(then:Callable)->void:
    after_stop=then
    job.cancel()

func _finished(result:Dictionary)->void:
    job=null
    progress=null
    if after_stop.is_valid():
        after_stop.call()
        return
    if not result.ok:
        _failure(result)
        return
    var m:Dictionary=result.manifest
    var key:String=m.kind+"/"+m.id
    changed=key
    var row:=REG.entry(m.kind,m.id)
    var on:bool=row.state==REG.State.ENABLED
    _page(WORDS.say("i_done",[preload("res://launcher/launcher.gd").title_of(row),m.version]),220.)
    _text(WORDS.problem(row) if not row.problem.is_empty() else WORDS.say("i_on" if on else "i_off"),76.,56.)
    if on or not row.problem.is_empty():_buttons(WORDS.say("close"),_close)
    else:_buttons(WORDS.say("close"),_close,WORDS.say("i_enable"),func():
        REG.set_enabled(m.kind,m.id,true)
        _close())

func _failure(result:Dictionary)->void:
    _page(WORDS.say("i_failed"),256.)
    _text(WORDS.error(result),76.,58.,C.INK).name="Error"
    _text(WORDS.say("i_kept"),142.,30.).name="Kept"
    _buttons(WORDS.say("i_list"),_close,WORDS.say("i_again"),choose,"secondary")

# Files already removed stay removed, so this differs from a failed import.
func _stuck(result:Dictionary)->void:
    _page(WORDS.say("r_failed"),268.)
    _text(WORDS.error(result),76.,58.,C.INK).name="Error"
    _text(WORDS.say("r_rest"),138.,56.).name="Rest"
    _buttons(WORDS.say("i_list"),_close)

func confirm_removal(row:Dictionary,title:String)->void:
    _page(WORDS.say("remove_title",[title]),268.)
    _text(WORDS.say("remove_text",[row.manifest.files.size(),String.humanize_size(row.bytes)]),76.,110.)
    _buttons(WORDS.say("cancel"),_close,WORDS.say("remove"),func():
        var result:=PACK.remove(row.kind,row.id)
        changed=row.key
        if not result.ok:_stuck(result)
        elif result.kept.is_empty():_close()
        else:
            _page(title,256.)
            _text(WORDS.say("remove_kept",[result.kept]),76.,100.)
            _buttons(WORDS.say("close"),_close),"danger")

func _exit_tree()->void:
    if job!=null:
        job.cancel()
        if job.worker!=null and job.worker.is_started():job.worker.wait_to_finish()
