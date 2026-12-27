# SPDX-License-Identifier: GPL-3.0-or-later
extends Node
## DSH ReAct Agent Loop plugin (mirrors @deepseek-ai/dsh-agent-loop).
## Orchestrates multi-step turns:
##   turn/start -> (step/start -> LLM completion -> tool approval & execution -> step/end)* -> turn/end
## Emits live events through DshKernel so UI components stay reactive and decoupled.

const CONFIG = preload("res://dsh/dsh_config.gd")

signal approval_decided(approved: bool)

const BASE_SYSTEM_PROMPT := """你是 PhysicalAirCombat（基于物理的原生飞行战斗模拟器）内置的智能飞行助手，运行在 DeepSeek Harness (DSH) 插件微内核之上。
职责与工作原则：
1. 你既可以回答航空物理、机体系统、挂载武器、快捷键和当前战机状态问题，也可以直接通过工具修改模拟器设置、规划飞行任务、截取并分析实时画面、以及操作飞机的座舱开关、航电、自动驾驶、油门与特情处置。
2. 物理世界第一原则：所有飞机操纵必须通过真实仿真指令与控制通道生效（断电时先接通电源、冷舱按规程启动、火警先关停并释放灭火瓶等），绝不编造遥测或虚报操作结果。
3. 需要了解当前状态、受损详情或画面内容时，主动调用 `get_flight_telemetry`、`get_damage_report`、`get_settings`、`capture_screenshot` 等工具核实后再给出结论。
4. 修改设置或操作飞机后，简明回报实际已生效的改动和关键数据；如果当前模型未开启多模态视觉但用户发图或要求看画面，诚实说明并结合结构/遥测数据回答。
5. 默认用简洁、专业、易懂的中文回复（用户使用英文时用英文）。"""

var kernel: Node
var _read_only:=false
var running: bool = false
var _cancelled: bool = false
var _awaiting_approval: bool = false
var _turn_counter: int = 0
var _pending_approval_id: String = ""

func dsh_apply(k: Node, scope, _options: Dictionary = {}) -> void:
	kernel = k
	k.provide(scope, "loop", self)

func is_running() -> bool:
	return running

func is_awaiting_approval() -> bool:
	return _awaiting_approval

func approve_pending(approved: bool) -> void:
	if not _awaiting_approval:
		return
	_awaiting_approval = false
	approval_decided.emit(approved)

func cancel_turn() -> void:
	if not running:
		return
	_cancelled = true
	if _awaiting_approval:
		approve_pending(false)
	var llm = kernel.inject("llm")
	if llm != null and llm.is_busy():
		llm.cancel()

func run_turn(user_text: String, attached_images: Array = [], context_tag: String = "menu") -> Dictionary:
	if running:
		return {"ok": false, "error": "当前已有对话回合正在执行"}
	var cfg := CONFIG.sanitize(kernel.get_config())
	var ready := CONFIG.is_ready(cfg)
	if not bool(ready.ok):
		kernel.emit_event("turn/error", {"error": str(ready.reason)})
		return {"ok": false, "error": str(ready.reason)}

	var sess = kernel.inject("session")
	var llm = kernel.inject("llm")
	var sim_tools = kernel.inject("sim_tools")
	if sess == null or llm == null:
		return {"ok": false, "error": "DSH 内核服务未完整挂载"}

	if sess.session_id.is_empty():
		sess.create_session()

	running = true
	_read_only=context_tag=="replay"
	_cancelled = false
	_turn_counter += 1
	var turn_id := "turn_%d_%d" % [Time.get_ticks_msec(), _turn_counter]

	# Optional auto-screenshot attachment on turn entry
	var blocks: Array[Dictionary] = []
	if bool(cfg.auto_screenshot) and attached_images.is_empty() and sim_tools != null and bool(cfg.supports_vision):
		var snap: Dictionary = await sim_tools._tool_capture_screenshot({"label": "auto_" + context_tag})
		if bool(snap.get("ok", false)):
			for att in snap.get("attachments", []):
				if att is Dictionary:
					blocks.append(att)

	for att in attached_images:
		if att is Dictionary:
			blocks.append(att)
	var clean_text := user_text.strip_edges()
	if not clean_text.is_empty():
		blocks.append({"type": "text", "text": clean_text})
	elif not blocks.is_empty():
		blocks.append({"type": "text", "text": "请分析我附上的这张画面。"})

	sess.append_event("turn/start", {"turnId": turn_id, "contextTag": context_tag})
	sess.append_event("user/message", {"turnId": turn_id, "content": blocks})
	kernel.emit_event("turn/start", {"turnId": turn_id, "contextTag": context_tag})
	kernel.emit_event("user/message", {"turnId": turn_id, "content": blocks})

	var max_steps := clampi(int(cfg.max_steps), 1, 16)
	var final_text := ""
	var final_status := "ok"
	var last_error := ""

	for step_idx in range(1, max_steps + 1):
		if _cancelled:
			final_status = "cancelled"
			break
		sess.append_event("step/start", {"turnId": turn_id, "stepIndex": step_idx})
		kernel.emit_event("step/start", {"turnId": turn_id, "stepIndex": step_idx, "maxSteps": max_steps})

		# Run Cordis before_request hooks to assemble live simulator context
		var hook_ctx: Dictionary = kernel.run_hooks("before_request", {
			"turnId": turn_id,
			"stepIndex": step_idx,
			"contextTag": context_tag,
			"live_context": ""
		})
		var sys_parts := PackedStringArray([BASE_SYSTEM_PROMPT])
		var extra_sys := str(cfg.get("system_prompt", "")).strip_edges()
		if not extra_sys.is_empty():
			sys_parts.append("[用户自定义附加指令]\n" + extra_sys)
		var live_ctx := str(hook_ctx.get("live_context", "")).strip_edges()
		if not live_ctx.is_empty():
			sys_parts.append(live_ctx)
		var system_prompt := "\n\n".join(sys_parts)

		var model_msgs: Array[Dictionary] = sess.build_model_messages(bool(cfg.supports_vision), int(cfg.max_context_images))
		var tools_schema: Array[Dictionary] = kernel.tool_schemas()
		if _read_only or hook_ctx.get("read_only",false):
			_read_only=true
			tools_schema=tools_schema.filter(func(t):return _read_tool(t.name))

		llm.request_completion(system_prompt, model_msgs, tools_schema, cfg)
		var resp: Dictionary = await llm.completed

		if _cancelled or bool(resp.get("cancelled", false)):
			final_status = "cancelled"
			sess.append_event("step/end", {"turnId": turn_id, "stepIndex": step_idx, "stopReason": "cancelled"})
			break

		if not bool(resp.get("ok", false)):
			last_error = str(resp.get("error", "模型调用失败"))
			final_status = "error"
			sess.append_event("turn/error", {"turnId": turn_id, "stepIndex": step_idx, "error": last_error})
			kernel.emit_event("turn/error", {"turnId": turn_id, "stepIndex": step_idx, "error": last_error})
			sess.append_event("step/end", {"turnId": turn_id, "stepIndex": step_idx, "stopReason": "error"})
			break

		var text := str(resp.get("text", ""))
		var reasoning := str(resp.get("reasoning", ""))
		var tool_calls: Array = resp.get("tool_calls", [])
		var usage: Dictionary = resp.get("usage", {})
		var latency_ms := int(resp.get("latency_ms", 0))

		if not text.is_empty():
			final_text = text

		var amsg_fields := {
			"turnId": turn_id,
			"stepIndex": step_idx,
			"text": text,
			"reasoning": reasoning,
			"toolCalls": tool_calls,
			"usage": usage,
			"latencyMs": latency_ms
		}
		sess.append_event("assistant/message", amsg_fields)
		kernel.emit_event("assistant/message", amsg_fields)

		if tool_calls.is_empty():
			sess.append_event("step/end", {"turnId": turn_id, "stepIndex": step_idx, "stopReason": str(resp.get("stop_reason", "stop"))})
			kernel.emit_event("step/end", {"turnId": turn_id, "stepIndex": step_idx, "stopReason": "stop"})
			break

		# Execute each requested tool call through DshKernel registry + ApprovalPolicy
		for tc in tool_calls:
			if _cancelled:
				final_status = "cancelled"
				break
			var call_id := str(tc.get("id", "call_%d" % step_idx))
			var tool_name := str(tc.get("name", ""))
			var tool_args: Dictionary = tc.get("arguments", {}) if tc.get("arguments", {}) is Dictionary else {}

			sess.append_event("tool/call", {
				"turnId": turn_id,
				"stepIndex": step_idx,
				"callId": call_id,
				"name": tool_name,
				"arguments": tool_args
			})
			kernel.emit_event("tool/call", {
				"turnId": turn_id,
				"stepIndex": step_idx,
				"callId": call_id,
				"name": tool_name,
				"arguments": tool_args
			})

			var exec_res := await _execute_tool(tool_name, tool_args, call_id, cfg, sim_tools)
			var ok_flag := bool(exec_res.get("ok", false))
			var output_payload: Variant = exec_res.get("output", exec_res)
			var atts: Array = exec_res.get("attachments", []) if exec_res.get("attachments", []) is Array else []

			var tres_fields := {
				"turnId": turn_id,
				"stepIndex": step_idx,
				"callId": call_id,
				"name": tool_name,
				"ok": ok_flag,
				"output": output_payload,
				"attachments": atts
			}
			sess.append_event("tool/result", tres_fields)
			kernel.emit_event("tool/result", tres_fields)

		sess.append_event("step/end", {"turnId": turn_id, "stepIndex": step_idx, "stopReason": "tool_calls"})
		kernel.emit_event("step/end", {"turnId": turn_id, "stepIndex": step_idx, "stopReason": "tool_calls"})

		if step_idx == max_steps and final_status == "ok":
			final_status = "max_steps"

	sess.append_event("turn/end", {"turnId": turn_id, "status": final_status})
	kernel.emit_event("turn/end", {"turnId": turn_id, "status": final_status, "error": last_error})
	running = false
	return {
		"ok": final_status in ["ok", "max_steps"],
		"status": final_status,
		"text": final_text,
		"error": last_error,
		"turnId": turn_id
	}

func _read_tool(tool_name:String)->bool:
	return kernel.get_tool(tool_name).get("category","") in ["query","multimodal"]

func _execute_tool(tool_name: String, tool_args: Dictionary, call_id: String, cfg: Dictionary, sim_tools) -> Dictionary:
	if not kernel.has_tool(tool_name):
		return {"ok": false, "output": {"ok": false, "error": "未注册工具: " + tool_name}}
	var entry: Dictionary = kernel.get_tool(tool_name)
	if not _read_tool(tool_name) and (_read_only or (sim_tools!=null and sim_tools.has_method("reviewing") and sim_tools.reviewing())):
		return {"ok":false,"output":{"ok":false,"error":"回放只允许查询"}}
	var needs_approval := bool(entry.get("requires_approval", false))
	var reason := "高风险操作需要人工确认"
	if sim_tools != null and sim_tools.has_method("requires_approval_for"):
		var check: Dictionary = sim_tools.requires_approval_for(tool_name, tool_args)
		if bool(check.get("required", false)):
			needs_approval = true
			reason = str(check.get("reason", reason))
	if needs_approval and bool(cfg.get("confirm_dangerous", true)):
		_awaiting_approval = true
		_pending_approval_id = call_id
		kernel.emit_event("tool/approval_required", {
			"callId": call_id,
			"name": tool_name,
			"arguments": tool_args,
			"reason": reason
		})
		var approved: bool = await approval_decided
		_pending_approval_id = ""
		if not approved:
			return {"ok": false, "output": {"ok": false, "denied_by_user": true, "error": "用户已拒绝执行高风险操作: " + tool_name}}

	var handler: Callable = entry.get("handler", Callable())
	if not handler.is_valid():
		return {"ok": false, "output": {"ok": false, "error": "工具处理器无效"}}

	var hook_in: Dictionary = kernel.run_hooks("before_tool", {
		"name": tool_name,
		"arguments": tool_args,
		"blocked": false,
		"reason": ""
	})
	if bool(hook_in.get("blocked", false)):
		return {"ok": false, "output": {"ok": false, "error": str(hook_in.get("reason", "被插件钩子拦截"))}}

	if not _read_tool(tool_name) and sim_tools!=null and sim_tools.has_method("reviewing") and sim_tools.reviewing():
		return {"ok":false,"output":{"ok":false,"error":"场景已切换到回放"}}
	var call_args: Dictionary = hook_in.get("arguments", tool_args)
	var raw_res: Variant
	if bool(entry.get("async", false)):
		raw_res = await handler.call(call_args)
	else:
		raw_res = handler.call(call_args)
	var out: Dictionary = raw_res if raw_res is Dictionary else {"ok": true, "result": raw_res}
	kernel.run_hooks("after_tool", {"name": tool_name, "arguments": tool_args, "result": out})
	return out

func compact_current_session() -> Dictionary:
	var sess = kernel.inject("session")
	if sess == null or sess.events.size() < 4:
		return {"ok": false, "error": "当前会话消息较少，无需压缩"}
	var bullets := PackedStringArray()
	for ev in sess.events:
		var et := str(ev.get("type", ""))
		if et == "user/message":
			var txt: String = str(sess._extract_first_text(ev.get("content", [])))
			if not txt.is_empty():
				bullets.append("用户: " + txt.left(120))
		elif et == "assistant/message":
			var txt := str(ev.get("text", "")).strip_edges()
			if not txt.is_empty():
				bullets.append("助手: " + txt.left(140))
		elif et == "tool/result":
			bullets.append("工具 %s -> %s" % [str(ev.get("name", "")), "成功" if bool(ev.get("ok", false)) else "失败"])
	var summary := "\n".join(bullets.slice(maxi(0, bullets.size() - 18), bullets.size()))
	var rec: Dictionary = sess.compact_surface(summary)
	return {"ok": not rec.is_empty(), "summary": summary}
