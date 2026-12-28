# SPDX-License-Identifier: GPL-3.0-or-later
extends Node
## High-level runtime facade owning the DshKernel and mounting all standard
## PhysicalAirCombat DSH plugins (session, llm, sim_tools, agent_loop).

const CONFIG = preload("res://dsh/dsh_config.gd")
const KERNEL = preload("res://dsh/dsh_kernel.gd")
const SESSION = preload("res://dsh/dsh_session.gd")
const LLM = preload("res://dsh/dsh_llm.gd")
const TOOLS = preload("res://dsh/dsh_tools.gd")
const LOOP = preload("res://dsh/dsh_loop.gd")

signal show_console
var commands:=preload("res://console/commands.gd").new()
var agent_link:=preload("res://console/local_agent.gd").new()
signal config_changed(cfg: Dictionary)
signal dsh_event(event_name: String, payload: Dictionary)

var kernel: KERNEL
var session: SESSION
var llm: LLM
var tools: TOOLS
var loop: LOOP
var config: Dictionary = {}
var qa_mode: bool = false

func boot(app: Node, is_qa: bool = false) -> void:
	qa_mode = is_qa
	config = CONFIG.load_config(qa_mode)
	kernel = KERNEL.new()
	kernel.name = "DshKernel"
	add_child(kernel)
	kernel.patch_config(config)
	kernel.kernel_event.connect(func(ev: String, payload: Dictionary): dsh_event.emit(ev, payload))

	session = SESSION.new()
	kernel.mount("dsh.session", session, {"qa_mode": qa_mode})

	llm = LLM.new()
	llm.name = "DshLlmAdapter"
	kernel.mount("dsh.llm", llm, {})

	tools = TOOLS.new()
	tools.name = "DshSimTools"
	kernel.mount("pac.sim_tools", tools, {"app": app})

	commands.setup(kernel,tools)
	add_child(agent_link)
	agent_link.setup(self)
	loop = LOOP.new()
	loop.name = "DshAgentLoop"
	kernel.mount("dsh.agent_loop", loop, {"commands":commands})

func update_config(next_cfg: Dictionary, persist: bool = true) -> Dictionary:
	var next := CONFIG.sanitize(next_cfg)
	# An in-flight turn owns a fixed model, endpoint, media and approval policy.
	# Never send its next tool results using stale permissions or credentials.
	for key in ["provider", "base_url", "protocol", "api_key", "model", "supports_vision", "confirm_dangerous"]:
		if next.get(key) != config.get(key):
			if loop != null and loop.is_running():
				loop.cancel_turn()
			elif llm != null and llm.is_busy():
				llm.cancel()
			break
	config = next
	if persist:
		CONFIG.save_config(config, qa_mode)
	if kernel != null:
		kernel.patch_config(config)
	config_changed.emit(CONFIG.public_config(config))
	return config.duplicate(true)

func test_connection(candidate_cfg: Dictionary = {}) -> Dictionary:
	var cfg := CONFIG.sanitize(config if candidate_cfg.is_empty() else candidate_cfg)
	var ready := CONFIG.is_ready(cfg)
	if not bool(ready.ok):
		return {"ok": false, "error": str(ready.reason)}
	if loop.is_running():
		return {"ok": false, "error": "智能体正在处理本轮问题，请稍后再试"}
	return await llm.test_connection(cfg)

func status_badge(read_only:=false) -> String:
	var mode_tag := "DSH"
	var model_name := str(config.get("model", "未设模型"))
	var vis := "视觉" if bool(config.get("supports_vision", false)) else "文本"
	var tcount := loop.available_tools(config, read_only).size() if loop != null else 0
	return "%s · %s · %s · %d工具" % [mode_tag, model_name, vis, tcount]
