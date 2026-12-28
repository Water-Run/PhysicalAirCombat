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
const TEST_KEY := "pac-isolated-test-value"

class Host extends Node:
	enum State { STARTUP, MENU, OPENING, LOCAL, REMOTE, PAUSE, REPLAY }
	var mode := State.MENU
	var home = preload("res://home.gd").new()
	var llm_modal: Control
	var command_console: Control
	var binding_sheet: Control
	var guide: Control
	var flight: Node
	var hud: Node
	var runtime: RefCounted
	var playback: Node
	var frame := {}
	var models := ["F-20", "J-7G"]
	var fields := []
	var preferences := {"fov": 64}
	var selection := {"aircraft": "F-20", "hour": 12, "runway": 0, "weather": 0, "scenario": 0, "fuel": 0.75, "loadout": 3}
	var captures := 0
	var open_settings_on_capture := false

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
	await _check_capture()
	await _check_protocols()
	await _check_cancel()
	await _check_approval()
	await _check_panel()
	await _check_replay()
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
	app.frame = {"tick": 9999}
	var cfg := _config("openai", "replay")
	cfg.auto_screenshot = true
	dsh.update_config(cfg, false)
	var replay := await dsh.loop.run_turn("REPLAY", [], "replay")
	check(replay.ok and replay.text == "150/480", "wrong screenshot stamp or replay telemetry")
	check(app.frame.tick == 9999 and app.playback.frame.tick == 150, "reading replay advanced a source")
