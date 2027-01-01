# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Multimodal DSH Agent drawer accessible from both Home and Flight Pause.
## Supports viewport screenshots, local image uploads, live ReAct tool cards,
## reasoning disclosure, high-risk action approval gates, and DSH v4 JSONL
## session history (resume / fork / compact).

const C = preload("res://carbon.gd")
const CONTEXT = preload("res://dsh/scene_context.gd")
const MARKDOWN = preload("res://dsh/markdown.gd")
const DSH_CFG = preload("res://dsh/dsh_config.gd")

signal closed
signal open_settings
signal request_capture
signal activity_changed(waiting:bool,running:bool)
signal edit_command(line:String)

const COMMANDS=preload("res://console/commands.gd")

const HOME_PROMPTS := [
	"对比当前可驾驶机型的特点并推荐一架适合缠斗的战机",
	"帮我配置歼-7G晴天空中拦截，并说明当前飞行辅助",
	"截屏看看当前预览画面并介绍这架飞机和挂载",
	"把画质设为高画质并开启空中标签和底部信息条"
]

const PAUSE_PROMPTS := [
	"截屏并结合遥测分析我当前战机的姿态、燃油和受损情况",
	"帮我开启平飞自动驾驶、设定返航航点并切回导航模式",
	"检查所有发动机、液压和母线电压有没有异常隐患",
	"把座舱视场角调到70°并切换到部件剖视检查页签"
]

var dsh: Node
var app: Node
var context_tag: String = "menu"
var light: bool = false
var history_open: bool = false
var pending_images: Array[Dictionary] = []
var expanded_reasoning: Dictionary = {}
var expanded_tools: Dictionary = {}
var pending_approval: Dictionary = {}
var status_text: String = ""
var _last_error: String = ""

var _panel: Control
var _scroll: ScrollContainer
var _feed: VBoxContainer
# TextEdit handles Ctrl+V before gui_input on some platforms. Inspect
# attachments first, then leave ordinary text and IME input to TextEdit.
class Composer extends TextEdit:
	var intercept:Callable
	func _input(event:InputEvent)->void:
		if not has_focus() or not is_visible_in_tree() or not event is InputEventKey:return
		if not event.pressed or event.echo or event.keycode!=KEY_V:return
		if event.is_command_or_control_pressed() and not event.alt_pressed and not event.shift_pressed:
			var view:=get_viewport()
			if intercept.is_valid() and intercept.call():view.set_input_as_handled()

var _input: TextEdit
var _send_btn: Button
var _status_lbl: Label
var _att_strip: Control
var _file_dialog: FileDialog
var _history_drawer: Control
var _connected_dsh: bool = false
var _draft_service := ""
var _refresh_queued := false
var _dirty := true
var _built_size := Vector2.ZERO
var _scroll_position := 0
var _follow_tail := true
var _input_state: Dictionary = {}
var _scroll_generation := 0
var _history_scroll := 0
var _history_query:=""
var _drafts:={}
var _hide_sidebar:=false
var _restoring:=false
var _switching:=false
var _latest:Button
var _partial:=""
var _pending_delete:=""
var _new_content:=false
var _rendered_events:=0
var _settled_rows:=0
var _unresolved:={}
var _turn_rows_ready:=false
var _transcript_width:=0.
var _first_event:=-1
const HISTORY_PAGE:=80
var _sidebar_rows:VBoxContainer
var _sidebar_sessions:Array=[]
var _history_limit:=40
var _turn_start := -1
var _turn_elapsed:Label
var _turn_pulse:ColorRect
var _turn_stage:Label
var _shown_second:=-1

func _ready()->void:
	set_process(false)

func _update_activity(now:int)->void:
	if _turn_start<0 or not is_instance_valid(_turn_elapsed) or not is_instance_valid(_turn_pulse):return
	var elapsed:=maxi(0,now-_turn_start)
	var seconds:=floori(elapsed*.001)
	if seconds!=_shown_second:
		_shown_second=seconds
		_turn_elapsed.text="%02d:%02d"%[floori(seconds/60.),seconds%60]
	var width:=_turn_pulse.get_parent_control().size.x-_turn_pulse.size.x
	_turn_pulse.position.x=width*(.5-.5*cos(float(elapsed%1900)*TAU/1900.))

func _process(_delta:float)->void:
	if is_visible_in_tree():_update_activity(Time.get_ticks_msec())

func _turn_bar(top:float,width:float)->void:
	var track:=ColorRect.new()
	track.color=Color("d0e2ff") if light else Color("223c62")
	track.mouse_filter=Control.MOUSE_FILTER_IGNORE
	C.place(_panel,track,0.,top+30.,width,3.)
	_turn_pulse=ColorRect.new()
	_turn_pulse.color=C.BLUE
	_turn_pulse.mouse_filter=Control.MOUSE_FILTER_IGNORE
	C.place(track,_turn_pulse,0.,0.,width*.24,3.)
	_turn_stage=C.label(_panel,status_text if not status_text.is_empty() else "思考中…",18.,top,maxf(1.,width-128.),30.,15,_accent_text(),1)
	_turn_stage.name="AgentTurnStage"
	_turn_stage.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	_turn_elapsed=C.label(_panel,"00:00",width-106.,top,88.,30.,15,_accent_text(),1)
	_turn_elapsed.name="AgentTurnElapsed"
	_turn_elapsed.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	_shown_second=-1
	_update_activity(Time.get_ticks_msec())

func _remember_view() -> void:
	if is_instance_valid(_scroll) and _scroll.is_inside_tree() and _scroll.visible and not _restoring:
		var bar := _scroll.get_v_scroll_bar()
		_scroll_position = _scroll.scroll_vertical
		_follow_tail = bar.value + bar.page >= bar.max_value - 4.
	if is_instance_valid(_history_drawer) and _history_drawer.has_node("HistoryList"):
		_history_scroll = _history_drawer.get_node("HistoryList").scroll_vertical
	if not is_instance_valid(_input):return
	_input_state = {"line":_input.get_caret_line(),"column":_input.get_caret_column(),
		"scroll":_input.scroll_vertical,"horizontal":_input.scroll_horizontal}
	if _input.has_selection():
		_input_state.selection = [_input.get_selection_from_line(),_input.get_selection_from_column(),
			_input.get_selection_to_line(),_input.get_selection_to_column()]

func _restore_view(generation:int) -> void:
	if generation!=_scroll_generation or not visible or not is_instance_valid(_scroll):return
	_restoring=true
	if _follow_tail and (not pending_approval.is_empty() or (dsh!=null and not dsh.session.events.is_empty())):
		_scroll_to_bottom()
	else:_scroll.scroll_vertical=_scroll_position
	if is_instance_valid(_history_drawer) and _history_drawer.has_node("HistoryList"):
		_history_drawer.get_node("HistoryList").scroll_vertical=_history_scroll
	_restoring=false
	_show_jump()

func _scroll_moved(value:float)->void:
	if _restoring or not visible or not is_instance_valid(_scroll):return
	var bar:=_scroll.get_v_scroll_bar()
	_scroll_position=roundi(value)
	_follow_tail=value+bar.page>=bar.max_value-4.
	if _follow_tail:_new_content=false
	_show_jump()

func _resized_messages()->void:
	if _follow_tail and visible and not _restoring:
		_restore_view.call_deferred(_scroll_generation)

func _show_jump()->void:
	if not is_instance_valid(_latest) or not is_instance_valid(_scroll):return
	var bar:=_scroll.get_v_scroll_bar()
	_latest.visible=not _follow_tail and _scroll.visible and bar.max_value>bar.page+4.
	_latest.text="新消息" if _new_content else "回到最新"

func _jump_to_end()->void:
	_follow_tail=true
	_new_content=false
	_restore_view(_scroll_generation)
	if is_instance_valid(_input):_input.grab_focus()

func _restore_input() -> void:
	if not is_instance_valid(_input) or _input_state.is_empty():return
	var row:int=clampi(_input_state.line,0,_input.get_line_count()-1)
	_input.set_caret_line(row)
	_input.set_caret_column(clampi(_input_state.column,0,_input.get_line(row).length()))
	if _input_state.has("selection"):
		var r:Array=_input_state.selection
		_input.select(r[0],r[1],r[2],r[3])
	_input.scroll_vertical=_input_state.scroll
	_input.scroll_horizontal=_input_state.horizontal

func suspend() -> void:
	_remember_view()
	_scroll_generation+=1
	if is_instance_valid(_input) and _input.has_focus():_input.release_focus()
	hide()

func picker_visible() -> bool:
	return is_instance_valid(_file_dialog) and _file_dialog.visible

func _return_to_scene() -> void:
	if not is_instance_valid(app) or picker_visible():return
	app.close_agent_panel()
	if context_tag=="pause" and app.mode==app.State.PAUSE and not app.command_page.opened:
		app._toggle_pause()

func leave_page() -> void:
	if visible:suspend()
	history_open=false
	_dirty=true

func _activity() -> void:
	activity_changed.emit(not pending_approval.is_empty(),dsh!=null and bool(dsh.loop.is_running()))

func open(dsh_runtime: Node, main_app: Node, ctx_tag: String, day_mode: bool) -> void:
	dsh = dsh_runtime
	app = main_app
	_dirty = _dirty or context_tag!=ctx_tag or light!=day_mode or _built_size!=size
	context_tag = ctx_tag
	light = day_mode
	if not C.palette_events.changed.is_connected(_palette):C.palette_events.changed.connect(_palette)
	mouse_filter = Control.MOUSE_FILTER_STOP
	if dsh != null and not _connected_dsh:
		dsh.dsh_event.connect(_on_dsh_event)
		_draft_service = DSH_CFG.service_scope(dsh.config)
		dsh.config_changed.connect(_on_config_changed)
		_connected_dsh = true
	if not resized.is_connected(_rebuild):
		resized.connect(_rebuild)
	visible = true
	if _dirty or not is_instance_valid(_input):_rebuild()
	else:
		_scroll_generation+=1
		_restore_view.call_deferred(_scroll_generation)
	if is_instance_valid(_input):
		_input.grab_focus()
		_restore_input()
	_activity()

func _palette() -> void:
	light = C.LIGHT
	_dirty = true
	if is_inside_tree() and visible:
		_rebuild()

func step_back() -> void:
	if is_instance_valid(_file_dialog) and _file_dialog.visible:
		_file_dialog.hide()
	elif history_open:
		_toggle_history()
	else:
		close_panel()

func close_panel() -> void:
	if is_instance_valid(_file_dialog) and _file_dialog.visible:
		_file_dialog.hide()
		return
	suspend()
	history_open=false
	_dirty=true
	closed.emit()

func _on_config_changed(_cfg: Dictionary) -> void:
	_dirty=true
	var scope_id := DSH_CFG.service_scope(dsh.config)
	if scope_id != _draft_service:
		_draft_service = scope_id
		_drafts.clear()
		_switching=true
		_clear_draft()
		status_text = "服务已切换，旧对话仅供查阅"
	if visible:
		_rebuild()

func _clear_draft() -> void:
	pending_images.clear()
	_input_state.clear()
	_follow_tail=true
	_scroll_position=0
	_new_content=false
	_first_event=-1
	_partial=""
	_history_scroll=0
	expanded_tools.clear()
	expanded_reasoning.clear()
	_last_error = ""
	if is_instance_valid(_input):
		_input.text = ""

func _image_limit() -> int:
	return int(dsh.config.get("max_context_images", 4)) if dsh != null else 4

func add_image_attachment(att: Dictionary) -> void:
	if att.is_empty():
		status_text = "未能读取图片"
	elif pending_images.size() >= _image_limit():
		status_text = "最多 %d 张，请先移除一张或修改图片上限" % _image_limit()
	else:
		pending_images.append(att)
		status_text = ""
	_rebuild()

func _bg() -> Color:
	return Color("f4f4f4") if light else C.BASE

func _surface() -> Color:
	return Color("ffffff") if light else C.PANEL

func _layer_col() -> Color:
	return Color("e8eaee") if light else C.LAYER

func _ink() -> Color:
	return Color("161616") if light else C.INK

func _muted() -> Color:
	return Color("525252") if light else C.MUTED

func _accent_text() -> Color:
	return C.BLUE.darkened(0.15) if light else C.PALE

func _rule() -> Color:
	return Color("c6c6c6") if light else C.RULE

func _rebuild() -> void:
	_refresh_queued = false
	_dirty=true
	if not visible or size.x < 280. or size.y < 210.:return
	var saved_text := _input.text if is_instance_valid(_input) else ""
	var had_focus := is_instance_valid(_input) and _input.has_focus()
	if not _switching and is_instance_valid(_input) and _input.is_visible_in_tree():_remember_view()
	_switching=false
	_restoring=true
	_built_size=size
	_dirty=false
	_scroll_generation+=1

	for ch in get_children():
		if ch == _file_dialog:
			continue
		remove_child(ch)
		ch.queue_free()

	var pw := size.x
	var ph := size.y
	_panel = Control.new()
	_panel.name="AgentContent"
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	C.place(self, _panel, 0., 0., pw, ph)
	C.divider(_panel,0.,0.,pw,ph,_bg())
	var compact:=pw<810.
	var small:=pw<530.
	var short_page:=ph<444.
	var header_h:=54. if short_page else 68.
	C.divider(_panel,0.,0.,pw,header_h,_surface())
	C.divider(_panel,0.,header_h,pw,1.,_rule())
	var can_return:=context_tag in ["pause","replay"]
	var action_width:=(213. if compact else 419.) + ((48. if compact else 134.) if can_return else 0.)
	var gap:=12. if small else 22.
	var info_w:=maxf(42.,pw-action_width-gap-12.)
	var ctx_label:=CONTEXT.describe(app)
	var location:=C.label(_panel,ctx_label,gap,4.,info_w,28. if short_page else 34.,16 if compact else 19,_ink(),1)
	location.tooltip_text=ctx_label
	var badge: String = str(dsh.status_badge(context_tag=="replay")) if dsh != null else "DSH 内核"
	C.label(_panel,badge,gap,29. if short_page else 36.,info_w,21.,12 if small else 13,_muted(),2).tooltip_text=badge

	var rx := pw - 16.
	var busy: bool = dsh != null and bool(dsh.loop.is_running())
	_turn_rows_ready=busy and _turn_start>=0
	var sidebar:=history_open or (pw>=1030. and not _hide_sidebar)
	var actions := [
		["设置", 96., func(): open_settings.emit(), "default", "settings"],
		["压缩", 76., _do_compact, "default", ""],
		["历史", 96., _toggle_history, "selected" if sidebar else "default", "layers"],
		["新对话", 112., _do_new_session, "default", "renew"]
	]
	if can_return:
		actions.append(["回到回放" if context_tag=="replay" else "回到飞行",128.,_return_to_scene,"primary","arrow--left"])
	for action in actions:
		var width := (42. if action[4] else 58.) if compact else float(action[1])
		var caption := "" if compact and action[4] else str(action[0])
		var control := _small_btn(_panel, caption, rx - width, (header_h-38.)*.5, width, 38., action[2], action[3], action[4])
		control.tooltip_text = action[0]
		control.accessibility_name = control.tooltip_text
		if action[0] in ["回到飞行","回到回放"]:control.name="ReturnToScene"
		control.disabled = busy and action[0] in ["新对话", "设置", "压缩"]
		rx -= width + 6.

	# --- Composer geometry ---
	var has_atts := not pending_images.is_empty()
	var input_h:=47. if short_page else 68.
	var image_h:=75. if has_atts else 0.
	var composer_h:=64.+input_h+image_h
	var feed_top:=header_h+1.
	if _turn_start>=0:
		_turn_bar(feed_top,pw)
		feed_top+=33.
	var feed_h := maxf(0., ph - feed_top - composer_h)

	# --- Optional left history drawer ---
	var feed_x := 0.
	var feed_w := pw
	if sidebar:
		var hw := pw if pw<725. else clampf(pw * 0.235, 284., 346.)
		feed_x = 0. if pw<725. else hw
		feed_w = pw-feed_x
		_build_history_drawer(0., feed_top, hw, feed_h)

	# --- Transcript scroll ---
	_scroll = ScrollContainer.new()
	_scroll.name="AgentHistory"
	_scroll.visible=not (history_open and pw<725.)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	C.place(_panel, _scroll, feed_x + 18., feed_top + 10., feed_w - 30., feed_h - 18.)
	_feed = VBoxContainer.new()
	_feed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_feed.add_theme_constant_override("separation", 10)
	_scroll.add_child(_feed)
	_scroll.get_v_scroll_bar().value_changed.connect(_scroll_moved)
	_scroll.get_v_scroll_bar().changed.connect(_resized_messages)
	_feed.resized.connect(_resized_messages)
	_populate_transcript(feed_w - 48.)
	_latest=C.button(_panel,"回到最新",feed_x+feed_w-152.,feed_top+feed_h-51.,114.,36.,_jump_to_end,"primary","chevron--down",14)
	_latest.name="JumpToLatest"
	_latest.hide()

	# --- Composer dock ---
	var cy := ph - composer_h
	C.divider(_panel, 0., cy, pw, 1., _rule())
	C.divider(_panel, 1., cy + 1., pw - 2., composer_h - 2., _surface())

	var iy := cy + 10.
	if has_atts:
		_build_attachment_strip(18., iy, pw - 36., 68.)
		iy += 75.

	# Action buttons row
	var button_w := 76. if small else 96. if compact else 134.
	var sx := 18.
	var cap_btn := _small_btn(_panel, "截屏" if compact else "截屏附图", sx, iy, button_w, 34., func(): request_capture.emit(), "default", "camera")
	cap_btn.disabled = busy or dsh == null or not dsh.tools.capture_allowed() or pending_images.size() >= _image_limit()
	cap_btn.tooltip_text = "隐藏问答面板后截取当前画面" if not cap_btn.disabled else "需要开启视觉、留有附图位置并离开连接设置和联机大厅"
	sx += button_w + 8.
	var up_btn := _small_btn(_panel, "选图" if compact else "选择图片", sx, iy, button_w, 34., _open_file_picker, "default", "view")
	up_btn.tooltip_text = "选择一张或多张 PNG、JPG 或 WebP 图片。单张不超过 32 MiB。"
	up_btn.disabled = pending_images.size() >= _image_limit()
	sx += button_w + 8.
	if has_atts:
		_small_btn(_panel, "清空" if compact else "清空附图", sx, iy, button_w, 34., func():
			pending_images.clear()
			status_text = ""
			_rebuild(), "ghost", "close")
		sx += button_w + 8.
	var hint_msg := "Enter 发送 · Shift+Enter 换行 · Ctrl+V 粘贴截图、图片或文本文件"
	if context_tag=="replay":hint_msg="只读回放 · "+hint_msg
	if has_atts:
		hint_msg = "已选 %d/%d 张 · 按排列顺序发送" % [pending_images.size(), _image_limit()] if dsh.config.supports_vision else "仅文本 · 图片留在本机，不发送像素"
	if not status_text.is_empty() and _turn_start<0:hint_msg=status_text
	_status_lbl = C.label(_panel, hint_msg, sx + 4., iy, maxf(0.,pw - sx - 24.), 34., 13, _accent_text() if busy else _muted(), 0)
	_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status_lbl.tooltip_text = hint_msg
	iy += 42.

	# TextEdit + Send/Stop button
	var composer:=Composer.new()
	composer.intercept=_paste_clipboard
	_input= composer
	_input.name = "AgentComposer"
	_input.text = saved_text
	_input.placeholder_text = "这一帧之前发生了什么？可附上截图一起看。" if context_tag=="replay" else "询问当前机况、附图分析或调整飞行计划…"
	_input.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_input.add_theme_stylebox_override("normal", C.rect(_layer_col(), 12., 1, _rule()))
	_input.add_theme_stylebox_override("focus", C.rect(_layer_col(), 12., 2, C.BLUE))
	_input.add_theme_color_override("font_color", _ink())
	_input.add_theme_color_override("font_placeholder_color", _muted())
	_input.add_theme_color_override("caret_color", _ink())
	_input.add_theme_color_override("selection_color", C.BLUE)
	_input.add_theme_font_override("font", C.font(0))
	_input.add_theme_font_size_override("font_size", 16)
	_input.gui_input.connect(_on_composer_input)
	var send_w:=79. if small else 108.
	C.place(_panel,_input,18.,iy,pw-send_w-46.,input_h)

	if busy:
		_send_btn = C.button(_panel, "停止", pw-send_w-18.,iy,send_w,input_h, _do_stop, "danger", "close", 17)
	else:
		_send_btn = C.button(_panel, "发送", pw-send_w-18.,iy,send_w,input_h, _do_send, "primary", "arrow--right", 17)

	if had_focus:_input.grab_focus()
	_restore_input()
	_restore_view.call_deferred(_scroll_generation)
	_activity()

func _compact_btn_pad(b: Button, pad:=10.) -> void:
	b.add_theme_constant_override("h_separation", 7)
	b.add_theme_constant_override("icon_max_width", 18)
	for st in ["normal", "hover", "pressed", "disabled"]:
		var sb := b.get_theme_stylebox(st)
		if sb is StyleBoxFlat:
			var dup: StyleBoxFlat = sb.duplicate()
			dup.content_margin_left = pad
			dup.content_margin_right = pad
			if pad<10.:
				dup.content_margin_top=pad
				dup.content_margin_bottom=pad
			b.add_theme_stylebox_override(st, dup)

func _toggle_history() -> void:
	if size.x>=1030.:
		_hide_sidebar=history_open or not _hide_sidebar
		history_open=not _hide_sidebar
	else:
		history_open=not history_open
	_pending_delete=""
	_rebuild()

func _small_btn(parent: Control, text_: String, x: float, y: float, w: float, h: float, fn: Callable, kind: String, sym: String) -> Button:
	var b := C.button(parent, text_, x, y, w, h, fn, kind, sym, 14)
	_compact_btn_pad(b)
	return b

func _stash_draft()->void:
	if dsh==null or dsh.session.session_id.is_empty() or not is_instance_valid(_input):return
	_remember_view()
	_drafts[dsh.session.session_id]={"text":_input.text,"state":_input_state.duplicate(true),
		"attachments":pending_images.duplicate(true),"follow":_follow_tail,"scroll":_scroll_position,
		"first":_first_event,
		"tools":expanded_tools.duplicate(),"reasoning":expanded_reasoning.duplicate()}
	if _drafts.size()>64:_drafts.erase(_drafts.keys()[0])

func _visit_session(sid:String)->void:
	if dsh==null or dsh.loop.is_running():return
	if sid!=dsh.session.session_id:
		_stash_draft()
		if not dsh.session.load_session(sid):
			status_text="无法读取会话"
			_rebuild()
			return
		var keep:=_history_scroll
		_clear_draft()
		_history_scroll=keep
		var draft:Dictionary=_drafts.get(sid,{})
		if not draft.is_empty():
			_input.text=draft.text
			_input_state=draft.state.duplicate(true)
			pending_images.assign(draft.attachments)
			_follow_tail=draft.follow
			_scroll_position=draft.scroll
			_first_event=draft.get("first",-1)
			expanded_tools=draft.tools.duplicate()
			expanded_reasoning=draft.reasoning.duplicate()
		_switching=true
		status_text=""
	if size.x<725.:history_open=false
	_pending_delete=""
	_rebuild()
	_input.grab_focus()

func _delete_session(sid:String)->void:
	if dsh.loop.is_running():return
	if _pending_delete!=sid:_pending_delete=sid
	else:
		if dsh.session.delete_session(sid):
			_drafts.erase(sid)
			if sid==dsh.session.session_id:
				dsh.session.reset_session()
				_switching=true
				_clear_draft()
		else:status_text="无法删除此记录"
		_pending_delete=""
	_rebuild()

func _build_history_drawer(x:float,y:float,w:float,h:float)->void:
	# Filtering an open drawer must not reopen every JSONL file on each key.
	_sidebar_sessions=dsh.session.list_sessions(0) if dsh!=null else []
	_history_drawer=Control.new()
	_history_drawer.name="Conversations"
	C.place(_panel,_history_drawer,x,y,w,h)
	C.divider(_history_drawer,0.,0.,w,h,_surface())
	C.divider(_history_drawer,w-1.,0.,1.,h,_rule())
	C.label(_history_drawer,"会话",14.,8.,w-144.,30.,17,_ink(),1)
	_small_btn(_history_drawer,"导出",w-128.,7.,58.,32.,_do_export_md,"ghost","")
	var fork:=_small_btn(_history_drawer,"分支",w-66.,7.,58.,32.,func():
		if dsh!=null and not dsh.loop.is_running() and not dsh.session.events.is_empty():
			_stash_draft()
			dsh.session.fork_session()
			_switching=true
			_clear_draft()
			_rebuild(),"ghost","")
	fork.disabled=dsh==null or dsh.loop.is_running() or dsh.session.events.is_empty()
	var query:=LineEdit.new()
	query.name="ConversationSearch"
	query.placeholder_text="搜索会话标题"
	query.text=_history_query
	query.clear_button_enabled=true
	query.add_theme_font_size_override("font_size",15)
	C.place(_history_drawer,query,10.,46.,w-21.,37.)
	var sc:=ScrollContainer.new()
	sc.name="HistoryList"
	sc.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	C.place(_history_drawer,sc,7.,91.,w-13.,maxf(28.,h-99.))
	_sidebar_rows=VBoxContainer.new()
	_sidebar_rows.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	_sidebar_rows.add_theme_constant_override("separation",3)
	sc.add_child(_sidebar_rows)
	query.text_changed.connect(func(value):
		_history_query=value
		_pending_delete=""
		_history_scroll=0
		sc.scroll_vertical=0
		_history_limit=40
		_history_items())
	_history_items()

func _history_items()->void:
	for child in _sidebar_rows.get_children():
		_sidebar_rows.remove_child(child)
		child.queue_free()
	var filter:=_history_query.strip_edges().to_lower()
	var count:=0
	for info in _sidebar_sessions:
		var sid:=str(info.id)
		if not filter.is_empty() and not str(info.title).to_lower().contains(filter):continue
		if count>=_history_limit:
			var more:=Button.new()
			more.text="显示更多会话"
			more.custom_minimum_size.y=39.
			more.pressed.connect(func():
				_history_limit+=40
				_history_items())
			_sidebar_rows.add_child(more)
			return
		count+=1
		var active:=sid==str(dsh.session.session_id)
		var item:=HBoxContainer.new()
		item.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		item.add_theme_constant_override("separation",2)
		_sidebar_rows.add_child(item)
		var row:=Button.new()
		row.set_meta("session_id",sid)
		row.auto_translate_mode=Node.AUTO_TRANSLATE_MODE_DISABLED
		row.text=str(info.title)
		row.icon=C.icon("checkmark") if active else null
		row.custom_minimum_size=Vector2(0.,61.)
		row.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		row.alignment=HORIZONTAL_ALIGNMENT_LEFT
		row.clip_text=true
		row.tooltip_text=row.text
		row.add_theme_font_size_override("font_size",15)
		C.skin(row,"selected" if active else "ghost")
		_compact_btn_pad(row)
		for key in ["normal","hover","pressed","disabled"]:
			var sb:=row.get_theme_stylebox(key).duplicate() as StyleBoxFlat
			if sb!=null:
				sb.content_margin_bottom=22.
				row.add_theme_stylebox_override(key,sb)
		var now:int=int(info.updated_ms)/1000+int(Time.get_time_zone_from_system().bias)*60
		var stamp:=Time.get_datetime_string_from_unix_time(now,true).substr(5,11)
		C.label(row,stamp+"   ·   "+str(info.turns)+" 轮",11.,31.,188.,23.,12,_muted(),2).mouse_filter=Control.MOUSE_FILTER_IGNORE
		row.pressed.connect(_visit_session.bind(sid))
		row.disabled=dsh.loop.is_running() and not active
		if row.disabled:row.tooltip_text="答复完成或停止后可切换会话"
		item.add_child(row)
		var remove:=Button.new()
		var confirm:=sid==_pending_delete
		remove.text="删除" if confirm else "×"
		remove.tooltip_text="再次点击确认删除" if confirm else "删除此会话"
		remove.custom_minimum_size=Vector2(57. if confirm else 35.,39.)
		remove.size_flags_vertical=Control.SIZE_SHRINK_CENTER
		remove.add_theme_font_size_override("font_size",14)
		C.skin(remove,"danger" if confirm else "ghost")
		_compact_btn_pad(remove)
		remove.disabled=dsh.loop.is_running()
		remove.pressed.connect(_delete_session.bind(sid))
		item.add_child(remove)
	if count==0:
		var empty:=Label.new()
		empty.text="没有匹配的会话" if not filter.is_empty() else "发送消息后，会话会出现在这里"
		empty.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		empty.add_theme_color_override("font_color",_muted())
		empty.add_theme_font_size_override("font_size",14)
		_sidebar_rows.add_child(empty)

func _build_attachment_strip(x: float, y: float, w: float, h: float) -> void:
	var sc := ScrollContainer.new()
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	C.place(_panel, sc, x, y, w, h)
	_att_strip = Control.new()
	h -= 12.
	_att_strip.custom_minimum_size = Vector2(220. * pending_images.size() - 8., h)
	sc.add_child(_att_strip)
	var cx := 0.
	for i in pending_images.size():
		var att: Dictionary = pending_images[i]
		var card := Control.new()
		C.place(_att_strip, card, cx, 0., 212., h)
		C.divider(card, 0., 0., 212., h, _layer_col())
		var tex: ImageTexture = dsh.session.load_attachment_texture(att) if dsh != null else null
		if tex != null:
			var tr := TextureRect.new()
			tr.texture = tex
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			C.place(card, tr, 4., 4., 84., h - 8.)
		var name_ := str(att.get("label", "图片"))
		var stamp: Dictionary = att.get("observation", {})
		if not stamp.is_empty():
			name_ = "第 %d 步" % stamp.tick if stamp.has("tick") else "现场画面"
		C.label(card, "%d · %s" % [i+1, name_], 94., 6., 88., 22., 13, _ink(), 1).tooltip_text = name_
		C.label(card, "%d×%d" % [int(att.get("width", 0)), int(att.get("height", 0))], 94., 28., 88., 22., 12, _muted(), 2)
		var idx := i
		var rm := C.button(card, "", 183., 3., 26., 26., func():
			if idx < pending_images.size():
				pending_images.remove_at(idx)
				status_text = ""
				_rebuild(), "ghost", "close", 15)
		_compact_btn_pad(rm, 3.)
		rm.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
		rm.tooltip_text = "移除附图"
		cx += 220.
	sc.set_deferred("scroll_horizontal", int(maxf(0., cx - w)))

static func _tool_id(ev: Dictionary) -> String:
	return "%s/%s/%s" % [ev.get("turnId", ""), ev.get("stepIndex", 0), ev.get("callId", "")]

func _populate_transcript(w: float) -> void:
	if dsh == null:
		return
	_transcript_width=w
	_unresolved.clear()
	var ready := DSH_CFG.is_ready(dsh.config)
	if not bool(ready.ok):
		_add_notice_card(w, "尚未完成 LLM 服务配置", str(ready.reason), true)
	if dsh.session.needs_new_session(DSH_CFG.service_scope(dsh.config)):
		_add_notice_card(w, "当前记录仅供查阅", "服务已变化或旧版记录没有服务信息。继续发送将新建对话，保留原记录。", false)

	var evs: Array = dsh.session.events
	var replaced:Dictionary=dsh.session.superseded_answers()
	if _first_event<0 or _first_event>=evs.size():
		_first_event=_page_start(evs,evs.size())
	if _first_event>0:
		var earlier:=Button.new()
		earlier.name="EarlierMessages"
		earlier.text="加载更早的消息"
		C.skin(earlier,"secondary")
		earlier.pressed.connect(_earlier_messages)
		_feed.add_child(earlier)
	var visible_count := 0
	var results_by_call: Dictionary = {}
	for i in range(_first_event,evs.size()):
		var ev:Dictionary=evs[i]
		if str(ev.get("type", "")) == "tool/result":
			results_by_call[_tool_id(ev)] = ev

	for i in range(_first_event,evs.size()):
		var ev:Dictionary=evs[i]
		if replaced.has(int(ev.get("seq",0))):continue
		if _render_event(ev,results_by_call):visible_count+=1
	if visible_count==0 and _partial.is_empty():_add_welcome_and_prompts(w)
	_rendered_events=evs.size()
	_settled_rows=_feed.get_child_count()
	_live_rows()
	var point:Dictionary=dsh.loop.recovery(context_tag) if dsh.loop.has_method("recovery") else {}
	if not point.is_empty():
		var resume:=Button.new()
		resume.name="ResumeAnswer"
		resume.text="继续回答" if not point.partial.is_empty() else "根据回执生成总结"
		resume.tooltip_text="只向当前服务请求答复，不会重复执行操作或重新截屏。"
		resume.custom_minimum_size.y=39.
		resume.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		resume.custom_minimum_size.x=minf(w-32.,C.font(1).get_string_size(C.UI.text(resume.text),HORIZONTAL_ALIGNMENT_LEFT,-1,17).x+48.)
		resume.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN
		resume.add_theme_font_size_override("font_size",16)
		C.skin(resume,"primary")
		resume.pressed.connect(_resume_answer.bind(dsh.session.session_id,int(point.endSeq)))
		_feed.add_child(resume)

static func _page_start(evs:Array,end:int)->int:
	var rows:=0
	for i in range(end-1,-1,-1):
		if evs[i].get("type") in ["user/message","assistant/message","tool/call","turn/error","surface/replace"]:
			rows+=1
			if rows==HISTORY_PAGE:return i
	return 0

func _earlier_messages()->void:
	_remember_view()
	var from_end:=_feed.size.y-_scroll.scroll_vertical
	_first_event=_page_start(dsh.session.events,_first_event)
	_switching=true
	_follow_tail=false
	_rebuild()
	var generation:=_scroll_generation
	await get_tree().process_frame
	if generation==_scroll_generation and is_instance_valid(_scroll):
		_scroll.scroll_vertical=maxi(0,roundi(_feed.size.y-from_end))

func _render_event(ev:Dictionary,results:Dictionary)->bool:
	var w:=_transcript_width
	match ev.get("type",""):
		"user/message":_add_user_card(w,ev)
		"assistant/message":_add_assistant_card(w,ev)
		"surface/replace":_add_notice_card(w,"已压缩上下文",str(ev.get("summary","")),false)
		"turn/error":_add_error_card(w,str(ev.get("error","请求失败")))
		"turn/end":_turn_summary(ev)
		"tool/call":
			var cid:=_tool_id(ev)
			_add_tool_card(w,ev,results.get(cid,{}))
			if not results.has(cid):_unresolved[cid]=[ev,_feed.get_child(-1)]
		"tool/result":
			var cid:=_tool_id(ev)
			if not _unresolved.has(cid):return false
			var pair:Array=_unresolved[cid]
			var prior:Control=pair[1]
			var at:=prior.get_index()
			_feed.remove_child(prior)
			prior.queue_free()
			_unresolved.erase(cid)
			_add_tool_card(w,pair[0],ev)
			_feed.move_child(_feed.get_child(-1),at)
		_:return false
	return true

func _turn_summary(ev:Dictionary)->void:
	var stats:Dictionary=ev.get("stats",{})
	var parts:=PackedStringArray()
	if ev.get("resumed",false):parts.append(C.UI.text("续答"))
	if ev.get("status")=="cancelled":parts.append(C.UI.text("已停止"))
	if not stats.is_empty():
		parts.append(C.UI.text("%d 次请求")%int(stats.requests))
		if stats.tools>0:parts.append(C.UI.text("工具成功 %d/%d")%[int(stats.tools)-int(stats.failedTools),int(stats.tools)])
		parts.append("%.1f %s"%[float(stats.elapsedMs)*.001,C.UI.text("秒")])
		if stats.metered>0:
			parts.append("%d tokens"%int(stats.tokens)+(C.UI.text("（部分请求）") if stats.metered<stats.requests else ""))
	if parts.is_empty():return
	var summary:=Label.new()
	summary.name="TurnSummary"
	summary.text="   ·   ".join(parts)
	summary.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	summary.add_theme_font_size_override("font_size",13)
	summary.add_theme_color_override("font_color",_muted())
	summary.tooltip_text=str(ev.get("reason",""))
	_feed.add_child(summary)

func _live_rows()->void:
	var w:=_transcript_width
	if not _partial.is_empty():_add_assistant_card(w,{"text":_partial,"partial":true})

	if not pending_approval.is_empty():
		_add_approval_card(w, pending_approval)
	elif not _last_error.is_empty() and not dsh.session.events.any(func(ev): return ev.get("type") == "turn/error" and ev.get("error") == _last_error):
		_add_error_card(w, _last_error)

func _add_welcome_and_prompts(w: float) -> void:
	var card := _make_card(_surface(), _rule())
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	card.add_child(vbox)

	var h := Label.new()
	h.text = "飞行智能体"
	h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	h.add_theme_font_override("font", C.font(1))
	h.add_theme_font_size_override("font_size", 19)
	h.add_theme_color_override("font_color", _ink())
	vbox.add_child(h)

	var sub := Label.new()
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.text = "回放已暂停。回答依据当前帧及之前的事件。点击回答中的时间可以跳转，按反引号再次提问。" if context_tag=="replay" else "可以直接问这一页或当前机况。需要看画面时，选择「截屏附图」或「选择图片」。发送的内容由所选模型服务处理。"
	sub.add_theme_font_size_override("font_size", 15)
	sub.add_theme_color_override("font_color", _muted())
	vbox.add_child(sub)

	var prompts: Array = PAUSE_PROMPTS if context_tag == "pause" else HOME_PROMPTS
	if context_tag=="replay":
		prompts=["从当前帧往前查，哪个部位先受损？给我当时的回放链接","这一步是擦碰、近炸还是实际接触？日志能确认哪些事？",
			"现在还能操纵吗？结合压力、电源、舵效和机组状态解释","结合损伤记录解释当前机体外形，列出无法确认的部分"]
	elif context_tag=="menu" and is_instance_valid(app.home) and app.home.section==9:
		prompts=["这组沙盒初值会让哪个部位先接触？说明判断依据和不确定性","我只想改变一个初始条件做对照，应该记录什么？",
			"当前机型能进座舱吗？怎么查看 AI 机受损？","给我一份逐帧回放这次试验的操作清单"]
	var grid := GridContainer.new()
	grid.columns = 1 if w<635. else 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	vbox.add_child(grid)
	for p_text in prompts:
		var prompt_str := str(p_text)
		var b := Button.new()
		b.text = prompt_str
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.custom_minimum_size = Vector2((w - 56.) * 0.5, 50.)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 14)
		C.skin(b, "secondary")
		b.pressed.connect(func():
			if is_instance_valid(_input):
				_input.text = prompt_str
				_do_send())
		grid.add_child(b)
	_feed.add_child(card)

func _add_notice_card(_w: float, title_txt: String, body_txt: String, show_settings_btn: bool) -> void:
	var card := _make_card(Color(C.BLUE, 0.12 if not light else 0.08), C.BLUE)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	card.add_child(vbox)
	var t := Label.new()
	t.text = title_txt
	t.add_theme_font_override("font", C.font(1))
	t.add_theme_font_size_override("font_size", 16)
	t.add_theme_color_override("font_color", _ink())
	vbox.add_child(t)
	var b := Label.new()
	b.text = body_txt
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.add_theme_font_size_override("font_size", 14)
	b.add_theme_color_override("font_color", _muted())
	vbox.add_child(b)
	if show_settings_btn:
		var btn := Button.new()
		btn.text = "前往设置 → LLM 与智能体"
		btn.custom_minimum_size = Vector2(220., 38.)
		btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		C.skin(btn, "primary")
		btn.pressed.connect(func(): open_settings.emit())
		vbox.add_child(btn)
	_feed.add_child(card)

func _add_error_card(_w: float, err_txt: String) -> void:
	var card := _make_card(Color("da1e2824"), C.DANGER)
	var lbl := Label.new()
	lbl.text = "错误: " + err_txt
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.add_theme_font_size_override("font_size", 15)
	lbl.add_theme_color_override("font_color", Color("a2191f") if light else C.DANGER)
	card.add_child(lbl)
	_feed.add_child(card)

func _copy_button(parent:Container,caption:String,raw:String)->void:
	var b:=Button.new()
	b.text=caption
	b.add_theme_font_size_override("font_size",13)
	C.skin(b,"inline")
	_compact_btn_pad(b,8.)
	b.disabled=not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD)
	b.pressed.connect(func():
		DisplayServer.clipboard_set(raw)
		b.text="已复制")
	parent.add_child(b)

func _add_user_card(_w: float, ev: Dictionary) -> void:
	var card := _make_card(_layer_col(), C.BLUE)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	card.add_child(vbox)

	var head := Label.new()
	head.text = "你"
	head.add_theme_font_override("font", C.font(1))
	head.add_theme_font_size_override("font_size", 14)
	head.add_theme_color_override("font_color", _accent_text())
	vbox.add_child(head)

	var img_row: HFlowContainer = null
	var texts := PackedStringArray()
	for blk in ev.get("content", []):
		if not blk is Dictionary:
			continue
		if str(blk.get("type", "")) == "image":
			if img_row == null:
				img_row = HFlowContainer.new()
				img_row.add_theme_constant_override("h_separation", 8)
				vbox.add_child(img_row)
			_append_image_thumb(img_row, blk)
		else:
			texts.append(str(blk.get("text", "")))
	if not texts.is_empty():
		var r := _make_richtext("\n".join(texts))
		vbox.add_child(r)
	_feed.add_child(card)

func _add_assistant_card(_w: float, ev: Dictionary) -> void:
	var text := str(ev.get("text", "")).strip_edges()
	var reasoning := str(ev.get("reasoning", "")).strip_edges()
	if text.is_empty() and reasoning.is_empty():
		return
	var seq_key := str(ev.get("seq", 0))
	var card := _make_card(_surface(), _rule())
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	card.add_child(vbox)

	var meta := "智能体"
	if ev.get("incomplete",false):meta+="  ·  未完成"
	elif ev.get("partial",false):meta+="  ·  续答中"
	var lat := int(ev.get("latencyMs", 0))
	if lat > 0:
		meta += "   ·   %d ms" % lat
	var usage: Dictionary = ev.get("usage", {}) if ev.get("usage", {}) is Dictionary else {}
	var tot := int(usage.get("total_tokens", usage.get("totalTokenCount", 0)))
	if tot > 0:
		meta += "   ·   %d tokens" % tot
	var head := Label.new()
	head.text = meta
	head.add_theme_font_override("font", C.font(2))
	head.add_theme_font_size_override("font_size", 13)
	head.add_theme_color_override("font_color", _muted())
	var top:=HBoxContainer.new()
	head.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	head.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	top.add_child(head)
	vbox.add_child(top)
	if not text.is_empty() and not ev.get("partial",false):
		_copy_button(top,"复制原文",str(ev.text))

	if not reasoning.is_empty():
		var open_r := bool(expanded_reasoning.get(seq_key, false))
		var rbtn := Button.new()
		rbtn.text = ("▾ 收起思考过程" if open_r else "▸ 展开思考过程 (%d 字)" % reasoning.length())
		rbtn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		rbtn.add_theme_font_size_override("font_size", 13)
		C.skin(rbtn, "inline")
		rbtn.pressed.connect(func():
			expanded_reasoning[seq_key] = not open_r
			_rebuild())
		vbox.add_child(rbtn)
		if open_r:
			var rlbl := Label.new()
			rlbl.text = reasoning
			rlbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			rlbl.add_theme_font_size_override("font_size", 14)
			rlbl.add_theme_color_override("font_color", _muted())
			vbox.add_child(rlbl)

	if not text.is_empty():
		vbox.add_child(_make_richtext(text))
	_feed.add_child(card)

func _add_tool_card(_w: float, call_ev: Dictionary, res_ev: Dictionary) -> void:
	var cid := _tool_id(call_ev)
	var tname := str(call_ev.get("name", ""))
	var label_cn: String = COMMANDS.caption(tname)
	var has_res := not res_ev.is_empty()
	var ok_res := bool(res_ev.get("ok", false))
	var border_col := C.GOOD if (has_res and ok_res) else C.DANGER if (has_res and not ok_res) else C.WARN
	var card := _make_card(_layer_col() if not light else Color("eceef2"), border_col)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	card.add_child(vbox)

	var status_word := "完成" if (has_res and ok_res) else "未完成" if has_res else "执行中" if dsh.loop.is_running() else "未取得结果"
	if has_res and res_ev.get("output") is Dictionary and res_ev.output.get("denied_by_user",false):
		status_word="已拒绝"
	var top := HBoxContainer.new()
	vbox.add_child(top)
	var title := Label.new()
	var decision:=str(res_ev.get("approval",""))
	if decision=="auto":status_word+=" · 自动批准"
	elif decision in ["manual","each","fallback"]:status_word+=" · 手动批准"
	title.text = "%s   ·   %s   ·   %s" % [label_cn, COMMANDS.NAMES.get(tname,tname), status_word]
	title.tooltip_text=tname
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_override("font", C.font(2))
	title.add_theme_font_size_override("font_size", 13)
	title.add_theme_color_override("font_color", _ink())
	top.add_child(title)

	var is_exp := bool(expanded_tools.get(cid, false))
	var tog := Button.new()
	tog.text = "收起详情" if is_exp else "详情"
	tog.add_theme_font_size_override("font_size", 12)
	C.skin(tog, "inline")
	tog.pressed.connect(func():
		expanded_tools[cid] = not is_exp
		_rebuild())
	top.add_child(tog)

	if has_res:
		var atts: Array = res_ev.get("attachments", []) if res_ev.get("attachments", []) is Array else []
		if not atts.is_empty():
			var row := HFlowContainer.new()
			row.add_theme_constant_override("h_separation", 8)
			vbox.add_child(row)
			for att in atts:
				if att is Dictionary and str(att.get("type", "")) == "image":
					_append_image_thumb(row, att)

	if is_exp:
		var args:Dictionary=call_ev.get("arguments",{})
		var line:String=dsh.commands.editable_line(tname,args)
		var output:=JSON.stringify(res_ev.get("output",{}),"  ",false)
		var bar:=HFlowContainer.new()
		vbox.add_child(bar)
		if has_res:_copy_button(bar,"复制结果",output)
		if not line.is_empty():
			_copy_button(bar,"复制命令",line)
			var edit:=Button.new()
			edit.name="EditInConsole"
			edit.text="在控制台编辑"
			edit.disabled=dsh.loop.is_running()
			edit.tooltip_text="仅填入空白命令行，按 Enter 才会执行。"
			edit.add_theme_font_size_override("font_size",13)
			C.skin(edit,"inline")
			_compact_btn_pad(edit,8.)
			edit.pressed.connect(func():edit_command.emit(line))
			bar.add_child(edit)
		# Receipts are plain data. Do not interpret Markdown, links or markup.
		var detail:=RichTextLabel.new()
		detail.name="ToolReceipt"
		detail.auto_translate_mode=Node.AUTO_TRANSLATE_MODE_DISABLED
		detail.selection_enabled=true
		detail.bbcode_enabled=false
		detail.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		detail.add_theme_font_override("normal_font",C.font(2))
		detail.add_theme_font_size_override("normal_font_size",14)
		detail.add_theme_color_override("default_color",_ink())
		detail.text=(line if not line.is_empty() else tname+" "+JSON.stringify(args))+"\n"+(output if has_res else C.UI.text("等待返回"))
		detail.custom_minimum_size.y=clampf(22.*(detail.text.count("\n")+2),80.,clampf(size.y*.36,112.,340.))
		vbox.add_child(detail)
	_feed.add_child(card)

func _add_approval_card(_w: float, req: Dictionary) -> void:
	var card := _make_card(Color("f1c21b22"), C.WARN)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	card.add_child(vbox)
	var t := Label.new()
	var policy:=str(req.get("policy","manual"))
	t.text = "请确认本次操作" if policy=="each" else "自动审查转手动确认" if policy=="fallback" else "请确认高风险操作"
	t.add_theme_font_override("font", C.font(1))
	t.add_theme_font_size_override("font_size", 16)
	t.add_theme_color_override("font_color", Color("8e6a00") if light else C.WARN)
	vbox.add_child(t)
	var desc := Label.new()
	desc.text = "%s\n工具: %s  参数: %s" % [
		str(req.get("reason", "")),
		str(req.get("name", "")),
		JSON.stringify(req.get("arguments", {}))
	]
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_font_size_override("font_size", 14)
	desc.add_theme_color_override("font_color", _ink())
	vbox.add_child(desc)

	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 10)
	vbox.add_child(btns)
	var allow := Button.new()
	allow.text = "允许执行"
	allow.custom_minimum_size = Vector2(128., 40.)
	C.skin(allow, "danger")
	allow.pressed.connect(func():
		pending_approval.clear()
		if dsh != null:
			dsh.loop.approve_pending(true)
		_rebuild())
	btns.add_child(allow)
	var deny := Button.new()
	deny.text = "拒绝"
	deny.custom_minimum_size = Vector2(108., 40.)
	C.skin(deny, "secondary")
	deny.pressed.connect(func():
		pending_approval.clear()
		if dsh != null:
			dsh.loop.approve_pending(false)
		_rebuild())
	btns.add_child(deny)
	_feed.add_child(card)

func _append_image_thumb(parent: Container, blk: Dictionary) -> void:
	var box := PanelContainer.new()
	var sb := C.rect(_bg(), 4., 1, _rule())
	sb.content_margin_top = 4.
	sb.content_margin_bottom = 4.
	box.add_theme_stylebox_override("panel", sb)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 3)
	box.add_child(vb)
	var tex: ImageTexture = dsh.session.load_attachment_texture(blk) if dsh != null else null
	if tex != null:
		var tr := TextureRect.new()
		tr.texture = tex
		tr.custom_minimum_size = Vector2(168., 96.)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		vb.add_child(tr)
	var cap := Label.new()
	cap.text = "%s (%d×%d)" % [str(blk.get("label", "image")).left(16), int(blk.get("width", 0)), int(blk.get("height", 0))]
	if blk.has("observation"):
		var stamp: Dictionary = blk.observation
		cap.text = str(stamp.get("scene", "现场画面"))
		if stamp.has("tick"):
			cap.text += "\n第 %d 步 · %d Hz" % [stamp.tick, stamp.hz]
	if blk.get("localOnly", false):
		cap.text += "\n图片留在本机"
	if tex == null:
		cap.text += "\n附件缺失或已损坏"
	cap.tooltip_text = cap.text
	cap.clip_text = true
	cap.custom_minimum_size.x = 168.
	cap.add_theme_font_override("font", C.font(2))
	cap.add_theme_font_size_override("font_size", 11)
	cap.add_theme_color_override("font_color", _muted())
	vb.add_child(cap)
	parent.add_child(box)

func _make_card(bg_col: Color, left_accent: Color) -> PanelContainer:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg_col
	sb.border_width_left = 3
	sb.border_color = left_accent
	sb.content_margin_left = 14.
	sb.content_margin_right = 14.
	sb.content_margin_top = 10.
	sb.content_margin_bottom = 10.
	card.add_theme_stylebox_override("panel", sb)
	return card

func _make_richtext(raw: String) -> RichTextLabel:
	var rtl := RichTextLabel.new()
	rtl.bbcode_enabled = false
	rtl.fit_content = true
	rtl.scroll_active = false
	rtl.selection_enabled = true
	rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rtl.add_theme_font_override("normal_font", C.font(0))
	rtl.add_theme_font_override("bold_font", C.font(1))
	rtl.add_theme_font_override("mono_font", C.font(2))
	rtl.add_theme_font_size_override("normal_font_size", 16)
	rtl.add_theme_font_size_override("bold_font_size", 16)
	rtl.add_theme_font_size_override("mono_font_size", 15)
	rtl.add_theme_color_override("default_color", _ink())
	rtl.add_theme_font_override("italics_font",C.font(0))
	rtl.add_theme_constant_override("line_separation",4)
	rtl.meta_clicked.connect(_open_link)
	MARKDOWN.new(rtl,light,app).render(raw)
	return rtl

func _open_link(meta:Variant)->void:
	if dsh.loop.is_running():
		_status_lbl.text="请等本次答复完成后再跳转"
		return
	if not CONTEXT.jump(app,str(meta)):
		_status_lbl.text="当前场景没有这个入口，或记录未覆盖这个时间"

func _scroll_to_bottom() -> void:
	if is_instance_valid(_scroll):
		var bar := _scroll.get_v_scroll_bar()
		if bar != null:
			_scroll.scroll_vertical = int(bar.max_value)

# --- User actions ---

# Only the worker owns these image resources. It never reads a live
# session or a Control. Decode and encode outside the input callback.
class BitmapJob extends RefCounted:
	var result:Dictionary={}
	var preview:Image
	var source:Image
	var qa:=false
	func run()->void:
		if source==null:
			var reader:RefCounted=ClassDB.instantiate("FlightRuntime")
			source=reader.call("clipboard_bitmap")
		if source==null or source.is_empty():return
		var store:=preload("res://dsh/dsh_session.gd").new()
		store.qa_mode=qa
		result=store.store_image(source,"clipboard")
		if result.is_empty():return
		var extent:=source.get_size()
		var factor:=minf(336./extent.x,192./extent.y)
		if factor<1.:source.resize(maxi(1,roundi(extent.x*factor)),maxi(1,roundi(extent.y*factor)),Image.INTERPOLATE_BILINEAR)
		preview=source

var _reading_bitmap:=false

func _paste_bitmap(image:Image=null)->void:
	if _reading_bitmap:return
	if pending_images.size()>=_image_limit():
		status_text="最多 %d 张，请先移除一张或修改图片上限"%_image_limit()
		if is_instance_valid(_status_lbl):_status_lbl.text=status_text
		return
	_reading_bitmap=true
	var destination=dsh.session
	var token:String=destination.session_id
	var service:=_draft_service
	var job:=BitmapJob.new()
	job.source=image
	job.qa=destination.qa_mode
	if is_instance_valid(_status_lbl):_status_lbl.text="正在读取截图…"
	var handle:=WorkerThreadPool.add_task(job.run,false,"PAC clipboard bitmap")
	# Always return through the input loop, even for a tiny image.
	await get_tree().process_frame
	while not WorkerThreadPool.is_task_completed(handle):
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(handle)
	_reading_bitmap=false
	if not is_instance_valid(dsh) or dsh.session!=destination or destination.session_id!=token or service!=_draft_service:return
	if job.preview!=null:destination.cache_preview(job.result,job.preview)
	add_image_attachment(job.result)

func _paste_clipboard()->bool:
	if dsh==null or (history_open and size.x<725.) or is_dialog_open_for_paste():return false
	var paths:=PackedStringArray()
	if OS.get_name()=="Windows" and ClassDB.class_has_method("FlightRuntime","clipboard_files"):
		var bridge:RefCounted=ClassDB.instantiate("FlightRuntime")
		if bridge.has_method("clipboard_has_bitmap") and bridge.call("clipboard_has_bitmap"):
			_paste_bitmap()
			return true
		paths=bridge.call("clipboard_files")
	if paths.is_empty() and DisplayServer.clipboard_has_image():
		var image:=DisplayServer.clipboard_get_image()
		if image!=null and not image.is_empty():
			_paste_bitmap(image)
			return true
	if paths.is_empty():
		var value:=DisplayServer.clipboard_get().strip_edges()
		if value.begins_with("file://"):
			for line in value.split("\n",false):
				var path:=line.strip_edges()
				if not path.begins_with("file:///"):return false
				path=path.trim_prefix("file://").uri_decode()
				if OS.get_name()=="Windows":path=path.trim_prefix("/")
				paths.append(path)
	return _paste_objects(paths,null)

func is_dialog_open_for_paste()->bool:
	return is_instance_valid(_file_dialog) and _file_dialog.visible

func _paste_objects(paths:PackedStringArray,image:Image)->bool:
	if paths.is_empty() and image==null:return false
	if paths.size()>64:
		status_text="一次最多粘贴 64 个文件"
		_rebuild()
		return true
	var skipped:=0
	var remaining:=65536
	if image!=null:
		if pending_images.size()>=_image_limit():skipped+=1
		else:
			var shot:Dictionary=dsh.session.store_image(image,"clipboard")
			if shot.is_empty():skipped+=1
			else:pending_images.append(shot)
	for src in paths:
		var path:=src.replace("\\","/")
		var ext:=path.get_extension().to_lower()
		if path.begins_with("//") or path.contains("://") or not path.is_absolute_path():
			skipped+=1
			continue
		if ext in ["png","jpg","jpeg","webp"]:
			if pending_images.size()>=_image_limit():
				skipped+=1
				continue
			var att:Dictionary=dsh.session.store_image_file(path)
			if att.is_empty():skipped+=1
			else:pending_images.append(att)
			continue
		if ext not in ["txt","md","log","json","jsonl","csv","xml","ini","cfg","yaml","yml","toml","gd","py","cpp","hpp","ts"]:
			skipped+=1
			continue
		var file:=FileAccess.open(path,FileAccess.READ)
		if file==null or file.get_length()==0 or file.get_length()>remaining:
			skipped+=1
			continue
		var data:=file.get_buffer(file.get_length())
		if data.has(0):
			skipped+=1
			continue
		var body:=data.get_string_from_utf8()
		if body.is_empty() or body.to_utf8_buffer()!=data:
			skipped+=1
			continue
		remaining-=data.size()
		# File text is visible and editable before the user sends it.
		_input.insert_text_at_caret("\n["+path.get_file()+"]\n"+body+"\n")
	status_text="%d 个项目未读入，请检查格式、图片上限或文本大小（合计 64 KiB）"%skipped if skipped else ""
	_rebuild.call_deferred()
	return true

func _on_composer_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not _input.has_ime_text():
		if e.keycode in [KEY_ENTER, KEY_KP_ENTER] and not e.shift_pressed:
			get_viewport().set_input_as_handled()
			if not e.echo:_do_send()

func _resume_answer(sid:String,end_seq:int)->void:
	if dsh==null or dsh.loop.is_running():return
	_last_error=""
	_follow_tail=true
	_new_content=false
	_switching=true
	if size.x<725.:history_open=false
	var result:Dictionary=await dsh.loop.resume_answer(context_tag,sid,end_seq)
	_last_error=str(result.get("error",""))
	_partial=""
	status_text=""
	_rebuild()
	if visible and is_instance_valid(_input):_input.grab_focus()

func _do_send() -> void:
	if _reading_bitmap:return
	if dsh == null or dsh.loop.is_running():
		return
	var text := _input.text.strip_edges() if is_instance_valid(_input) else ""
	if text.is_empty() and pending_images.is_empty():
		return
	var ready: Dictionary = dsh.loop.validate_request(text, pending_images)
	if not ready.ok:
		_last_error = ready.error
		_rebuild()
		return
	_last_error = ""
	_partial=""
	_switching=true
	_first_event=-1
	_follow_tail=true
	_new_content=false
	_input_state.clear()
	if size.x<725.:history_open=false
	var imgs: Array = pending_images.duplicate(true)
	pending_images.clear()
	if is_instance_valid(_input):
		_input.text = ""
	status_text = "DSH 内核正在准备回合…"
	_rebuild()
	var res: Dictionary = await dsh.loop.run_turn(text, imgs, context_tag)
	if not bool(res.get("ok", false)):
		_last_error = str(res.get("error", ""))
		# A second Enter must not replay a write that has a receipt. Preserve
		# any new draft typed during the request, even when it was cancelled.
		if not res.get("hasReceipt",false) and is_instance_valid(_input) and _input.text.is_empty() and pending_images.is_empty():
			_input.text=text
			_input.set_caret_line(_input.get_line_count()-1)
			_input.set_caret_column(_input.get_line(_input.get_caret_line()).length())
			pending_images.assign(imgs)
	_partial=""
	status_text = ""
	_dirty=true
	_activity()
	if visible:
		_rebuild()

func _do_stop() -> void:
	if dsh != null:
		dsh.loop.cancel_turn()
	pending_approval.clear()
	status_text = ""
	_rebuild()

func _do_new_session() -> void:
	if dsh == null or dsh.loop.is_running():
		return
	_stash_draft()
	dsh.session.reset_session()
	_switching=true
	_history_query=""
	if size.x<725.:history_open=false
	_clear_draft()
	pending_approval.clear()
	status_text = ""
	_rebuild()

func _do_compact() -> void:
	if dsh == null or dsh.loop.is_running():
		return
	var res: Dictionary = dsh.loop.compact_current_session()
	status_text = "已压缩上下文" if bool(res.get("ok", false)) else str(res.get("error", ""))
	_rebuild()

func _do_export_md() -> void:
	if dsh == null or dsh.session.events.is_empty():
		status_text = "当前对话为空，无法导出"
		_rebuild()
		return
	var dir_path := ProjectSettings.globalize_path(dsh.session._root_dir() + "/exports")
	DirAccess.make_dir_recursive_absolute(dir_path)
	var dest := dir_path + "/" + str(dsh.session.session_id) + ".md"
	var f := FileAccess.open(dest, FileAccess.WRITE)
	if f != null:
		f.store_string(dsh.session.export_markdown())
		f.close()
		status_text = "已导出 Markdown: " + dest.get_file()
	else:
		status_text = "导出失败，无法写入文件"
	_rebuild()

func _open_file_picker() -> void:
	if not is_instance_valid(_file_dialog):
		_file_dialog = preload("res://attachment_picker.gd").new()
		_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_file_dialog.files_selected.connect(_on_files_selected)
		add_child(_file_dialog)
	_file_dialog.popup_centered_ratio(0.65)

func _on_files_selected(paths: PackedStringArray) -> void:
	if dsh == null:
		return
	if paths.size() + pending_images.size() > _image_limit():
		status_text = "还可选择 %d 张，本次未添加" % maxi(0, _image_limit() - pending_images.size())
		_rebuild()
		return
	var failed := 0
	for path in paths:
		var att: Dictionary = dsh.session.store_image_file(path)
		if att.is_empty():
			failed += 1
		else:
			pending_images.append(att)
	status_text = "%d 张未读入，请检查文件格式或大小" % failed if failed > 0 else ""
	_rebuild()

func _refresh_feed() -> void:
	if not _refresh_queued:return
	_refresh_queued=false
	if not visible:return
	# During multi-step tasks only update appended events, unfinished tool
	# cards and the ephemeral tail. Keep the editor, IME, selection and
	# history sidebar alive instead of reopening every conversation file.
	if not _turn_rows_ready or not dsh.loop.is_running() or not is_instance_valid(_feed):
		_rebuild()
		return
	_dirty=false
	_turn_stage.text=status_text
	_turn_stage.tooltip_text=status_text
	_restoring=true
	while _feed.get_child_count()>_settled_rows:
		var item:=_feed.get_child(-1)
		_feed.remove_child(item)
		item.queue_free()
	var events:Array=dsh.session.events
	for i in range(_rendered_events,events.size()):
		_render_event(events[i],{})
	_rendered_events=events.size()
	_settled_rows=_feed.get_child_count()
	_live_rows()
	_restore_view.call_deferred(_scroll_generation)

func _on_dsh_event(event_name: String, payload: Dictionary) -> void:
	if event_name in ["turn/start","step/start"] and _turn_start<0:
		_turn_start=Time.get_ticks_msec()
		set_process(true)
	match event_name:
		"turn/start":
			_partial=""
			_turn_rows_ready=false
			_follow_tail=true
			_switching=true
		"step/start":
			var limit:=int(payload.get("maxSteps",0))
			var step:=int(payload.get("stepIndex",1))
			status_text="第 %d 步 · 整理现场信息"%step if limit==0 else "第 %d / %d 步"%[step,limit]
			if payload.get("summary",false):status_text=str(payload.reason)+"，正在汇总"
		"answer/partial":
			_partial=str(payload.text)
			status_text="正在继续生成 · 已收到 %d 字"%_partial.length()
		"assistant/message":
			_partial=""
		"tool/review":
			status_text="正在核对本轮授权…"
		"tool/call":
			var tn := str(payload.get("name", ""))
			status_text = C.UI.text("正在执行工具 · %s…") % C.UI.text(COMMANDS.caption(tn))
		"tool/approval_required":
			pending_approval = payload.duplicate(true)
			status_text = "等待你确认本次操作…"
			# Never move the caret out of an active shell command.
			if not visible and app != null and app.has_method("_open_agent"):
				var console=app.get("command_console")
				if not is_instance_valid(console) or not console.visible:app._open_agent()
		"tool/result":
			pending_approval.clear()
			status_text = "已收到工具回执，生成答复中…" if payload.get("ok",false) else "工具未完成，正在核对原因…"
		"turn/end", "turn/error":
			_partial=""
			_turn_start=-1
			set_process(false)
			pending_approval.clear()
			status_text = ""
	if not _follow_tail and event_name in ["answer/partial","assistant/message","tool/result","turn/error"]:_new_content=true
	_dirty=true
	_activity()
	if visible and not _refresh_queued:
		_refresh_queued = true
		_refresh_feed.call_deferred()
