# SPDX-License-Identifier: GPL-3.0-or-later
extends CanvasLayer
const C=preload("res://carbon.gd")
const COMMANDS=preload("res://console/commands.gd")
var router:COMMANDS
var host:Node
var sheet:=Panel.new()
var command:=preload("res://console/prompt.gd").new()
var picks:Array[Button]=[]
var offered:=PackedStringArray()
var inserted:=""
var first_pick:=0
var transcript:=RichTextLabel.new()
var hint:=Label.new()
var more:=Label.new()
var state:=Label.new()
var confirm:Button
var history:=PackedStringArray()
var history_pos:=0
var return_focus:Control
var unfinished:=""
var pending:=""
var busy:=false
var candidates:=PackedStringArray()
var cursor:=-1
var stem:=""
var start_col:=0
var tail:=""
var output_rows:Array=[]
var heading:Label

func setup(runtime:Node)->void:
    name="CommandConsole"
    layer=128
    host=runtime
    router=host.commands
    sheet.theme=C.theme()
    add_child(sheet)
    sheet.mouse_filter=Control.MOUSE_FILTER_STOP
    heading=C.label(sheet,"飞行控制台",23.,8.,175.,42.,22,C.INK,1)
    C.place(sheet,state,201.,10.,490.,38.)
    state.add_theme_font_override("font",C.font(2))
    state.add_theme_font_size_override("font_size",14)
    state.add_theme_color_override("font_color",C.PALE)
    state.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    state.clip_text=true
    var copy:=C.button(sheet,"复制 MCP 配置",0.,9.,183.,38.,_copy_mcp,"dark","link",15)
    copy.name="CopyMCP"
    C.button(sheet,"清屏",0.,9.,86.,38.,clear,"dark","renew",15).name="ClearConsole"
    C.button(sheet,"",0.,9.,43.,38.,hide_console,"ghost","close").name="Dismiss"
    transcript.add_theme_font_override("normal_font",C.font(2))
    transcript.add_theme_font_size_override("normal_font_size",15)
    transcript.selection_enabled=true
    transcript.scroll_following=true
    transcript.bbcode_enabled=false
    C.place(sheet,transcript,23.,58.,100.,100.)
    command.name="Command"
    command.placeholder_text="输入命令，例如 Find-Manual -Query 副翼"
    for i in 6:
        var pick:=C.button(sheet,"",55.,0.,120.,32.,_choose.bind(i),"dark","",15)
        pick.alignment=HORIZONTAL_ALIGNMENT_LEFT
        pick.add_theme_font_override("font",C.font(2))
        pick.focus_mode=Control.FOCUS_NONE
        pick.clip_text=true
        pick.hide()
        picks.append(pick)
    C.place(sheet,command,55.,200.,120.,45.)
    C.label(sheet,">",24.,200.,30.,45.,22,C.PALE,2).name="Prompt"
    command.text_changed.connect(func():
        if command.text!=inserted:_changed(command.text))
    command.caret_changed.connect(func():
        if command.text!=inserted or (cursor>=0 and command.caret_column!=start_col+candidates[cursor].length()):
            _changed(command.text))
    for label in [hint,more]:
        C.place(sheet,label,24.,0.,100.,29.)
        label.clip_text=true
        label.add_theme_font_size_override("font_size",15)
        label.add_theme_font_override("font",C.font(2 if label==hint else 0))
        label.add_theme_color_override("font_color",C.PALE if label==hint else C.MUTED)
    confirm=C.button(sheet,"确认执行",0.,0.,144.,45.,_confirm,"primary","checkmark",16)
    confirm.hide()
    get_viewport().size_changed.connect(_layout)
    host.config_changed.connect(func(_cfg):_badge())
    router.ran.connect(_invoked)
    host.show_console.connect(show_console)
    _palette()
    C.palette_events.changed.connect(_palette)
    _badge()
    _layout()
    clear()
    hide()

func _badge()->void:
    state.text="DSH    /    MCP  "+["关闭","仅查询","查询与控制"][int(host.config.mcp_mode)]

func _layout()->void:
    var span:=get_viewport().get_visible_rect().size
    var w:=span.x
    var h:=span.y
    sheet.size=span
    sheet.get_node("CopyMCP").position.x=w-345.
    sheet.get_node("ClearConsole").position.x=w-155.
    sheet.get_node("Dismiss").position.x=w-61.
    state.size.x=maxf(0.,w-552.)
    var bottom:=h-67.
    command.position.y=bottom
    command.size.x=w-80.-(151. if confirm.visible else 0.)
    confirm.position=Vector2(w-169.,bottom)
    sheet.get_node("Prompt").position.y=bottom
    var n:=mini(offered.size(),clampi(int((h-292.)/33.),1,picks.size()))
    var start:=bottom-68.-33.*n
    transcript.size=Vector2(w-46.,maxf(24.,start-67.))
    hint.position=Vector2(55.,start)
    more.position=Vector2(55.,bottom-35.)
    hint.size.x=w-85.
    more.size.x=w-85.
    var index:=cursor
    first_pick=clampi(index-n+1,0,maxi(0,offered.size()-n))
    for k in picks.size():
        var button:=picks[k]
        button.visible=k<n
        if k>=n:continue
        var at:=first_pick+k
        var token:=offered[at]
        button.position=Vector2(55.,start+30.+k*33.)
        button.size=Vector2(w-80.,32.)
        var info:=router.help_for(token) if token.contains("-") and not token.begins_with("-") else {}
        var desc:=str(info.get("description",""))
        button.text="  "+token.rpad(29)+"   "+desc
        C.skin(button,"selected" if index==at else "dark")
        button.add_theme_font_override("font",C.font(2))

func _choose(slot:int)->void:
    var at:=first_pick+slot
    if at>=offered.size():return
    if cursor<0:_parts()
    cursor=at
    _replace()
    command.grab_focus()

func _palette()->void:
    sheet.add_theme_stylebox_override("panel",C.rect(C.PANEL,0.,2.,C.PALE))
    for item in [heading,sheet.get_node("Prompt"),hint,more,state]:
        item.add_theme_color_override("font_color",C.INK if item==heading else C.MUTED if item==more else C.PALE)
    command.add_theme_color_override("caret_color",C.INK)
    command.syntax_highlighter.clear_highlighting_cache()
    for kind in ["normal","focus"]:
        var surface:=C.rect(C.FIELD,12.,2.,C.PALE if kind=="focus" else C.RULE)
        surface.content_margin_top=10.
        surface.content_margin_bottom=6.
        command.add_theme_stylebox_override(kind,surface)
    transcript.clear()
    for row in output_rows:_write(row)

func _write(row:Array)->void:
    transcript.push_color([C.INK,C.PALE,C.MUTED,C.WARN,C.DANGER][row[1]])
    transcript.add_text(row[0])
    transcript.pop()

func _out(text:String,ink:=C.INK)->void:
    if output_rows.size()>128:
        transcript.clear()
        output_rows.clear()
    var tone:=[C.INK,C.PALE,C.MUTED,C.WARN,C.DANGER].find(ink)
    var row:=[text.left(16000)+("  …" if text.length()>16000 else "")+"\n",maxi(0,tone)]
    output_rows.append(row)
    _write(row)

func _invoked(name_:String,source:String,ok:bool)->void:
    if source=="player":return
    _out("[%s]  %s    %s"%[source.to_upper(),name_,"完成" if ok else "未执行"],C.MUTED if ok else C.WARN)

func clear()->void:
    transcript.clear()
    output_rows.clear()
    _out("Get-Command    列出命令      Get-Help Set-FlightPlan    查看参数和示例",C.PALE)
    _out("Tab / Shift+Tab    补全      ↑ ↓    历史      Enter    执行      Esc    关闭",C.MUTED)

func _copy_mcp()->void:
    var server:=OS.get_executable_path().get_base_dir().path_join("pac_mcp"+(".exe" if OS.get_name()=="Windows" else ""))
    var cfg:={"mcpServers":{"PhysicalAirCombat":{"command":server,"args":["--session",ProjectSettings.globalize_path("user://mcp-session.json")]}}}
    DisplayServer.clipboard_set(JSON.stringify(cfg,"  "))
    _out("已复制本机 MCP 客户端配置。访问范围可在设置里的「LLM 与智能体」中调整。",C.PALE)

func show_console()->void:
    if visible:return
    return_focus=get_viewport().gui_get_focus_owner()
    if is_instance_valid(router.sim.app):
        var app=router.sim.app
        app._unlock_pointer()
        app.driver.clear_held()
        if app.mode==app.State.REPLAY and is_instance_valid(app.playback):
            app.playback.held_code=0
            app.playback.inspection.cancel()
            app.playback.set_process(false)
        if app.mode in [app.State.LOCAL,app.State.REPLAY] and is_instance_valid(app.flight):app.flight.pause(true)
    show()
    _layout()
    history_pos=history.size()
    _changed(command.text)
    command.grab_focus.call_deferred()

func hide_console()->void:
    var app=router.sim.app
    if is_instance_valid(app) and app.mode in [app.State.LOCAL,app.State.REPLAY] and is_instance_valid(app.flight):
        var replaying:bool=app.mode==app.State.REPLAY and is_instance_valid(app.playback)
        if replaying:app.playback.set_process(true)
        app.flight.pause(replaying and not app.playback.playing)
    command.release_focus()
    hide()
    _drop_confirmation()
    if is_instance_valid(return_focus) and return_focus.is_visible_in_tree():
        return_focus.grab_focus()
    return_focus=null

func _drop_confirmation()->void:
    pending=""
    if confirm.visible:
        confirm.hide()
        _layout()

func _changed(value:String)->void:
    _drop_confirmation()
    inserted=""
    cursor=-1
    var left:=value.left(command.caret_column)
    var words:=left.split(" ",false)
    var help:=router.help_for(words[0]) if not words.is_empty() else {}
    offered=router.complete(left) if not left.strip_edges().is_empty() else PackedStringArray()
    hint.text=help.get("syntax","")
    more.text=help.get("description","Tab 补全    Shift+Tab 反向补全    ↑ ↓ 历史    Ctrl+L 清屏    Esc 退出")
    if words.size()>1 and help.get("parameters",{}).has(words[-1]):more.text=help.parameters[words[-1]]
    if not offered.is_empty():
        hint.text=("%d 个匹配    "%offered.size())+hint.text
    _layout()

func _parts()->void:
    var left:=command.text.left(command.caret_column)
    candidates=router.complete(left)
    start_col=left.rfind(" ")+1
    stem=left.left(start_col)
    var end:=command.text.find(" ",command.caret_column)
    tail=command.text.substr(end) if end>=0 else ""

func _complete(reverse:bool)->void:
    if cursor<0:
        _parts()
        if candidates.is_empty():return
        cursor=candidates.size()-1 if reverse else 0
    else:cursor=posmod(cursor+(-1 if reverse else 1),candidates.size())
    _replace()

func _replace()->void:
    _drop_confirmation()
    var token:=candidates[cursor]
    inserted=stem+token+tail
    command.text=inserted
    command.caret_column=start_col+token.length()
    offered=candidates
    var name_:=inserted.get_slice(" ",0)
    var help:=router.help_for(name_)
    hint.text="%d / %d    %s"%[cursor+1,candidates.size(),help.get("syntax",name_)]
    more.text=help.get("parameters",{}).get(token,help.get("description",""))
    _layout()

func receive(e:InputEvent)->bool:
    if not e is InputEventKey:return false
    if not visible:return false
    if (e.keycode==KEY_QUOTELEFT or e.physical_keycode==KEY_QUOTELEFT) and e.alt_pressed and not e.ctrl_pressed and not e.shift_pressed:
        if e.pressed and not e.echo:hide_console()
        return true
    if not e.pressed:return false
    match e.keycode:
        KEY_ESCAPE:
            if e.echo:return true
            if confirm.visible:
                _drop_confirmation()
                command.grab_focus()
            elif cursor>=0:
                cursor=-1
                offered.clear()
                _layout()
                command.grab_focus()
            else:hide_console()
        KEY_ENTER,KEY_KP_ENTER:
            if not e.echo:_submit(command.text)
        KEY_TAB:_complete(e.shift_pressed)
        KEY_UP,KEY_DOWN:
            if history_pos==history.size():unfinished=command.text
            history_pos=clampi(history_pos+(-1 if e.keycode==KEY_UP else 1),0,history.size())
            command.text=unfinished if history_pos==history.size() else history[history_pos]
            command.caret_column=command.text.length()
            _changed(command.text)
        KEY_L:
            if not e.ctrl_pressed:return false
            clear()
        _:return false
    return true

func _confirm()->void:
    if pending!="" and command.text==pending:_submit(pending,true)

func _submit(value:String,approved:=false)->void:
    if busy or value.strip_edges().is_empty():return
    _drop_confirmation()
    busy=true
    if not approved:_out("> "+value,C.PALE)
    var result:Dictionary=await router.line(value,"player",approved)
    busy=false
    if result.get("needs_confirmation",false):
        pending=value
        _out(result.error+"。请核对后点「确认执行」。",C.WARN)
        confirm.show()
        _layout()
        return
    if history.is_empty() or history[-1]!=value:history.append(value)
    if history.size()>100:history.remove_at(0)
    history_pos=history.size()
    if result.has("attachments"):result.erase("attachments")
    if result.has("commands"):
        _out("  ·  ".join(result.commands))
        _out(result.help,C.PALE)
    elif result.has("syntax"):
        _out(result.command+"    "+result.description)
        for key in result.parameters:_out("  "+key.rpad(19)+"   "+result.parameters[key],C.MUTED)
        _out(result.example,C.PALE)
    elif result.get("ok",false):_out(JSON.stringify(result,"  ",false))
    else:_out(str(result.get("error","执行失败")),C.DANGER)
    command.clear()
    _changed("")
    if visible:command.grab_focus()
