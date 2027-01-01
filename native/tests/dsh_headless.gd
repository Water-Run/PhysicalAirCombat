# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Real runtime, console dispatch, session files and HTTP adapters. Only
## the viewport and model service are synthetic. No main scene is opened.

const CONFIG = preload("res://dsh/dsh_config.gd")
const ADAPTER = preload("res://dsh/dsh_llm.gd")
const RUNTIME = preload("res://dsh/dsh_runtime.gd")
const PANEL = preload("res://agent_panel.gd")
const SETTINGS = preload("res://llm_settings.gd")
const C = preload("res://carbon.gd")
const TAPE = preload("res://flight_tape.gd")
const CONTEXT = preload("res://dsh/scene_context.gd")
const PAUSE = preload("res://pause_sheet.gd")
const GUIDE = preload("res://control_guide.gd")
const TEST_KEY := "pac-isolated-test-value"

class Host extends Node:
	enum State { STARTUP, MENU, OPENING, LOCAL, REMOTE, PAUSE, REPLAY }
	var mode := State.MENU
	var last_mode := State.LOCAL
	var home = preload("res://home.gd").new()
	var llm_modal: Control
	var command_console: Control
	var agent_panel: Control
	var binding_sheet: Control
	var guide: Control
	var flight: Node
	var hud: Node
	var runtime: RefCounted
	var playback: Node
	var frame := {}
	var packet := ""
	var tape := TAPE.new()
	var driver := {"throttle": 0.0}
	var meter := preload("res://store_meter.gd").new()
	var models := ["F-20", "J-7G", "F-15C"]
	var fields := []
	var preferences := {"fov": 64}
	var selection := {"aircraft": "F-20", "hour": 12, "runway": 0, "weather": 0, "scenario": 0, "fuel": 0.75, "loadout": 3}
	var captures := 0
	var open_settings_on_capture := false
	var panel_closed := false

	func close_agent_panel() -> void:
		panel_closed = true

	func _save_settings() -> void:
		pass

	static func marks(n: int) -> Image:
		var img := Image.create(64, 48, false, Image.FORMAT_RGB8)
		img.fill(Color.BLACK)
		for i in n:
			img.fill_rect(Rect2i(6 + i * 12, 20, 6, 8), Color.RED)
		return img

	func capture_agent_screenshot() -> Image:
		captures += 1
		await get_tree().process_frame
		if open_settings_on_capture:
			home.section = 3
			home.agent_open = true
		return marks(3)

class Playback extends Node:
	var frame: Dictionary
	var cursor := 0
	var events := []
	var playing := false
	var speed := .25
	var ticks := PackedInt64Array([150])
	var chart_data := PackedVector4Array([Vector4.ZERO])
	var tape: RefCounted

class Handbook extends Node:
	var section := 0
	var entry := "start"
	var wiki_history := []
	var catalog := ["F-20"]
	var charts := {"F-20": {}}
	var wiki := preload("res://wiki_catalog.gd").new()

	func _navigate(index: int) -> void:
		section = index

	func _wiki_follow(key: String) -> void:
		wiki_history.append(entry)
		entry = key

class PartSheet extends Node:
	var parts := {5: {"id": 5}}
	var detail := -1
	func _jump_to(index: int) -> void:
		detail = index

class Inspector extends Node:
	var pause_sheet := PartSheet.new()

var app := Host.new()
var dsh := RUNTIME.new()
var url: String
var failures := 0
var assertions := 0
var result := {}
var image_one: Dictionary
var image_two: Dictionary

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if DisplayServer.get_name() != "headless" or args.size() != 1 or not args[0].is_valid_int() or OS.get_environment("PAC_DSH_TEST") != "isolated":
		push_error("Use tools/test_dsh_headless.py with an isolated profile")
		quit(2)
		return
	url = "http://127.0.0.1:" + args[0]
	_run.call_deferred()

func check(ok: bool, why: String) -> void:
	assertions += 1
	if not ok:
		failures += 1
		push_error("DSH headless: " + why)

func _config(proto := "openai", model := "observe") -> Dictionary:
	var cfg := CONFIG.defaults()
	cfg.merge({"base_url": url + "/" + proto, "protocol": proto, "provider": "custom",
		"api_key": TEST_KEY, "model": model, "supports_vision": true, "timeout_sec": 10}, true)
	return cfg

func _run() -> void:
	root.add_child(app)
	app.home.aircraft_options = app.models
	root.add_child(dsh)
	dsh.boot(app, true)
	dsh.dsh_event.connect(func(name, payload):
		if name == "config/patched":
			check(not TEST_KEY in JSON.stringify(payload) and not payload.config.has("system_prompt"), "configuration event leaked private fields"))
	dsh.config_changed.connect(func(cfg): check(not cfg.has("api_key") and not cfg.has("base_url"), "settings signal contains credentials"))
	image_one = dsh.session.store_image(Host.marks(1), "private-test-filename.png")
	image_two = dsh.session.store_image(Host.marks(2), "private-other-filename.png")
	check(image_one.get("mimeType") == "image/png" and image_one != image_two, "lossless sample encoding")
	_check_projection()
	_check_responses()
	await _check_commands()
	await _check_keys()
	await _check_links()
	await _check_capture()
	await _check_protocols()
	await _check_cancel()
	await _check_approval()
	await _check_continuation()
	await _check_recovery()
	await _check_panel()
	await _check_replay()
	await _check_recording()
	check(not dsh.llm.is_busy() and not dsh.loop.is_running(), "unfinished requests")
	app.home.free()
	print("DSH headless checks=", assertions, " failures=", failures)
	quit(0 if failures == 0 else 2)

func _check_projection() -> void:
	var sess = dsh.session
	sess.create_session()
	sess.bind_service(CONFIG.service_scope(_config()))
	var bad := image_two.duplicate(true)
	bad.attachmentId = "00000000000000000000"
	var hidden := image_two.duplicate(true)
	hidden.localOnly = true
	sess.append_event("user/message", {"content": [image_one, image_two, hidden, bad]})
	var projected: Array = sess.build_model_messages(true, 1)
	var text := JSON.stringify(projected)
	check(text.contains("校验失败") and text.contains("仅文本") and text.contains("图片上限"), "three distinct image omissions")
	check(text.count('"type":"image"') == 1 and not text.contains("filename"), "image budget and filename privacy")
	check(not JSON.stringify(sess.build_model_messages(false, 4)).contains('"data"'), "text fallback sent bytes")
	var id: String = sess.session_id
	var branch: String = sess.fork_session()
	check(branch != id and not sess.needs_new_session(CONFIG.service_scope(_config())), "fork lost provider scope")
	check(sess.load_session(id) and sess.needs_new_session(CONFIG.service_scope(_config("gemini"))), "provider scope lost on reload")
	sess.append_event("assistant/message", {"toolCalls": [{"id": "x", "name": "get_settings"}, {"id": "y", "name": "get_runways"}]})
	sess.append_event("tool/result", {"callId": "x", "name": "get_settings", "output": {"ok": true}})
	sess.append_event("turn/end", {"status": "cancelled"})
	var n: int = sess.events.size()
	var messages: Array = sess.build_model_messages(true)
	check(messages.back().tool_call_id == "y" and messages.back().content.contains("interrupted") and sess.events.size() == n, "partial tool history was not repaired on projection")
	var cfg := _config()
	check(CONFIG.restore_defaults(cfg).api_key.is_empty(), "restored key on a different provider")
	check(CONFIG.apply_provider_preset(cfg, "deepseek").api_key.is_empty(), "preset reused a key")
	cfg.provider = "deepseek"
	cfg.base_url = "http://localhost.invalid/v1"
	cfg.api_key = ""
	check(not CONFIG.is_ready(cfg).ok, "lookalike host treated as loopback")
	check(not sess.load_session("../invalid") and not sess.delete_session("../invalid"), "invalid archive identifier")
	sess.reset_session()

func _check_responses() -> void:
	var malformed := {"openai": [{"choices": null}, {"choices": [{"message": null}]},
		{"choices": [{"message": {"tool_calls": [{"function": {"name": "get_settings", "arguments": "["}}]}}]},
		{"choices": [{"finish_reason": "length", "message": {"content": "partial"}}]}],
		"gemini": [{"candidates": [{}]}, {"candidates": [{"content": {"parts": [null]}}]}],
		"anthropic": [{"content": null}, {"content": [{"type": "tool_use", "input": null}]}]}
	for proto in malformed:
		for body in malformed[proto]:
			var response := ADAPTER._parse_response(HTTPRequest.RESULT_SUCCESS, 200, JSON.stringify(body).to_utf8_buffer(), _config(proto))
			check(not response.ok, "unexpected completion for invalid " + proto)

func _check_capture() -> void:
	dsh.update_config(_config(), true)
	app.home.section = 1
	var lobby: Dictionary = await dsh.commands.line("Get-Screenshot")
	check(not lobby.ok and app.captures == 0, "captured room credentials")
	app.home.section = 0
	app.open_settings_on_capture = true
	var race: Dictionary = await dsh.commands.line("Get-Screenshot")
	check(not race.ok and app.captures == 1 and not race.has("attachments"), "captured settings during a draw")
	app.home.section = 0
	app.home.agent_open = false
	app.open_settings_on_capture = false
	app.command_console = Control.new()
	check(not dsh.tools.capture_allowed(), "console transcript visible during capture")
	app.command_console.free()
	var cfg := _config()
	cfg.supports_vision = false
	cfg.auto_screenshot = true
	dsh.update_config(cfg, false)
	var rejected: Dictionary = await dsh.loop._execute_tool("capture_screenshot", {}, "c1", cfg)
	check(not rejected.ok and app.captures == 1, "text model executed a hidden image tool")
	# Start the first HTTP deadline after the fixture's cold startup frame.
	# All three adapters still use the same ten-second request timeout.
	await process_frame
	await process_frame
	var answer := await dsh.loop.run_turn("TEXT_ONLY", [image_one])
	check(answer.ok and answer.text == "NO_IMAGES" and app.captures == 1,
		"text fallback failed "+str(answer.get("error",""))+" "+str(answer.get("stats",{})))
	cfg.supports_vision = true
	cfg.auto_screenshot = false
	dsh.update_config(cfg, false)
	answer = await dsh.loop.run_turn("RE_ENABLE")
	check(answer.ok and answer.text == "NO_IMAGES", "re-enabling vision exposed local-only pixels")

func _check_keys() -> void:
	var bindings: Dictionary = GUIDE.ROUTER.STICK_PRESET.duplicate(true)
	bindings["gear"] = ["Shift+G"]
	bindings["gear_up"] = []
	bindings["camera1"] = ["F11"]
	app.driver["hotas"] = {"buttons": bindings}
	var rows := GUIDE.profile_rows(bindings)
	check(rows.size() == GUIDE.ROUTER.ACTIONS.size() + GUIDE.EXTRA.size(), "incomplete control guide")
	var gear := await dsh.commands.line('Find-Manual -Query "按键 起落架 Shift+G"')
	check(gear.ok and gear.binding_source == "active" and gear.shortcut_count == 1 and gear.shortcuts[0].keys == "Shift+G", "custom gear binding ignored")
	var missing := await dsh.commands.line("Find-Manual -Query gear_up")
	check(missing.ok and missing.shortcuts[0].keys == "未绑定", "unbound key replaced with a preset")
	var camera: Dictionary = await dsh.loop._execute_tool("search_manual", {"query": "camera1 F11"}, "keys", dsh.config)
	check(camera.ok and camera.shortcuts[0].usage.contains("Ctrl+Shift+F11"), "camera gesture followed an old binding")
	var console := await dsh.commands.line("Find-Manual -Query 飞行控制台")
	var current: Array = GUIDE.EXTRA.filter(func(item):return item[1] == "飞行控制台")
	check(console.shortcut_count == current.size() and console.shortcuts[0].keys == current[0][2], "context gesture duplicated or stale")
	app.driver.erase("hotas")
	var defaults := await dsh.commands.line("Find-Manual -Query gear_up")
	check(defaults.binding_source == "default", "unconfigured test host announced a custom profile")

func _check_commands() -> void:
	var executed := dsh.commands.executed
	for row in [["gear", 2], ["flaps", .2], ["mode", 2.5], ["eject", 0], ["trim", -1.2]]:
		var args := {"commands": [{"key": row[0], "value": row[1]}]}
		var response := await dsh.loop._execute_tool("aircraft_command", args, "validation", dsh.config)
		check(not response.ok, "DSH accepted invalid switch " + row[0])
	check(dsh.commands.executed == executed, "invalid switch reached handler")
	var command := {"key": "gear", "value": 1}
	var too_many := []
	too_many.resize(33)
	too_many.fill(command)
	check(not dsh.commands.prepare("aircraft_command", {"commands": too_many}).ok, "accepted more controls than the physical interface")
	app.mode = Host.State.PAUSE
	app.preferences["labels"] = true
	app.preferences["quality"] = 2
	var off := await dsh.commands.line('Set-Settings -Changes {"labels":"false"}')
	check(off.ok and not app.preferences.labels, "the string false enabled a setting")
	var invalid := await dsh.commands.line('Set-Settings -Changes {"labels":"maybe","quality":1.5}')
	check(not invalid.ok and app.preferences.quality == 2 and not app.preferences.labels, "mistyped setting changed the profile")
	app.mode = Host.State.MENU

func _check_links() -> void:
	var home = app.home
	var book := Handbook.new()
	book.wiki._controls()
	app.home = book
	var article := await dsh.commands.line('Find-Manual -Query "副翼"')
	var uri: String = article.articles[0].link
	check(uri == "pac://manual/wiki/aileron" and CONTEXT.jump(app, uri) and app.panel_closed and
		book.section == 4 and book.entry == "wiki/aileron", "article did not land on the matching page")
	var rich := RichTextLabel.new()
	var markdown := preload("res://dsh/markdown.gd").new(rich, true, app)
	markdown.render("**观察** [副翼](pac://manual/wiki/aileron) [未知](pac://manual/wiki/missing) [文件](file:///example)")
	check("观察 副翼" in rich.get_parsed_text() and "](pac://manual/wiki/missing)" in rich.get_parsed_text() and
		"](file:///example)" in rich.get_parsed_text(), "Markdown activated unseen or external pages")
	rich.free()
	check(CONTEXT.jump(app, "pac://manual/air/F-20") and book.wiki_history == ["wiki/aileron"], "handbook lost previous article")
	app.panel_closed = false
	for text in ["pac://manual/wiki/missing", "pac://manual/air/unloaded", "pac://manual/wiki/../../test",
		"pac://manual/map/0", "pac://manual/load/-1", "pac://manual/wiki/%2E%2E", "pac://airframe/5", "pac://execute/start"]:
		check(not CONTEXT.jump(app, text) and not app.panel_closed, "unsafe or absent page activated " + text)
	check(book.entry == "air/F-20", "a rejected link changed the page")
	app.mode = Host.State.PAUSE
	app.hud = Inspector.new()
	check(not CONTEXT.jump(app, uri) and not CONTEXT.jump(app, "pac://airframe/6"), "bad pause link accepted")
	check(CONTEXT.jump(app, "pac://airframe/5") and app.hud.pause_sheet.detail == 5, "link did not select the actual part")
	app.hud.pause_sheet.free()
	app.hud.free()
	app.mode = Host.State.MENU
	app.home = home
	book.free()

func _check_protocols() -> void:
	for proto in ["openai", "anthropic", "gemini"]:
		var cfg := _config(proto)
		if proto == "openai":
			dsh.session.reset_session()
		dsh.update_config(cfg, false)
		var prev := dsh.session.session_id
		var answer := await dsh.loop.run_turn("COUNT 截图", [image_one, image_two])
		check(answer.ok and answer.text == "1,2,3", "invalid " + proto + " image sequence or tool replies")
		check(dsh.session.session_id != prev, "different provider reused history")
		check(not TEST_KEY in dsh.session.export_markdown(), "model key in exported history")
		check(not JSON.stringify(dsh.session.events).contains('"data"'), "payload in session log")
	var cfg := _config("openai", "errors")
	dsh.update_config(cfg, false)
	var failure := await dsh.loop.run_turn("ERROR")
	check(not failure.ok and "REDACTED" in failure.error and not TEST_KEY in failure.error, "error leaked the API key")
	cfg["base_url"] = "invalid"
	var invalid := await dsh.llm.test_connection(cfg)
	check(not invalid.ok and not dsh.llm.is_busy(), "synchronous error left a waiting caller")

func _start_slow_request() -> void:
	result = await dsh.loop.run_turn("SLOW")

func _check_cancel() -> void:
	var cfg := _config("openai", "slow")
	dsh.update_config(cfg, false)
	dsh.session.reset_session()
	_start_slow_request()
	await process_frame
	var other := await dsh.test_connection(cfg)
	check(not other.ok and dsh.llm.is_busy() and result.is_empty(), "connection test consumed conversation result")
	cfg.supports_vision = false
	dsh.update_config(cfg, false)
	check(result.get("status") == "cancelled" and not dsh.loop.is_running() and not dsh.llm.is_busy(), "changing permissions failed to cancel")
	dsh.session.reset_session()
	dsh.update_config(_config("openai", "ping"), false)
	var ping := await dsh.test_connection()
	check(ping.ok and ping.text == "OK", "retry after cancellation")

func _check_continuation() -> void:
	var previous:int=app.captures
	for proto in ["openai","anthropic","gemini"]:
		dsh.session.reset_session()
		var cfg:=_config(proto,"story")
		cfg.auto_screenshot=true
		dsh.update_config(cfg,false)
		var reply:=await dsh.loop.run_turn("LONG_STORY 查航图操作按键")
		check(reply.stats.requests==2 and reply.stats.tools==0,proto+" unaccounted continuation request")
		check(reply.ok and reply.text=="开头\n| 键 | 动作 |\n|---|---|\n| M | 航图 |\n结尾",proto+" overlap on truncation "+str(reply))
		check(dsh.session.events.filter(func(e):return e.type=="assistant/message").size()==1,proto+" continuation split into turns")
		check(dsh.session.events.filter(func(e):return e.type=="tool/call").is_empty(),"continuation executed a tool")
	dsh.session.reset_session()
	var cfg:=_config("openai","extended")
	cfg.auto_screenshot=true
	dsh.update_config(cfg,false)
	var finish:=await dsh.loop.run_turn("LONG_TOOLS 逐项核对配置和按键，不要截图")
	var calls:=dsh.session.events.filter(func(e):return e.type=="tool/result")
	check(finish.ok and finish.text=="FINISHED" and calls.size()==18,"eighteen-step goal "+str(finish))
	check(finish.stats.requests==19 and finish.stats.tools==18,"wrong request/tool count")
	check(app.captures==previous,"text-only queries acquired a picture")
	dsh.session.reset_session()
	cfg.model="repeat"
	dsh.update_config(cfg,false)
	var converged:=await dsh.loop.run_turn("确认当前设置")
	check(converged.ok and converged.text=="UNCHANGED","no progress guard")
	dsh.session.reset_session()
	cfg.model="fragment"
	dsh.update_config(cfg,false)
	var aborted:=await dsh.loop.run_turn("TRUNCATED_CALL")
	check(not aborted.ok and dsh.session.events.filter(func(e):return e.type=="tool/call").is_empty(),"acted on cut-off arguments")
	dsh.session.reset_session()
	print("DSH continuation: 3 protocols, 18 tool steps, text captures ",app.captures-previous)

func _check_recovery()->void:
	var before:=app.captures
	for proto in ["openai","anthropic","gemini"]:
		dsh.session.reset_session()
		var cfg:=_config(proto,"recover")
		cfg.auto_screenshot=true
		dsh.update_config(cfg,false)
		var reply:=await dsh.loop.run_turn("RECOVER_TABLE 只查读数，不要截图")
		var sid:=dsh.session.session_id
		check(not reply.ok and "503" in reply.error and reply.stats.requests==2,proto+" interrupted continuation")
		check(reply.stats.metered==1 and reply.stats.tokens==17,proto+" reported usage")
		check(dsh.session.load_session(sid),"restore interrupted session")
		var point:=dsh.loop.recovery("menu")
		check(not point.is_empty() and point.partial.text.ends_with("电压 | "),proto+" missing partial after reload")
		if point.is_empty():continue
		check(dsh.loop.recovery("pause").is_empty(),"recovery crossed scenes")
		var mismatch:=cfg.duplicate(true)
		mismatch.base_url+="/other"
		dsh.update_config(mismatch,false)
		check(dsh.loop.recovery("menu").is_empty(),"recovery crossed providers")
		dsh.update_config(cfg,false)
		reply=await dsh.loop.resume_answer("menu",sid,point.endSeq)
		check(reply.ok and reply.text=="| 仪表 | 读数 |\n|---|---|\n| 电压 | 27 V |",proto+" joined recovery "+str(reply))
		check(dsh.loop.recovery("menu").is_empty() and dsh.session.build_model_messages(true).size()==2,"stale partial in model history")
		check(dsh.session.export_markdown().count("电压 |")==1,"duplicate partial in export")
		check(not (await dsh.loop.resume_answer("menu",sid,point.endSeq)).ok,"duplicate recovery allowed")
	dsh.session.reset_session()
	var settings:=_config("openai","receipt")
	settings.auto_screenshot=true
	dsh.update_config(settings,false)
	var start:=dsh.commands.executed
	var panel:=PANEL.new()
	panel.size=Vector2(1280,720)
	panel.theme=C.theme()
	root.add_child(panel)
	panel.open(dsh,app,"menu",false)
	panel._input.text="RECOVER_RECEIPT 修改视场再报告，不要截图"
	await panel._do_send()
	var failed:Dictionary=dsh.session.events.back()
	check(failed.status=="error" and "429" in panel._last_error and failed.stats.tools==1 and failed.stats.failedTools==0,"missing receipt before rate limit")
	check(panel._input.text=="" and panel._feed.has_node("ResumeAnswer"),"UI requeued a mutation or omitted recovery")
	var point:=dsh.loop.recovery("menu")
	if point.is_empty():
		check(false,"missing tool recovery")
		panel.free()
		return
	var sid:=dsh.session.session_id
	var blocked:=await dsh.loop.resume_answer("menu",sid,point.endSeq)
	check(not blocked.ok and "未执行" in blocked.error,"accepted tool on recovery")
	panel._input.text="下一步我想了解油量"
	await panel._resume_answer(sid,dsh.loop.recovery("menu").endSeq)
	var done:Dictionary=dsh.session.events.back()
	check(done.status=="ok" and dsh.session.build_model_messages(false).back().content=="RECEIPT_OK" and done.stats.tools==0 and done.stats.requests==1,"tool-only recovery")
	check(panel._input.text=="下一步我想了解油量" and not panel._feed.has_node("ResumeAnswer"),"resume consumed a new draft or survived success")
	panel.free()
	check(dsh.commands.executed==start+1 and int(app.preferences.fov)==73,"repeated or lost write")
	app.preferences.fov=64
	dsh.session.reset_session()
	settings.model="unrequested"
	dsh.update_config(settings,false)
	var refused:=await dsh.loop.run_turn("报告当前机况，不需要截图")
	check(refused.ok and refused.stats.failedTools==1 and app.captures==before and dsh.commands.executed==start+1,"ordinary query captured pixels")
	dsh.session.reset_session()
	print("DSH recovery: 3 adapters, interrupted table, one write, no replay, no captures")

func _check_approval() -> void:
	var cfg := _config("openai", "limits")
	cfg.max_steps = 1
	dsh.update_config(cfg, false)
	var result_ := await dsh.loop.run_turn("LIMIT")
	check(result_.ok and result_.text == "SUMMARY", "tool budget must end with a tool-free summary")
	var on_request := func(name, _payload):
		if name == "tool/approval_required":
			dsh.loop.approve_pending(false)
	dsh.dsh_event.connect(on_request)
	var denied := await dsh.loop._execute_tool("inject_fault", {"part": "nose"}, "approval", cfg)
	dsh.dsh_event.disconnect(on_request)
	check(not denied.ok and denied.output.denied_by_user and not dsh.loop.is_awaiting_approval(), "immediate rejection was lost")

func _check_panel() -> void:
	var cfg := _config()
	cfg.max_context_images = 2
	dsh.update_config(cfg, false)
	dsh.session.reset_session()
	var panel := PANEL.new()
	panel.theme = C.theme()
	root.add_child(panel)
	for day in [true, false]:
		for extent in [Vector2(1600,900), Vector2(900,600), Vector2(720,400)]:
			panel.size = extent
			panel.open(dsh, app, "menu", day)
			panel._input.text = "pending text"
			panel.add_image_attachment(image_one)
			panel.add_image_attachment(image_two)
			panel.add_image_attachment(image_two)
			check(panel.pending_images == [image_one, image_two], "attachment limit silently replaced an earlier image")
			check(panel._input.text == "pending text" and panel._input.get_theme_color("font_color") == panel._ink(), "composer draft or contrast lost")
			panel._toggle_history()
			await process_frame
			check(panel._input.get_rect().end.y <= panel._panel.size.y, "composer clipped")
			check(panel._scroll.get_rect().end.y < panel._input.position.y - 75, "attachment strip covers history")
			var buttons := []
			var actions := []
			for node in panel._panel.get_children():
				if node is Button and node.position.y < 50:
					for box in buttons:
						check(not node.get_rect().intersects(box), "header controls overlap")
					buttons.append(node.get_rect())
					actions.append(node.accessibility_name)
			# Close belongs to the shared console/agent frame, outside this panel.
			check(actions.size() == 4 and ["新对话","历史","压缩","设置"].all(func(name_):return actions.has(name_)),
				"incorrect agent header actions "+str(actions))
			panel._do_new_session()
			check(panel._input.text.is_empty() and panel.pending_images.is_empty(), "new session retained a previous draft")
		var settings := SETTINGS.new()
		settings.theme = C.theme()
		settings.size = Vector2(940, 760)
		root.add_child(settings)
		settings.setup(dsh, day)
		check(settings._key_edit.secret, "settings reveal the key by default")
		settings.queue_free()
		await process_frame
	var sample := ProjectSettings.globalize_path("user://sample.png")
	Host.marks(2).save_png(sample)
	panel._on_files_selected(PackedStringArray([sample, sample]))
	check(panel.pending_images.size() == 2 and panel.pending_images[0].attachmentId == image_two.attachmentId, "file chooser did not retain both images")
	cfg.supports_vision = false
	dsh.update_config(cfg, false)
	await panel._do_send()
	check(panel.pending_images.size() == 2 and not panel._last_error.is_empty(), "invalid send discarded draft")
	panel._input.text = "not for another service"
	dsh.update_config(_config("gemini"), false)
	check(panel.pending_images.is_empty() and panel._input.text.is_empty(), "a draft crossed providers")
	panel.queue_free()
	await process_frame

func _check_replay() -> void:
	app.mode = Host.State.REPLAY
	app.playback = Playback.new()
	app.add_child(app.playback)
	app.playback.frame = {"tick": 150, "slot": 0, "hz": 480, "own": {"id": "F-20", "damage": [], "motors": [[]], "end": 0},
		"state": {"time": 0.3125, "tas": 100., "pressure": [1., 1.], "fuel": 1800.}}
	check(CONTEXT.available_link(app, "pac://replay/150") and not CONTEXT.available_link(app, "pac://replay/149") and
		not CONTEXT.available_link(app, "pac://replay/151"), "replay link accepted absent or future sample")
	app.frame = {"tick": 9999}
	app.playback.frame["objects"]=[{"id":72,"loadG":1.73,"trackState":"tracking"},{"id":88,"loadG":0.}]
	var original_captures:int=app.captures
	var query:Dictionary=await dsh.commands.line('Get-Frame -Fields ["state.tas","objects#88.loadG","objects#72.trackState","objects#71.position","state.absent"]')
	check(query.ok and query.source=="replay" and int(query.tick)==150 and query.fields["state.tas"].value==100. and query.fields["objects#88.loadG"].value==0.,"source frame, measured zero")
	check(query.fields["objects#72.trackState"].value=="tracking" and query.fields["objects#71.position"].status=="not_visible" and query.fields["state.absent"].status=="absent","object ownership")
	var first:Dictionary=await dsh.commands.line("Get-Frame -Find LOADg -Limit 1")
	var second:Dictionary=await dsh.loop._execute_tool("get_frame_fields",{"find":"loadg","offset":1},"page",dsh.config)
	check(first.ok and first.tick==150 and first.next_offset==1 and first.fields["objects.0.loadG"].unit=="g","first field page")
	check(second.ok and second.fields["objects.1.loadG"].value==0 and second.next_offset==null,"last field page")
	var hidden:Dictionary=await dsh.commands.line("Get-Frame -Find tracking")
	check(hidden.ok and hidden.fields.is_empty(),"field search leaked values")
	app.playback.frame.own.end=6
	hidden=await dsh.commands.line("Get-Frame -Find fuel")
	check(hidden.ok and hidden.fields.is_empty(),"retired body in search results")
	app.playback.frame.own.end=0
	for bad in ["-Find x -Offset -1","-Limit 2","-Find x -Fields []","-Find x -Limit 65","-Find x -Tick 151"]:
		check(not (await dsh.commands.line("Get-Frame "+bad)).ok,"invalid field query "+bad)
	var future_query:Dictionary=await dsh.commands.line("Get-Frame -Tick 151")
	check(not future_query.ok and app.captures==original_captures and app.playback.cursor==0,"field lookup moved cursor or read pixels")
	var cfg := _config("openai", "replay")
	cfg.auto_screenshot = true
	dsh.update_config(cfg, false)
	var replay := await dsh.loop.run_turn("REPLAY 画面", [], "replay")
	check(replay.ok and replay.text == "150/480", "wrong screenshot stamp or replay telemetry")
	check(app.frame.tick == 9999 and app.playback.frame.tick == 150, "reading replay advanced a source")
	var id := dsh.session.session_id
	var picture: Dictionary = dsh.session.events.filter(func(e):return e.type == "user/message").back().content[0]
	app.playback.frame.tick = 140
	app.playback.ticks[0] = 140
	check(not dsh.loop.validate_request("EARLIER", [picture]).ok, "future screenshot accepted")
	cfg.auto_screenshot = false
	cfg.model = "earlier"
	dsh.update_config(cfg, false)
	var earlier := await dsh.loop.run_turn("EARLIER", [], "replay")
	check(earlier.ok and earlier.text == "EARLIER" and id != dsh.session.session_id, "later question or image leaked after rewind")
	await _check_residual_reports()
	app.playback.frame.own.end = 6
	app.playback.frame.debris = [{"owner": 0, "mass": 20., "serial": 10}, {"owner": 1, "mass": 30., "serial": 11}]
	var retired := await dsh.commands.line("Get-FlightTelemetry")
	check(not retired.flight_readings_available and not retired.has("flight") and retired.visible_remains.count == 1, "retired parent supplied valid flight readings")
	var remains := await dsh.commands.line("Get-DamageReport")
	check(remains.destroyed and remains.overall_integrity_pct == null and remains.visible_remains.count == 1, "retired parent reported intact structure")
	var rate := await dsh.commands.line("Get-SimRate")
	check(not rate.playing and rate.physicsHz == 480 and rate.rate == .25, "replay rate mixed with local controls")
	check(not dsh.tools._tool_get_sim_context({}).has("flight_plan") and not dsh.tools._tool_get_settings({}).has("selection"), "mixed live plan into replay")

func _check_residual_reports() -> void:
	var legacy: Dictionary = app.playback.frame
	check(CONTEXT.surface_work(legacy.state)==null and CONTEXT.loose_tanks(legacy)==null and
		CONTEXT.mounted_tanks(legacy.own)==null, "legacy tape invented missing meters")
	var incomplete := await dsh.commands.line("Get-FlightTelemetry")
	check(incomplete.flight.fuel_kg==1800. and incomplete.flight.cas_kmh==null and
		incomplete.systems.volts==null and incomplete.systems.powered==null and
		incomplete.systems.integrity_pct==null,"missing legacy channels were turned into plausible readings")
	var old_scope: String = dsh.tools.replay_context().id
	app.playback.tape = TAPE.new()
	check(dsh.tools.replay_context().id!=old_scope,"reusing the viewer carried context to another recording")
	app.playback.tape = null
	var before := legacy.duplicate(true)
	before.own.id = "F-15C"
	before.own.damage = [{"id":0,"health":1.,"heat":.55,"mist":.35}]
	before.members = [{"id":0,"health":1.,"detached":false,"frameShearJ":6.5}]
	before.state.surfaceWork = {"slideJ":10.,"normalJ":20.,"part":0,"speedWork":50.}
	before.debris = [
		{"owner":0,"serial":71,"station":10,"part":-1,"store":17,"mass":50.,"fuelKg":4.,
			"capacityKg":38.,"burnedKg":.05,"ventedKg":.1,"mistKg":.2,"openingM2":.0001},
		{"owner":1,"serial":83,"station":10,"part":-1,"store":17,"mass":75.,"fuelKg":7.},
		{"owner":0,"serial":72,"station":2,"part":-1,"store":5,"mass":12.,"fuelKg":0.}]
	var current := before.duplicate(true)
	current.tick = int(before.tick)+1
	current.state.surfaceWork.merge({"slideJ":16.,"normalJ":42.,"speedWork":98.},true)
	current.own.damage[0].merge({"mistKg":.09,"burnKgS":.1,"burnW":4280000.})
	current.members[0].frameShearJ = 11.
	current.debris[0].merge({"fuelKg":3.,"burnedKg":.15,"ventedKg":.8,"mistKg":.4,"burnW":8500.},true)
	var delta: Dictionary = CONTEXT.compare(before,current).delta
	check(delta.included_frame_shear[0].work_j==4.5 and delta.surface_work.sliding_j==6. and
		delta.surface_work.normal_j==22. and delta.surface_work.work_weighted_sliding_mps==8.,
		"contact work or measured slide speed did not follow the two samples")
	check(delta.same_visible_tanks.size()==1 and delta.same_visible_tanks[0].serial==71 and
		delta.same_visible_tanks[0].fuel_kg==-1. and is_equal_approx(delta.same_visible_tanks[0].burned_kg,.1),
		"wrong loose fuel inventory")
	var swapped := current.duplicate(true)
	swapped.debris[0].serial = 99
	check(CONTEXT.compare(before,swapped).delta.same_visible_tanks.is_empty(),
		"two detached tanks at the same station were treated as one")
	app.playback.frame = current
	var damage := await dsh.commands.line("Get-DamageReport -OnlyDamaged true")
	check(damage.ok and damage.parts.size()==1 and damage.parts[0].included_frame_shear_j==11. and
		damage.parts[0].combustion.mist_kg==.09 and damage.parts[0].combustion.heat_release_w==4280000.,
		"mechanical and thermal readings mixed")
	check(damage.visible_remains.count==2 and damage.visible_remains.visible_detached_tanks.size()==1 and
		damage.visible_remains.visible_detached_tanks[0].fuel_kg==3.,"other aircraft entered remaining stores")
	var receipt := CONTEXT.receipt({"tick":7,"fraction":.25,"key":"fuel_flash","actor":0,"target":-1,
		"part":0,"value":.02,"sourceJ":856000.},current)
	check(receipt.source_kind=="fuel_heat" and receipt.source_j==856000. and receipt.flash_fuel_kg==.02 and
		not receipt.has("work_j") and "放热" in receipt.label,"flash reported as contact energy")
	var hit := CONTEXT.receipt({"tick":8,"fraction":.125,"key":"part_impact","actor":0,"target":-1,
		"part":-1,"workJ":32.,"resonator":{"liquidKg":3.,"openingM2":.002,"yieldPa":260000000.},
		"vibration":[93.,2.5,11.]},current)
	check(hit.work_j==32. and hit.impact_material.liquid_kg==3. and hit.joint_vibration.frequency_hz==93.,
		"contact material and vibration lost")
	var unmetered := CONTEXT.combustion(before.own.damage[0])
	check(unmetered.mist_level==.35 and not unmetered.has("mist_kg") and not unmetered.has("heat_release_w"),
		"dimensionless legacy mist or heat treated as measured quantities")
	app.playback.frame = legacy

func _check_recording() -> void:
	if not ClassDB.class_exists("FlightRuntime"):
		check(false, "build and import the current FlightRuntime extension before testing")
		return
	app.runtime = ClassDB.instantiate("FlightRuntime")
	if not app.runtime.open(ProjectSettings.globalize_path("res://../data")):
		check(false, "opening local simulation data")
		return
	app.mode = Host.State.PAUSE
	var original := app.selection.duplicate(true)
	for item in [["BVR",9],["编队BVR",10],["編隊BVR",10],["BVR2v2",10],["ACM",11],["双机对抗",8]]:
		var plan := await dsh.commands.line("Set-FlightPlan -Scenario "+item[0])
		check(plan.ok and plan.selection.scenario==item[1], "mission alias "+str(item))
	var wrong_mission := await dsh.commands.line("Set-FlightPlan -Scenario 12")
	check(not wrong_mission.ok and app.selection.scenario==8,"invalid mission ID changed plan")
	app.selection = original.duplicate(true)
	var legacy := await dsh.commands.line("Set-FlightPlan -Aircraft F-15C -Stations [0,0,0,0,0,0]")
	check(legacy.ok and legacy.selection.stations.size() == 8 and app.selection.stations.size() == 8, "legacy configuration did not use actual station count")
	var invalid := await dsh.commands.line("Set-FlightPlan -Aircraft F-20 -Stations [0,0,0]")
	check(not invalid.ok and app.selection == legacy.selection, "failed plan changed the aircraft")
	var wet := await dsh.commands.line("Set-FlightPlan -Stations [16,16,16,16,16,16,16,16] -CenterTank 17 -WingTanks [17,0] -ExternalFuel 0.5")
	check(wet.ok and wet.selection.centerTank==17 and wet.selection.externalFuel==.5 and wet.selection.wingTanks==[17,0], "wet loadout was not applied")
	for bad in ["-Aircraft F-20 -CenterTank 18","-CenterTank 16","-ExternalFuel -1","-WingTanks [17]","-WingTanks [17,18]"]:
		var rejected := await dsh.commands.line("Set-FlightPlan "+bad)
		check(not rejected.ok and app.selection==wet.get("selection",{}),"invalid external tank changed the active plan")
	var catalog:Dictionary=dsh.tools._tool_get_aircraft_catalog({"aircraft":"F-15C"})
	check(catalog.ok and catalog.loadout.center_options.back().code==17 and catalog.loadout.wing_options.back().capacity_kg>0., "tank options missing from catalogue")
	check(dsh.tools.requires_approval_for("aircraft_command",{"commands":[{"key":"jettison_tanks"}]}).required,"external tank jettison does not request approval")
	var preset := await dsh.commands.line("Set-FlightPlan -Loadout 3")
	check(preset.ok and not app.selection.has("stations") and not app.selection.has("centerTank") and not app.selection.has("wingTanks") and app.selection == preset.selection, "old station overrides survived preset selection")
	app.selection = original
	var config := {"aircraft": "F-20", "scenario": 0, "runway": 0, "weather": 1, "assist": false,
		"assistLevel": 0, "physicsHz": 480, "loadout": 3, "fuel": .75, "hour": 11., "sandbox": 1,
		"testHeight": 1200., "testSpeed": 142., "testSink": 0., "testBank": 0., "testPitch": 1.}
	app.packet = app.runtime.exchange(JSON.stringify({"op": "start", "config": config, "archive": true}))
	app.frame = JSON.parse_string(app.packet)
	if not app.frame.get("ok") or not app.tape.begin(config, "dsh", false, "user://qa-physics", "", 480):
		check(false, "creating an isolated 480 Hz recording")
		return
	app.tape.capture(app.frame, app.packet, app.runtime, {"op": "start"})
	var initial := app.frame.duplicate(true)
	var fuel_search:=await dsh.commands.line("Get-Frame -Find state.fuel")
	check(fuel_search.ok and fuel_search.tick==initial.tick and fuel_search.fields["state.fuel"].value==initial.state.fuel and fuel_search.fields["state.fuel"].unit=="kg","live frame search did not read physical fuel")
	var gear := await dsh.commands.line("Set-Gear 1")
	check(gear.ok and gear.state_after.gear_down and gear.state_after.gear_extension == 0., "selector moved the actuator without a physics step")
	var second_engine := await dsh.commands.line('Invoke-Aircraft -Commands [{"key":"gear","value":0},{"key":"engine2","value":1}]')
	check(not second_engine.ok and app.frame.state.gearDown, "single engine accepted a partial command group")
	var rejected := await dsh.commands.line("Set-FlightControl -Pitch 2")
	check(not rejected.ok, "out-of-range paused controls accepted")
	var trim := await dsh.commands.line("Set-PitchTrim -Value 0.08")
	check(trim.ok and app.frame.tick == initial.tick, "trim unexpectedly consumed a physics step")
	var stick := await dsh.commands.line("Set-FlightControl -Roll 0.12")
	check(stick.ok and app.frame.tick == initial.tick, "axis control unexpectedly consumed a physics step")
	var advance := await dsh.commands.line("Set-FlightControl -Throttle 0.67 -AdvanceSeconds 0.1")
	app.tape.finish()
	check(advance.ok and app.frame.tick == 48 and app.driver.throttle == .67, "48-step simulator advance")
	if not app.tape.load_index(app.tape.template + ".acr"):
		check(false, "reading the new result recording")
		return
	check(app.tape.ticks.size() == 49 and app.tape.ticks[48] == 48, "dropped recorded frames")
	for i in app.tape.ticks.size():
		check(app.tape.ticks[i] == i, "gap at tick %d" % i)
	_check_rerun(config)
	var viewer = app.playback
	viewer.frame = app.tape.result(48).frame
	viewer.cursor = 48
	viewer.events = app.tape.marks
	viewer.chart_data = app.tape.overview
	viewer.ticks = app.tape.ticks
	viewer.tape = app.tape
	var final := app.frame.duplicate(true)
	app.mode = Host.State.REPLAY
	var readings := await dsh.commands.line("Get-FlightTelemetry -CompareTick 0 -IncludePeers false")
	if not readings.get("ok") or not readings.has("comparison"):
		check(false, "missing recorded comparison")
		return
	var comparison: Dictionary = readings.comparison
	check(is_equal_approx(float(comparison.elapsed_s), .1) and comparison.from_link == "pac://replay/0", "comparison clock")
	check(is_equal_approx(comparison.delta.fuel_kg, float(final.state.fuel - initial.state.fuel)), "archived fuel change")
	check(is_equal_approx(comparison.delta.root_moment_nm[1], float(final.state.sectionLoads[1] - initial.state.sectionLoads[1])), "archived wing load change")
	check(readings.environment.local == final.state.atmosphere and readings.environment.static_pressure_pa == final.state.staticPa,
		"weather did not come from the cursor frame")
	check(readings.systems.surface_positions.flaps == final.own.surfaces[4] and readings.systems.gear_extension == final.own.gear,
		"actuator positions came from cockpit commands")
	check(readings.indicated.values == final.state.indicated and readings.flight.root_moment_nm == final.state.sectionLoads,
		"instrument and load readings")
	check(readings.systems.pump_lps == final.state.pumpLps and readings.systems.bus_current_a == final.state.current,
		"hydraulic and electrical readings")
	check(readings.engines[0].stage_name == "运行" and readings.engines[0].start_inhibited_by == "" and
		readings.engines[0].actual_lever == final.state.engines[0].lever, "engine stage and inhibit did not match the flight instruments")
	check(readings.flight.tanks[2].apparentG == final.state.tanks[2].apparentG, "apparent gravity did not reach telemetry")
	_check_accessories(initial, final, readings)
	var future := await dsh.commands.line("Get-FlightTelemetry -CompareTick 49")
	check(not future.ok and viewer.cursor == 48 and viewer.frame == app.tape.result(48).frame, "comparison changed cursor or accepted future data")
	var receipt := CONTEXT.receipt({"tick": 7, "fraction": .5, "recordedTick": 8, "seq": 3, "key": "scrape",
		"actor": 0, "target": -1, "part": 4, "sourceJ": 40., "workJ": 20.}, viewer.frame)
	check(receipt.replay_link == "pac://replay/8" and receipt.time_s == 7.5 / 480. and receipt.source_j == 40. and receipt.work_j == 20., "subtick hierarchy")
	viewer.chart_data.resize(16)
	var progress := CONTEXT.replay_coverage(app)
	check(not progress.complete_through_cursor and progress.through_tick == 15, "partial event index reported as complete")
	app.tape.finish()
	app.mode = Host.State.PAUSE
	var path_before:Dictionary=app.frame.state.controlPath.duplicate()
	var off:=await dsh.commands.line("Set-Augmentation off")
	var readback:=await dsh.loop._execute_tool("get_flight_telemetry",{"include_peers":false},"controls",dsh.config)
	var fields:=await dsh.commands.line('Get-Frame -Fields ["state.controlPath.augmentation","state.controlPath.force","state.controlPath.mostG"]')
	check(path_before.switchable and off.ok and off.state_after.control_path.augmentation==false,"F-20 augmentation command was not applied")
	check(readback.systems.get("control_path")==off.state_after.control_path and fields.fields["state.controlPath.augmentation"].value==false,"augmentation receipt differs from telemetry")
	check(fields.fields["state.controlPath.force"].unit=="N" and fields.fields["state.controlPath.mostG"].unit=="g","control path units")
	var restored:=await dsh.commands.line("Set-Augmentation -Value "+str(int(path_before.augmentation)))
	check(restored.ok and restored.state_after.control_path==path_before and app.frame.tick==48,"restoring switch advanced or changed control path")
	var five := await dsh.commands.line("Set-FlightControl -Throttle 0.67 -AdvanceSeconds 5")
	check(five.ok and app.frame.tick == 2448 and five.advanced_seconds == 5., "five seconds were silently clipped at 480 Hz")
	print("DSH physical record ticks=", viewer.ticks.size(), " start=", initial.tick, " finish=", final.tick,
		" unrecorded_advance=", app.frame.tick - final.tick, " hz=", app.frame.hz)
	var one := await dsh.commands.line("Set-FlightControl -AdvanceSeconds 0.002083333")
	check(one.advanced_steps == 1 and one.advanced_seconds == 1.0 / 480.0, "single tick rounded to zero")
	var tick_now := int(app.frame.tick)
	app.last_mode = Host.State.REMOTE
	var watch := await dsh.commands.line("Set-Gear 0")
	var restart := await dsh.commands.line("Invoke-Sortie -Action restart", "player", true)
	check(not watch.ok and not restart.ok, "observer queued controls or restarted the local world")
	var remote := await dsh.commands.line("Set-FlightControl -Throttle 0.05 -AdvanceSeconds 1")
	check(not remote.ok and app.driver.throttle == .67 and app.frame.tick == tick_now, "paused remote session changed local controls")
	app.last_mode = Host.State.LOCAL
	app.home.aircraft_options = []
	var unpiloted := await dsh.commands.line("Set-FlightControl -Throttle 0.2 -AdvanceSeconds 0.2")
	check(not unpiloted.ok and app.driver.throttle == .67 and app.frame.tick == tick_now, "reported success for unavailable seat")
	app.home.aircraft_options = app.models
	await _check_stop(tick_now)
	await _check_wet_archive()
	app.runtime.close()

func _check_wet_archive() -> void:
	# Generate a second short, sparse tape. The simulated aircraft keeps
	# flying while the dropped tank receives its own ground contact.
	var config := {"aircraft":"F-15C","scenario":0,"runway":0,"weather":0,"assist":false,
		"assistLevel":0,"physicsHz":480,"loadout":3,"fuel":.75,"externalFuel":.5,
		"centerTank":17,"hour":11.,"sandbox":1,"testHeight":12.,"testSpeed":126.,
		"testSink":0.,"testBank":0.,"testPitch":4.}
	var tape := TAPE.new()
	var request := {"op":"start","config":config,"archive":true}
	var raw: String = app.runtime.exchange(JSON.stringify(request))
	app.frame = JSON.parse_string(raw)
	if not app.frame.get("ok") or not tape.begin(config,"dsh",false,"user://qa-tanks","",480):
		check(false,"starting the wet archive")
		return
	tape.capture(app.frame,raw,app.runtime,request)
	var installed := await dsh.commands.line("Get-FlightTelemetry")
	check(installed.source=="live" and installed.flight.mounted_tanks.size()==1 and
		installed.flight.mounted_tanks[0].station==10 and installed.flight.mounted_tanks[0].code==17 and
		installed.flight.mounted_tanks[0].opening_m2==0. and installed.flight.mounted_tanks[0].apparent_g.size()==3,
		"installed tank was not measured in the live source")
	var impact := false
	for i in range(1,145):
		request={"op":"frame","steps":8,"archive":true,"packedDebris":true}
		if i==4:request.buttons=[["jettison_tanks",1]]
		raw=app.runtime.exchange(JSON.stringify(request))
		app.frame=JSON.parse_string(raw)
		if not app.frame.get("ok"):
			tape.finish()
			check(false,"wet recording frame")
			return
		tape.capture(app.frame,raw,app.runtime,request)
		for event in app.frame.events:
			if event.key=="part_impact" and event.weapon==17 and event.get("resonator",{}).get("liquidKg",0.)>0.:
				impact=true
		if impact:break
	tape.finish()
	check(impact,"a loose wet tank produced no independent contact")
	if not tape.load_index(tape.template+".acr") or tape.ticks.size()<6:
		check(false,"reread the wet recording")
		return
	var viewer = app.playback
	viewer.ticks=tape.ticks
	viewer.tape=tape
	viewer.events=tape.marks
	viewer.chart_data=tape.overview
	app.mode=Host.State.REPLAY
	viewer.cursor=5
	viewer.frame=tape.result(5).frame
	var later := await dsh.commands.line("Get-FlightTelemetry -CompareTick 32")
	if not later.get("ok") or later.flight.visible_detached_tanks.size()!=1:
		check(false,"tank missing one sample after release")
		return
	var detached:Dictionary=later.flight.visible_detached_tanks[0]
	check(later.tick==40 and later.flight.mounted_tanks.is_empty() and later.flight.external_fuel_kg==0. and
		detached.station==10 and detached.code==17 and detached.fuel_kg>0. and detached.opening_m2==0.,
		"replay substituted the live rupture or retained the tank on the aircraft")
	check(later.comparison.delta.same_visible_tanks.size()==1 and
		later.comparison.delta.same_visible_tanks[0].serial==detached.serial and
		later.comparison.delta.same_visible_tanks[0].fuel_kg==0. and not later.comparison.has("supply_step"),
		"sparse tank comparison or power scope")
	var lost := await dsh.commands.line("Get-FlightTelemetry -CompareTick 33")
	check(not lost.ok and viewer.cursor==5,"sparse tape accepted a neighbouring tick")
	var cfg := _config("openai","tank_replay")
	cfg.auto_screenshot=true
	dsh.update_config(cfg,false)
	var response := await dsh.loop.run_turn("TANK_CASE 截图",[],"replay")
	check(response.ok and response.text=="TANK/40" and viewer.cursor==5,
		"loopback screenshot, physical telemetry and damage cursor did not agree "+str(response))
	viewer.cursor=0
	viewer.frame=tape.result(0).frame
	var earlier := await dsh.commands.line("Get-FlightTelemetry")
	check(earlier.flight.mounted_tanks.size()==1 and earlier.flight.visible_detached_tanks.is_empty(),
		"turning back before release retained a future tank")
	viewer.cursor=tape.ticks.size()-1
	viewer.frame=tape.result(viewer.cursor).frame
	var struck := await dsh.commands.line("Get-DamageReport -OnlyDamaged true -EventLimit 40")
	var measured := false
	for event in struck.recent_events:
		if event.key=="part_impact" and event.get("impact_material",{}).get("liquid_kg",0.)>0.:
			measured=measured or event.get("work_j",0.)>0.
	check(measured,"recorded wet impact lost liquid mass or mechanical work")
	print("DSH detached tank ticks=",tape.ticks.size()," impact=",viewer.frame.tick," first_kg=",detached.fuel_kg)

func _check_rerun(config: Dictionary) -> void:
	var first: Dictionary = app.tape.result(1)
	check(first.before.size() == 3 and first.before[0].buttons[0] == ["gear", 1.] and
		first.before[1].buttons[0] == ["trim", .08] and first.before[2].axes == {"roll": .12}, "accepted inputs missing or reordered")
	check(app.tape.result(2).before.is_empty() and app.tape.result(0).before.is_empty(), "replayed controls attached to multiple ticks")
	var clipped := TAPE._instant_input({"op": "input", "axes": {"roll": .2, "note": "private"}, "text": "private"})
	check(clipped == {"op": "input", "slot": 0, "axes": {"roll": .2}}, "non-simulator context entered tape")
	check(TAPE._instant_input({"op": "capture_screenshot"}).is_empty(), "unknown step action accepted")
	var replay: RefCounted = ClassDB.instantiate("FlightRuntime")
	if not replay.open(ProjectSettings.globalize_path("res://../data")):
		check(false, "independent replay solver")
		return
	var start: Dictionary = JSON.parse_string(replay.exchange(JSON.stringify({"op": "start", "config": config})))
	check(start.ok, "replay start failed")
	for i in range(1, app.tape.ticks.size()):
		var row: Dictionary = app.tape.result(i)
		var fresh := TAPE.rerun_step(replay, row)
		check(fresh.ok and fresh.tick == row.frame.tick and fresh.own.legs == row.frame.own.legs and
			fresh.state.pitchTrim == row.frame.state.pitchTrim and fresh.state.hydraulics == row.frame.state.hydraulics and
			fresh.state.electrical == row.frame.state.electrical and fresh.own.position == row.frame.own.position and
			fresh.own.angles == row.frame.own.angles and fresh.events == row.frame.events, "rerun diverged at tick %d" % i)
	replay.close()

func _check_accessories(initial: Dictionary, final: Dictionary, readings: Dictionary) -> void:
	check(readings.systems.electrical_balance == final.state.electrical and readings.systems.hydraulic_balance == final.state.hydraulics,
		"stored energy was not read from the tape")
	check(readings.comparison.delta.has("hydraulic_storage_j") and readings.comparison.delta.has("battery_storage_j"),
		"missing stored energy comparison")
	check(readings.systems.gear_down_command and readings.systems.gear_extension > 0. and readings.systems.gear_extension < .1,
		"gear feedback came from the command rather than travel")
	check(not readings.comparison.has("supply_step"), "final instantaneous powers extrapolated over 48 ticks")
	var last_step := CONTEXT.compare(app.tape.result(47).frame,final)
	check(last_step.has("supply_step") and last_step.supply_step.substeps==1 and
		absf(last_step.supply_step.electrical_residual_j)<1.e-5 and
		absf(last_step.supply_step.hydraulic_residual_j[0])<1.e-5 and
		absf(last_step.supply_step.hydraulic_residual_j[1])<1.e-5, "single-tick accessory accounting")
	var previous: Dictionary = initial.state
	var error_e := 0.
	var error_h := 0.
	for i in range(1, app.tape.ticks.size()):
		var archived: Dictionary = app.tape.result(i).frame.state
		var e: Dictionary = archived.electrical
		var h: Dictionary = archived.hydraulics
		var dt := 1. / float(initial.hz)
		var net: float = e.generatorW - e.loadW - e.cellHeatW - e.feederHeatW - e.faultHeatW
		error_e = maxf(error_e, absf(e.storedJ - previous.electrical.storedJ - net * dt))
		for j in 2:
			var flow: float = h.pumpW[j] - h.actuatorW[j] - h.returnW[j]
			error_h = maxf(error_h, absf(h.storedJ[j] - previous.hydraulics.storedJ[j] - flow * dt))
		previous = archived
	check(error_e < 1.e-5 and error_h < 1.e-5, "energy balance changed while recording")
	var battery := PAUSE._supply_readings("battery", final.state)
	var hydraulic := PAUSE._supply_readings("hydraulic1", final.state)
	check(battery.size() >= 6 and hydraulic.size() >= 7, "missing supply instrument rows")
	check(PAUSE._supply_readings("hydraulic2", {"pressure": [.7, .5]}) == [["回路压力", "50.0 %"]], "legacy tape invented unrecorded flow")
	check(PAUSE._supply_readings("battery", {"volts": 24.}) == [["母线电压", "24.0 V"]], "legacy tape invented available charge")

func _start_advance() -> void:
	result = await dsh.loop.run_turn("ADVANCE", [], "pause")

func _check_stop(start: int) -> void:
	dsh.update_config(_config("openai", "advance"), false)
	result = {}
	_start_advance()
	for _n in 120:
		await process_frame
		if dsh.tools._advancing or not result.is_empty():
			break
	check(dsh.tools._advancing and app.frame.tick > start, "long advance never yielded control")
	var partial := int(app.frame.tick)
	var overlap := await dsh.commands.line("Set-FlightControl -Throttle 0.1")
	check(not overlap.ok, "accepted overlapping controls")
	dsh.loop.cancel_turn()
	await process_frame
	check(result.get("status") == "cancelled" and not dsh.tools._advancing and app.frame.tick == partial,
		"cancelled simulation continued stepping")
