# SPDX-License-Identifier: GPL-3.0-or-later
extends CanvasLayer
const C=preload("res://carbon.gd")
const COMMANDS=preload("res://console/commands.gd")
var router:COMMANDS
var host:Node
var sheet:=Panel.new()
var command:=LineEdit.new()
var transcript:=RichTextLabel.new()
var hint:=Label.new()
var more:=Label.new()
var state:=Label.new()
var confirm:Button
var history:=PackedStringArray()
var history_pos:=0
var unfinished:=""
var pending:=""
var busy:=false
var candidates:=PackedStringArray()
var cursor:=-1
var stem:=""
var start_col:=0
var tail:=""
var log_entries:=0

func setup(runtime:Node)->void:
    name="CommandConsole"
    layer=128
    host=runtime
    router=host.commands
    sheet.theme=C.theme()
    sheet.add_theme_stylebox_override("panel",C.rect(Color("10151bf8"),0.,2.,C.PALE))
    add_child(sheet)
    sheet.mouse_filter=Control.MOUSE_FILTER_STOP
    C.label(sheet,"飞行控制台",23.,8.,175.,42.,22,C.INK,1)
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
    command.add_theme_font_override("font",C.font(2))
    command.add_theme_font_size_override("font_size",18)
    command.add_theme_stylebox_override("normal",C.rect(C.LAYER,12.,2.,C.RULE))
    command.add_theme_stylebox_override("focus",C.rect(C.LAYER,12.,2.,C.PALE))
    command.max_length=8192
    C.place(sheet,command,55.,200.,120.,45.)
    C.label(sheet,">",24.,200.,30.,45.,22,C.PALE,2).name="Prompt"
    command.text_changed.connect(_changed)
    command.text_submitted.connect(_submit)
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
    _badge()
    _layout()
    clear()
    hide()

func _badge()->void:
    state.text="DSH    /    MCP  "+["关闭","仅查询","查询与控制"][int(host.config.mcp_mode)]

func _layout()->void:
    var span:=get_viewport().get_visible_rect().size
    var w:=span.x
    var h:=minf(span.y,maxf(336.,span.y*.57))
    sheet.size=Vector2(w,h)
    sheet.get_node("CopyMCP").position.x=w-345.
    sheet.get_node("ClearConsole").position.x=w-155.
    sheet.get_node("Dismiss").position.x=w-61.
    state.size.x=maxf(0.,w-552.)
    transcript.size=Vector2(w-46.,h-201.)
    command.position.y=h-128.
    command.size.x=w-80.-(151. if confirm.visible else 0.)
    confirm.position=Vector2(w-169.,h-128.)
    sheet.get_node("Prompt").position.y=h-128.
    hint.position.y=h-74.
    more.position.y=h-43.
    hint.size.x=w-52.
    more.size.x=w-52.

func _out(text:String,ink:=C.INK)->void:
    if log_entries>128:
        transcript.clear()
        log_entries=0
    transcript.push_color(ink)
    transcript.add_text(text.left(16000)+("  …" if text.length()>16000 else "")+"\n")
    transcript.pop()
    log_entries+=1

func _invoked(name_:String,source:String,ok:bool)->void:
    if source=="player":return
    _out("[%s]  %s    %s"%[source.to_upper(),name_,"完成" if ok else "未执行"],C.MUTED if ok else C.WARN)

func clear()->void:
    transcript.clear()
    log_entries=0
    _out("Get-Command    列出命令      Get-Help Set-FlightPlan    查看参数和示例",C.PALE)
    _out("Tab / Shift+Tab    补全      ↑ ↓    历史      Enter    执行      Esc    关闭",C.MUTED)

func _copy_mcp()->void:
    var server:=OS.get_executable_path().get_base_dir().path_join("pac_mcp"+(".exe" if OS.get_name()=="Windows" else ""))
    var cfg:={"mcpServers":{"PhysicalAirCombat":{"command":server,"args":["--session",ProjectSettings.globalize_path("user://mcp-session.json")]}}}
    DisplayServer.clipboard_set(JSON.stringify(cfg,"  "))
    _out("已复制本机 MCP 客户端配置。访问范围可在设置里的「LLM 与智能体」中调整。",C.PALE)

func show_console()->void:
    if is_instance_valid(router.sim.app):
        var app=router.sim.app
        app._unlock_pointer()
        app.driver.clear_held()
    show()
    _layout()
    history_pos=history.size()
    _changed(command.text)
    command.grab_focus.call_deferred()

func hide_console()->void:
    command.release_focus()
    hide()
    _drop_confirmation()

func _drop_confirmation()->void:
    pending=""
    if confirm.visible:
        confirm.hide()
        _layout()

func _changed(value:String)->void:
    _drop_confirmation()
    cursor=-1
    var words:=value.split(" ",false)
    var id:=COMMANDS.lookup(words[0]) if not words.is_empty() else ""
    var hits:=router.complete(value)
    hint.text="    ".join(hits)
    if id=="":
        more.text="输入 Get-Help 和命令名查看示例。支持引号、负数和 JSON 数组。"
    else:
        var help:=router.describe(id)
        if hits.is_empty():hint.text=help.syntax
        more.text=help.description
        if words.size()>1 and help.parameters.has(words[-1]):more.text=help.parameters[words[-1]]

func _complete(reverse:bool)->void:
    if cursor<0:
        var left:=command.text.left(command.caret_column)
        candidates=router.complete(left)
        if candidates.is_empty():return
        start_col=left.rfind(" ")+1
        stem=left.left(start_col)
        tail=command.text.substr(command.caret_column)
        cursor=candidates.size()-1 if reverse else 0
    else:cursor=posmod(cursor+(-1 if reverse else 1),candidates.size())
    var token:=candidates[cursor]
    command.text=stem+token+tail
    command.caret_column=start_col+token.length()
    _changed_suggestion()

func _changed_suggestion()->void:
    _drop_confirmation()
    var pos:=cursor
    _changed(command.text)
    cursor=pos
    hint.text="%d / %d    %s"%[cursor+1,candidates.size(),"    ".join(candidates.slice(cursor,cursor+6))]

func receive(e:InputEvent)->bool:
    if not e is InputEventKey:return false
    if e.keycode==KEY_QUOTELEFT or e.physical_keycode==KEY_QUOTELEFT:
        if e.pressed and not e.echo:
            if visible:hide_console()
            else:show_console()
        return true
    if not visible or not e.pressed:return false
    match e.keycode:
        KEY_ESCAPE:hide_console()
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
