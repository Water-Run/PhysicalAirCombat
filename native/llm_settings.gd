# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Carbon-styled Settings view for LLM providers, multimodal vision options,
## and DeepSeek Harness (DSH) microkernel configuration.

const C = preload("res://carbon.gd")
const DSH_CFG = preload("res://dsh/dsh_config.gd")

signal open_agent
signal notice(text: String)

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
	focused_key = focus_key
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

	var x := clampf(size.x * 0.05, 36., 58.)
	var w := maxf(480., size.x - x * 2.0)

	# Fixed header
	C.label(self, "LLM 与智能体", x, 30., w - 370., 52., 34, C.INK, 1)
	var ready := DSH_CFG.is_ready(draft)
	var pill_text := ("DSH 内核就绪 · " + str(draft.model)) if bool(ready.ok) else "未完成服务配置"
	var pill_col := (Color("198038") if light else C.GOOD) if bool(ready.ok) else (Color("8e6a00") if light else C.WARN)
	var pill := C.label(self, pill_text, x, 82., w - 370., 28., 15, pill_col, 2)
	pill.set_meta("fixed_preview", true)

	_test_btn = C.button(self, "测试中…" if testing else "测试连接", x + w - 356., 36., 164., 48.,
		_run_test, "secondary", "connection-signal", 16)
	_test_btn.disabled = testing
	C.button(self, "打开智能体", x + w - 180., 36., 180., 48.,
		func(): open_agent.emit(), "primary", "network--3", 17)

	# Live connection test feedback banner
	var content_top := 122.
	if not test_status.is_empty():
		var bar_col := Color("1980382e") if test_ok > 0 else Color("da1e282e") if test_ok < 0 else Color(C.BLUE, 0.16)
		var bar := C.divider(self, x, 118., w, 40., bar_col)
		bar.set_meta("fixed_preview", true)
		var ink := C.GOOD if test_ok > 0 else C.DANGER if test_ok < 0 else C.PALE
		if light:
			ink = Color("198038") if test_ok > 0 else Color("a2191f") if test_ok < 0 else C.BLUE
		_status_label = C.label(self, test_status, x + 14., 118., w - 28., 40., 15, ink, 0)
		_status_label.set_meta("fixed_preview", true)
		content_top = 170.

	# Scrollable form body
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	C.place(self, _scroll, x, content_top, w, maxf(200., size.y - content_top - 22.))

	var body := Control.new()
	var iw := w - 18.
	body.custom_minimum_size = Vector2(iw, 1120.)
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scroll.add_child(body)

	var y := 4.
	var half := (iw - 16.) * 0.5
	var third := (iw - 24.) / 3.0

	# --- Section 1: Provider Presets ---
	_section_head(body, "服务商预设", 0., y, iw)
	y += 34.
	var cols := 5 if iw < 760. else DSH_CFG.PROVIDERS.size()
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
			notice.emit("服务地址已改变，请重新填写对应密钥")
		draft["base_url"] = v
		_commit(false))
	C.place(body, url_edit, third + 12., y + 28., iw - third - 12., 46.)
	y += 92.

	_field_label(body, "API 密钥  (" + DSH_CFG.masked_key(str(draft.get("api_key", ""))) + ")", 0., y, half)
	_field_label(body, "模型名称 (Model ID)", half + 16., y, half)
	_focus_mark(body, "api_key", 0., y, half, 76.)
	_focus_mark(body, "model", half + 16., y, half, 76.)

	_key_edit = LineEdit.new()
	_key_edit.name = "LlmApiKey"
	_key_edit.secret = not reveal_key
	_key_edit.text = str(draft.get("api_key", ""))
	_key_edit.placeholder_text = "sk-... （本地 Ollama 可留空）"
	_style_edit(_key_edit)
	_key_edit.text_changed.connect(func(v): draft["api_key"] = v; _commit(false))
	C.place(body, _key_edit, 0., y + 28., half - 92., 46.)
	C.button(body, "隐藏" if reveal_key else "显示", half - 86., y + 28., 86., 46., func():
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
		var across := 1 if suggested.any(func(v):return str(v).length() > 23) else (2 if half < 510. else 3)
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

	# Multimodal vision toggle
	_focus_mark(body, "vision", 0., y, iw, 54.)
	C.label(body, "允许发送截图与上传的图片", 0., y, iw - 140., 46., 17)
	var vis_on := bool(draft.get("supports_vision", false))
	C.button(body, "已启用" if vis_on else "仅文本", iw - 130., y + 4., 130., 38., func():
		draft["supports_vision"] = not bool(draft.get("supports_vision", false))
		_commit(true), "active" if vis_on else "default", "checkmark" if vis_on else "", 15)
	y += 51.
	C.label(body, "每次请求最多包含的图片数（含历史和工具截屏）", 0., y, iw - 148., 46., 16)
	_spin(body, iw - 130., y, 130., 1., 8., 1., float(draft.max_context_images), " 张", func(v):
		draft.max_context_images = int(v)
		_commit(false))
	y += 54.
	C.label(body, "仅文本时图片保留在本机。切换服务会新开对话，原记录可查阅。", 0., y, iw, 32., 14, C.MUTED)
	y += 43.
	C.divider(body, 0., y, iw)
	y += 18.

	_section_head(body, "内置 DSH 与控制台", 0., y, iw)
	y += 36.
	_field_label(body, "本机 MCP 访问", 0., y, half)
	_focus_mark(body, "mcp_mode", 0., y, half, 76.)
	C.field(body, ["关闭","仅查询","查询与控制"], int(draft.get("mcp_mode",0)), 0., y+28., half, 46., func(i):
		draft["mcp_mode"]=i
		_commit(false))
	C.button(body,"打开控制台    Alt + `",half+16.,y+28.,half,46.,func():dsh.show_console.emit(),"secondary","activity",16)
	y+=84.
	C.label(body,"MCP 仅供本机客户端使用。控制台可复制连接配置，回放期间只接受查询。",0.,y,iw,32.,14,C.MUTED)
	y+=42.

	# Numeric parameters row
	_field_label(body, "温度 (0.0 – 1.5)", 0., y, third)
	_field_label(body, "单次最大输出 Token", third + 12., y, third)
	_field_label(body, "单回合最大工具步数", 2. * (third + 12.), y, third)
	_focus_mark(body, "temperature", 0., y, third, 76.)

	_spin(body, 0., y + 28., third, 0.0, 1.5, 0.1, float(draft.get("temperature", 0.3)), "", func(v):
		draft["temperature"] = float(v); _commit(false))
	_spin(body, third + 12., y + 28., third, 256., 16384., 256., float(draft.get("max_tokens", 2048)), "", func(v):
		draft["max_tokens"] = int(round(v)); _commit(false))
	_spin(body, 2. * (third + 12.), y + 28., third, 1., 16., 1., float(draft.get("max_steps", 8)), " 步", func(v):
		draft["max_steps"] = int(round(v)); _commit(false))
	y += 92.

	# Safety & auto-screenshot toggles
	_focus_mark(body, "confirm_dangerous", 0., y, iw, 50.)
	C.label(body, "高危操作二次确认（弹射、抛弃外挂、故障注入、重开架次需手动批准）", 0., y, iw - 140., 44., 17)
	var safe_on := bool(draft.get("confirm_dangerous", true))
	C.button(body, "开启保护" if safe_on else "直接执行", iw - 130., y + 3., 130., 38., func():
		draft["confirm_dangerous"] = not bool(draft.get("confirm_dangerous", true))
		_commit(true), "active" if safe_on else "danger", "checkmark" if safe_on else "", 15)
	y += 54.

	C.label(body, "提问时自动附带当前 3D 画面截屏（需开启多模态视觉）", 0., y, iw - 140., 44., 17)
	var auto_cap := bool(draft.get("auto_screenshot", false))
	var auto_btn := C.button(body, "自动截屏" if auto_cap and vis_on else "手动附图" if vis_on else "仅文本", iw - 130., y + 3., 130., 38., func():
		draft["auto_screenshot"] = not bool(draft.get("auto_screenshot", false))
		_commit(true), "active" if auto_cap and vis_on else "default", "checkmark" if auto_cap and vis_on else "", 15)
	auto_btn.disabled = not vis_on
	auto_btn.tooltip_text = "本轮已有手动附图时，跳过自动截屏。" if vis_on else "先开启图片输入"
	y += 60.

	# Custom System Prompt
	_field_label(body, "自定义附加系统提示词（可选，追加在飞行助手规则之后）", 0., y, iw)
	_focus_mark(body, "system_prompt", 0., y, iw, 132.)
	var sys_edit := TextEdit.new()
	sys_edit.name = "LlmSystemPrompt"
	sys_edit.text = str(draft.get("system_prompt", ""))
	sys_edit.placeholder_text = "例如：请始终使用公制单位并兼顾双机编队战术术语；分析受损时优先提醒剩余可用操控面。"
	sys_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_style_edit(sys_edit)
	sys_edit.text_changed.connect(func(): draft["system_prompt"] = sys_edit.text; _commit(false))
	C.place(body, sys_edit, 0., y + 28., iw, 96.)
	y += 140.

	# Footer actions
	C.button(body, "恢复默认配置", 0., y, 186., 44., func():
		draft = DSH_CFG.restore_defaults(draft)
		reveal_key = false
		test_status = ""
		test_ok = 0
		_commit(true)
		notice.emit("已恢复 LLM 与 DSH 默认配置"), "secondary", "renew", 16)
	C.button(body, "清除 API 密钥", 200., y, 174., 44., func():
		draft["api_key"] = ""
		test_status = ""
		test_ok = 0
		_commit(true)
		notice.emit("已清除本机保存的 API 密钥"), "ghost", "close", 16)
	var info_summary: String = str(dsh.status_badge()) if dsh != null else ""
	var foot := C.label(body, info_summary, 390., y, iw - 390., 44., 14, C.PALE, 2)
	foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	y += 64.

	body.custom_minimum_size = Vector2(iw, y)
	_scroll.set_deferred("scroll_vertical", previous)

func _section_head(parent: Control, title: String, x: float, y: float, w: float) -> void:
	C.label(parent, title, x, y, w, 30., 20, C.INK, 1)

func _field_label(parent: Control, text: String, x: float, y: float, w: float) -> void:
	C.label(parent, text, x, y, w, 24., 15, C.MUTED)

func _focus_mark(parent: Control, target: String, x: float, y: float, w: float, h: float) -> void:
	if focused_key.is_empty() or focused_key != target:
		return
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
		draft = dsh.update_config(draft, true)
	if rebuild:
		_build()

func _run_test() -> void:
	if testing or dsh == null:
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
		test_status = "连接成功 (%d ms) · 回复: %s" % [ms, echo]
	else:
		test_ok = -1
		test_status = "连接失败: " + str(res.get("error", "未知错误"))
	if is_inside_tree():
		_build()
