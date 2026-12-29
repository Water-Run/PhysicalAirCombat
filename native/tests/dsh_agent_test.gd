# SPDX-License-Identifier: GPL-3.0-or-later
# Automated end-to-end test for the DeepSeek Harness (DSH) microkernel,
# multimodal image attachments, settings/flight-plan/aircraft tool loops,
# approval gates, OpenAI/Anthropic/Gemini adapters, and console routing.
extends Node

const CONTEXT=preload("res://dsh/scene_context.gd")
const DSH_CFG = preload("res://dsh/dsh_config.gd")

var app: Node
var mock_port: int = 0

func ensure(ok: bool, why: String) -> bool:
	if not ok:
		push_error("DSH test failed: " + why)
		app._quit(2)
	return ok

func _arg_int(prefix: String) -> int:
	for a in app.arguments:
		if a.begins_with(prefix):
			return a.substr(prefix.length()).to_int()
	return 0

func run(subject: Node) -> void:
	app = subject
	mock_port = _arg_int("--dsh-mock=")
	if not ensure(mock_port > 0, "missing --dsh-mock=<port>"):
		return
	for _i in 6:
		await get_tree().process_frame

	print("DSH-TEST 1/8: Cordis microkernel plugin lifecycle")
	var k = app.dsh.kernel
	var probe_plugin := RefCounted.new()
	var scope = k.mount("qa.ephemeral", probe_plugin)
	k.provide(scope, "qa_svc", {"answer": 42})
	var hook_fired := [false]
	k.add_hook(scope, "qa_phase", func(c: Dictionary):
		hook_fired[0] = true
		c["tagged"] = true
		return c, 10)
	k.register_tool(scope, {
		"name": "qa_ping",
		"description": "temporary ping",
		"parameters": {"type": "object", "properties": {}},
		"handler": func(_a): return {"ok": true}
	})
	if not ensure(k.inject("qa_svc").answer == 42, "service inject"): return
	var h_out: Dictionary = k.run_hooks("qa_phase", {})
	if not ensure(hook_fired[0] and bool(h_out.get("tagged", false)), "hook pipeline"): return
	if not ensure(k.has_tool("qa_ping"), "tool register"): return
	if not ensure(k.dispose("qa.ephemeral"), "plugin dispose"): return
	if not ensure(k.inject("qa_svc") == null and not k.has_tool("qa_ping"), "reversible teardown"): return
	if not ensure(k.tool_names().size() >= 16, "expected >=16 simulator tools, got %d" % k.tool_names().size()): return

	print("DSH-TEST 2/8: v4 JSONL session, attachment, fork, compact, and vision fallback")
	var sess = app.dsh.session
	var sid: String = sess.create_session("QA 初始会话")
	var sample_img := Image.create(64, 48, false, Image.FORMAT_RGB8)
	sample_img.fill(Color(0.2, 0.5, 0.85))
	var att: Dictionary = sess.store_image(sample_img, "test_sample")
	if not ensure(not att.is_empty() and int(att.width) == 64, "store image attachment"): return
	sess.append_event("user/message", {"turnId": "t0", "content": [att, {"type": "text", "text": "检查样图"}]})
	sess.append_event("assistant/message", {"turnId": "t0", "stepIndex": 1, "text": "收到样图", "reasoning": "分析完成", "toolCalls": []})
	var vision_msgs: Array = sess.build_model_messages(true, 4)
	if not ensure(vision_msgs.size() == 2 and vision_msgs[0].content[1].type == "image", "vision message keeps base64 image"): return
	var text_msgs: Array = sess.build_model_messages(false, 4)
	if not ensure(text_msgs[0].content[0].type == "text" and "附图已省略" in str(text_msgs[0].content[0].text), "text-only model image fallback"): return
	var forked_id: String = sess.fork_session()
	if not ensure(forked_id != sid and sess.parent_session == sid, "session fork lineage"): return
	if not ensure(sess.load_session(sid) and sess.events.size() >= 3, "reload original v4 JSONL session"): return
	var comp: Dictionary = app.dsh.loop.compact_current_session()
	if not ensure(not comp.is_empty(), "session compaction"): return

	print("DSH-TEST 3/8: LLM config isolation, redaction, and connection test")
	var test_key := "sk-pac-secret-99887766"
	var cfg := DSH_CFG.defaults()
	cfg["provider"] = "custom"
	cfg["protocol"] = "openai"
	cfg["base_url"] = "http://127.0.0.1:%d/openai/v1" % mock_port
	cfg["api_key"] = test_key
	cfg["model"] = "mock-vl-agent"
	cfg["supports_vision"] = true
	cfg["approval_mode"] = "manual"
	app.dsh.update_config(cfg, true)
	if not ensure(not DSH_CFG.redact("err with " + test_key, cfg).contains(test_key), "api key redaction"): return
	var ping: Dictionary = await app.dsh.test_connection(cfg)
	if not ensure(bool(ping.get("ok", false)), "openai connection test failed: " + str(ping)): return

	print("DSH-TEST 4/8: Home multimodal ReAct loop (settings + flight plan + screenshot-first parallel tools)")
	sess.create_session("QA 主页多模态回合")
	var home_res: Dictionary = await app.dsh.loop.run_turn("HOME_FLOW: 请改设置、配歼7G并截屏", [att], "menu")
	if not ensure(bool(home_res.get("ok", false)), "home turn failed: " + str(home_res)): return
	if not ensure(not app.preferences.has("physicsHz") and int(app.selection.physicsHz)==540, "fixed physics clock changed"): return
	if not ensure(absf(float(app.preferences.fov) - 70.0) < 0.1, "update_settings fov=70 failed"): return
	if not ensure(bool(app.preferences.labels) == true, "update_settings labels=true failed"): return
	if not ensure(str(app.selection.aircraft) == "J-7G", "update_flight_plan aircraft=J-7G failed: %s" % str(app.selection.aircraft)): return
	var handbook: Dictionary = await app.dsh.commands.line("Find-Manual -Query 副翼")
	if not ensure(handbook.ok and not handbook.articles.is_empty(), "missing manual article"): return
	if not ensure(CONTEXT.jump(app, handbook.articles[0].link) and app.home.entry == "wiki/aileron" and app.home.section == 4, "manual link landed on wrong page"): return
	if not ensure(CONTEXT.jump(app, "pac://plan") and app.home.section == 0, "plan link did not return home"): return
	if not ensure(int(app.selection.weather) == 0, "update_flight_plan weather=0 failed"): return
	if not ensure(int(app.selection.scenario) == 5, "update_flight_plan scenario=5 failed"): return
	# Verify JSON null reasoning_content never serialized into literal "<null>"
	for ev in sess.events:
		if str(ev.get("type", "")) == "assistant/message":
			if not ensure(str(ev.get("reasoning", "")) != "<null>", "null reasoning leaked as <null>"): return

	print("DSH-TEST 5/8: Flight Pause aircraft commands, controls, approval gate, and fire extinguish")
	app.selection.scenario = 0
	app.selection.aircraft = "MiG-29A"
	app._start(false)
	for _i in 4000:
		if app.mode == app.State.LOCAL and not is_instance_valid(app.cover):
			break
		await get_tree().process_frame
	if not ensure(app.mode == app.State.LOCAL, "flight did not enter LOCAL"): return
	for _i in 15:
		await get_tree().process_frame
	app._toggle_pause()
	if not ensure(app.mode == app.State.PAUSE, "did not enter PAUSE"): return

	# Auto-respond to approval requests: first DENY inject_fault, second ALLOW inject_fault!
	var approval_calls := [0]
	app.dsh.dsh_event.connect(func(ev_name: String, _payload: Dictionary):
		if ev_name == "tool/approval_required":
			approval_calls[0] += 1
			var allow_it: bool = approval_calls[0] >= 2
			get_tree().create_timer(0.05).timeout.connect(func(): app.dsh.loop.approve_pending(allow_it)))

	sess.create_session("QA 暂停操控与审批")
	var pause_res: Dictionary = await app.dsh.loop.run_turn("PAUSE_FLOW: 操控飞机并测试高危审批与灭火", [], "pause")
	if not ensure(bool(pause_res.get("ok", false)), "pause turn failed: " + str(pause_res)): return
	if not ensure(approval_calls[0] == 2, "expected 2 approval prompts (deny+allow), got %d" % approval_calls[0]): return
	if not ensure(bool(app.frame.state.get("level", false)) == true, "aircraft_command level=1 failed"): return
	if not ensure(bool(app.frame.state.get("approach", false)) == true, "aircraft_command home failed"): return
	if not ensure(absf(float(app.driver.throttle) - 0.72) < 0.02, "set_flight_controls throttle=0.72 failed"): return
	# Engine 1 fire was injected on approved call, then extinguished by extinguish=1!
	var eng0: Dictionary = app.frame.state.engines[0]
	if not ensure(float(eng0.get("fire", 1.0)) < 0.05, "extinguish engine 1 did not suppress fire: %s" % str(eng0)): return
	# Verify real 3-press ejection handle engages when approved!
	var eject_res: Dictionary = await app.dsh.commands.dispatch("aircraft_command", {"commands": [{"key": "eject", "value": 1.0}]}, "dsh", true)
	if not ensure(bool(eject_res.get("ok", false)) and int(app.frame.own.escape.phase) >= 1, "3-press eject sequence failed: %s" % str(eject_res)): return

	print("DSH-TEST 6/8: Anthropic Messages & Gemini GenerateContent multimodal/tool adapters")
	var anth_cfg := cfg.duplicate(true)
	anth_cfg["protocol"] = "anthropic"
	anth_cfg["base_url"] = "http://127.0.0.1:%d/anthropic/v1" % mock_port
	anth_cfg["model"] = "claude-mock"
	app.dsh.update_config(anth_cfg, false)
	sess.create_session("QA Anthropic")
	var anth_res: Dictionary = await app.dsh.loop.run_turn("ANTHROPIC_FLOW: 检查遥测", [att], "pause")
	if not ensure(bool(anth_res.get("ok", false)) and "Anthropic" in str(anth_res.get("text", "")), "anthropic flow failed: " + str(anth_res)): return

	var gem_cfg := cfg.duplicate(true)
	gem_cfg["protocol"] = "gemini"
	gem_cfg["base_url"] = "http://127.0.0.1:%d/gemini/v1beta" % mock_port
	gem_cfg["model"] = "gemini-mock"
	app.dsh.update_config(gem_cfg, false)
	sess.create_session("QA Gemini")
	var gem_res: Dictionary = await app.dsh.loop.run_turn("GEMINI_FLOW: 检查手册", [att], "pause")
	if not ensure(bool(gem_res.get("ok", false)) and "Gemini" in str(gem_res.get("text", "")), "gemini flow failed: " + str(gem_res)): return

	print("DSH-TEST 7/8: local command router and legacy profile migration")
	var legacy:Dictionary=cfg.duplicate(true)
	legacy.merge({"kernel_mode":"external","bridge_url":"http://127.0.0.1:1"})
	app.dsh.update_config(legacy,false)
	if not ensure(not app.dsh.config.has("kernel_mode") and not app.dsh.config.has("bridge_url"),"obsolete transport survived"):return
	if not ensure(app.dsh.commands.executed>0,"agent bypassed the console"):return
	var check_cmd:Dictionary=await app.dsh.commands.line("Find-Manual -Query 副翼")
	if not ensure(check_cmd.get("ok",false) and not check_cmd.get("articles",[]).is_empty(),"console wiki search"):return

	print("DSH-TEST 8/8: frozen replay, interpreted marks, local links, formatted answer")
	app.dsh.update_config(cfg,false)
	sess.create_session("QA 回放")
	app._open_agent()
	if not ensure(not CONTEXT.jump(app,"pac://restart") and not CONTEXT.valid_route("file:///test"),"unsafe link accepted"):return
	if not ensure(CONTEXT.jump(app,"pac://airframe") and app.hud.pause_sheet.tab==1,"airframe shortcut"):return
	if not ensure(CONTEXT.jump(app,"pac://replay") and app.mode==app.State.REPLAY,"replay shortcut"):return
	var viewer=app.playback
	var live_tick:int=int(app.frame.tick)
	viewer.seek(maxi(0,viewer.ticks.size()-2))
	viewer.ask.emit()
	if not ensure(not viewer.playing and app.agent_panel.visible,"question did not freeze replay"):return
	var sample:Dictionary=app.dsh.tools._tool_get_flight_telemetry({})
	var brief:Dictionary=app.dsh.tools._tool_get_damage_report({})
	if not ensure(sample.tick==viewer.frame.tick and brief.recorded_tick==viewer.frame.tick and brief.source=="replay","sample mixup"):return
	for ev in brief.recent_events:
		if not ensure(ev.tick<=viewer.frame.tick,"future event leaked"):return
	var reject:Dictionary=await app.dsh.loop._execute_tool("update_settings",{"quality":1},"blocked",cfg)
	if not ensure(not reject.ok,"replay modified settings"):return
	var response:Dictionary=await app.dsh.loop.run_turn("我在回放里提问时，你能看到哪些记录？",[],"replay")
	if not ensure(response.ok and response.text.contains("pac://replay/0"),"missing internal link"):return
	var raw:RichTextLabel=app.agent_panel._make_richtext("**受损** `[url]` [img]user://missing[/img] [回到开头](pac://replay/0)")
	if not ensure(raw.get_parsed_text().contains("[img]user://missing[/img]") and not raw.get_parsed_text().contains("**"),"raw markup executed"):return
	raw.free()
	app.agent_panel._rebuild()
	for _frame in 10:await RenderingServer.frame_post_draw
	var dest:=ProjectSettings.globalize_path("res://../build/qa-native")
	DirAccess.make_dir_recursive_absolute(dest)
	get_viewport().get_texture().get_image().save_png(dest+"/qa-agent-replay.png")
	app.agent_panel._open_link("pac://replay/0")
	if not ensure(viewer.cursor==0 and not app.agent_panel.visible and not viewer.playing,"replay time link failed"):return
	if not ensure(int(app.frame.tick)==live_tick,"live clock advanced during review"):return
	app._end_replay()
	print("DSH-TEST ALL PASSED, errors=", app.error_count)
	app._quit(0 if app.error_count == 0 else 1)
