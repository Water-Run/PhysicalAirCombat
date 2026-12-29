# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
signal open_requested
signal close_requested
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
var execute:Button
var last_selection:=Vector2i(-1,-1)
var history:=PackedStringArray()
var history_pos:=0
var saved_scroll:=-1.
var follow_tail:=true
var opened_once:=false
var session:=0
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
var typed:=""
var replacing:=false

func setup(runtime:Node)->void:
    name="CommandConsole"
    mouse_filter=Control.MOUSE_FILTER_STOP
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
        var label:=RichTextLabel.new()
        label.name="Match"
        label.mouse_filter=Control.MOUSE_FILTER_IGNORE
        label.scroll_active=false
        label.autowrap_mode=TextServer.AUTOWRAP_OFF
        label.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
        label.add_theme_font_override("normal_font",C.font(2))
        label.add_theme_font_size_override("normal_font_size",15)
        label.add_theme_stylebox_override("normal",StyleBoxEmpty.new())
        pick.add_child(label)
        pick.hide()
        picks.append(pick)
    C.place(sheet,command,55.,200.,120.,45.)
    C.label(sheet,">",24.,200.,30.,45.,22,C.PALE,2).name="Prompt"
    command.text_changed.connect(func():
        if not replacing and (cursor<0 or command.text!=inserted):_changed(command.text))
    command.caret_changed.connect(func():
        if not replacing and (cursor<0 or command.text!=inserted or command.caret_column!=start_col+candidates[cursor].length()):
            _changed(command.text))
    for label in [hint,more]:
        C.place(sheet,label,24.,0.,100.,29.)
        label.clip_text=true
        label.add_theme_font_size_override("font_size",15)
        label.add_theme_font_override("font",C.font(2 if label==hint else 0))
        label.add_theme_color_override("font_color",C.PALE if label==hint else C.MUTED)
    execute=C.button(sheet,"执行",0.,0.,108.,45.,func():_submit(command.text),"primary","arrow--right",16)
    execute.name="RunCommand"
    execute.disabled=true
    confirm=C.button(sheet,"确认执行",0.,0.,144.,45.,_confirm,"primary","checkmark",16)
    confirm.hide()
    resized.connect(_layout)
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
    var span:=size
    var w:=span.x
    var h:=span.y
    sheet.size=span
    var compact:=w<720.
    var copy:=sheet.get_node("CopyMCP") as Button
    var erase:=sheet.get_node("ClearConsole") as Button
    copy.text="MCP" if compact else "复制 MCP 配置"
    copy.tooltip_text="复制本机 MCP 配置"
    copy.size.x=95. if compact else 183.
    erase.size.x=78. if compact else 86.
    erase.position.x=w-erase.size.x-14.
    copy.position.x=erase.position.x-copy.size.x-8.
    heading.size.x=minf(174.,maxf(68.,copy.position.x-30.))
    heading.text="命令行" if w<435. else "飞行控制台"
    state.visible=copy.position.x>332.
    state.size.x=maxf(0.,copy.position.x-215.)
    var bottom:=h-67.
    command.position.y=bottom
    var action_w:=(112. if w<490. else 144.) if confirm.visible else (78. if w<490. else 108.)
    execute.visible=not confirm.visible
    execute.disabled=busy or command.text.strip_edges().is_empty()
    for button in [execute,confirm]:
        button.size.x=action_w
        button.position=Vector2(w-action_w-24.,bottom)
    command.size.x=maxf(72.,w-88.-action_w)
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
        button.tooltip_text=desc
        _row(button,token,desc,at)

func _options(left:String)->PackedStringArray:
    var result:=router.complete(left)
    if result.size()<2 or history.is_empty():return result
    # Prefer a recently used token in the same command/argument context.
    # Never complete from a raw history value outside the router's list.
    var head:=left.left(left.rfind(" ")+1).to_lower()
    var prefix:=left.substr(head.length()).to_lower()
    for i in range(history.size()-1,-1,-1):
        var recent:=history[i].to_lower()
        if not recent.begins_with(head+prefix):continue
        var word:=recent.substr(head.length()).get_slice(" ",0)
        for k in result.size():
            if result[k].to_lower()!=word:continue
            if k>0:
                var candidate:=result[k]
                result.remove_at(k)
                result.insert(0,candidate)
            return result
    return result

func _row(button:Button,token:String,desc:String,index:int)->void:
    var label:=button.get_node("Match") as RichTextLabel
    var first:=index==cursor or (cursor<0 and index==0)
    var mark:=typed.length() if token.to_lower().begins_with(typed.to_lower()) else 0
    label.clear()
    label.position=Vector2(13.,0.)
    label.size=Vector2(maxf(0.,button.size.x-24.),button.size.y)
    button.accessibility_name=token
    label.push_color(C.PALE)
    label.add_text(token.left(mark))
    label.pop()
    label.push_color(C.INK)
    label.add_text(token.substr(mark))
    label.pop()
    if size.x>=640. and desc!="":
        label.push_color(C.MUTED)
        label.add_text(" ".repeat(maxi(3,32-token.length()))+desc)
        label.pop()
    C.skin(button,"selected" if first else "dark")
    button.focus_mode=Control.FOCUS_NONE

func _choose(slot:int)->void:
    var at:=first_pick+slot
    if at>=offered.size():return
    if cursor<0:_parts()
    cursor=at
    _replace()
    command.grab_focus()

func _palette()->void:
    _remember_scroll()
    sheet.add_theme_stylebox_override("panel",C.rect(C.PANEL,0.))
    for item in [heading,sheet.get_node("Prompt"),hint,more,state]:
        item.add_theme_color_override("font_color",C.INK if item==heading else C.MUTED if item==more else C.PALE)
    command.add_theme_color_override("caret_color",C.INK)
    command.syntax_highlighter.clear_highlighting_cache()
    command.queue_redraw()
    _layout()
    for kind in ["normal","focus"]:
        var surface:=C.rect(C.FIELD,12.,2.,C.PALE if kind=="focus" else C.RULE)
        surface.content_margin_top=10.
        surface.content_margin_bottom=6.
        command.add_theme_stylebox_override(kind,surface)
    transcript.clear()
    for row in output_rows:_write(row)
    _restore_scroll.call_deferred()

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
    _out("Tab / Shift+Tab    补全      ↑ ↓    历史      Enter    执行      Esc    返回",C.MUTED)

func _copy_mcp()->void:
    var server:=OS.get_executable_path().get_base_dir().path_join("pac_mcp"+(".exe" if OS.get_name()=="Windows" else ""))
    var cfg:={"mcpServers":{"PhysicalAirCombat":{"command":server,"args":["--session",ProjectSettings.globalize_path("user://mcp-session.json")]}}}
    DisplayServer.clipboard_set(JSON.stringify(cfg,"  "))
    _out("已复制本机 MCP 客户端配置。访问范围可在设置里的「LLM 与智能体」中调整。",C.PALE)

func show_console()->void:
    open_requested.emit()

func hide_console()->void:
    if visible:close_requested.emit()

func _remember_scroll()->void:
    if not visible or not is_instance_valid(transcript) or not transcript.is_inside_tree():return
    var bar:=transcript.get_v_scroll_bar()
    saved_scroll=bar.value
    follow_tail=bar.value+bar.page>=bar.max_value-3.

func _restore_scroll()->void:
    if not visible or saved_scroll<0.:return
    var bar:=transcript.get_v_scroll_bar()
    bar.value=bar.max_value if follow_tail else saved_scroll

func activate()->void:
    show()
    _layout()
    if not opened_once:
        opened_once=true
        history_pos=history.size()
        _changed(command.text)
    _restore_scroll.call_deferred()
    command.grab_focus()
    if last_selection.x>=0 and last_selection.y<=command.text.length():
        command.select(0,last_selection.x,0,last_selection.y)

func conceal(leaving:bool)->void:
    _remember_scroll()
    if visible:
        last_selection=Vector2i(command.get_selection_from_column(),command.get_selection_to_column()) if command.has_selection() else Vector2i(-1,-1)
    if command.has_focus():command.release_focus()
    hide()
    if leaving:
        session+=1
        _drop_confirmation()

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
    offered=_options(left) if not left.strip_edges().is_empty() else PackedStringArray()
    typed=left.substr(left.rfind(" ")+1)
    command.preview(typed,offered[0] if not offered.is_empty() else "")
    hint.text=help.get("syntax","")
    more.text=help.get("description","Tab 补全    Shift+Tab 反向补全    ↑ ↓ 历史    Ctrl+L 清屏    Esc 退出")
    if words.size()>1 and help.get("parameters",{}).has(words[-1]):more.text=help.parameters[words[-1]]
    if not offered.is_empty():
        hint.text=("%d 个匹配    "%offered.size())+hint.text
    _layout()

func _parts()->void:
    var left:=command.text.left(command.caret_column)
    candidates=_options(left)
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
    replacing=true
    command.begin_complex_operation()
    command.select(0,start_col,0,command.text.length()-tail.length())
    command.insert_text_at_caret(token)
    command.caret_column=start_col+token.length()
    command.end_complex_operation()
    replacing=false
    command.preview("","")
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
        KEY_TAB:
            if command.has_ime_text() or e.alt_pressed or e.ctrl_pressed or e.meta_pressed:return false
            if not e.echo:_complete(e.shift_pressed)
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
    execute.disabled=true
    if not approved:_out("> "+value,C.PALE)
    var submitted:=command.text
    var revision:=session
    var result:Dictionary=await router.line(value,"player",approved)
    busy=false
    execute.disabled=command.text.strip_edges().is_empty()
    if result.get("needs_confirmation",false):
        if command.text!=submitted or session!=revision:return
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
    if command.text==submitted and session==revision:
        last_selection=Vector2i(-1,-1)
        command.clear()
        _changed("")
    if visible:command.grab_focus()
