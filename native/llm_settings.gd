# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Carbon-styled Settings view for LLM providers, multimodal vision options,
## and DeepSeek Harness (DSH) microkernel configuration.

const C = preload("res://carbon.gd")
const DSH_CFG = preload("res://dsh/dsh_config.gd")

signal open_agent
signal notice(text: String)

const PAGES := {"agent":"LLM 连接", "assistant":"内置智能体", "mcp":"MCP"}
const OPTIONS := {
	"agent": ["provider","protocol","base_url","api_key","model","supports_vision","timeout_sec"],
	"assistant": ["temperature","max_tokens","max_steps","approval_mode","auto_screenshot","max_context_images","system_prompt"],
	"mcp": ["mcp_mode"]
}

var section: String = "agent"
var _focus_y := -1
var dsh: Node
var draft: Dictionary = {}
var light: bool = false
var focused_key: String = ""
var reveal_key: bool = false
var testing: bool = false
var test_status: String = ""
var test_ok: int = 0 # 0=none, 1=ok, -1=err

var _scroll: ScrollContainer
var _status_label: Label
var _test_btn: Button
var _key_edit: LineEdit

func setup(dsh_runtime: Node, day_mode: bool, focus_key: String = "") -> void:
	dsh = dsh_runtime
	light = day_mode
	if not C.palette_events.changed.is_connected(_palette):C.palette_events.changed.connect(_palette)
	focused_key = focus_key.get_slice(":", 1) if ":" in focus_key else focus_key
	if focused_key == "supports_vision": focused_key = "vision"
	if not PAGES.has(section): section = "agent"
	for page in OPTIONS:
		if focused_key in OPTIONS[page] or (page == "agent" and focused_key == "vision"):
			section = page
			break
	reveal_key = false
	_focus_y = -1
	draft = dsh.config.duplicate(true) if dsh != null else DSH_CFG.defaults()
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()

func _palette() -> void:
	light = C.LIGHT
	if is_inside_tree() and visible:
		_build()

func _input_bg() -> Color:
	return Color("e4e6ea") if light else Color("2b2e35")

func _input_ink() -> Color:
	return Color("161616") if light else C.INK

func _input_hint() -> Color:
	return Color("525252") if light else C.MUTED

func _card_bg() -> Color:
	return Color("eaecef") if light else Color("1c1f26")

func _style_edit(edit: Control) -> void:
	var normal := C.rect(_input_bg(), 12., 1, Color("6f6f6f") if light else C.MUTED)
	var focus := C.rect(_input_bg(), 12., 2, C.BLUE)
	var ro_bg := Color("eceef1") if light else Color("1d2026")
	var ro_style := C.rect(ro_bg, 12., 1, Color("b8bdc5") if light else C.RULE)
	edit.add_theme_stylebox_override("normal", normal)
	edit.add_theme_stylebox_override("focus", focus)
	edit.add_theme_stylebox_override("read_only", ro_style)
	edit.add_theme_color_override("font_color", _input_ink())
	edit.add_theme_color_override("font_uneditable_color", _input_hint())
	edit.add_theme_color_override("font_placeholder_color", _input_hint())
	edit.add_theme_color_override("caret_color", _input_ink())
	edit.add_theme_color_override("selection_color", C.BLUE)
	edit.add_theme_font_override("font", C.font(0))
	edit.add_theme_font_size_override("font_size", 16)

func _build() -> void:
	var previous := _scroll.scroll_vertical if is_instance_valid(_scroll) else 0
	for ch in get_children():
		remove_child(ch)
		ch.queue_free()
	_key_edit = null
	_test_btn = null
	_status_label = null
	var x := clampf(size.x * .031, 14., 38.)
	var w := maxf(332., size.x - 2. * x)
	var narrow := w < 560.
	var content_top := 94. if narrow else 83.
	var title_w := w if narrow else w - 161.
	C.label(self, str(PAGES[section]), x, 9., title_w, 38., 26, C.INK, 1)
	var right := x + w
	if section == "agent":
		_test_btn = C.button(self, "测试中…" if testing else "测试连接", right - 133., 13., 133., 37.,
			_run_test, "secondary", "connection-signal", 15)
		_test_btn.disabled = testing or dsh == null
	elif section == "assistant":
		C.button(self,"打开智能体",right - 145.,13.,145.,37.,
			func(): open_agent.emit(),"primary","network--3",15)
	else:
		var console := C.button(self,"打开控制台",right - 145.,13.,145.,37.,
			func(): dsh.show_console.emit(),"secondary","activity",15)
		console.disabled = dsh == null
	var hint := {"agent":"设置模型服务与图片输入权限。", "assistant":"设置本机助手如何回复、使用工具和附图。",
		"mcp":"管理本机客户端的查询和控制权限。"}
	var subtitle := C.label(self,str(hint[section]),x,48.,w,30.,14,C.MUTED)
	subtitle.tooltip_text = subtitle.text
	if section == "agent" and not test_status.is_empty():
		var ink := C.GOOD if test_ok > 0 else (C.DANGER if test_ok < 0 else C.PALE)
		if light: ink = Color("198038") if test_ok > 0 else (Color("a2191f") if test_ok < 0 else C.BLUE)
		_status_label = C.label(self,test_status,x,content_top,w,32.,14,ink)
		_status_label.tooltip_text = test_status
		content_top += 37.
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	C.place(self,_scroll,x,content_top,w,maxf(94.,size.y-content_top-14.))
	var body := Control.new()
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scroll.add_child(body)
	var iw := w - 17.
	var y := 4.
	match section:
		"agent": y = _connection(body,iw)
		"assistant": y = _assistant(body,iw)
		"mcp": y = _mcp(body,iw)
	C.divider(body,0.,y,iw)
	y += 12.
	var caption := "恢复" + str(PAGES[section]) + "默认值"
	var reset := C.button(body,caption,0.,y,180.,38.,_restore_page,"secondary","renew",14)
	reset.name = "ResetPage"
	if section == "agent":
		reset.tooltip_text = "只重置连接参数。若默认服务不同，将清除当前密钥。"
		C.button(body,"清除密钥",188.,y,122.,38.,func():
			draft.api_key = ""
			reveal_key = false
			_commit(true)
			notice.emit("已清除本机保存的 API 密钥"),"ghost","close",14)
		y += 44.
		_note(body,reset.tooltip_text,y,iw)
	else:
		reset.tooltip_text = "仅重置本页配置，不影响其他设置。"
	body.custom_minimum_size = Vector2(iw, y + 50.)
	if _focus_y >= 0:
		previous = _focus_y
		_focus_y = -1
		focused_key = ""
	_scroll.set_deferred("scroll_vertical",previous)


func _note(parent:Control, message:String, y:float, width:float) -> void:
	var note := C.label(parent,message,0.,y,width,41.,14,C.MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.tooltip_text = message


func _restore_page() -> void:
	var defaults := DSH_CFG.restore_defaults(draft)
	for key in OPTIONS[section]:
		draft[key] = defaults[key]
	reveal_key = false
	_commit(true)
	notice.emit("已恢复「" + str(PAGES[section]) + "」本页默认值")


func _connection(body:Control, iw:float) -> float:
	var y := 4.
	var half := (iw - 16.) * .5
	var third := (iw - 24.) / 3.
	_focus_mark(body, "provider", 0., y, iw, 98.)
	# --- Section 1: Provider Presets ---
	_section_head(body, "服务商预设", 0., y, iw)
	y += 34.
	var cols := mini(DSH_CFG.PROVIDERS.size(),maxi(3,int(iw / 76.)))
	var pw := (iw - float(cols - 1) * 8.) / float(cols)
	var cur_prov := str(draft.get("provider", "deepseek"))
	for i in DSH_CFG.PROVIDERS.size():
		var p: Dictionary = DSH_CFG.PROVIDERS[i]
		var pid := str(p.id)
		var px := (i % cols) * (pw + 8.)
		var py := y + float(i / cols) * 63.
		var selected := pid == cur_prov
		var btn := C.button(body, "", px, py, pw, 56., _select_provider.bind(pid),
			"selected" if selected else "default", "", 15)
		btn.name = "prov_" + pid
		btn.tooltip_text = str(p.label) + "  ·  " + str(p.hint)
		btn.accessibility_name = str(p.label)
		if pid == "poe":
			btn.text = "Poe"
			continue
		var badge := TextureRect.new()
		badge.texture = C.icon("settings--adjust" if pid == "custom" else "providers/" + pid)
		badge.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		badge.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		badge.mouse_filter = MOUSE_FILTER_IGNORE
		if light and pid in ["openai","anthropic","openrouter","ollama","custom"]:
			badge.modulate = Color("161616")
		C.place(btn,badge,(pw-31.)*.5,12.,31.,31.)
	y += ceilf(float(DSH_CFG.PROVIDERS.size()) / float(cols)) * 63. + 3.
	var pinfo := DSH_CFG.provider_info(cur_prov)
	C.label(body, str(pinfo.label) + "    /    " + str(pinfo.hint), 0., y, iw, 28., 14, C.MUTED)
	y += 35.
	C.divider(body, 0., y, iw)
	y += 18.

	# --- Section 2: Endpoint & Credentials ---
	_section_head(body, "连接设置", 0., y, iw)
	y += 36.

	_focus_mark(body,"protocol",0.,y,third,76.)
	_field_label(body, "接口协议", 0., y, third)
	_field_label(body, "服务地址 (Base URL)", third + 12., y, iw - third - 12.)
	_focus_mark(body, "base_url", third + 12., y, iw - third - 12., 76.)
	var proto_idx := maxi(0, DSH_CFG.PROTOCOLS.find(str(draft.get("protocol", "openai"))))
	C.field(body, DSH_CFG.PROTOCOL_LABELS, proto_idx, 0., y + 28., third, 46., func(i):
		draft["protocol"] = DSH_CFG.PROTOCOLS[i]
		_commit(false))
	var url_edit := LineEdit.new()
	url_edit.name = "LlmBaseUrl"
	url_edit.text = str(draft.get("base_url", ""))
	url_edit.placeholder_text = "https://api.deepseek.com/v1"
	_style_edit(url_edit)
	url_edit.text_changed.connect(func(v):
		if v.strip_edges().trim_suffix("/") != str(draft.base_url).strip_edges().trim_suffix("/") and not str(draft.api_key).is_empty():
			draft["api_key"] = ""
			_key_edit.clear()
			var label := body.get_node_or_null("KeyState") as Label
			if label != null:label.text = "API 密钥  (未填写)"
			notice.emit("服务地址已改变，请重新填写对应密钥")
		draft["base_url"] = v
		_commit(false))
	C.place(body, url_edit, third + 12., y + 28., iw - third - 12., 46.)
	y += 92.

	var key_label := C.label(body, "API 密钥  (" + DSH_CFG.masked_key(str(draft.get("api_key", ""))) + ")", 0., y, half, 24., 15, C.MUTED)
	key_label.name = "KeyState"
	_field_label(body, "模型名称 (Model ID)", half + 16., y, half)
	_focus_mark(body, "api_key", 0., y, half, 76.)
	_focus_mark(body, "model", half + 16., y, half, 76.)

	_key_edit = LineEdit.new()
	_key_edit.name = "LlmApiKey"
	_key_edit.secret = not reveal_key
	_key_edit.text = str(draft.get("api_key", ""))
	_key_edit.placeholder_text = "sk-... （本地 Ollama 可留空）"
	_style_edit(_key_edit)
	_key_edit.text_changed.connect(func(v):
		draft["api_key"] = v
		key_label.text = "API 密钥  (" + DSH_CFG.masked_key(v) + ")"
		_commit(false))
	_key_edit.text_submitted.connect(func(_v): _run_test())
	C.place(body, _key_edit, 0., y + 28., half - 64., 46.)
	C.button(body, "隐藏" if reveal_key else "显示", half - 59., y + 28., 59., 46., func():
		reveal_key = not reveal_key
		_build(), "default", "", 15)

	var model_edit := LineEdit.new()
	model_edit.name = "LlmModel"
	model_edit.text = str(draft.get("model", ""))
	model_edit.placeholder_text = "填写服务商提供的模型 ID"
	_style_edit(model_edit)
	model_edit.text_changed.connect(func(v): draft["model"] = v; _commit(false))
	C.place(body, model_edit, half + 16., y + 28., half, 46.)
	y += 84.

	# Quick model suggestion chips for current provider
	var suggested: Array = pinfo.get("models", [])
	if not suggested.is_empty():
		var across := 1 if half < 340. or suggested.any(func(v):return str(v).length() > 23) else (2 if half < 510. else 3)
		across = mini(suggested.size(),across)
		var chip_w := (half - (across-1)*6.) / across
		for idx in suggested.size():
			var mstr := str(suggested[idx])
			var is_cur := mstr == str(draft.get("model", ""))
			var cb := C.button(body, mstr, half+16.+(idx%across)*(chip_w+6.), y+(idx/across)*36., chip_w, 33., func():
				draft["model"] = mstr
				draft["supports_vision"] = bool(pinfo.vision) and not "v4-pro" in mstr.to_lower()
				_commit(true), "selected" if is_cur else "ghost", "", 13)
			cb.tooltip_text = mstr
		y += ceilf(float(suggested.size())/across)*36.+6.

	var probe := C.button(body, "正在测试…" if testing else "测试连接", 0., y, 146., 42.,
		_run_test, "primary", "connection-signal", 15)
	probe.name = "TestConnection"
	probe.disabled = testing or dsh == null
	probe.tooltip_text = "按当前地址和模型发起一次简短文本请求，不发送对话、图片或飞行数据。"
	var msg := test_status if not test_status.is_empty() else "仅发送简短文本，检查密钥和模型是否可用。"
	var feedback := C.label(body, msg, 158., y, iw - 158., 42., 14, C.GOOD if test_ok>0 else C.DANGER if test_ok<0 else C.MUTED)
	feedback.name = "TestResult"
	feedback.tooltip_text = msg
	y += 55.
	# Multimodal vision toggle
	_focus_mark(body, "vision", 0., y, iw, 54.)
	C.label(body, "允许发送截图与附图", 0., y, iw - 140., 46., 16)
	var vis_on := bool(draft.get("supports_vision", false))
	C.button(body, "已启用" if vis_on else "仅文本", iw - 130., y + 4., 130., 38., func():
		draft["supports_vision"] = not bool(draft.get("supports_vision", false))
		_commit(true), "active" if vis_on else "default", "checkmark" if vis_on else "", 15)
	y += 51.
	_focus_mark(body, "timeout_sec", 0., y, iw, 46.)
	C.label(body,"请求超时",0.,y,iw-142.,44.,16)
	_spin(body,iw-130.,y,130.,10.,300.,1.,float(draft.get("timeout_sec",90))," 秒",func(v):
		draft.timeout_sec = int(v)
		_commit(false))
	return y + 57.


func _mcp(body:Control, iw:float) -> float:
	_focus_mark(body,"mcp_mode",0.,4.,iw,78.)
	_field_label(body,"本机 MCP 访问",0.,4.,iw)
	var mode := int(draft.get("mcp_mode",0))
	var access := C.field(body,["关闭","仅查询","查询与控制"],mode,0.,32.,minf(iw,385.),42.,func(i):
		draft.mcp_mode = i
		_commit(true))
	access.name = "McpAccess"
	var states := ["客户端不能访问模拟器。","客户端可以读取当前状态。","客户端可以读取状态并发送控制命令。"]
	C.label(body,states[mode],0.,82.,iw,32.,15,C.INK)
	C.divider(body,0.,128.,iw)
	_section_head(body,"连接本机客户端",0.,144.,iw)
	C.label(body,"在控制台复制 MCP 连接配置。",0.,181.,iw,31.,15,C.MUTED)
	_note(body,"回放期间仅接受查询。关闭访问后，查询也会停用。",215.,iw)
	return 274.


func _assistant(body:Control, iw:float) -> float:
	var y := 4.
	var vis_on := bool(draft.get("supports_vision",false))
	_section_head(body,"回复与工具",0.,y,iw)
	y += 38.
	var fields := [
		["temperature","温度",0.,1.5,.1,""],
		["max_tokens","单次输出 Token",128.,65536.,128.,""],
		["max_steps","工具步数 · 0 不限",0.,512.,1.," 步"]
	]
	var columns := 3 if iw >= 515. else 1
	var width := (iw - (columns-1)*12.)/columns
	for j in fields.size():
		var item: Array = fields[j]
		var key := str(item[0])
		var left := (j%columns)*(width+12.)
		_field_label(body,str(item[1]),left,y,width)
		_focus_mark(body,key,left,y,width,75.)
		_spin(body,left,y+27.,width,item[2],item[3],item[4],float(draft[key]),item[5],func(v):
			draft[key] = float(v) if key == "temperature" else int(v)
			_commit(false))
		if (j+1)%columns == 0:y += 84.
	_focus_mark(body,"approval_mode",0.,y,iw,47.)
	var active:=DSH_CFG.approval_policy(draft)
	var start:=clampf(iw*.31,82.,164.)
	var cell:=(iw-start-4.)/3.
	C.label(body,"操作审批",0.,y,start-4.,42.,16)
	for i in DSH_CFG.APPROVAL_MODES.size():
		var mode:String=DSH_CFG.APPROVAL_MODES[i]
		var btn:=C.button(body,DSH_CFG.APPROVAL_TITLES[i],start+i*(cell+2.),y,cell,40.,func():
			if draft.get("approval_mode")!=mode:
				draft.approval_mode=mode
				_commit(true), "selected" if mode==active else "default","",15)
		btn.name="Approval_"+mode
		btn.tooltip_text=DSH_CFG.APPROVAL_HELP[i]
		btn.accessibility_name="操作审批 · "+DSH_CFG.APPROVAL_TITLES[i]
	y+=44.
	_note(body,DSH_CFG.APPROVAL_HELP[DSH_CFG.APPROVAL_MODES.find(active)],y,iw)
	y+=48.

	C.label(body, "问画面时附上现场截图", 0., y, iw - 140., 44., 17)
	_focus_mark(body,"auto_screenshot",0.,y,iw,46.)
	var auto_cap := bool(draft.get("auto_screenshot", false))
	var auto_btn := C.button(body, "自动截屏" if auto_cap and vis_on else "手动附图" if vis_on else "仅文本", iw - 130., y + 3., 130., 38., func():
		draft["auto_screenshot"] = not bool(draft.get("auto_screenshot", false))
		_commit(true), "active" if auto_cap and vis_on else "default", "checkmark" if auto_cap and vis_on else "", 15)
	auto_btn.disabled = not vis_on
	auto_btn.tooltip_text = "只在询问当前画面时附图。读仪表、查按键和已有附件时不自动拍摄。" if vis_on else "先开启图片输入"
	y += 60.

	_focus_mark(body,"max_context_images",0.,y,iw,47.)
	C.label(body,"每次请求的图片上限",0.,y,iw-140.,45.,16)
	_spin(body,iw-130.,y,130.,1.,8.,1.,float(draft.max_context_images)," 张",func(v):
		draft.max_context_images = int(v)
		_commit(false))
	y += 50.
	var note := "含历史附图和工具截屏。手动附图时跳过自动截屏。" if vis_on else "请在「LLM 连接」启用图片输入。仅文本时图片留在本机。"
	_note(body,note,y,iw)
	y += 45.
	_field_label(body, "附加系统提示词（可选）", 0., y, iw)
	_focus_mark(body, "system_prompt", 0., y, iw, 132.)
	var sys_edit := TextEdit.new()
	sys_edit.name = "LlmSystemPrompt"
	sys_edit.text = str(draft.get("system_prompt", ""))
	sys_edit.placeholder_text = "追加在飞行助手规则之后。例如，请始终使用公制单位。"
	sys_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_style_edit(sys_edit)
	sys_edit.text_changed.connect(func(): draft["system_prompt"] = sys_edit.text; _commit(false))
	C.place(body, sys_edit, 0., y + 28., iw, 96.)
	y += 140.

	return y

func _section_head(parent: Control, title: String, x: float, y: float, w: float) -> void:
	C.label(parent, title, x, y, w, 30., 20, C.INK, 1)

func _field_label(parent: Control, text: String, x: float, y: float, w: float) -> void:
	C.label(parent, text, x, y, w, 24., 15, C.MUTED)

func _focus_mark(parent: Control, target: String, x: float, y: float, w: float, h: float) -> void:
	if focused_key.is_empty() or focused_key != target:
		return
	_focus_y = maxi(0, int(y) - 12)
	var mark := Panel.new()
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := StyleBoxFlat.new()
	box.bg_color = Color(C.BLUE, 0.09)
	box.border_color = C.PALE
	box.set_border_width_all(2)
	box.set_corner_radius_all(3)
	mark.add_theme_stylebox_override("panel", box)
	C.place(parent, mark, x - 4., y - 4., w + 8., h + 8.)

func _spin(parent: Control, x: float, y: float, w: float, lo: float, hi: float, step_val: float, cur: float, suffix: String, fn: Callable) -> void:
	var box := SpinBox.new()
	box.min_value = lo
	box.max_value = hi
	box.allow_greater = hi in [512.,65536.]
	box.step = step_val
	box.value = cur
	box.suffix = suffix
	box.value_changed.connect(fn)
	var le := box.get_line_edit()
	_style_edit(le)
	le.add_theme_font_override("font", C.font(2))
	C.place(parent, box, x, y, w, 46.)

func _select_provider(pid: String) -> void:
	if pid == str(draft.provider):return
	reveal_key = false
	draft = DSH_CFG.apply_provider_preset(draft, pid)
	test_status = ""
	test_ok = 0
	_commit(true)

func _commit(rebuild: bool) -> void:
	if dsh != null:
		var merged: Dictionary = dsh.config.duplicate(true)
		for key in OPTIONS[section]:
			merged[key] = draft[key]
		if section == "agent" and merged != dsh.config:
			test_status = ""
			test_ok = 0
			var feedback := find_child("TestResult",true,false) as Label
			if is_instance_valid(feedback):
				feedback.text = "配置已变更，请重新测试连接"
				feedback.tooltip_text = feedback.text
				feedback.add_theme_color_override("font_color",C.MUTED)
			if is_instance_valid(_status_label):
				_status_label.text = "配置已变更，请重新测试连接"
				_status_label.tooltip_text = _status_label.text
				_status_label.add_theme_color_override("font_color",C.MUTED)
		draft = dsh.update_config(merged, true)
	if rebuild:
		_build()

func _run_test() -> void:
	if testing or dsh == null or section != "agent":
		return
	_commit(false)
	testing = true
	test_ok = 0
	test_status = "正在连接测试，请稍候…"
	_build()
	var candidate := draft.duplicate(true)
	var res: Dictionary = await dsh.test_connection(candidate)
	testing = false
	if candidate != draft:
		test_ok = 0
		test_status = "配置已变更，请重新测试连接"
	elif bool(res.get("ok", false)):
		test_ok = 1
		var ms := int(res.get("latency_ms", 0))
		var echo := str(res.get("text", "OK")).strip_edges().replace("\n", " ").left(48)
		test_status = "连接成功  ·  %d ms  ·  %s" % [ms, DSH_CFG.redact(echo, candidate)]
	else:
		test_ok = -1
		test_status = "连接失败  ·  " + DSH_CFG.redact(str(res.get("error", "未知错误")), candidate)
	if is_inside_tree():
		_build()
