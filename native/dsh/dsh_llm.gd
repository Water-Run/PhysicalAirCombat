# SPDX-License-Identifier: GPL-3.0-or-later
extends Node
## Async multimodal LLM ModelAdapter plugin for the DSH kernel.
## Supports:
##   1. OpenAI-compatible (/chat/completions) — DeepSeek, OpenAI, DashScope, SiliconFlow, OpenRouter, Ollama/vLLM, custom
##   2. Anthropic Messages API (/messages)
##   3. Google Gemini GenerateContent API

const CONFIG = preload("res://dsh/dsh_config.gd")

signal _reply_received(reply: Array)

var _http: HTTPRequest
# Count actual submissions, including review and short-answer requests.
var requests_sent := 0
var reported_tokens := 0
var metered_requests := 0

func dsh_apply(k: Node, scope, _options: Dictionary = {}) -> void:
	k.provide(scope, "llm", self)

func is_busy() -> bool:
	return _http != null

func cancel() -> void:
	if not is_busy():
		return
	_http.cancel_request()
	_reply_received.emit([])

func request_completion(system_prompt: String, messages: Array, tools: Array, cfg: Dictionary) -> Dictionary:
	# Return errors to this caller only. A connection check must never wake
	# a conversation awaiting its own HTTP response (or miss a sync error).
	if is_busy():
		return {"ok": false, "error": "上一个模型请求仍在进行中"}
	var clean := CONFIG.sanitize(cfg)
	var ready := CONFIG.is_ready(clean)
	if not bool(ready.ok):
		return {"ok": false, "error": str(ready.reason)}

	var url := ""
	var headers := PackedStringArray(["Content-Type: application/json"])
	var payload: Dictionary = {}

	match clean.protocol:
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
				headers.append("x-goog-api-key: " + str(clean.api_key))
			payload = _build_gemini_body(system_prompt, messages, tools, clean)
		_:
			url = _endpoint(str(clean.base_url), "/chat/completions")
			if not str(clean.api_key).is_empty():
				headers.append("Authorization: Bearer " + str(clean.api_key))
			payload = _build_openai_body(system_prompt, messages, tools, clean)

	var start_ms := Time.get_ticks_msec()
	_http = HTTPRequest.new()
	_http.use_threads = true
	_http.max_redirects = 0
	_http.body_size_limit = 8 * 1024 * 1024
	_http.timeout = float(clean.timeout_sec)
	add_child(_http)
	_http.request_completed.connect(_on_http_completed.bind(_http), CONNECT_ONE_SHOT)
	var err := _http.request(url, headers, HTTPClient.METHOD_POST, JSON.stringify(payload))
	var reply: Array = []
	if err == OK:
		requests_sent += 1
		reply = await _reply_received
	_http.queue_free()
	_http = null
	var response: Dictionary
	if err != OK:
		response = {"ok": false, "error": "无法发起 HTTP 请求（错误码 %d）" % err}
	elif reply.is_empty():
		response = {"ok": false, "cancelled": true, "error": "请求已取消"}
	else:
		response = _parse_response(reply[0], reply[1], reply[2], clean)
		response["status_code"] = reply[1]
	response["latency_ms"] = Time.get_ticks_msec() - start_ms
	var total := token_count(response.get("usage"))
	if total >= 0:
		metered_requests += 1
		reported_tokens += total
	# A length stop is not an executable turn. Keep any usable answer
	# visible, never dispatch partially generated arguments. For a budget
	# exhausted before any visible text, request one concise text-only reply
	# from the already collected results, without raising the user's limit.
	if response.get("truncated",false) and not cfg.get("_compact_reply",false):
		var partial:=str(response.get("partial",""))
		if not partial.strip_edges().is_empty():
			# Only the conversation loop may resume a partial reply. A
			# connection probe or approval must never authorize partial data.
			if not cfg.get("_conversation",false):return response
			response={"ok":true,"text":partial,"truncated":true,
				"tool_calls":[],"stop_reason":"length","latency_ms":response.latency_ms,"usage":response.get("usage",{})}
		elif not tools.is_empty() and not response.get("tool_fragment",false):
			var retry:=cfg.duplicate(true)
			retry["_compact_reply"]=true
			var none:Array[Dictionary]=[]
			var answer:Dictionary=await request_completion(system_prompt+"\n仅根据已有结果给出简短结论。请先说结论和关键读数，不调用工具，不推断未执行的操作。",messages,none,retry)
			if not answer.get("tool_calls",[]).is_empty():
				return {"ok":false,"error":"简短答复仍请求操作，已停止，未执行新指令"}
			answer["latency_ms"]=Time.get_ticks_msec()-start_ms
			return answer
	return response

static func token_count(usage: Variant) -> int:
	if not usage is Dictionary:return -1
	var total:Variant=usage.get("total_tokens",usage.get("totalTokenCount"))
	var input:Variant=usage.get("input_tokens")
	if total==null and (input is float or input is int):
		var output:Variant=usage.get("output_tokens")
		if output is float or output is int:total=input+output
	return int(total) if (total is int or total is float) and total>=0 else -1

func _on_http_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray, sender: HTTPRequest) -> void:
	if sender == _http:
		_reply_received.emit([result, code, body])

func test_connection(cfg: Dictionary) -> Dictionary:
	var probe_cfg := CONFIG.sanitize(cfg)
	probe_cfg["max_tokens"] = 128
	probe_cfg["timeout_sec"] = mini(int(probe_cfg.timeout_sec), 30)
	var msgs: Array[Dictionary] = [{"role": "user", "content": [{"type": "text", "text": "Reply with OK only."}]}]
	var empty_tools: Array[Dictionary] = []
	return await request_completion("You are a connection health check.", msgs, empty_tools, probe_cfg)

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

static func _parse_response(result: int, code: int, body: PackedByteArray, cfg: Dictionary) -> Dictionary:
	if result != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "error": _transport_error(result)}
	var raw := body.get_string_from_utf8()
	var json := JSON.new()
	var parsed: Variant = json.data if json.parse(raw) == OK else null
	if code < 200 or code >= 300:
		var detail := _extract_api_error(parsed, raw)
		return {"ok": false, "error": CONFIG.redact("HTTP %d: %s" % [code, detail], cfg).left(280)}
	if not parsed is Dictionary:
		return {"ok": false, "error": "服务端返回了非 JSON 响应"}
	if parsed.get("error") != null:
		return {"ok": false, "error": CONFIG.redact(_extract_api_error(parsed, raw), cfg).left(260)}
	var out: Dictionary
	match cfg.protocol:
		"anthropic": out = _parse_anthropic(parsed)
		"gemini": out = _parse_gemini(parsed)
		_: out = _parse_openai(parsed)
	if not out.get("ok", false):
		return out
	# Empty/truncated responses are not proof of vision, success or permission
	# to dispatch a partial function call. Validate the entire batch first.
	if not out.usage is Dictionary:
		out.usage = {}
	var key := str(cfg.api_key)
	if key.length() >= 6 and JSON.stringify(out).contains(key):
		return {"ok": false, "error": "服务端答复包含敏感配置，已丢弃"}
	var reason := str(out.get("stop_reason", "")).to_lower()
	if reason in ["length", "max_tokens", "max_output_tokens"]:
		var visible := str(out.get("text","")) if out.get("tool_calls",[]).is_empty() else ""
		return {"ok": false, "truncated":true, "tool_fragment":not out.get("tool_calls",[]).is_empty(), "partial":CONFIG.redact(visible,cfg), "usage":out.get("usage",{}),
			"error":"模型达到输出上限，未执行未完成的操作。可缩小问题范围或调高单次最大输出。"}
	if str(out.text).strip_edges().is_empty() and out.tool_calls.is_empty():
		return {"ok": false, "error": "模型没有返回有效答复或工具调用"}
	var ids := {}
	for call in out.tool_calls:
		if str(call.id).is_empty() or str(call.name).is_empty() or ids.has(call.id):
			return {"ok": false, "error": "模型返回无效或重复的工具调用标识"}
		ids[call.id] = true
	return out

static func _parse_openai(data: Dictionary) -> Dictionary:
	var choices: Variant = data.get("choices")
	if not choices is Array or choices.is_empty() or not choices[0] is Dictionary:
		return {"ok": false, "error": "响应缺少 choices 字段"}
	var first: Dictionary = choices[0]
	var msg: Variant = first.get("message")
	if not msg is Dictionary:
		return {"ok": false, "error": "响应缺少有效 message"}
	var text := ""
	var raw_content = msg.get("content", "")
	if raw_content is String:
		text = raw_content
	elif raw_content is Array:
		var parts := PackedStringArray()
		for item in raw_content:
				if item is Dictionary and item.get("type") == "text" and item.get("text") is String:
					parts.append(item.text)
		text = "\n".join(parts)
	var reasoning := _opt_str(msg.get("reasoning_content", null))
	if reasoning.is_empty():
		reasoning = _opt_str(msg.get("reasoning", null))
	var tool_calls: Array = []
	var raw_calls = msg.get("tool_calls", [])
	if raw_calls != null and not raw_calls is Array:
		return {"ok": false, "error": "无效的工具调用列表"}
	if raw_calls is Array:
		for i in raw_calls.size():
			var tc = raw_calls[i]
			if not tc is Dictionary or not tc.get("function") is Dictionary:
				return {"ok": false, "error": "工具调用缺少 function 字段"}
			var fn: Dictionary = tc.function
			var arg_raw = fn.get("arguments", "{}")
			if arg_raw is String:
				var parser := JSON.new()
				arg_raw = parser.data if parser.parse(arg_raw) == OK else null
			if not arg_raw is Dictionary:
				return {"ok": false, "error": "模型返回的工具参数不是有效的 JSON 对象"}
			tool_calls.append({
				"id": _opt_str(tc.get("id", "call_%d" % i)),
				"name": _opt_str(fn.get("name", "")),
				"arguments": arg_raw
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
	var blocks: Variant = data.get("content")
	if not blocks is Array:
		return {"ok": false, "error": "Anthropic 响应缺少 content"}
	var texts := PackedStringArray()
	var reasonings := PackedStringArray()
	var tool_calls: Array = []
	for b in blocks:
		if not b is Dictionary:
			continue
		var bt := str(b.get("type", ""))
		if bt == "text" and b.get("text") is String:
			texts.append(b.text)
		elif bt == "thinking":
			reasonings.append(str(b.get("thinking", "")))
		elif bt == "tool_use":
			if not b.get("input") is Dictionary:
				return {"ok": false, "error": "Anthropic 工具参数不完整"}
			tool_calls.append({
				"id": _opt_str(b.get("id", "toolu_%d" % tool_calls.size())),
				"name": _opt_str(b.get("name")),
				"arguments": b.input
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
	var candidates: Variant = data.get("candidates")
	if not candidates is Array or candidates.is_empty() or not candidates[0] is Dictionary:
		return {"ok": false, "error": "Gemini 响应缺少 candidates"}
	var cand: Dictionary = candidates[0]
	if not cand.get("content") is Dictionary or not cand.content.get("parts") is Array:
		return {"ok": false, "error": "Gemini 响应缺少 content.parts"}
	var parts: Array = cand.content.parts
	var texts := PackedStringArray()
	var reasonings := PackedStringArray()
	var tool_calls: Array = []
	for p in parts:
		if not p is Dictionary:
			continue
		if p.get("text") is String:
			if bool(p.get("thought", false)):
				reasonings.append(str(p.get("text", "")))
			else:
				texts.append(str(p.get("text", "")))
		elif p.has("functionCall"):
			var fc: Variant = p.functionCall
			if not fc is Dictionary or not fc.get("args", {}) is Dictionary:
				return {"ok": false, "error": "Gemini 工具参数不完整"}
			var args = fc.get("args", {})
			tool_calls.append({
				"id": "gemini_%d_%d" % [Time.get_ticks_msec(), tool_calls.size()],
				"name": _opt_str(fc.get("name")),
				"arguments": args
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
				return msg
		elif err is String and not err.is_empty():
			return err
		var detail := _opt_str(parsed.get("message", parsed.get("detail", null)))
		if not detail.is_empty():
			return detail
	return "未提供错误详情" if raw_text.strip_edges().is_empty() else "服务端未返回可识别的错误"

static func _transport_error(code: int) -> String:
	match code:
		HTTPRequest.RESULT_CANT_RESOLVE: return "无法解析服务器域名，请检查 Base URL 与网络"
		HTTPRequest.RESULT_CANT_CONNECT: return "无法连接到服务器，请检查地址与端口"
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR: return "TLS/HTTPS 握手失败，请检查证书或协议"
		HTTPRequest.RESULT_TIMEOUT: return "请求超时，请检查网络或适当调大超时秒数"
		HTTPRequest.RESULT_REDIRECT_LIMIT_REACHED: return "服务地址发生重定向，请直接填写最终接口地址"
		HTTPRequest.RESULT_BODY_SIZE_LIMIT_EXCEEDED: return "模型答复超过大小限制"
		HTTPRequest.RESULT_CONNECTION_ERROR: return "连接意外中断"
		_: return "网络传输错误（代码 %d）" % code
