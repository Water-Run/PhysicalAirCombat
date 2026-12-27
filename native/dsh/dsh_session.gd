# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Append-only JSONL v4 session store & content-addressed multimodal attachment
## manager following @deepseek-ai/dsh-session (SESSION_FORMAT_VERSION = 4) and
## @deepseek-ai/dsh-llm content projection / image budget policies.

const SESSION_FORMAT_VERSION := 4
const MAX_IMAGE_DIM := 1280
const MAX_INLINE_BYTES := 900000

var qa_mode: bool = false
var session_id: String = ""
var title: String = "新对话"
var parent_session: String = ""
var events: Array[Dictionary] = []
var next_seq: int = 1
var kernel: Node

func dsh_apply(k: Node, scope, options: Dictionary = {}) -> void:
	kernel = k
	qa_mode = bool(options.get("qa_mode", false))
	_ensure_dirs()
	k.provide(scope, "session", self)

func _root_dir() -> String:
	return "user://qa-dsh" if qa_mode else "user://dsh"

func _sessions_dir() -> String:
	return _root_dir() + "/sessions"

func _attachments_dir() -> String:
	return _root_dir() + "/attachments"

func _ensure_dirs() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_sessions_dir()))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_attachments_dir()))

func _session_path(sid: String) -> String:
	return _sessions_dir() + "/" + sid + ".jsonl"

static func _now_ms() -> int:
	return int(Time.get_unix_time_from_system() * 1000.0)

static func _new_id(prefix: String = "dsh") -> String:
	var dt := Time.get_datetime_dict_from_system(false)
	var stamp := "%04d%02d%02d-%02d%02d%02d" % [dt.year, dt.month, dt.day, dt.hour, dt.minute, dt.second]
	var rnd := "%04x" % (randi() & 0xffff)
	return "%s-%s-%s" % [prefix, stamp, rnd]

func create_session(initial_title: String = "新对话", parent_id: String = "", fork_seq: int = 0) -> String:
	_ensure_dirs()
	session_id = _new_id("dsh")
	title = initial_title
	parent_session = parent_id
	events.clear()
	next_seq = 1
	append_event("session/header", {
		"title": title,
		"parentSession": parent_id,
		"forkSeq": fork_seq,
		"simulatorVersion": str(ProjectSettings.get_setting("application/config/version", "dev"))
	})
	if kernel != null:
		kernel.emit_event("session/changed", {"sessionId": session_id, "title": title})
	return session_id

func append_event(event_type: String, fields: Dictionary = {}) -> Dictionary:
	if session_id.is_empty():
		create_session()
	var record := {
		"version": SESSION_FORMAT_VERSION,
		"seq": next_seq,
		"time": _now_ms(),
		"sessionId": session_id,
		"type": event_type
	}
	for k in fields.keys():
		record[k] = fields[k]
	next_seq += 1
	events.append(record)
	_append_line(_session_path(session_id), JSON.stringify(record))
	if event_type == "user/message" and title == "新对话":
		var preview := _extract_first_text(record.get("content", []))
		if not preview.is_empty():
			title = preview.left(26) + ("…" if preview.length() > 26 else "")
			append_event("session/title", {"title": title})
	return record

func _append_line(path: String, line: String) -> void:
	var abs_path := ProjectSettings.globalize_path(path)
	var f: FileAccess
	if FileAccess.file_exists(abs_path):
		f = FileAccess.open(abs_path, FileAccess.READ_WRITE)
		if f != null:
			f.seek_end()
	else:
		f = FileAccess.open(abs_path, FileAccess.WRITE)
	if f != null:
		f.store_line(line)
		f.close()

func load_session(sid: String) -> bool:
	var path := _session_path(sid)
	if not FileAccess.file_exists(path):
		return false
	var text := FileAccess.get_file_as_string(path)
	var parsed: Array[Dictionary] = []
	var max_seq := 0
	var loaded_title := sid
	var loaded_parent := ""
	for raw in text.split("\n", false):
		var line := raw.strip_edges()
		if line.is_empty():
			continue
		var obj: Variant = JSON.parse_string(line)
		if obj is Dictionary:
			parsed.append(obj)
			max_seq = maxi(max_seq, int(obj.get("seq", parsed.size())))
			var etype := str(obj.get("type", ""))
			if etype == "session/header":
				loaded_title = str(obj.get("title", loaded_title))
				loaded_parent = str(obj.get("parentSession", ""))
			elif etype == "session/title":
				loaded_title = str(obj.get("title", loaded_title))
	session_id = sid
	title = loaded_title
	parent_session = loaded_parent
	events = parsed
	next_seq = max_seq + 1
	if kernel != null:
		kernel.emit_event("session/changed", {"sessionId": session_id, "title": title})
	return true

func fork_session(up_to_seq: int = -1) -> String:
	if events.is_empty():
		return create_session()
	var old_id := session_id
	var old_title := title
	var cut := next_seq - 1 if up_to_seq <= 0 else up_to_seq
	var seed_events: Array[Dictionary] = []
	for ev in events:
		var sq := int(ev.get("seq", 0))
		if sq <= cut and str(ev.get("type", "")) not in ["session/header", "session/title"]:
			seed_events.append(ev.duplicate(true))
	var new_id := create_session("分支 · " + old_title.left(18), old_id, cut)
	for ev in seed_events:
		var etype := str(ev.get("type", ""))
		var payload := ev.duplicate(true)
		for reserved in ["version", "seq", "time", "sessionId", "type"]:
			payload.erase(reserved)
		payload["isSeeded"] = true
		append_event(etype, payload)
	append_event("session/end-seed", {"sourceSession": old_id, "sourceSeq": cut})
	return new_id

func compact_surface(summary_text: String) -> Dictionary:
	if events.size() <= 2:
		return {}
	var start_seq := 1
	var end_seq := next_seq - 1
	for ev in events:
		if str(ev.get("type", "")) not in ["session/header", "session/title"]:
			start_seq = int(ev.get("seq", 1))
			break
	var rec := append_event("surface/replace", {
		"surfaceOp": {"op": "replace", "startSeq": start_seq, "endSeq": end_seq},
		"summary": summary_text
	})
	if kernel != null:
		kernel.emit_event("session/compacted", {"sessionId": session_id, "startSeq": start_seq, "endSeq": end_seq})
	return rec

func list_sessions(limit: int = 24) -> Array[Dictionary]:
	_ensure_dirs()
	var out: Array[Dictionary] = []
	var dir := DirAccess.open(_sessions_dir())
	if dir == null:
		return out
	dir.list_dir_begin()
	var fname := dir.get_next()
	while not fname.is_empty():
		if not dir.current_is_dir() and fname.ends_with(".jsonl"):
			var sid := fname.trim_suffix(".jsonl")
			var meta := _peek_session(sid)
			if not meta.is_empty():
				out.append(meta)
		fname = dir.get_next()
	dir.list_dir_end()
	out.sort_custom(func(a, b): return int(a.updated_ms) > int(b.updated_ms))
	if out.size() > limit:
		out.resize(limit)
	return out

func _peek_session(sid: String) -> Dictionary:
	var path := _session_path(sid)
	if not FileAccess.file_exists(path):
		return {}
	var content := FileAccess.get_file_as_string(path)
	var lines := content.split("\n", false)
	if lines.is_empty():
		return {}
	var sess_title := sid
	var updated := 0
	var turns := 0
	for raw in lines:
		var obj: Variant = JSON.parse_string(raw)
		if obj is Dictionary:
			updated = maxi(updated, int(obj.get("time", 0)))
			var et := str(obj.get("type", ""))
			if et == "session/header" or et == "session/title":
				sess_title = str(obj.get("title", sess_title))
			elif et == "user/message":
				turns += 1
	return {
		"id": sid,
		"title": sess_title,
		"updated_ms": updated,
		"turns": turns,
		"events": lines.size()
	}

func delete_session(sid: String) -> bool:
	var path := ProjectSettings.globalize_path(_session_path(sid))
	if FileAccess.file_exists(path):
		return DirAccess.remove_absolute(path) == OK
	return false

# --- Content-addressed multimodal attachment store ---

func store_image(image: Image, label: String = "screenshot") -> Dictionary:
	_ensure_dirs()
	if image == null or image.is_empty():
		return {}
	var img := image.duplicate() as Image
	var w := img.get_width()
	var h := img.get_height()
	if w > MAX_IMAGE_DIM or h > MAX_IMAGE_DIM:
		var scale := float(MAX_IMAGE_DIM) / float(maxi(w, h))
		img.resize(maxi(1, roundi(w * scale)), maxi(1, roundi(h * scale)), Image.INTERPOLATE_LANCZOS)
		w = img.get_width()
		h = img.get_height()
	var bytes: PackedByteArray = img.save_jpg_to_buffer(0.86)
	var mime := "image/jpeg"
	var ext := "jpg"
	if bytes.is_empty() or bytes.size() > MAX_INLINE_BYTES:
		bytes = img.save_jpg_to_buffer(0.72)
	if bytes.is_empty():
		bytes = img.save_png_to_buffer()
		mime = "image/png"
		ext = "png"
	var sha := _sha256_bytes(bytes)
	var att_id := sha.left(20)
	var file_path := _attachments_dir() + "/" + att_id + "." + ext
	if not FileAccess.file_exists(file_path):
		var f := FileAccess.open(file_path, FileAccess.WRITE)
		if f != null:
			f.store_buffer(bytes)
			f.close()
	return {
		"type": "image",
		"attachmentId": att_id,
		"mimeType": mime,
		"ext": ext,
		"width": w,
		"height": h,
		"bytes": bytes.size(),
		"label": label
	}

func store_image_file(src_path: String) -> Dictionary:
	var img := Image.new()
	if img.load(src_path) != OK:
		return {}
	var base := src_path.get_file()
	return store_image(img, base)

func load_attachment_base64(block: Dictionary) -> String:
	var path := attachment_path(block)
	if path.is_empty() or not FileAccess.file_exists(path):
		return ""
	var bytes := FileAccess.get_file_as_bytes(path)
	return Marshalls.raw_to_base64(bytes)

func load_attachment_texture(block: Dictionary) -> ImageTexture:
	var path := attachment_path(block)
	if path.is_empty() or not FileAccess.file_exists(path):
		return null
	var img := Image.new()
	if img.load(path) != OK:
		return null
	return ImageTexture.create_from_image(img)

func attachment_path(block: Dictionary) -> String:
	var att_id := str(block.get("attachmentId", ""))
	if att_id.is_empty():
		return ""
	var ext := str(block.get("ext", "jpg" if str(block.get("mimeType", "")).ends_with("jpeg") else "png"))
	var p := _attachments_dir() + "/" + att_id + "." + ext
	if FileAccess.file_exists(p):
		return p
	for candidate: String in ["jpg", "png", "webp"]:
		var alt: String = _attachments_dir() + "/" + att_id + "." + candidate
		if FileAccess.file_exists(alt):
			return alt
	return ""

static func _sha256_bytes(data: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	return ctx.finish().hex_encode()

static func _extract_first_text(blocks: Variant) -> String:
	if blocks is String:
		return blocks.strip_edges()
	if blocks is Array:
		for b in blocks:
			if b is Dictionary and str(b.get("type", "")) == "text":
				var t := str(b.get("text", "")).strip_edges()
				if not t.is_empty():
					return t
	return ""

# --- Active Surface Projection for Model Adapters ---

func build_model_messages(supports_vision: bool, max_images: int = 4) -> Array[Dictionary]:
	# Apply surface/replace compaction ranges first.
	var hidden_ranges: Array[Dictionary] = []
	for ev in events:
		if str(ev.get("type", "")) == "surface/replace":
			var op = ev.get("surfaceOp", {})
			if op is Dictionary:
				hidden_ranges.append({
					"start": int(op.get("startSeq", 0)),
					"end": int(op.get("endSeq", 0)),
					"seq": int(ev.get("seq", 0))
				})

	var active: Array[Dictionary] = []
	for ev in events:
		var sq := int(ev.get("seq", 0))
		var hidden := false
		for hr in hidden_ranges:
			if sq >= hr.start and sq <= hr.end and sq < hr.seq:
				hidden = true
				break
		if not hidden:
			active.append(ev)

	# Determine which image attachment indices stay inline under the image budget.
	var all_image_locs: Array[Vector2i] = []
	for ei in active.size():
		var ev := active[ei]
		var et := str(ev.get("type", ""))
		if et == "user/message":
			var blocks: Array = ev.get("content", [])
			for bi in blocks.size():
				if blocks[bi] is Dictionary and str(blocks[bi].get("type", "")) == "image":
					all_image_locs.append(Vector2i(ei, bi))
		elif et == "tool/result":
			var atts: Array = ev.get("attachments", [])
			for ai in atts.size():
				if atts[ai] is Dictionary and str(atts[ai].get("type", "")) == "image":
					all_image_locs.append(Vector2i(ei, 1000 + ai))

	var allowed_images: Dictionary = {}
	if supports_vision and max_images > 0:
		var keep_from := maxi(0, all_image_locs.size() - max_images)
		for idx in range(keep_from, all_image_locs.size()):
			var loc := all_image_locs[idx]
			allowed_images["%d:%d" % [loc.x, loc.y]] = true

	var messages: Array[Dictionary] = []
	var pending_obs: Array[Dictionary] = []
	for ei in active.size():
		var ev := active[ei]
		var et := str(ev.get("type", ""))
		# Flush deferred tool-captured image observations ONLY after all
		# tool/call + tool/result pairs of the same assistant step finish,
		# preventing HTTP 400 errors on OpenAI / DeepSeek / Anthropic / Gemini.
		if et in ["user/message", "assistant/message", "surface/replace", "step/end", "turn/end"] and not pending_obs.is_empty():
			messages.append({"role": "user", "content": pending_obs.duplicate(true)})
			pending_obs.clear()
		if et == "surface/replace":
			messages.append({
				"role": "user",
				"content": [{"type": "text", "text": "[已压缩的历史对话摘要]\n" + str(ev.get("summary", ""))}]
			})
		elif et == "user/message":
			var blocks: Array = ev.get("content", [])
			var projected: Array[Dictionary] = []
			for bi in blocks.size():
				var b = blocks[bi]
				if not b is Dictionary:
					continue
				if str(b.get("type", "")) == "image":
					var key := "%d:%d" % [ei, bi]
					if allowed_images.has(key):
						var b64 := load_attachment_base64(b)
						if not b64.is_empty():
							projected.append({
								"type": "image",
								"mimeType": str(b.get("mimeType", "image/jpeg")),
								"data": b64,
								"label": str(b.get("label", "image"))
							})
							continue
					# DSH projectImagesForTextModel / image-budget offload placeholder
					projected.append({
						"type": "text",
						"text": _image_fallback_note(b, supports_vision)
					})
				else:
					projected.append(b.duplicate(true))
			if not projected.is_empty():
				messages.append({"role": "user", "content": projected})
		elif et == "assistant/message":
			var raw_txt = ev.get("text", "")
			var raw_rsn = ev.get("reasoning", "")
			var msg := {
				"role": "assistant",
				"content": "" if raw_txt == null else str(raw_txt),
				"reasoning": "" if raw_rsn == null else str(raw_rsn),
				"tool_calls": ev.get("toolCalls", [])
			}
			messages.append(msg)
		elif et == "tool/result":
			var result_text := JSON.stringify(ev.get("output", {}))
			messages.append({
				"role": "tool",
				"tool_call_id": str(ev.get("callId", "")),
				"name": str(ev.get("name", "")),
				"content": result_text
			})
			var atts: Array = ev.get("attachments", [])
			if not atts.is_empty():
				pending_obs.append({"type": "text", "text": "[工具 %s 返回的实时画面截图]" % str(ev.get("name", ""))})
				for ai in atts.size():
					var att = atts[ai]
					if not att is Dictionary or str(att.get("type", "")) != "image":
						continue
					var key := "%d:%d" % [ei, 1000 + ai]
					if allowed_images.has(key):
						var b64 := load_attachment_base64(att)
						if not b64.is_empty():
							pending_obs.append({
								"type": "image",
								"mimeType": str(att.get("mimeType", "image/jpeg")),
								"data": b64,
								"label": str(att.get("label", "capture"))
							})
							continue
					pending_obs.append({"type": "text", "text": _image_fallback_note(att, supports_vision)})
	if not pending_obs.is_empty():
		messages.append({"role": "user", "content": pending_obs})
	return messages

static func _image_fallback_note(block: Dictionary, supports_vision: bool) -> String:
	var lbl := str(block.get("label", "image"))
	var w := int(block.get("width", 0))
	var h := int(block.get("height", 0))
	if not supports_vision:
		return "[附图已省略：%s (%d×%d)。当前模型未启用视觉/多模态输入，请结合遥测工具回答或提醒用户开启支持视觉的模型。]" % [lbl, w, h]
	return "[较早附图已卸载以节省上下文：%s (%d×%d)]" % [lbl, w, h]

func export_markdown() -> String:
	var lines := PackedStringArray()
	lines.append("# PhysicalAirCombat DSH 会话记录 — %s" % title)
	lines.append("- Session ID: `%s`" % session_id)
	lines.append("- Format Version: `DSH v%d`" % SESSION_FORMAT_VERSION)
	lines.append("")
	for ev in events:
		var et := str(ev.get("type", ""))
		if et == "user/message":
			lines.append("## 用户")
			for b in ev.get("content", []):
				if b is Dictionary:
					if str(b.get("type", "")) == "text":
						lines.append(str(b.get("text", "")))
					elif str(b.get("type", "")) == "image":
						lines.append("_[图片: %s (%dx%d)]_" % [str(b.get("label", "image")), int(b.get("width", 0)), int(b.get("height", 0))])
			lines.append("")
		elif et == "assistant/message":
			lines.append("## 智能体")
			var r := str(ev.get("reasoning", "")).strip_edges()
			if not r.is_empty():
				lines.append("> 思考: " + r.replace("\n", "\n> "))
			var t := str(ev.get("text", "")).strip_edges()
			if not t.is_empty():
				lines.append(t)
			lines.append("")
		elif et == "tool/call":
			lines.append("- 调用工具 `%s`: `%s`" % [str(ev.get("name", "")), JSON.stringify(ev.get("arguments", {}))])
		elif et == "tool/result":
			lines.append("- 工具结果 `%s` (%s): `%s`" % [str(ev.get("name", "")), "OK" if bool(ev.get("ok", false)) else "ERR", JSON.stringify(ev.get("output", {})).left(240)])
	return "\n".join(lines)
