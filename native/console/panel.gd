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
var visible_picks:=0
var pick_bar:=VScrollBar.new()
var latest:Button
var viewer:=ColorRect.new()
var picture:=TextureRect.new()
var caption:=Label.new()
var muted_input:=""
var typed_source:=""
var typed_column:=-1
var resizing_bar:=false
var scroll_guard:=false
var cleared:=0
# Display-only summaries. Command names, argument schemas, examples,
# saved input and actual tool responses remain unchanged.
const CAPTIONS:={
    "Get-SimContext":"读取模拟器上下文","Get-FlightTelemetry":"读取实时飞行遥测",
    "Get-Frame":"查询同帧读数","Get-DamageReport":"生成逐部件受损报告",
    "Get-Aircraft":"查询机队性能图鉴","Get-Runway":"查询机场与跑道",
    "Get-Settings":"读取模拟器设置","Find-Manual":"检索飞行手册与键位",
    "Get-Screenshot":"截取实时 3D 画面","Export-FlightDump":"导出飞行 Dump",
    "Set-Settings":"修改模拟器设置","Set-ChartLayers":"设置航图图层","Set-FlightPlan":"修改飞行计划",
    "Invoke-Sortie":"架次起飞 / 重开","Invoke-Aircraft":"操纵飞机","Set-FlightControl":"调整飞行操纵",
    "Set-CameraView":"切换视角","Set-AIOrder":"编队指令","Set-Fault":"设置故障",
    "Get-SimRate":"查询模拟倍率","Set-SimRate":"设置模拟倍率",
    "Get-FlightPanel":"读取仪表面板","Set-FlightPanel":"设置仪表面板",
    "Get-Trials":"查询试验条件","Set-Trial":"修改试验条件","Invoke-Trial":"启动试验"}
var intro_locale:=""
const INTRO:=["Get-Command    列出命令      Get-Help Set-FlightPlan    查看参数和示例",
    "↑ ↓ 选择匹配或翻历史      Tab 补全      Enter 执行      Clear 清屏"]
const AT_REST:="Tab 补全    ↑ ↓ 历史    Ctrl+L 清屏    Esc 退出"
const PICK_HELP:="↑ ↓ 选择    Tab 接受    Shift+Tab 上一项    Esc 收起"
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
    transcript.scroll_following=false
    transcript.bbcode_enabled=false
    transcript.mouse_force_pass_scroll_events=false
    transcript.meta_clicked.connect(_open_image)
    transcript.get_v_scroll_bar().value_changed.connect(_track_scroll)
    transcript.get_v_scroll_bar().changed.connect(_output_resized)
    C.place(sheet,transcript,23.,58.,100.,100.)
    latest=C.button(sheet,"回到底部",0.,0.,118.,32.,_follow,"secondary","chevron--down",14)
    latest.name="Latest"
    latest.hide()
    pick_bar.name="MatchScroll"
    pick_bar.step=1.
    pick_bar.focus_mode=Control.FOCUS_NONE
    pick_bar.mouse_force_pass_scroll_events=false
    pick_bar.value_changed.connect(_scroll_matches)
    pick_bar.gui_input.connect(_pick_input)
    sheet.add_child(pick_bar)
    sheet.mouse_force_pass_scroll_events=false
    command.name="Command"
    command.placeholder_text="输入命令，例如 Find-Manual -Query 副翼"
    for i in 6:
        var pick:=C.button(sheet,"",55.,0.,120.,32.,_choose.bind(i),"dark","",15)
        pick.alignment=HORIZONTAL_ALIGNMENT_LEFT
        pick.add_theme_font_override("font",C.font(2))
        pick.focus_mode=Control.FOCUS_NONE
        pick.mouse_force_pass_scroll_events=false
        pick.gui_input.connect(_pick_input)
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
    command.text_changed.connect(_sync_edit)
    command.caret_changed.connect(_sync_edit)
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
    sheet.add_child(viewer)
    viewer.name="ResultImage"
    viewer.color=Color("080d14fa")
    viewer.mouse_filter=Control.MOUSE_FILTER_STOP
    viewer.mouse_force_pass_scroll_events=false
    viewer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    viewer.gui_input.connect(func(e):
        if e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]:
            _close_image()
            viewer.accept_event())
    viewer.add_child(picture)
    picture.mouse_filter=Control.MOUSE_FILTER_IGNORE
    picture.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    picture.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    picture.offset_top=50.
    picture.offset_bottom=-12.
    C.place(viewer,caption,20.,5.,120.,40.)
    caption.add_theme_color_override("font_color",Color.WHITE)
    caption.clip_text=true
    caption.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    var close:=C.button(viewer,"关闭",0.,6.,95.,36.,_close_image,"dark","close",15)
    close.name="CloseImage"
    viewer.hide()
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
    state.text="DSH    /    MCP  "+[C.UI.text("关"),C.UI.text("仅查询"),C.UI.text("查询与控制")][int(host.config.mcp_mode)]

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
    copy.size.x=95. if compact else 208.
    erase.size.x=92. if compact else 128.
    erase.icon=C.icon("renew") if not compact else null
    erase.add_theme_font_size_override("font_size",14 if compact else 15)
    erase.position.x=w-erase.size.x-14.
    copy.position.x=erase.position.x-copy.size.x-8.
    heading.size.x=minf(189.,maxf(68.,copy.position.x-30.))
    heading.text="命令行" if w<435. else "飞行控制台"
    state.visible=copy.position.x>332.
    state.size.x=maxf(0.,copy.position.x-215.)
    var bottom:=h-67.
    command.position.y=bottom
    var action_w:=(112. if w<490. else 144.) if confirm.visible else (78. if w<490. else 108.)
    var button_text:=tr(confirm.text if confirm.visible else execute.text)
    action_w=clampf(maxf(action_w,C.font(1).get_string_size(button_text,HORIZONTAL_ALIGNMENT_LEFT,-1,17).x+62.),68.,minf(216.,w*.36))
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
    latest.position=Vector2(w-latest.size.x-51.,transcript.position.y+transcript.size.y-latest.size.y-7.)
    caption.size.x=maxf(64.,w-144.)
    viewer.get_node("CloseImage").position.x=w-110.
    visible_picks=n
    first_pick=clampi(first_pick,0,maxi(0,offered.size()-n))
    pick_bar.visible=n>0 and offered.size()>n
    if pick_bar.visible:
        resizing_bar=true
        pick_bar.position=Vector2(w-40.,start+30.)
        pick_bar.size=Vector2(16.,n*33.-1.)
        pick_bar.max_value=offered.size()
        pick_bar.page=n
        pick_bar.set_value_no_signal(first_pick)
        resizing_bar=false
    _draw_matches()

func _draw_matches()->void:
    var n:=visible_picks
    for k in picks.size():
        var button:=picks[k]
        button.visible=k<n
        if k>=n:continue
        var at:=first_pick+k
        var token:=offered[at]
        button.position=Vector2(55.,hint.position.y+30.+k*33.)
        button.size=Vector2(size.x-(98. if pick_bar.visible else 80.),33.)
        var info:=router.help_for(token) if not token.begins_with("-") else {}
        var desc:=str(info.get("description",""))
        var summary:String=C.UI.text(CAPTIONS[token]) if CAPTIONS.has(token) else desc
        button.tooltip_text=desc if C.UI.language.begins_with("zh") else summary+"\n"+str(info.get("syntax",""))
        _row(button,token,summary,at)

func _scroll_matches(at:float)->void:
    if resizing_bar or offered.is_empty():return
    first_pick=clampi(roundi(at),0,maxi(0,offered.size()-visible_picks))
    _draw_matches()

func _pick_input(e:InputEvent)->void:
    if not pick_bar.visible:return
    if e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
        var rows:=maxi(1,roundi(3.*e.factor))
        pick_bar.value+=rows*(-1 if e.button_index==MOUSE_BUTTON_WHEEL_UP else 1)
        get_viewport().set_input_as_handled()
    elif e is InputEventPanGesture:
        pick_bar.value+=signf(e.delta.y)*ceilf(absf(e.delta.y))
        get_viewport().set_input_as_handled()

func _reveal_pick()->void:
    first_pick=clampi(first_pick,maxi(0,cursor-visible_picks+1),maxi(0,cursor))
    _layout()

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
        surface.content_margin_top=7.
        surface.content_margin_bottom=4.
        command.add_theme_stylebox_override(kind,surface)
    transcript.clear()
    for row in output_rows:_write(row)
    _restore_scroll.call_deferred()

func _track_scroll(at:float)->void:
    if scroll_guard or not visible:return
    var bar:=transcript.get_v_scroll_bar()
    saved_scroll=at
    follow_tail=at+bar.page>=bar.max_value-3.
    if is_instance_valid(latest):latest.visible=not follow_tail

func _output_resized()->void:
    if not is_instance_valid(latest) or not visible or scroll_guard:return
    if follow_tail:_restore_scroll.call_deferred()
    else:latest.show()

func _follow()->void:
    follow_tail=true
    saved_scroll=0.
    latest.hide()
    _restore_scroll()
    _restore_scroll.call_deferred()
    if visible:command.grab_focus()

func _close_image()->void:
    viewer.hide()
    picture.texture=null
    if visible:command.grab_focus()

func _open_image(block:Variant)->void:
    if not block is Dictionary or not block.has("attachmentId"):return
    var image:Texture2D=host.session.load_attachment_texture(block,true)
    if image==null:
        _out("无法读取原图，附件可能已被清理。",C.WARN)
        return
    picture.texture=image
    caption.text="%s    %d × %d"%[block.get("label","截屏"),image.get_width(),image.get_height()]
    viewer.show()
    command.release_focus()

func _write(row:Array)->void:
    if row.size()>2:
        var block:Dictionary=row[2]
        var texture:Texture2D=host.session.load_attachment_texture(block)
        if texture!=null:
            var w:=mini(texture.get_width(),maxi(90,int(transcript.size.x)-32))
            var h:=maxi(1,roundi(w*float(texture.get_height())/texture.get_width()))
            transcript.push_meta(block,RichTextLabel.META_UNDERLINE_NEVER,"打开原图")
            transcript.add_image(texture,w,h)
            transcript.add_text("\n")
            transcript.push_color(C.PALE)
            transcript.add_text("%s    %d × %d    查看大图\n"%[block.get("label","截屏"),block.get("width",0),block.get("height",0)])
            transcript.pop()
            transcript.pop()
            return
        transcript.push_color(C.WARN)
        transcript.add_text("图像加载失败，请检查附件是否仍然存在。\n")
        transcript.pop()
        return
    transcript.push_color([C.INK,C.PALE,C.MUTED,C.WARN,C.DANGER][row[1]])
    transcript.add_text(row[0])
    transcript.pop()

func _append(row:Array)->void:
    # Keep the scroll anchor while the reader is inspecting previous results.
    # Compact only from the head, and only while following new output.
    scroll_guard=true
    if output_rows.size()>=512 and follow_tail:
        output_rows=output_rows.slice(128)
        transcript.clear()
        for prior in output_rows:_write(prior)
    output_rows.append(row)
    _write(row)
    scroll_guard=false
    if follow_tail:_restore_scroll.call_deferred()

func _out(text:String,ink:=C.INK)->void:
    var tone:=[C.INK,C.PALE,C.MUTED,C.WARN,C.DANGER].find(ink)
    _append([text.left(65536)+("  …" if text.length()>65536 else "")+"\n",maxi(0,tone)])

func _invoked(name_:String,source:String,ok:bool)->void:
    if source=="player":return
    _out("[%s]  %s    %s"%[source.to_upper(),name_,C.UI.text("完成" if ok else "未执行")],C.MUTED if ok else C.WARN)

func clear()->void:
    cleared+=1
    _close_image()
    follow_tail=true
    saved_scroll=0.
    latest.hide()
    transcript.clear()
    output_rows.clear()
    intro_locale=C.UI.language
    _out(C.UI.text(INTRO[0]),C.PALE)
    _out(C.UI.text(INTRO[1]),C.MUTED)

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
    if not visible or (saved_scroll<0. and not follow_tail):return
    var bar:=transcript.get_v_scroll_bar()
    scroll_guard=true
    bar.value=bar.max_value if follow_tail else saved_scroll
    scroll_guard=false
    latest.visible=not follow_tail and bar.value+bar.page<bar.max_value-3.

func activate()->void:
    if C.UI.language!=intro_locale and output_rows.size()>=2:
        intro_locale=C.UI.language
        # Translate only the two built-in hints. After scrollback was
        # trimmed the first rows may be user input or historic responses.
        if str(output_rows[0][0]).begins_with("Get-Command    "):
            for i in INTRO.size():output_rows[i][0]=C.UI.text(INTRO[i])+"\n"
            transcript.clear()
            for row in output_rows:_write(row)
        _changed(command.text)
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
    if viewer.visible:_close_image()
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

func _sync_edit()->void:
    if replacing or (command.text==typed_source and command.caret_column==typed_column):return
    _changed(command.text)

func _changed(value:String)->void:
    typed_source=value
    typed_column=command.caret_column
    _drop_confirmation()
    inserted=""
    cursor=-1
    first_pick=0
    if muted_input!=value:
        muted_input=""
        history_pos=history.size()
    var left:=value.left(command.caret_column)
    var words:=left.split(" ",false)
    var help:=router.help_for(words[0]) if not words.is_empty() else {}
    offered=_options(left) if not left.strip_edges().is_empty() else PackedStringArray()
    typed=left.substr(left.rfind(" ")+1)
    if muted_input==value or (offered.size()==1 and offered[0].nocasecmp_to(typed)==0):offered.clear()
    command.preview(typed,offered[0] if not offered.is_empty() else "")
    hint.text=help.get("syntax","")
    more.text=help.get("description",AT_REST)
    if not C.UI.language.begins_with("zh") and not words.is_empty() and words[0] in CAPTIONS:
        more.text=C.UI.text(CAPTIONS[words[0]])
    more.tooltip_text=more.text
    if words.size()>1 and help.get("parameters",{}).has(words[-1]):more.text=help.parameters[words[-1]]
    if not offered.is_empty():
        hint.text=("1 / %d 个匹配    "%offered.size())+hint.text
        more.text=PICK_HELP
    _layout()

func _parts()->void:
    var left:=command.text.left(command.caret_column)
    candidates=_options(left)
    start_col=left.rfind(" ")+1
    stem=left.left(start_col)
    var end:=command.text.find(" ",command.caret_column)
    tail=command.text.substr(end) if end>=0 else ""

func _move_pick(amount:int)->void:
    if cursor<0:_parts()
    if candidates.is_empty():return
    cursor=posmod(maxi(0,cursor)+amount,candidates.size())
    if not inserted.is_empty():
        _replace()
        return
    command.preview(typed,candidates[cursor])
    var info:=router.help_for(candidates[cursor]) if start_col==0 else router.help_for(stem.get_slice(" ",0))
    hint.text="%d / %d 个匹配    %s"%[cursor+1,candidates.size(),info.get("syntax","")]
    more.text=PICK_HELP
    _reveal_pick()

func _complete(reverse:bool)->void:
    if cursor<0:
        _parts()
        if candidates.is_empty():return
        cursor=candidates.size()-1 if reverse else 0
    elif not inserted.is_empty() or reverse:
        cursor=posmod(cursor+(-1 if reverse else 1),candidates.size())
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
    typed_source=command.text
    typed_column=command.caret_column
    replacing=false
    command.preview("","")
    offered=candidates
    var name_:=inserted.get_slice(" ",0)
    var help:=router.help_for(name_)
    hint.text="%d / %d    %s"%[cursor+1,candidates.size(),help.get("syntax",name_)]
    more.tooltip_text=help.get("parameters",{}).get(token,help.get("description",""))
    more.text="↑ ↓ / Tab 切换    Esc 收起    Enter 执行"
    _reveal_pick()

func receive(e:InputEvent)->bool:
    if not e is InputEventKey:return false
    if not visible:return false
    if (e.keycode==KEY_QUOTELEFT or e.physical_keycode==KEY_QUOTELEFT) and e.alt_pressed and not e.ctrl_pressed and not e.shift_pressed:
        if e.pressed and not e.echo:hide_console()
        return true
    if not e.pressed:return false
    if viewer.visible:
        if e.keycode==KEY_ESCAPE and not e.echo:_close_image()
        return true
    if command.has_ime_text():return false
    match e.keycode:
        KEY_ESCAPE:
            if e.echo:return true
            if confirm.visible:
                _drop_confirmation()
                command.grab_focus()
            elif not offered.is_empty():
                muted_input=command.text
                _changed(command.text)
                command.grab_focus()
            else:hide_console()
        KEY_ENTER,KEY_KP_ENTER:
            if not e.echo:_submit(command.text)
        KEY_TAB:
            if command.has_ime_text() or e.alt_pressed or e.ctrl_pressed or e.meta_pressed:return false
            if not e.echo:_complete(e.shift_pressed)
        KEY_UP,KEY_DOWN:
            var step:=-1 if e.keycode==KEY_UP else 1
            if not offered.is_empty() and not e.ctrl_pressed:
                _move_pick(step)
                return true
            if history_pos==history.size():unfinished=command.text
            history_pos=clampi(history_pos+step,0,history.size())
            muted_input=unfinished if history_pos==history.size() else history[history_pos]
            command.text=muted_input
            command.caret_column=command.text.length()
            _changed(command.text)
        KEY_PAGEUP,KEY_PAGEDOWN:
            var step:=-1 if e.keycode==KEY_PAGEUP else 1
            if not offered.is_empty():_move_pick(step*visible_picks)
            else:
                var bar:=transcript.get_v_scroll_bar()
                bar.value+=step*bar.page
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
    var page_generation:=cleared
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
    if cleared!=page_generation:return
    var images:Array=result.get("attachments",[])
    result=result.duplicate()
    result.erase("attachments")
    if result.get("clear_console",false):clear()
    elif result.has("commands"):
        _out("  ·  ".join(result.commands))
        _out(result.help,C.PALE)
    elif result.has("syntax"):
        _out(result.command+"    "+result.description)
        for key in result.parameters:_out("  "+key.rpad(19)+"   "+result.parameters[key],C.MUTED)
        _out(result.example,C.PALE)
    elif result.get("ok",false):
        if images.is_empty() or not result.get("output") is Dictionary or not result.output.get("captured",false):
            _out(JSON.stringify(result,"  ",false))
        for image in images:
            if image is Dictionary and image.get("type","")=="image":_append(["",0,image])
    else:_out(str(result.get("error","执行失败")),C.DANGER)
    if command.text==submitted and session==revision:
        last_selection=Vector2i(-1,-1)
        command.clear()
        _changed("")
    if visible:command.grab_focus()
