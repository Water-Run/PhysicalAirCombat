# SPDX-License-Identifier: GPL-3.0-or-later
extends Node
## Async multimodal LLM ModelAdapter plugin for the DSH kernel.
## Supports:
##   1. OpenAI-compatible (/chat/completions) — DeepSeek, OpenAI, DashScope, SiliconFlow, OpenRouter, Ollama/vLLM, custom
##   2. Anthropic Messages API (/messages)
##   3. Google Gemini GenerateContent API
##   4. External @deepseek-ai/dsh Cordis HTTP/JSON-RPC bridge (tools/dsh_bridge/server.mjs)

const CONFIG = preload("res://dsh/dsh_config.gd")

signal completed(result: Dictionary)

var kernel: Node
var _http: HTTPRequest
var _busy: bool = false
var _cancelled: bool = false
var _start_ms: int = 0
var _active_protocol: String = "openai"
var _active_cfg: Dictionary = {}

func dsh_apply(k: Node, scope, _options: Dictionary = {}) -> void:
	kernel = k
	_http = HTTPRequest.new()
	_http.use_threads = true
	add_child(_http)
	_http.request_completed.connect(_on_http_completed)
	k.provide(scope, "llm", self)

func is_busy() -> bool:
	return _busy

func cancel() -> void:
	if not _busy:
		return
	_cancelled = true
	if is_instance_valid(_http):
		_http.cancel_request()
	_busy = false
	completed.emit({
		"ok": false,
		"cancelled": true,
		"error": "请求已取消",
		"latency_ms": Time.get_ticks_msec() - _start_ms
	})

func request_completion(system_prompt: String, messages: Array, tools: Array, cfg: Dictionary) -> void:
	if _busy:
		completed.emit({"ok": false, "error": "上一个模型请求仍在进行中"})
		return
	var clean := CONFIG.sanitize(cfg)
	var ready := CONFIG.is_ready(clean)
	if not bool(ready.ok):
		completed.emit({"ok": false, "error": str(ready.reason)})
		return

	_active_cfg = clean
	_cancelled = false
	_busy = true
	_start_ms = Time.get_ticks_msec()
	_http.timeout = float(clean.timeout_sec)

	var url := ""
	var headers := PackedStringArray(["Content-Type: application/json"])
	var payload: Dictionary = {}

	if str(clean.kernel_mode) == "external":
		_active_protocol = "external"
		url = str(clean.bridge_url) + "/v1/dsh/complete"
		payload = {
			"protocol": str(clean.protocol),
			"provider": str(clean.provider),
			"base_url": str(clean.base_url),
			"api_key": str(clean.api_key),
			"model": str(clean.model),
			"supports_vision": bool(clean.supports_vision),
			"temperature": float(clean.temperature),
			"max_tokens": int(clean.max_tokens),
			"system": system_prompt,
			"messages": messages,
			"tools": tools
		}
	else:
		_active_protocol = str(clean.protocol)
		match _active_protocol:
			"anthropic":
				url = _endpoint(str(clean.base_url), "/messages")
				headers.append("anthropic-version: 2023-06-01")
				if not str(clean.api_key).is_empty():
					headers.append("x-api-key: " + str(clean.api_key))
				payload = _build_anthropic_body(system_prompt, messages, tools, clean)
			"gemini":
				var model_id := str(clean.model).trim_prefix("models/")
				url = str(clean.base_url) + "/models/" + model_id + ":generateContent"
				if not str(clean.api_key).is_empty():
					url += "?key=" + str(clean.api_key).uri_encode()
				payload = _build_gemini_body(system_prompt, messages, tools, clean)
			_:
				url = _endpoint(str(clean.base_url), "/chat/completions")
				if not str(clean.api_key).is_empty():
					headers.append("Authorization: Bearer " + str(clean.api_key))
				payload = _build_openai_body(system_prompt, messages, tools, clean)

	var body := JSON.stringify(payload)
	var err := _http.request(url, headers, HTTPClient.METHOD_POST, body)
	if err != OK:
		_busy = false
		completed.emit({
			"ok": false,
			"error": "无法发起 HTTP 请求（错误码 %d）" % err,
			"latency_ms": Time.get_ticks_msec() - _start_ms
		})

func test_connection(cfg: Dictionary) -> void:
	if _busy:
		completed.emit({"ok": false, "error": "当前正忙，请稍后再试"})
		return
	var clean := CONFIG.sanitize(cfg)
	if str(clean.kernel_mode) == "external":
		_active_cfg = clean
		_active_protocol = "external_health"
		_cancelled = false
		_busy = true
		_start_ms = Time.get_ticks_msec()
		_http.timeout = 12.0
		var url := str(clean.bridge_url) + "/health"
		var err := _http.request(url, PackedStringArray(), HTTPClient.METHOD_GET)
		if err != OK:
			_busy = false
			completed.emit({"ok": false, "error": "无法连接外部 DSH 桥接 (%s)" % url})
		return
	var probe_cfg := clean.duplicate(true)
	probe_cfg["max_tokens"] = 32
	probe_cfg["timeout_sec"] = mini(int(clean.timeout_sec), 30)
	var msgs: Array[Dictionary] = [{"role": "user", "content": [{"type": "text", "text": "Reply with OK only."}]}]
	var empty_tools: Array[Dictionary] = []
	request_completion("You are a connection health check.", msgs, empty_tools, probe_cfg)

static func _opt_str(v: Variant) -> String:
	return "" if v == null else str(v)

static func _endpoint(base: String, suffix: String) -> String:
	var b := base.strip_edges().trim_suffix("/")
	if b.ends_with(suffix):
		return b
	return b + suffix

# --- Provider request builders ---

static func _build_openai_body(system_prompt: String, messages: Array, tools: Array, cfg: Dictionary) -> Dictionary:
	var out_msgs: Array = []
	if not system_prompt.strip_edges().is_empty():
		out_msgs.append({"role": "system", "content": system_prompt})
	for m in messages:
		var role := str(m.get("role", "user"))
		if role == "user":
			var blocks: Array = m.get("content", [])
			var has_img := false
			for b in blocks:
				if b is Dictionary and str(b.get("type", "")) == "image":
					has_img = true
					break
			if has_img:
				var parts: Array = []
				for b in blocks:
					if not b is Dictionary:
						continue
					if str(b.get("type", "")) == "image":
						parts.append({
							"type": "image_url",
							"image_url": {
								"url": "data:%s;base64,%s" % [str(b.get("mimeType", "image/jpeg")), str(b.get("data", ""))]
							}
						})
					else:
						parts.append({"type": "text", "text": str(b.get("text", ""))})
				out_msgs.append({"role": "user", "content": parts})
			else:
				var texts := PackedStringArray()
				for b in blocks:
					if b is Dictionary:
						texts.append(str(b.get("text", "")))
				out_msgs.append({"role": "user", "content": "\n".join(texts)})
		elif role == "assistant":
			var amsg: Dictionary = {"role": "assistant"}
			var txt := _opt_str(m.get("content", ""))
			var rsn := _opt_str(m.get("reasoning", ""))
			var tcalls: Array = m.get("tool_calls", [])
			if not tcalls.is_empty():
				amsg["content"] = txt if not txt.is_empty() else null
				if not rsn.is_empty():
					amsg["reasoning_content"] = rsn
				var tc_out: Array = []
				for tc in tcalls:
					var args_str := JSON.stringify(tc.get("arguments", {}))
					tc_out.append({
						"id": str(tc.get("id", "call_0")),
						"type": "function",
						"function": {
							"name": str(tc.get("name", "")),
							"arguments": args_str
						}
					})
				amsg["tool_calls"] = tc_out
			else:
				amsg["content"] = txt
			out_msgs.append(amsg)
		elif role == "tool":
			out_msgs.append({
				"role": "tool",
				"tool_call_id": str(m.get("tool_call_id", "")),
				"content": str(m.get("content", "{}"))
			})
	var body := {
		"model": str(cfg.model),
		"messages": out_msgs,
		"max_tokens": int(cfg.max_tokens)
	}
	if str(cfg.provider)=="openai" and str(cfg.model).begins_with("gpt-6"):
		body["max_completion_tokens"]=body.max_tokens
		body.erase("max_tokens")
	elif not str(cfg.model).begins_with("o1") and not str(cfg.model).begins_with("o3") and not str(cfg.model).begins_with("o4") and not "reasoner" in str(cfg.model).to_lower():
		body["temperature"] = float(cfg.temperature)
	if not tools.is_empty():
		var t_list: Array = []
		for t in tools:
			t_list.append({
				"type": "function",
				"function": {
					"name": str(t.name),
					"description": str(t.description),
					"parameters": t.parameters
				}
			})
		body["tools"] = t_list
		body["tool_choice"] = "auto"
	return body

static func _build_anthropic_body(system_prompt: String, messages: Array, tools: Array, cfg: Dictionary) -> Dictionary:
	var out_msgs: Array = []
	for m in messages:
		var role := str(m.get("role", "user"))
		if role == "user":
			var blocks: Array = []
			for b in m.get("content", []):
				if not b is Dictionary:
					continue
				if str(b.get("type", "")) == "image":
					blocks.append({
						"type": "image",
						"source": {
							"type": "base64",
							"media_type": str(b.get("mimeType", "image/jpeg")),
							"data": str(b.get("data", ""))
						}
					})
				else:
					blocks.append({"type": "text", "text": str(b.get("text", ""))})
			_append_or_merge_anthropic(out_msgs, "user", blocks)
		elif role == "assistant":
			var blocks: Array = []
			var txt := str(m.get("content", ""))
			if not txt.is_empty():
				blocks.append({"type": "text", "text": txt})
			for tc in m.get("tool_calls", []):
				blocks.append({
					"type": "tool_use",
					"id": str(tc.get("id", "toolu_0")),
					"name": str(tc.get("name", "")),
					"input": tc.get("arguments", {})
				})
			if blocks.is_empty():
				blocks.append({"type": "text", "text": " "})
			_append_or_merge_anthropic(out_msgs, "assistant", blocks)
		elif role == "tool":
			var blocks := [{
				"type": "tool_result",
				"tool_use_id": str(m.get("tool_call_id", "")),
				"content": str(m.get("content", "{}"))
			}]
			_append_or_merge_anthropic(out_msgs, "user", blocks)
	var body := {
		"model": str(cfg.model),
		"max_tokens": int(cfg.max_tokens),
		"temperature": float(cfg.temperature),
		"messages": out_msgs
	}
	if not system_prompt.strip_edges().is_empty():
		body["system"] = system_prompt
	if not tools.is_empty():
		var t_list: Array = []
		for t in tools:
			t_list.append({
				"name": str(t.name),
				"description": str(t.description),
				"input_schema": t.parameters
			})
		body["tools"] = t_list
	return body

static func _append_or_merge_anthropic(out_msgs: Array, role: String, blocks: Array) -> void:
	if not out_msgs.is_empty() and str(out_msgs[out_msgs.size() - 1].role) == role:
		var prev_content: Array = out_msgs[out_msgs.size() - 1].content
		prev_content.append_array(blocks)
	else:
		out_msgs.append({"role": role, "content": blocks})

static func _build_gemini_body(system_prompt: String, messages: Array, tools: Array, cfg: Dictionary) -> Dictionary:
	var contents: Array = []
	for m in messages:
		var role := str(m.get("role", "user"))
		if role == "user":
			var parts: Array = []
			for b in m.get("content", []):
				if not b is Dictionary:
					continue
				if str(b.get("type", "")) == "image":
					parts.append({
						"inlineData": {
							"mimeType": str(b.get("mimeType", "image/jpeg")),
							"data": str(b.get("data", ""))
						}
					})
				else:
					parts.append({"text": _opt_str(b.get("text", ""))})
			_append_or_merge_gemini(contents, "user", parts)
		elif role == "assistant":
			var parts: Array = []
			var txt := _opt_str(m.get("content", ""))
			if not txt.is_empty():
				parts.append({"text": txt})
			for tc in m.get("tool_calls", []):
				parts.append({
					"functionCall": {
						"name": _opt_str(tc.get("name", "")),
						"args": tc.get("arguments", {})
					}
				})
			if not parts.is_empty():
				_append_or_merge_gemini(contents, "model", parts)
		elif role == "tool":
			var parsed: Variant = JSON.parse_string(_opt_str(m.get("content", "{}")))
			var resp: Dictionary = parsed if parsed is Dictionary else {"result": parsed}
			_append_or_merge_gemini(contents, "user", [{
				"functionResponse": {
					"name": _opt_str(m.get("name", "tool")),
					"response": resp
				}
			}])
	var body := {
		"contents": contents,
		"generationConfig": {
			"temperature": float(cfg.temperature),
			"maxOutputTokens": int(cfg.max_tokens)
		}
	}
	if not system_prompt.strip_edges().is_empty():
		body["systemInstruction"] = {"parts": [{"text": system_prompt}]}
	if not tools.is_empty():
		var decls: Array = []
		for t in tools:
			decls.append({
				"name": str(t.name),
				"description": str(t.description),
				"parameters": _sanitize_gemini_schema(t.parameters)
			})
		body["tools"] = [{"functionDeclarations": decls}]
	return body

static func _append_or_merge_gemini(contents: Array, role: String, parts: Array) -> void:
	if parts.is_empty():
		return
	if not contents.is_empty() and str(contents[contents.size() - 1].role) == role:
		var prev_parts: Array = contents[contents.size() - 1].parts
		prev_parts.append_array(parts)
	else:
		contents.append({"role": role, "parts": parts})

static func _sanitize_gemini_schema(schema: Variant) -> Variant:
	if schema is Dictionary:
		var out := {}
		for k in schema.keys():
			if k in ["additionalProperties", "$schema"]:
				continue
			out[k] = _sanitize_gemini_schema(schema[k])
		return out
	if schema is Array:
		var arr := []
		for item in schema:
			arr.append(_sanitize_gemini_schema(item))
		return arr
	return schema

# --- Response parsers ---

func _on_http_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if _cancelled:
		return
	_busy = false
	var latency := Time.get_ticks_msec() - _start_ms
	var raw_text := body.get_string_from_utf8()

	if result != HTTPRequest.RESULT_SUCCESS:
		completed.emit({
			"ok": false,
			"error": CONFIG.redact(_transport_error(result), _active_cfg),
			"status_code": response_code,
			"latency_ms": latency
		})
		return

	var parsed: Variant = JSON.parse_string(raw_text)
	if response_code < 200 or response_code >= 300:
		var err_detail := _extract_api_error(parsed, raw_text)
		completed.emit({
			"ok": false,
			"error": CONFIG.redact("HTTP %d: %s" % [response_code, err_detail], _active_cfg),
			"status_code": response_code,
			"latency_ms": latency
		})
		return

	if not parsed is Dictionary:
		completed.emit({
			"ok": false,
			"error": "服务端返回了非 JSON 响应",
			"status_code": response_code,
			"latency_ms": latency
		})
		return

	var out: Dictionary
	match _active_protocol:
		"external_health":
			out = {
				"ok": bool(parsed.get("ok", true)),
				"text": "DSH Bridge %s (%s)" % [str(parsed.get("dshVersion", "ok")), str(parsed.get("runtime", "cordis"))],
				"reasoning": "",
				"tool_calls": [],
				"usage": {},
				"stop_reason": "stop",
				"bridge_info": parsed
			}
		"external":
			out = {
				"ok": bool(parsed.get("ok", false)),
				"text": _opt_str(parsed.get("text", "")),
				"reasoning": _opt_str(parsed.get("reasoning", "")),
				"tool_calls": parsed.get("tool_calls", []),
				"usage": parsed.get("usage", {}),
				"stop_reason": _opt_str(parsed.get("stop_reason", "stop")),
				"error": CONFIG.redact(_opt_str(parsed.get("error", "")), _active_cfg)
			}
		"anthropic":
			out = _parse_anthropic(parsed)
		"gemini":
			out = _parse_gemini(parsed)
		_:
			out = _parse_openai(parsed)

	out["status_code"] = response_code
	out["latency_ms"] = latency
	completed.emit(out)

static func _parse_openai(data: Dictionary) -> Dictionary:
	var choices: Array = data.get("choices", [])
	if choices.is_empty() or not choices[0] is Dictionary:
		return {"ok": false, "error": "响应缺少 choices 字段"}
	var first: Dictionary = choices[0]
	var msg: Dictionary = first.get("message", {})
	var text := ""
	var raw_content = msg.get("content", "")
	if raw_content is String:
		text = raw_content
	elif raw_content is Array:
		var parts := PackedStringArray()
		for item in raw_content:
			if item is Dictionary and str(item.get("type", "")) == "text":
				parts.append(str(item.get("text", "")))
		text = "\n".join(parts)
	var reasoning := _opt_str(msg.get("reasoning_content", null))
	if reasoning.is_empty():
		reasoning = _opt_str(msg.get("reasoning", null))
	var tool_calls: Array = []
	var raw_calls = msg.get("tool_calls", [])
	if raw_calls is Array:
		for i in raw_calls.size():
			var tc = raw_calls[i]
			if not tc is Dictionary:
				continue
			var fn: Dictionary = tc.get("function", {})
			var arg_raw = fn.get("arguments", "{}")
			var args: Dictionary = {}
			if arg_raw is Dictionary:
				args = arg_raw
			elif arg_raw is String and not arg_raw.strip_edges().is_empty():
				var p: Variant = JSON.parse_string(arg_raw)
				if p is Dictionary:
					args = p
				else:
					args = {"_raw": arg_raw}
			tool_calls.append({
				"id": _opt_str(tc.get("id", "call_%d" % i)),
				"name": _opt_str(fn.get("name", "")),
				"arguments": args
			})
	return {
		"ok": true,
		"text": text,
		"reasoning": reasoning,
		"tool_calls": tool_calls,
		"usage": data.get("usage", {}),
		"stop_reason": str(first.get("finish_reason", "stop"))
	}

static func _parse_anthropic(data: Dictionary) -> Dictionary:
	var blocks: Array = data.get("content", [])
	var texts := PackedStringArray()
	var reasonings := PackedStringArray()
	var tool_calls: Array = []
	for b in blocks:
		if not b is Dictionary:
			continue
		var bt := str(b.get("type", ""))
		if bt == "text":
			texts.append(str(b.get("text", "")))
		elif bt == "thinking":
			reasonings.append(str(b.get("thinking", "")))
		elif bt == "tool_use":
			var inp = b.get("input", {})
			tool_calls.append({
				"id": str(b.get("id", "toolu_%d" % tool_calls.size())),
				"name": str(b.get("name", "")),
				"arguments": inp if inp is Dictionary else {}
			})
	return {
		"ok": true,
		"text": "\n".join(texts),
		"reasoning": "\n".join(reasonings),
		"tool_calls": tool_calls,
		"usage": data.get("usage", {}),
		"stop_reason": str(data.get("stop_reason", "end_turn"))
	}

static func _parse_gemini(data: Dictionary) -> Dictionary:
	var candidates: Array = data.get("candidates", [])
	if candidates.is_empty() or not candidates[0] is Dictionary:
		return {"ok": false, "error": "Gemini 响应缺少 candidates"}
	var cand: Dictionary = candidates[0]
	var content: Dictionary = cand.get("content", {})
	var parts: Array = content.get("parts", [])
	var texts := PackedStringArray()
	var reasonings := PackedStringArray()
	var tool_calls: Array = []
	for p in parts:
		if not p is Dictionary:
			continue
		if p.has("text"):
			if bool(p.get("thought", false)):
				reasonings.append(str(p.get("text", "")))
			else:
				texts.append(str(p.get("text", "")))
		elif p.has("functionCall"):
			var fc: Dictionary = p.get("functionCall", {})
			var args = fc.get("args", {})
			tool_calls.append({
				"id": "gemini_%d_%d" % [Time.get_ticks_msec(), tool_calls.size()],
				"name": str(fc.get("name", "")),
				"arguments": args if args is Dictionary else {}
			})
	return {
		"ok": true,
		"text": "\n".join(texts),
		"reasoning": "\n".join(reasonings),
		"tool_calls": tool_calls,
		"usage": data.get("usageMetadata", {}),
		"stop_reason": str(cand.get("finishReason", "STOP"))
	}

static func _extract_api_error(parsed: Variant, raw_text: String) -> String:
	if parsed is Dictionary:
		var err = parsed.get("error", null)
		if err is Dictionary:
			var msg := _opt_str(err.get("message", null))
			if not msg.is_empty():
				return msg.left(260)
		elif err is String and not err.is_empty():
			return err.left(260)
		var detail := _opt_str(parsed.get("message", parsed.get("detail", null)))
		if not detail.is_empty():
			return detail.left(260)
	return raw_text.strip_edges().left(240) if not raw_text.strip_edges().is_empty() else "未知错误"

static func _transport_error(code: int) -> String:
	match code:
		HTTPRequest.RESULT_CANT_RESOLVE: return "无法解析服务器域名，请检查 Base URL 与网络"
		HTTPRequest.RESULT_CANT_CONNECT: return "无法连接到服务器，请检查地址与端口"
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR: return "TLS/HTTPS 握手失败，请检查证书或协议"
		HTTPRequest.RESULT_TIMEOUT: return "请求超时，请检查网络或适当调大超时秒数"
		HTTPRequest.RESULT_CONNECTION_ERROR: return "连接意外中断"
		_: return "网络传输错误（代码 %d）" % code
