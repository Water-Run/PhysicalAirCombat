# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
signal open_requested
signal close_requested
const C=preload("res://carbon.gd")
const COMMANDS=preload("res://console/commands.gd")
const APPROVAL=preload("res://dsh/dsh_approval.gd")
const SYNTAX=preload("res://console/syntax.gd")
const MOTION=preload("res://motion.gd")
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
var pick_marker:=ColorRect.new()
var marker_index:=-1
var marker_y:=-1.
var argument_help:={}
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
const MAX_ROWS:=512
var last_result:=""
var copy_result:Button
var find_output:Button
var find_history:Button
var finder:=Panel.new()
var query:=LineEdit.new()
var match_status:Label
var previous:Button
var next:Button
var close_find:Button
var history_choice:Button
var searching_history:=false
var matches:=PackedStringArray()
var match_index:=0
var hit_rows:=PackedInt32Array()
var hit_column:=-1
var hit_character:=-1
# Display-only summaries. Command names, argument schemas, examples,
# saved input and actual tool responses remain unchanged.
const CAPTIONS:=COMMANDS.CAPTIONS
var intro_locale:=""
const INTRO:=["Get-Command    列出命令      Get-Help Set-FlightPlan    查看参数和示例",
    "Get-SimContext    当前场景      Get-Frame -Find fuel    同帧燃油读数"]
const AT_REST:="Tab 补全    ↑ ↓ 历史    Ctrl+F 查找输出    Ctrl+R 搜索历史    Ctrl+L 清屏    Esc 退出"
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
var pending_target:={}
var busy:=false
enum {IDLE,RUNNING,CONFIRMATION,SUCCEEDED,FAILED}
var outcome:=IDLE
var outcome_text:=""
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
    find_output=C.button(sheet,"查找",0.,9.,78.,38.,_open_find.bind(false),"dark","",15)
    find_output.name="FindOutput"
    find_output.tooltip_text="查找输出  ·  Ctrl+F"
    find_history=C.button(sheet,"历史",0.,9.,78.,38.,_open_find.bind(true),"dark","",15)
    find_history.name="FindHistory"
    find_history.tooltip_text="搜索命令历史  ·  Ctrl+R"
    copy_result=C.button(sheet,"",0.,9.,42.,38.,_copy_result,"dark","copy",15)
    copy_result.name="CopyResult"
    copy_result.tooltip_text="复制上一次命令的完整文字结果"
    copy_result.accessibility_name=copy_result.tooltip_text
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
        var surface:=C.rect(C.FLOATING)
        pick.add_theme_stylebox_override("normal",surface)
        pick.add_theme_stylebox_override("hover",surface)
        pick.mouse_entered.connect(_tint_pick.bind(pick,true))
        pick.mouse_exited.connect(_tint_pick.bind(pick,false))
        var label:=RichTextLabel.new()
        label.name="Match"
        label.auto_translate_mode=Node.AUTO_TRANSLATE_MODE_DISABLED
        label.mouse_filter=Control.MOUSE_FILTER_IGNORE
        label.scroll_active=false
        label.autowrap_mode=TextServer.AUTOWRAP_OFF
        label.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
        label.add_theme_font_override("normal_font",C.font(2))
        label.add_theme_font_size_override("normal_font_size",15)
        label.add_theme_stylebox_override("normal",StyleBoxEmpty.new())
        pick.add_child(label)
        var accept:=C.label(pick,"Tab",0.,0.,52.,32.,13,C.PALE,2)
        accept.name="Accept"
        accept.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
        pick.hide()
        picks.append(pick)
    pick_marker.name="ActiveMatch"
    pick_marker.mouse_filter=Control.MOUSE_FILTER_IGNORE
    pick_marker.size=Vector2(4.,25.)
    pick_marker.hide()
    sheet.add_child(pick_marker)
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
    _setup_finder()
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
    var close:=C.button(viewer,"关闭图片",0.,6.,118.,36.,_close_image,"dark","close",15)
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

func _setup_finder()->void:
    finder.name="ConsoleSearch"
    sheet.add_child(finder)
    finder.hide()
    finder.mouse_filter=Control.MOUSE_FILTER_STOP
    query.name="Query"
    query.clear_button_enabled=true
    query.add_theme_font_size_override("font_size",16)
    C.place(finder,query,12.,9.,160.,38.)
    query.text_changed.connect(_query_changed)
    match_status=C.label(finder,"",0.,9.,98.,38.,14,C.MUTED)
    previous=C.button(finder,"上一条",0.,9.,84.,38.,_find_next.bind(-1),"dark","",14)
    next=C.button(finder,"下一条",0.,9.,84.,38.,_find_next.bind(1),"dark","",14)
    close_find=C.button(finder,"",0.,9.,38.,38.,_close_find,"ghost","close")
    close_find.tooltip_text="关闭搜索  ·  Esc"
    history_choice=C.button(finder,"",12.,52.,200.,40.,_load_history,"selected","",15)
    history_choice.name="HistoryChoice"
    history_choice.auto_translate_mode=Node.AUTO_TRANSLATE_MODE_DISABLED
    history_choice.alignment=HORIZONTAL_ALIGNMENT_LEFT
    history_choice.add_theme_font_override("font",C.font(2))
    history_choice.tooltip_text="点选或按 Enter 填入命令行，不会直接执行。"
    for button in [previous,next,close_find,history_choice]:
        button.focus_mode=Control.FOCUS_NONE
    command.focus_entered.connect(func():
        if finder.visible:_close_find())

func _layout_finder(w:float)->void:
    finder.size=Vector2(w,98. if searching_history else 56.)
    history_choice.size.x=maxf(1.,w-24.)
    close_find.position.x=w-50.
    next.position.x=w-138.
    previous.position.x=w-226.
    match_status.visible=w>=520.
    match_status.position.x=w-331.
    query.size.x=maxf(60.,w-(350. if match_status.visible else 243.))

func _open_find(in_history:bool)->void:
    _drop_confirmation()
    searching_history=in_history
    history_choice.visible=in_history
    query.placeholder_text="搜索历史，Enter 填入" if in_history else "查找输出，Enter 下一处"
    query.accessibility_name=query.placeholder_text
    query.text=""
    finder.show()
    _layout_finder(size.x)
    query.grab_focus()
    _query_changed("")

func _close_find()->void:
    finder.hide()
    matches.clear()
    if hit_character>=0:_paint_output()
    hit_rows.clear()
    hit_column=-1
    if visible and not viewer.visible:command.grab_focus()

func _query_changed(value:String)->void:
    matches.clear()
    match_index=0
    hit_rows.clear()
    hit_column=-1
    if searching_history:
        for i in range(history.size()-1,-1,-1):
            if (value.is_empty() or history[i].findn(value)>=0) and not matches.has(history[i]):
                matches.append(history[i])
    elif not value.is_empty():
        for i in output_rows.size():
            if str(output_rows[i][0]).findn(value)>=0:hit_rows.append(i)
    _find_next(0)

func _find_next(delta:int)->void:
    if searching_history:
        var n:=matches.size()
        match_index=posmod(match_index+delta,n) if n>0 else 0
        history_choice.disabled=n==0
        history_choice.text=matches[match_index] if n else "没有匹配的命令"
        match_status.text="%d / %d"%[match_index+1,n] if n else "无匹配"
        previous.disabled=n<2
        next.disabled=n<2
    else:
        var n:=hit_rows.size()
        if n:
            var row:=hit_rows[match_index]
            var content:=str(output_rows[row][0])
            if hit_column<0:
                hit_column=content.rfindn(query.text) if delta<0 else content.findn(query.text)
            elif delta<0:
                hit_column=content.rfindn(query.text,hit_column-1) if hit_column>0 else -1
            else:
                hit_column=content.findn(query.text,hit_column+query.text.length())
            if hit_column<0:
                match_index=posmod(match_index+delta,n)
                row=hit_rows[match_index]
                content=str(output_rows[row][0])
                hit_column=content.rfindn(query.text) if delta<0 else content.findn(query.text)
            _paint_output(row)
            _reveal_hit.call_deferred()
        elif hit_character>=0:_paint_output()
        match_status.text="%d / %d"%[match_index+1,n] if n else "输出" if query.text.is_empty() else "无匹配"
        previous.disabled=n==0
        next.disabled=n==0
    if finder.visible:query.grab_focus()

func _paint_output(hit:=-1)->void:
    scroll_guard=true
    transcript.clear()
    hit_character=-1
    for i in output_rows.size():
        if i==hit:hit_character=transcript.get_total_character_count()+hit_column
        _write(output_rows[i],hit_column if i==hit else -1)
    scroll_guard=false
    _restore_scroll.call_deferred()

func _reveal_hit()->void:
    if not finder.visible or hit_character<0:return
    var line:=transcript.get_character_line(hit_character)
    if line<0:return
    transcript.scroll_to_line(maxi(0,line-2))
    _track_scroll(transcript.get_v_scroll_bar().value)

func _load_history()->void:
    if matches.is_empty():return
    var picked:=matches[match_index]
    _close_find()
    # One undo returns the original draft. Enter here never dispatches.
    command.begin_complex_operation()
    command.select_all()
    command.insert_text_at_caret(picked)
    command.end_complex_operation()
    muted_input=picked
    _changed(picked)

func _copy_result()->void:
    if last_result.is_empty():return
    DisplayServer.clipboard_set(last_result)
    copy_result.tooltip_text="已复制完整结果"

func stage(line:String)->bool:
    if busy or not command.text.is_empty() or not pending.is_empty() or viewer.visible or finder.visible:return false
    var spec:=router.parse(line)
    if not spec.ok or not spec.has("id"):return false
    command.text=line
    command.caret_column=line.length()
    last_selection=Vector2i(-1,-1)
    muted_input=line
    _changed(line)
    return true

func _layout()->void:
    var span:=size
    var w:=span.x
    var h:=span.y
    sheet.size=span
    var compact:=w<920.
    var copy:=sheet.get_node("CopyMCP") as Button
    var erase:=sheet.get_node("ClearConsole") as Button
    copy.text="MCP" if compact else "复制 MCP 配置"
    copy.tooltip_text="复制本机 MCP 配置"
    copy.size.x=95. if compact else 208.
    copy.visible=w>=545.
    erase.size.x=92. if compact else 128.
    erase.icon=C.icon("renew") if not compact else null
    erase.add_theme_font_size_override("font_size",14 if compact else 15)
    erase.position.x=w-erase.size.x-14.
    copy.position.x=erase.position.x-copy.size.x-8.
    var right:=copy.position.x if copy.visible else erase.position.x
    for b in [copy_result,find_history,find_output]:
        if b!=copy_result:b.size.x=68. if compact else 82.
        right-=b.size.x+6.
        b.position.x=right
    heading.size.x=minf(170.,maxf(0.,right-30.))
    heading.text="命令行" if right<175. else "飞行控制台"
    state.visible=right>345.
    state.size.x=maxf(0.,right-215.)
    _layout_finder(w)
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
    viewer.get_node("CloseImage").position.x=w-133.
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
        var desc:=str(argument_help.get(token,info.get("description","")))
        var summary:=C.UI.text(str(CAPTIONS.get(token,desc)))
        button.tooltip_text=desc if C.UI.language.begins_with("zh") else summary+"\n"+str(info.get("syntax",""))
        _row(button,token,summary,at)
    _show_marker()

# The highlighted text, click targets and Tab always follow the new cursor
# immediately. Only the small left indicator moves between adjacent rows.
func _show_marker()->void:
    var index:=maxi(0,cursor)
    var slot:=index-first_pick
    if slot<0 or slot>=visible_picks or not is_visible_in_tree():
        _hide_marker()
        return
    var target:=picks[slot].position+Vector2(0.,4.)
    if marker_y==target.y and marker_index==index and pick_marker.visible:return
    var from:=target.y
    if pick_marker.visible and abs(index-marker_index)==1 and absf(target.y-pick_marker.position.y)<=66.:
        from=clampf(pick_marker.position.y,picks[0].position.y+4.,picks[visible_picks-1].position.y+4.)
    marker_index=index
    marker_y=target.y
    pick_marker.color=C.PALE
    pick_marker.position=Vector2(target.x,from)
    pick_marker.show()
    MOTION.run(pick_marker,&"move",func(t:float):
        pick_marker.position.y=roundf(lerpf(from,target.y,t))
        pick_marker.size.x=roundf(lerpf(7.,4.,t)),MOTION.QUICK)

func _hide_marker()->void:
    MOTION.stop(pick_marker,&"move")
    marker_index=-1
    marker_y=-1.
    pick_marker.hide()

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
    var head:=left.left(_token_start(left)).to_lower()
    var prefix:=left.substr(head.length()).to_lower()
    for i in range(history.size()-1,-1,-1):
        var recent:=history[i].to_lower()
        if not recent.begins_with(head+prefix):continue
        var word:=recent.substr(head.length()).replace("\t"," ").get_slice(" ",0)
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
    var accept:=button.get_node("Accept") as Label
    accept.visible=first and button.size.x>=360. and inserted.is_empty()
    accept.position.x=button.size.x-68.
    accept.add_theme_color_override("font_color",SYNTAX.ink(SYNTAX.COMMAND))
    label.clear()
    label.position=Vector2(13.,0.)
    label.size=Vector2(maxf(0.,button.size.x-(82. if accept.visible else 24.)),button.size.y)
    button.accessibility_name=token
    label.push_color(SYNTAX.ink(SYNTAX.PREFIX))
    label.add_text(token.left(mark))
    label.pop()
    label.push_color(SYNTAX.ink(SYNTAX.role_for(token)))
    label.add_text(token.substr(mark))
    label.pop()
    if size.x>=640. and desc!="":
        label.push_color(SYNTAX.ink(SYNTAX.SYMBOL))
        label.add_text(" ".repeat(maxi(3,32-token.length()))+desc)
        label.pop()
    C.skin(button,"selected" if first else "dark")
    button.focus_mode=Control.FOCUS_NONE
    _tint_pick(button,button.is_hovered())

func _tint_pick(button:Button,hover:bool)->void:
    var surface:=button.get_theme_stylebox("normal") as StyleBoxFlat
    var active:bool=button.get_meta("variant")=="selected"
    var to:=C.TINT if active else C.FLOATING
    if hover:to=to.lerp(C.PALE,.09)
    surface.border_width_bottom=2 if active else 0
    surface.border_color=C.PALE
    if button.get_meta("target",Color.TRANSPARENT)==to:return
    var from:=surface.bg_color
    button.set_meta("target",to)
    if not button.is_visible_in_tree() or not button.has_meta("palette") or button.get_meta("palette")!=C.LIGHT:
        MOTION.stop(button,&"tint")
        button.set_meta("palette",C.LIGHT)
        surface.bg_color=to
        return
    MOTION.run(button,&"tint",func(t:float):surface.bg_color=from.lerp(to,t),MOTION.QUICK)

func _choose(slot:int)->void:
    var at:=first_pick+slot
    if at>=offered.size():return
    if cursor<0:_parts()
    cursor=at
    _replace()
    command.grab_focus()

func _palette()->void:
    _remember_scroll()
    _hide_marker()
    command.settle()
    sheet.add_theme_stylebox_override("panel",C.rect(C.PANEL,0.))
    finder.add_theme_stylebox_override("panel",C.rect(C.PANEL,0.))
    match_status.add_theme_color_override("font_color",C.MUTED)
    for item in [heading,sheet.get_node("Prompt"),hint,more,state]:
        item.add_theme_color_override("font_color",C.INK if item==heading else C.MUTED if item==more else C.PALE)
    command.add_theme_color_override("caret_color",C.INK)
    command.recolor()
    _layout()
    for kind in ["normal","focus"]:
        var surface:=C.rect(C.FIELD,12.,2.,C.PALE if kind=="focus" else C.RULE)
        surface.content_margin_top=7.
        surface.content_margin_bottom=4.
        command.add_theme_stylebox_override(kind,surface)
    _apply_feedback()
    command.settle()
    if finder.visible and not searching_history:_query_changed(query.text)
    else:_paint_output()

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
        _out(C.UI.text("无法读取原图，附件可能已被清理。"),C.WARN)
        return
    picture.texture=image
    caption.text="%s    %d × %d"%[block.get("label","截屏"),image.get_width(),image.get_height()]
    viewer.show()
    command.release_focus()

func _write(row:Array,highlight:=-1)->void:
    if row.size()>2 and row[2] is Dictionary:
        var block:Dictionary=row[2]
        var texture:Texture2D=host.session.load_attachment_texture(block)
        if texture!=null:
            var w:=mini(texture.get_width(),maxi(90,int(transcript.size.x)-32))
            var h:=maxi(1,roundi(w*float(texture.get_height())/texture.get_width()))
            transcript.push_meta(block,RichTextLabel.META_UNDERLINE_NEVER,C.UI.text("打开原图"))
            transcript.add_image(texture,w,h)
            transcript.add_text("\n")
            transcript.push_color(C.PALE)
            transcript.add_text("%s    %d × %d    %s\n"%[block.get("label",C.UI.text("截屏")),block.get("width",0),block.get("height",0),C.UI.text("查看大图")])
            transcript.pop()
            transcript.pop()
            return
        transcript.push_color(C.WARN)
        transcript.add_text(C.UI.text("图像加载失败，请检查附件是否仍然存在。")+"\n")
        transcript.pop()
        return
    var base:Color=[C.INK,C.PALE,C.MUTED,C.WARN,C.DANGER,C.TEAL][row[1]]
    var marks:PackedInt32Array=row[2] if row.size()>2 else PackedInt32Array()
    SYNTAX.write(transcript,row[0],base,marks,highlight,query.text.length())

func _append(row:Array)->void:
    # Bound background DSH/MCP traffic even with the reader scrolled up.
    scroll_guard=true
    if output_rows.size()>=MAX_ROWS:
        var old_height:=transcript.get_content_height()
        output_rows=output_rows.slice(128)
        if finder.visible and not searching_history:
            var removed:=0
            while removed<hit_rows.size() and hit_rows[removed]<128:removed+=1
            hit_rows=hit_rows.slice(removed)
            for i in hit_rows.size():hit_rows[i]-=128
            match_index=maxi(0,match_index-removed)
            hit_column=-1
            hit_character=-1
            previous.disabled=hit_rows.is_empty()
            next.disabled=hit_rows.is_empty()
            match_status.text=C.UI.text("%d 条匹配")%hit_rows.size() if not query.text.is_empty() else "输出"
        transcript.clear()
        for prior in output_rows:_write(prior)
        if not follow_tail:
            saved_scroll=maxf(0.,saved_scroll-old_height+transcript.get_content_height())
            _restore_scroll.call_deferred()
    output_rows.append(row)
    _write(row)
    if finder.visible and not searching_history and not query.text.is_empty() and str(row[0]).findn(query.text)>=0:
        hit_rows.append(output_rows.size()-1)
        previous.disabled=false
        next.disabled=false
        match_status.text=C.UI.text("%d 条匹配")%hit_rows.size()
    scroll_guard=false
    if follow_tail:_restore_scroll.call_deferred()

func _out(text:String,ink:=C.INK,mode:=-1,start:=0)->void:
    var tone:=[C.INK,C.PALE,C.MUTED,C.WARN,C.DANGER,C.TEAL].find(ink)
    var value:=text.left(65536)+(C.UI.text("  …（预览已截断，可复制完整结果）") if text.length()>65536 else "")+"\n"
    var row:=[value,maxi(0,tone)]
    if mode>=0:row.append(SYNTAX.spans(value,mode,start))
    _append(row)

# Format the same result returned to DSH and MCP. Never acquire another
# frame for display. The copy button retains the unformatted packet.
func _frame_report(result:Dictionary)->void:
    var source:=C.UI.text("回放" if result.source=="replay" else "现场")
    var rate:=C.UI.text("步率未知") if result.hz==null else "%d Hz"%int(result.hz)
    _out(C.UI.text("%s   ·   第 %d 步   ·   %s   ·   %d 项")%[source,int(result.tick),rate,result.fields.size()],C.PALE)
    if result.has("groups"):_out(C.UI.text("可用分组")+"    "+"   ".join(result.groups),C.MUTED)
    var width:=12
    for path in result.fields:width=mini(40,maxi(width,str(path).length()))
    var labels:={"absent":"缺少字段","unknown":"未知","retired":"母体已解体","not_visible":"对象不可见","invalid_path":"路径无效"}
    for path in result.fields:
        var item:Dictionary=result.fields[path]
        var name_:=str(path).rpad(width)+"   "
        match item.status:
            "ok":
                var unit:="" if not item.has("unit") else "  "+str(item.unit)
                _out(name_+JSON.stringify(item.value)+unit,C.TEAL,SYNTAX.DATA,name_.length())
            "group":
                var note:=""
                if item.has("fields"):note="  ".join(item.fields)
                else:
                    note=C.UI.text("%d 项")%int(item.count)
                    if item.has("ids"):note+="   "+str(item.id_field)+"  "+JSON.stringify(item.ids)
                _out(name_+note,C.MUTED)
            _:_out(name_+C.UI.text(str(labels.get(item.status,item.status))),C.WARN)
    if result.get("next_offset")!=null:
        _out(C.UI.text("还有更多匹配。下一页使用 -Offset %d，请核对物理步。")%int(result.next_offset),C.PALE)
    elif result.fields.is_empty():_out(C.UI.text("这一帧没有匹配的字段。用 Get-Frame 查看分组。"),C.MUTED)

func _invoked(name_:String,source:String,ok:bool)->void:
    if source=="player":return
    _out("[%s]  %s    %s"%[source.to_upper(),name_,C.UI.text("完成" if ok else "未执行")],C.MUTED if ok else C.WARN)

func clear()->void:
    cleared+=1
    _drop_confirmation()
    _feedback(IDLE)
    if finder.visible:_close_find()
    last_result=""
    copy_result.disabled=true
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
    _out(C.UI.text("已复制本机 MCP 客户端配置。访问范围可在设置里的「LLM 与智能体」中调整。"),C.PALE)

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
    _hide_marker()
    for pick in picks:
        MOTION.stop(pick,&"tint")
        if pick.has_meta("target"):pick.remove_meta("target")
        if pick.has_meta("palette"):pick.remove_meta("palette")
    command.settle()
    if finder.visible:_close_find()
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
    pending_target={}
    if confirm.visible:
        confirm.hide()
        _feedback(IDLE)
        _layout()

func _feedback(next_outcome:int,message:="")->void:
    if outcome==IDLE and next_outcome==IDLE:return
    if next_outcome!=FAILED:command.show_problem(Vector2i(-1,-1))
    if outcome!=IDLE and hint.text==outcome_text:hint.text=""
    outcome=next_outcome
    outcome_text=message
    _apply_feedback()

func _apply_feedback()->void:
    var ink:Color=[C.PALE,C.PALE,C.WARN,C.GOOD,C.DANGER][outcome]
    var prompt:=sheet.get_node("Prompt") as Label
    prompt.text=[">","…","?","✓","!"][outcome]
    prompt.add_theme_color_override("font_color",ink)
    hint.add_theme_color_override("font_color",ink)
    if outcome!=IDLE and offered.is_empty():
        hint.text=outcome_text
        hint.tooltip_text=outcome_text
    else:hint.tooltip_text=""
    command.feedback(ink if outcome!=IDLE else Color.TRANSPARENT)

func _sync_edit()->void:
    if replacing or (command.text==typed_source and command.caret_column==typed_column):return
    _changed(command.text)

static func _token_start(left:String)->int:
    return maxi(left.rfind(" "),left.rfind("\t"))+1

func _changed(value:String)->void:
    typed_source=value
    typed_column=command.caret_column
    _drop_confirmation()
    _feedback(IDLE)
    inserted=""
    cursor=-1
    first_pick=0
    if muted_input!=value:
        muted_input=""
        history_pos=history.size()
    var left:=value.left(command.caret_column)
    var words:=left.replace("\t"," ").split(" ",false)
    var help:=router.help_for(words[0]) if not words.is_empty() else {}
    argument_help=help.get("parameters",{})
    offered=_options(left) if not left.strip_edges().is_empty() else PackedStringArray()
    typed=left.substr(_token_start(left))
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
    start_col=_token_start(left)
    stem=left.left(start_col)
    var end:=command.text.replace("\t"," ").find(" ",command.caret_column)
    tail=command.text.substr(end) if end>=0 else ""

func _move_pick(amount:int)->void:
    if cursor<0:_parts()
    if candidates.is_empty():return
    cursor=posmod(maxi(0,cursor)+amount,candidates.size())
    if not inserted.is_empty():
        _replace()
        return
    command.preview(typed,candidates[cursor])
    var info:=router.help_for(candidates[cursor]) if stem.strip_edges()=="" else router.help_for(stem.strip_edges().replace("\t"," ").get_slice(" ",0))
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
    command.acknowledge(start_col,command.caret_column)
    offered=candidates
    var name_:=inserted.strip_edges().replace("\t"," ").get_slice(" ",0)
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
    if command.has_ime_text() or (finder.visible and query.has_ime_text()):return false
    # Keep Ctrl shortcuts on external keyboards and support Command on
    # macOS. Never intercept AltGr combinations used for text entry.
    var shortcut:bool=(e.ctrl_pressed or e.is_command_or_control_pressed()) and not e.alt_pressed
    if shortcut and e.keycode in [KEY_F,KEY_R]:
        if not e.echo:
            if finder.visible and searching_history and e.keycode==KEY_R:_find_next(1)
            else:_open_find(e.keycode==KEY_R)
        return true
    if finder.visible:
        match e.keycode:
            KEY_ESCAPE:
                if not e.echo:_close_find()
            KEY_ENTER,KEY_KP_ENTER:
                if not e.echo:
                    if searching_history:_load_history()
                    else:_find_next(-1 if e.shift_pressed else 1)
            KEY_UP:_find_next(-1)
            KEY_DOWN:_find_next(1)
            _:return false
        return true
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
            if not shortcut:return false
            if not e.echo:clear()
        _:return false
    return true

func _confirm()->void:
    if pending.is_empty() or command.text!=pending:return
    if pending_target!=APPROVAL.target(router.sim):
        _drop_confirmation()
        _out(C.UI.text("等待确认时目标或物理步已改变，未执行。请核对后重新提交。"),C.WARN)
        _feedback(FAILED,C.UI.text("未执行"))
        command.grab_focus()
        return
    _submit(pending,true)

func _submit(value:String,approved:=false)->void:
    if busy or value.strip_edges().is_empty():return
    _drop_confirmation()
    busy=true
    execute.disabled=true
    if not approved:_out("> "+value,C.MUTED,SYNTAX.SHELL,2)
    var submitted:=command.text
    var revision:=session
    var page_generation:=cleared
    var name_:=value.strip_edges().replace("\t"," ").get_slice(" ",0)
    var started:=Time.get_ticks_usec()
    _feedback(RUNNING,C.UI.text("执行中")+"   ·   "+name_)
    var result:Dictionary=await router.line(value,"player",approved)
    var elapsed:=Time.get_ticks_usec()-started
    busy=false
    if outcome==RUNNING:_feedback(IDLE)
    execute.disabled=command.text.strip_edges().is_empty()
    if result.get("needs_confirmation",false):
        if command.text!=submitted or session!=revision or cleared!=page_generation:return
        pending=value
        pending_target=APPROVAL.target(router.sim)
        _out(C.UI.text(str(result.error))+C.UI.text("。请核对后点「确认执行」。"),C.WARN)
        confirm.show()
        _feedback(CONFIRMATION,C.UI.text("待确认")+"   ·   "+name_)
        _layout()
        return
    if history.is_empty() or history[-1]!=value:history.append(value)
    if history.size()>100:history.remove_at(0)
    history_pos=history.size()
    if cleared!=page_generation:return
    var images:Array=result.get("attachments",[])
    result=result.duplicate()
    result.erase("attachments")
    last_result=JSON.stringify(result,"  ",false)
    copy_result.disabled=not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD)
    copy_result.tooltip_text="复制上一次命令的完整文字结果"
    if result.get("clear_console",false):clear()
    elif result.has("commands"):
        _out("  ·  ".join(result.commands),C.INK,SYNTAX.CATALOG)
        _out(C.UI.text(COMMANDS.HELP_SUMMARY)%result.commands.size(),C.PALE)
    elif result.has("syntax"):
        # Only the command and flag names are code. Help prose may itself
        # contain quotes or ranges such as -1..1.
        var description:=C.UI.text(str(result.description))
        if not C.UI.language.begins_with("zh") and description==result.description and CAPTIONS.has(result.command):
            description=C.UI.text(CAPTIONS[result.command])
        _append([result.command+"    "+description+"\n",0,PackedInt32Array([0,SYNTAX.COMMAND,result.command.length(),SYNTAX.TEXT])])
        for key in result.parameters:
            _append(["  "+key.rpad(19)+"   "+C.UI.text(result.parameters[key])+"\n",0,PackedInt32Array([2,SYNTAX.OPTION,2+key.length(),SYNTAX.SYMBOL])])
        _out(result.example,C.INK,SYNTAX.SHELL)
    elif result.get("ok",false) and result.has("tick") and result.get("source") in ["replay","live"] and result.get("fields") is Dictionary:
        _frame_report(result)
    elif result.get("ok",false):
        if images.is_empty() or not result.get("output") is Dictionary or not result.output.get("captured",false):
            _out(last_result,C.INK,SYNTAX.DATA)
        for image in images:
            if image is Dictionary and image.get("type","")=="image":_append(["",0,image])
    else:_out(C.UI.text(str(result.error)) if result.has("error") else last_result,C.DANGER)
    if command.text==submitted and session==revision:
        var ok:bool=result.get("ok",false)
        if ok:
            last_selection=Vector2i(-1,-1)
            command.clear()
            _changed("")
        if not result.get("clear_console",false):
            var duration:="<1 ms" if elapsed<1000 else "%d ms"%roundi(elapsed*.001)
            var summary:=C.UI.text("完成" if ok else "未完成")+"   ·   "+name_+"   ·   "+duration
            if not ok and result.has("error"):summary+="   ·   "+C.UI.text(str(result.error))
            _feedback(SUCCEEDED if ok else FAILED,summary)
            if not ok and submitted==value:command.show_problem(COMMANDS.problem_span(value,result))
    if visible and not finder.visible:command.grab_focus()
