# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Append-only JSONL v4 session store & content-addressed multimodal attachment
## manager following @deepseek-ai/dsh-session (SESSION_FORMAT_VERSION = 4) and
## @deepseek-ai/dsh-llm content projection / image budget policies.

const SESSION_FORMAT_VERSION := 4
const MAX_IMAGE_DIM := 1280
const MAX_INLINE_BYTES := 900000
const MAX_FILE_BYTES := 32 * 1024 * 1024
const THUMB_LIMIT := 24

var qa_mode: bool = false
var session_id: String = ""
var title: String = "新对话"
var parent_session: String = ""
var service_scope: String = ""
var events: Array[Dictionary] = []
var next_seq: int = 1
var kernel: Node
var _thumbnails: Dictionary = {}
var _metadata: Dictionary = {}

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

func reset_session() -> void:
	session_id = ""
	title = "新对话"
	parent_session = ""
	service_scope = ""
	events.clear()
	next_seq = 1

func needs_new_session(scope_id: String) -> bool:
	if service_scope.is_empty():
		# Older v4 files did not record their provider. Keep them readable
		# without implicitly uploading their contents to a different endpoint.
		return events.any(func(ev): return ev.get("type") == "user/message")
	return scope_id != service_scope

func timeline_changed(timeline: Dictionary) -> bool:
	for i in range(events.size() - 1, -1, -1):
		if events[i].get("type") != "turn/start":
			continue
		var prior: Dictionary = events[i].get("replay", {})
		return prior.get("id") != timeline.get("id") or int(prior.get("tick", -1)) > int(timeline.get("tick", -1))
	return false

func bind_service(scope_id: String, timeline: Dictionary = {}) -> void:
	if session_id.is_empty() or needs_new_session(scope_id) or timeline_changed(timeline):
		create_session()
	if service_scope.is_empty():
		service_scope = scope_id
		append_event("session/service", {"scope": service_scope})

static func _now_ms() -> int:
	return int(Time.get_unix_time_from_system() * 1000.0)

static func _new_id(prefix: String = "dsh") -> String:
	var dt := Time.get_datetime_dict_from_system(false)
	var stamp := "%04d%02d%02d-%02d%02d%02d" % [dt.year, dt.month, dt.day, dt.hour, dt.minute, dt.second]
	var rnd := "%04x" % (randi() & 0xffff)
	return "%s-%s-%s" % [prefix, stamp, rnd]

func create_session(initial_title: String = "新对话", parent_id: String = "", fork_seq: int = 0) -> String:
	_ensure_dirs()
	reset_session()
	session_id = _new_id("dsh")
	title = initial_title
	parent_session = parent_id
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

# Recover only the most recent, uncompressed turn. A summary request has
# no tools. In particular, an unpaired tool call is never dispatched again.
func recovery_point() -> Dictionary:
	if events.is_empty() or service_scope.is_empty():return {}
	var last:=events.back() as Dictionary
	if last.type!="turn/end" or last.get("status") not in ["error","cancelled"]:return {}
	var id:=str(last.get("turnId",""))
	if id.is_empty():return {}
	var partial:={}
	var calls:=0
	var has_question:=false
	for i in range(events.size()-2,-1,-1):
		var ev:=events[i]
		if ev.type=="surface/replace":return {}
		if str(ev.get("turnId",""))!=id:continue
		match ev.type:
			"tool/call":calls+=1
			"user/message":has_question=true
			"assistant/message":
				if partial.is_empty() and ev.get("incomplete",false):partial=ev
			"turn/start":
				if not has_question or (partial.is_empty() and calls==0):return {}
				return {"turnId":id,"context":ev.get("contextTag",""),"replay":ev.get("replay",{}),
					"calls":calls,"partial":partial,"steps":int(last.get("steps",0)),"endSeq":last.seq}
	return {}

# Only the new, joined text belongs in the transcript and model history.
# Keep the interrupted versions in the append-only log.
func superseded_answers() -> Dictionary:
	var replaced:={}
	for ev in events:
		if ev.type=="assistant/message" and ev.has("replacesSeq"):
			replaced[int(ev.replacesSeq)]=true
	return replaced

func load_session(sid: String) -> bool:
	if not sid.is_valid_filename():
		return false
	var path := _session_path(sid)
	if not FileAccess.file_exists(path):
		return false
	var text := FileAccess.get_file_as_string(path)
	var parsed: Array[Dictionary] = []
	var max_seq := 0
	var loaded_title := sid
	var loaded_parent := ""
	var loaded_scope := ""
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
			elif etype == "session/service":
				loaded_scope = str(obj.get("scope", ""))
	if parsed.is_empty():
		return false
	session_id = sid
	title = loaded_title
	parent_session = loaded_parent
	service_scope = loaded_scope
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
		if etype == "session/service":
			service_scope = str(ev.get("scope", ""))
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
	if limit>0 and out.size() > limit:
		out.resize(limit)
	return out

func _peek_session(sid: String) -> Dictionary:
	var path := _session_path(sid)
	if not FileAccess.file_exists(path):
		return {}
	var stamp:=FileAccess.get_modified_time(path)
	var f:=FileAccess.open(path,FileAccess.READ)
	if not f:return {}
	var length:=f.get_length()
	if _metadata.has(sid):
		var prior:Array=_metadata[sid]
		if prior[0]==stamp and prior[1]==length:return prior[2].duplicate()
	var content:=f.get_as_text()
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
	var summary:={"id":sid,"title":sess_title,"updated_ms":updated,"turns":turns,"events":lines.size()}
	_metadata[sid]=[stamp,length,summary.duplicate()]
	return summary

func delete_session(sid: String) -> bool:
	if not sid.is_valid_filename():
		return false
	var path := ProjectSettings.globalize_path(_session_path(sid))
	if FileAccess.file_exists(path):
		_metadata.erase(sid)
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
	# Small diagrams and instrument crops benefit from lossless edges. Never
	# forward a source file directly (EXIF, filenames and location metadata).
	var bytes := img.save_png_to_buffer() if w * h <= 262144 else PackedByteArray()
	var ext := "png"
	if bytes.is_empty() or bytes.size() > MAX_INLINE_BYTES:
		ext = "jpg"
		for quality in [0.89, 0.76, 0.63, 0.50]:
			bytes = img.save_jpg_to_buffer(quality)
			if not bytes.is_empty() and bytes.size() <= MAX_INLINE_BYTES:
				break
	if bytes.is_empty() or bytes.size() > MAX_INLINE_BYTES:
		return {}
	var sha := _sha256_bytes(bytes)
	var att_id := sha.left(20)
	var file_path := _attachments_dir() + "/" + att_id + "." + ext
	if not FileAccess.file_exists(file_path):
		var f := FileAccess.open(file_path, FileAccess.WRITE)
		if f == null:
			return {}
		f.store_buffer(bytes)
		f.close()
		if _sha256_bytes(FileAccess.get_file_as_bytes(file_path)) != sha:
			return {}
	return {
		"type": "image",
		"attachmentId": att_id,
		"mimeType": "image/png" if ext == "png" else "image/jpeg",
		"ext": ext,
		"width": w,
		"height": h,
		"bytes": bytes.size(),
		"label": label
	}

func store_image_file(src_path: String) -> Dictionary:
	if src_path.get_extension().to_lower() not in ["png", "jpg", "jpeg", "webp"]:
		return {}
	var source := FileAccess.open(src_path, FileAccess.READ)
	if source == null or source.get_length() < 1 or source.get_length() > MAX_FILE_BYTES:
		return {}
	source.close()
	var img := Image.new()
	if img.load(src_path) != OK:
		return {}
	var base := src_path.get_file()
	return store_image(img, base)

func _attachment_bytes(block: Dictionary) -> PackedByteArray:
	var path := attachment_path(block)
	if path.is_empty():
		return PackedByteArray()
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() > MAX_INLINE_BYTES or f.get_length() < 1:
		return PackedByteArray()
	var bytes := f.get_buffer(f.get_length())
	if _sha256_bytes(bytes).left(20) != str(block.attachmentId):
		return PackedByteArray()
	return bytes

func cache_preview(block: Dictionary, preview:Image) -> void:
	var key:=str(block.get("attachmentId",""))
	if key.is_empty() or preview.is_empty() or _thumbnails.has(key):return
	if _thumbnails.size()>=THUMB_LIMIT:_thumbnails.erase(_thumbnails.keys()[0])
	_thumbnails[key]=ImageTexture.create_from_image(preview)

func load_attachment_texture(block: Dictionary, full_size: bool = false) -> ImageTexture:
	var key := str(block.get("attachmentId", ""))
	if not full_size and _thumbnails.has(key):
		return _thumbnails[key]
	var data := _attachment_bytes(block)
	if data.is_empty():
		return null
	var img := Image.new()
	var err := ERR_INVALID_DATA
	match block.get("mimeType"):
		"image/jpeg": err = img.load_jpg_from_buffer(data)
		"image/png": err = img.load_png_from_buffer(data)
		"image/webp": err = img.load_webp_from_buffer(data)
	if err != OK:
		return null
	if full_size:
		return ImageTexture.create_from_image(img)
	var scale := minf(336.0 / img.get_width(), 192.0 / img.get_height())
	if scale < 1.0:
		img.resize(maxi(1, roundi(img.get_width() * scale)), maxi(1, roundi(img.get_height() * scale)), Image.INTERPOLATE_BILINEAR)
	if _thumbnails.size() >= THUMB_LIMIT:
		_thumbnails.erase(_thumbnails.keys()[0])
	_thumbnails[key] = ImageTexture.create_from_image(img)
	return _thumbnails[key]

func attachment_path(block: Dictionary) -> String:
	var att_id := str(block.get("attachmentId", ""))
	if att_id.length() != 20 or not att_id.is_valid_hex_number(false) or not att_id.is_valid_filename():
		return ""
	var ext := str(block.get("ext", "jpg" if str(block.get("mimeType", "")).ends_with("jpeg") else "png"))
	if ext not in ["jpg", "png", "webp"]:
		return ""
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

func _active_events() -> Array[Dictionary]:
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

	var replaced:=superseded_answers()
	var active: Array[Dictionary] = []
	for ev in events:
		var sq := int(ev.get("seq", 0))
		if replaced.has(sq):continue
		var hidden := false
		for hr in hidden_ranges:
			if sq >= hr.start and sq <= hr.end and sq < hr.seq:
				hidden = true
				break
		if not hidden:
			active.append(ev)

	return active

func _inline_images(active: Array[Dictionary], budget: int) -> Dictionary:
	# Only recent, readable attachments consume the budget. A missing file,
	# text-only message or interrupted transfer cannot evict a readable image.
	var selected := {}
	if budget <= 0:
		return selected
	for ei in range(active.size() - 1, -1, -1):
		var ev := active[ei]
		if ev.type not in ["user/message", "tool/result"]:
			continue
		var images: Array = ev.get("content" if ev.type == "user/message" else "attachments", [])
		for i in range(images.size() - 1, -1, -1):
			var block = images[i]
			if not block is Dictionary or block.get("type") != "image" or block.get("localOnly", false):
				continue
			var data := _attachment_bytes(block)
			var loc := Vector2i(ei, i)
			selected[loc] = ""
			if data.is_empty():
				continue
			selected[loc] = Marshalls.raw_to_base64(data)
			budget -= 1
			if budget == 0:
				return selected
	return selected

static func _project_blocks(out: Array[Dictionary], blocks: Array, ei: int, images: Dictionary, vision: bool) -> void:
	var index := 0
	for i in blocks.size():
		var b = blocks[i]
		if not b is Dictionary:
			continue
		if b.get("type") == "text":
			out.append({"type": "text", "text": str(b.get("text", ""))})
			continue
		if b.get("type") != "image":
			continue
		index += 1
		var location := Vector2i(ei, i)
		var data: String = images.get(location, "")
		var note := "图 %d · %d×%d" % [index, int(b.get("width", 0)), int(b.get("height", 0))]
		if not vision or b.get("localOnly", false):
			note += " · 附图已省略，仅文本模式。请勿推测画面。"
		elif data.is_empty():
			note += " · 附图缺失或校验失败" if images.has(location) else " · 较早附图已超出上下文图片上限"
		elif b.get("observation") is Dictionary:
			note += " · 模拟器截屏 " + JSON.stringify(b.observation)
		else:
			note += " · 用户附图，未核实拍摄时刻"
		out.append({"type": "text", "text": "[" + note + "]"})
		if not data.is_empty():
			out.append({"type": "image", "mimeType": str(b.get("mimeType", "image/jpeg")), "data": data})

static func _finish_tools(messages: Array[Dictionary], pending: Dictionary, observations: Array[Dictionary]) -> void:
	# A cancelled turn or an old branch may end between two parallel calls.
	# Preserve the logged results and report missing results without executing
	# anything or mutating the original archive.
	for id in pending:
		messages.append({"role": "tool", "tool_call_id": id, "name": pending[id],
			"content": JSON.stringify({"ok": false, "interrupted": true, "error": "操作中断，结果未知。先核对状态，不要自动重试。"})})
	pending.clear()
	if not observations.is_empty():
		messages.append({"role": "user", "content": observations.duplicate()})
		observations.clear()

func build_model_messages(supports_vision: bool, max_images: int = 4) -> Array[Dictionary]:
	var active := _active_events()
	var images := _inline_images(active, max_images if supports_vision else 0)

	var messages: Array[Dictionary] = []
	var pending_obs: Array[Dictionary] = []
	var pending_calls := {}
	for ei in active.size():
		var ev := active[ei]
		var et := str(ev.get("type", ""))
		# Flush deferred tool-captured image observations ONLY after all
		# tool/call + tool/result pairs of the same assistant step finish,
		# preventing HTTP 400 errors on OpenAI / DeepSeek / Anthropic / Gemini.
		if et in ["user/message", "assistant/message", "surface/replace", "step/end", "turn/end"]:
			_finish_tools(messages, pending_calls, pending_obs)
		if et == "surface/replace":
			messages.append({
				"role": "user",
				"content": [{"type": "text", "text": "[已压缩的历史对话摘要]\n" + str(ev.get("summary", ""))}]
			})
		elif et == "user/message":
			var blocks: Array = ev.get("content", [])
			var projected: Array[Dictionary] = []
			_project_blocks(projected, blocks, ei, images, supports_vision)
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
			for call in msg.tool_calls:
				pending_calls[str(call.id)] = str(call.name)
		elif et == "tool/result":
			if not pending_calls.erase(str(ev.get("callId", ""))):
				continue
			var result_text := JSON.stringify(ev.get("output", {}))
			messages.append({
				"role": "tool",
				"tool_call_id": str(ev.get("callId", "")),
				"name": str(ev.get("name", "")),
				"content": result_text
			})
			var atts: Array = ev.get("attachments", [])
			if not atts.is_empty():
				pending_obs.append({"type": "text", "text": "[工具 %s · %s]" % [ev.name, ev.callId]})
				_project_blocks(pending_obs, atts, ei, images, supports_vision)
	_finish_tools(messages, pending_calls, pending_obs)
	return messages

func export_markdown() -> String:
	var lines := PackedStringArray()
	lines.append("# PhysicalAirCombat DSH 会话记录 — %s" % title)
	lines.append("- Session ID: `%s`" % session_id)
	lines.append("- Format Version: `DSH v%d`" % SESSION_FORMAT_VERSION)
	lines.append("")
	var replaced:=superseded_answers()
	for ev in events:
		if replaced.has(int(ev.get("seq",0))):continue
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
			lines.append("## 智能体" + ("（未完成）" if ev.get("incomplete", false) else ""))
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
			lines.append("- 工具结果 `%s` (%s)" % [str(ev.get("name", "")), "OK" if bool(ev.get("ok", false)) else "ERR"])
			lines.append("```json\n"+JSON.stringify(ev.get("output", {}),"  ")+"\n```")
		elif et == "turn/error":
			lines.append("请求中断 · "+str(ev.get("error","")))
		elif et == "turn/end" and ev.get("status")=="cancelled":
			lines.append("本轮已停止")
	return "\n".join(lines)
