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
	var answer := await dsh.loop.run_turn("TEXT_ONLY", [image_one])
	check(answer.ok and answer.text == "NO_IMAGES" and app.captures == 1, "text fallback uploaded an image")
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
		var answer := await dsh.loop.run_turn("COUNT", [image_one, image_two])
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

func _check_approval() -> void:
	var cfg := _config("openai", "limits")
	cfg.max_steps = 1
	dsh.update_config(cfg, false)
	var result_ := await dsh.loop.run_turn("LIMIT")
	check(not result_.ok and result_.status == "max_steps" and not result_.error.is_empty(), "tool limit reported as a completed answer")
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
			for node in panel._panel.get_children():
				if node is Button and node.position.y < 50:
					for box in buttons:
						check(not node.get_rect().intersects(box), "header controls overlap")
					buttons.append(node.get_rect())
			check(buttons.size() == 5, "missing header controls")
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
	var cfg := _config("openai", "replay")
	cfg.auto_screenshot = true
	dsh.update_config(cfg, false)
	var replay := await dsh.loop.run_turn("REPLAY", [], "replay")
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
	app.playback.frame.own.end = 6
	app.playback.frame.debris = [{"owner": 0, "mass": 20., "serial": 10}, {"owner": 1, "mass": 30., "serial": 11}]
	var retired := await dsh.commands.line("Get-FlightTelemetry")
	check(not retired.flight_readings_available and not retired.has("flight") and retired.visible_remains.count == 1, "retired parent supplied valid flight readings")
	var remains := await dsh.commands.line("Get-DamageReport")
	check(remains.destroyed and remains.overall_integrity_pct == null and remains.visible_remains.count == 1, "retired parent reported intact structure")
	var rate := await dsh.commands.line("Get-SimRate")
	check(not rate.playing and rate.physicsHz == 480 and rate.rate == .25, "replay rate mixed with local controls")
	check(not dsh.tools._tool_get_sim_context({}).has("flight_plan") and not dsh.tools._tool_get_settings({}).has("selection"), "mixed live plan into replay")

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
	app.runtime.close()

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
