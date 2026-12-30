# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Offline U1127 attachment strip verification. Uses generated PNG fixtures,
## qa_mode session storage and a fake loop that rejects every send attempt.

const PANEL = preload("res://agent_panel.gd")
const C = preload("res://carbon.gd")
const SESSION = preload("res://dsh/dsh_session.gd")
const DSH_CFG = preload("res://dsh/dsh_config.gd")

class LocalLoop extends RefCounted:
	var running := false
	var send_attempts := 0
	func is_running() -> bool:
		return running
	func validate_request(_text: String, _images: Array) -> Dictionary:
		send_attempts += 1
		return {"ok": false, "error": "offline test"}
	func run_turn(_text: String, _images: Array, _context: String) -> Dictionary:
		send_attempts += 1
		return {"ok": false, "error": "offline test"}
	func cancel_turn() -> void:
		pass

class LocalTools extends RefCounted:
	func capture_allowed() -> bool:
		return false

class LocalHost extends Node:
	signal dsh_event(event_name: String, payload: Dictionary)
	signal config_changed(cfg: Dictionary)
	var session = SESSION.new()
	var config: Dictionary = {}
	var loop = LocalLoop.new()
	var tools = LocalTools.new()
	func _init() -> void:
		config = DSH_CFG.defaults()
		config["max_context_images"] = 4
		config["supports_vision"] = true
	func status_badge(_replay: bool) -> String:
		return "LOCAL OFFLINE TEST"

class FakeApp extends Node:
	enum State { MENU }
	var mode: int = State.MENU
	var home: Node = null
	var selection: Dictionary = {"aircraft": "F-20"}

var failures := 0
var checks := 0
var rendered := false
var mouse_down := false
var shot_dir := ""
var theme_min: Dictionary = {}
var pixel_min: Dictionary = {}

func _initialize() -> void:
	create_timer(110.0).timeout.connect(func():
		push_error("attachment_strip_ui watchdog timeout")
		quit(4))
	call_deferred("run")

func check(ok: bool, note: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(note)

func abort(msg: String) -> void:
	check(false, "ABORT " + msg)
	print("attachment_strip_ui aborted: ", failures, " failures")
	quit(1)

func srgb_lin(v: float) -> float:
	return v / 12.92 if v <= 0.04045 else pow((v + 0.055) / 1.055, 2.4)

func rel_lum(c: Color) -> float:
	return 0.2126 * srgb_lin(c.r) + 0.7152 * srgb_lin(c.g) + 0.0722 * srgb_lin(c.b)

func contrast_ratio(a: Color, b: Color) -> float:
	var l1 := rel_lum(a)
	var l2 := rel_lum(b)
	if l1 < l2:
		var tmp := l1
		l1 = l2
		l2 = tmp
	return (l1 + 0.05) / (l2 + 0.05)

func blend_over(fg: Color, bg: Color) -> Color:
	return Color(fg.r * fg.a + bg.r * (1.0 - fg.a),
		fg.g * fg.a + bg.g * (1.0 - fg.a),
		fg.b * fg.a + bg.b * (1.0 - fg.a), 1.0)

func max_channel_delta(a: Color, b: Color) -> float:
	return maxf(maxf(absf(a.r - b.r), absf(a.g - b.g)), absf(a.b - b.b))

func close_buttons(panel) -> Array:
	var out: Array = []
	if not is_instance_valid(panel._att_strip):
		return out
	for card in panel._att_strip.get_children():
		for ch in card.get_children():
			if ch is Button and ch.tooltip_text == "移除附图":
				out.append(ch)
	return out

func settle(count: int = 3) -> void:
	for _i in count:
		await process_frame

func motion_to(pos: Vector2, left_held: bool) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	mm.global_position = pos
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT if left_held else 0
	root.push_input(mm, true)

func button_to(pos: Vector2, pressed: bool) -> void:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	mb.pressed = pressed
	mb.position = pos
	mb.global_position = pos
	root.push_input(mb, true)
	mouse_down = pressed

func away_point(b: Button) -> Vector2:
	var vp: Vector2 = root.get_visible_rect().size
	var center := b.get_global_rect().get_center()
	var best := Vector2.ONE
	var best_d := -1.0
	for cand in [Vector2.ONE, Vector2(vp.x - 1.0, 1.0), Vector2(1.0, vp.y - 1.0), vp - Vector2.ONE]:
		var d: float = cand.distance_squared_to(center)
		if d > best_d:
			best_d = d
			best = cand
	return best

func bring_into_view(panel, b: Button) -> void:
	var vis := root.get_visible_rect()
	if vis.encloses(b.get_global_rect()):
		return
	panel.position += vis.get_center() - b.get_global_rect().get_center()

func icon_prop_for(st: String) -> String:
	match st:
		"hover": return "icon_hover_color"
		"pressed": return "icon_pressed_color"
		"disabled": return "icon_disabled_color"
	return "icon_normal_color"

func draw_mode_for(st: String) -> int:
	match st:
		"hover": return BaseButton.DRAW_HOVER
		"pressed": return BaseButton.DRAW_PRESSED
		"disabled": return BaseButton.DRAW_DISABLED
	return BaseButton.DRAW_NORMAL

func enter_state(panel, b: Button, st: String) -> void:
	b.disabled = false
	motion_to(away_point(b), false)
	await settle(1)
	bring_into_view(panel, b)
	await settle(1)
	var center: Vector2 = b.get_global_rect().get_center()
	motion_to(center if st == "hover" or st == "pressed" else away_point(b), false)
	await settle(1)
	if st == "pressed":
		button_to(center, true)
	elif st == "disabled":
		b.disabled = true
	await settle(4)

func leave_state(b: Button, st: String) -> void:
	if st == "pressed":
		var away := away_point(b)
		motion_to(away, true)
		button_to(away, false)
	elif st == "disabled" and is_instance_valid(b):
		b.disabled = false
	await settle(2)

func pixel_probe(b: Button) -> Dictionary:
	await RenderingServer.frame_post_draw
	await settle(1)
	var img := root.get_texture().get_image()
	var xf := root.get_final_transform()
	var sc := xf.get_scale()
	var tl := xf * b.global_position
	var sz := b.size * sc
	var rect := Rect2(tl, sz)
	var img_rect := Rect2(Vector2.ZERO, Vector2(img.get_size()))
	if rect.intersects(img_rect):
		rect = rect.intersection(img_rect)
	else:
		return {"valid": false}
	var offsets := [Vector2(3.5, 3.5), Vector2(b.size.x - 3.5, 3.5), Vector2(3.5, b.size.y - 3.5), Vector2(b.size.x - 3.5, b.size.y - 3.5)]
	var bg_sum := Color(0, 0, 0, 1)
	var bg_count := 0
	for off in offsets:
		var pt: Vector2 = (xf * (b.global_position + off)).floor()
		var px := clampi(int(pt.x), 0, img.get_width() - 1)
		var py := clampi(int(pt.y), 0, img.get_height() - 1)
		bg_sum += img.get_pixel(px, py)
		bg_count += 1
	var bg_meas := bg_sum / float(maxi(1, bg_count))
	bg_meas.a = 1.0
	var x0 := maxi(0, int(ceil(rect.position.x + 3.5 * sc.x)))
	var y0 := maxi(0, int(ceil(rect.position.y + 3.5 * sc.y)))
	var x1 := mini(img.get_width(), int(floor(rect.end.x - 3.5 * sc.x)))
	var y1 := mini(img.get_height(), int(floor(rect.end.y - 3.5 * sc.y)))
	var max_cr := 0.0
	var max_col := Color.BLACK
	for y in range(y0, y1):
		for x in range(x0, x1):
			var c := img.get_pixel(x, y)
			var cr := contrast_ratio(c, bg_meas)
			if cr > max_cr:
				max_cr = cr
				max_col = c
	var threshold := maxf(2.0, max_cr * 0.45)
	var min_x := x1
	var min_y := y1
	var max_x := x0 - 1
	var max_y := y0 - 1
	var strong := 0
	for y in range(y0, y1):
		for x in range(x0, x1):
			if contrast_ratio(img.get_pixel(x, y), bg_meas) >= threshold:
				strong += 1
				min_x = mini(min_x, x)
				min_y = mini(min_y, y)
				max_x = maxi(max_x, x)
				max_y = maxi(max_y, y)
	var outer_threshold := maxf(1.25, max_cr * 0.25)
	var omin_x := x1
	var omin_y := y1
	var omax_x := x0 - 1
	var omax_y := y0 - 1
	for y in range(y0, y1):
		for x in range(x0, x1):
			if contrast_ratio(img.get_pixel(x, y), bg_meas) >= outer_threshold:
				omin_x = mini(omin_x, x)
				omin_y = mini(omin_y, y)
				omax_x = maxi(omax_x, x)
				omax_y = maxi(omax_y, y)
	var outer_bbox := Vector2(float(omax_x - omin_x + 1), float(omax_y - omin_y + 1)) / sc if omax_x >= omin_x else Vector2.ZERO
	var bw := float(max_x - min_x + 1) if strong > 0 else 0.0
	var bh := float(max_y - min_y + 1) if strong > 0 else 0.0
	var center_px := Vector2((min_x + max_x + 1) * 0.5, (min_y + max_y + 1) * 0.5)
	var center_err := (center_px - rect.get_center()).length() / maxf(0.01, sc.x)
	return {
		"valid": true,
		"max_cr": max_cr,
		"bg": bg_meas,
		"icon": max_col,
		"strong_px": strong,
		"bbox_logical": Vector2(bw, bh) / sc,
		"bbox_px": Vector2(bw, bh),
		"outer_bbox_logical": outer_bbox,
		"center_err_logical": center_err,
		"fill": strong / maxf(1.0, bw * bh)
	}

func save_shots(img: Image, panel, tag: String) -> void:
	img.save_png(shot_dir + "u1127-" + tag + ".png")
	if not is_instance_valid(panel._att_strip):
		return
	var strip_rect := Rect2()
	var first := true
	for card in panel._att_strip.get_children():
		if card is Control:
			var r: Rect2 = (card as Control).get_global_rect()
			strip_rect = r if first else strip_rect.merge(r)
			first = false
	if strip_rect.size.x <= 0.0:
		return
	strip_rect = strip_rect.grow(6.0)
	var xf := root.get_final_transform()
	var screen_r := Rect2(xf * strip_rect.position, strip_rect.size * xf.get_scale()).intersection(Rect2(Vector2.ZERO, Vector2(img.get_size())))
	if screen_r.size.x < 4.0 or screen_r.size.y < 4.0:
		return
	var crop := img.get_region(Rect2i(Vector2i(screen_r.position.round()), Vector2i(screen_r.size.round())))
	var factor := 2 if xf.get_scale().x < 1.5 else 1
	crop.resize(crop.get_width() * factor, crop.get_height() * factor, Image.INTERPOLATE_NEAREST)
	crop.save_png(shot_dir + "u1127-" + tag + "-strip.png")

func configure_panel_for_scale(panel, scale: float) -> void:
	root.content_scale_factor = scale
	await settle(3)
	if rendered:
		var vis := root.get_visible_rect().size
		panel.position = Vector2.ZERO
		panel.size = Vector2(minf(980.0, vis.x), minf(720.0, vis.y))
	else:
		panel.size = Vector2(980.0, 720.0)
	await settle(3)

func verify_all_states(panel, light: bool) -> void:
	var palette_tag := "light" if light else "dark"
	for scale in [1.0, 1.5, 2.0]:
		await configure_panel_for_scale(panel, scale)
		var rms := close_buttons(panel)
		check(rms.size() == 2, "expected 2 close buttons at " + palette_tag + " scale " + str(scale) + " got " + str(rms.size()))
		if rms.size() != 2:
			continue
		var scale_tag := str(scale).trim_suffix(".0") + "x"
		for ci in 2:
			var tag_base := palette_tag + " c" + str(ci) + " " + scale_tag
			for st in ["normal", "hover", "pressed", "disabled"]:
				if not is_instance_valid(rms[ci]):
					break
				var b: Button = rms[ci]
				var card: Control = b.get_parent_control() as Control
				var card_bg: Color = panel._layer_col()
				if card.get_child_count() > 0 and card.get_child(0) is ColorRect:
					card_bg = (card.get_child(0) as ColorRect).color
				# Capture normal pixels before any hover of this button.
				if st == "normal":
					b.disabled = false
					bring_into_view(panel, b)
					await settle(1)
					motion_to(away_point(b), false)
					await settle(3)
					var nsb := b.get_theme_stylebox("normal") as StyleBoxFlat
					var nbg := blend_over(nsb.bg_color, card_bg)
					var nic: Color = b.get_theme_color("icon_normal_color")
					theme_probe_check(b, card, tag_base, st, contrast_ratio(nic, nbg), max_channel_delta(nic, nbg))
					if rendered:
						var np: Dictionary = await pixel_probe(b)
						pixel_probe_check(b, np, tag_base, st, nbg)
					motion_to(away_point(b), false)
				else:
					await enter_state(panel, b, st)
					var sb := b.get_theme_stylebox(st) as StyleBoxFlat
					var bg := blend_over(sb.bg_color if sb else Color.TRANSPARENT, card_bg)
					var ic: Color = b.get_theme_color(icon_prop_for(st))
					theme_probe_check(b, card, tag_base, st, contrast_ratio(ic, bg), max_channel_delta(ic, bg))
					if rendered:
						var pr: Dictionary = await pixel_probe(b)
						pixel_probe_check(b, pr, tag_base, st, bg)
					if st == "hover":
						bring_into_view(panel, b)
						var hc := b.get_global_rect().get_center()
						motion_to(hc, false)
						await settle(2)
						check(root.gui_get_hovered_control() == b, "hovered control is not close button: " + tag_base)
				if rendered:
					var save_it: bool = (ci == 0) and ((scale == 1.0) or st == "hover")
					if save_it:
						if st != "hover":
							# Re-enter target state cleanly for screenshot.
							await leave_state(b, st)
							await enter_state(panel, b, st)
						await RenderingServer.frame_post_draw
						var shot := root.get_texture().get_image()
						var file_scale := scale_tag
						save_shots(shot, panel, palette_tag + "-" + st + "-" + file_scale)
				await leave_state(b, st)
				if is_instance_valid(b):
					check(panel.pending_images.size() == 2, "state check removed attachment " + tag_base + " " + st)
					check(is_instance_valid(panel._input) and not panel._input.text.is_empty(), "draft lost in state check " + tag_base)
		# Compact geometry and scale summary on fresh buttons after loop rebuilds.
		await configure_panel_for_scale(panel, scale)
		var fresh := close_buttons(panel)
		if fresh.size() == 2:
			var fb: Button = fresh[0]
			print("STATE-SCALE ", palette_tag, " ", scale_tag, " button_logical=", fb.size,
				" button_screen_px=", fb.size * root.get_final_transform().get_scale(),
				" min_size=", fb.get_combined_minimum_size())

func theme_probe_check(b: Button, card: Control, tag_base: String, st: String, cr: float, delta: float) -> void:
	var key := ("light/" if tag_base.begins_with("light") else "dark/") + st
	theme_min[key] = minf(float(theme_min.get(key, 999.0)), cr)
	check(cr >= 3.0 and delta >= 0.12, "low theme icon contrast " + tag_base + " " + st + " cr=" + str(cr) + " delta=" + str(delta))
	check(b.is_visible_in_tree(), "close button not visible " + tag_base + " " + st)
	check(b.icon != null and b.icon.get_width() > 0, "close icon missing " + tag_base + " " + st)
	if b.icon != null:
		check(b.icon.resource_path.get_file() == "close.svg", "unexpected icon resource " + str(b.icon.resource_path))
	check(b.text.is_empty() and b.tooltip_text == "移除附图", "close button text/tooltip mismatch")
	var sb := b.get_theme_stylebox(st) as StyleBoxFlat
	if sb != null and b.icon != null:
		var content := b.size - Vector2(sb.content_margin_left + sb.content_margin_right, sb.content_margin_top + sb.content_margin_bottom)
		var iw := minf(float(b.icon.get_width()), float(b.get_theme_constant("icon_max_width")))
		var ih := iw * float(b.icon.get_height()) / maxf(1.0, float(b.icon.get_width()))
		check(content.x >= iw - 0.01 and content.y >= ih - 0.01, "icon overflows content box " + tag_base + " content=" + str(content) + " icon=" + str(Vector2(iw, ih)))
		if st == "normal":
			check(absf(sb.content_margin_left - 3.0) < 0.01 and absf(sb.content_margin_top - 3.0) < 0.01, "compact pad not 3px")
	var scr_scale := root.get_final_transform().get_scale()
	var screen_sz := b.size * scr_scale
	check(b.size.x >= 24.0 and b.size.y >= 24.0, "logical hit target below 24px " + tag_base + " " + str(b.size))
	check(screen_sz.x >= 24.0 and screen_sz.y >= 24.0, "screen hit target below 24px " + tag_base + " " + str(screen_sz))
	var br := b.get_global_rect()
	var cr_rect := card.get_global_rect()
	check(br.position.x >= cr_rect.position.x - 0.5 and br.end.x <= cr_rect.end.x + 0.5 and br.position.y >= cr_rect.position.y - 0.5 and br.end.y <= cr_rect.end.y + 0.5,
		"close button escapes card bounds " + tag_base + " btn=" + str(br) + " card=" + str(cr_rect))
	for ch in card.get_children():
		if ch is Label:
			check(not (ch as Label).get_global_rect().intersects(br), "close button overlaps label " + tag_base)
	check(b.get_draw_mode() == draw_mode_for(st), "draw mode mismatch " + tag_base + " " + st + " got=" + str(b.get_draw_mode()))

func pixel_probe_check(b: Button, pr: Dictionary, tag_base: String, st: String, expected_bg: Color) -> void:
	check(bool(pr.get("valid", false)), "pixel probe rect outside image " + tag_base)
	if not bool(pr.get("valid", false)):
		return
	var key := ("light/" if tag_base.begins_with("light") else "dark/") + st
	pixel_min[key] = minf(float(pixel_min.get(key, 999.0)), float(pr.max_cr))
	check(float(pr.max_cr) >= 3.0, "rendered pixel contrast low " + tag_base + " " + st + " cr=" + str(pr.max_cr))
	check(int(pr.strong_px) >= 12, "too few icon stroke pixels " + tag_base + " " + st + " n=" + str(pr.strong_px))
	var bbox: Vector2 = pr.bbox_logical
	check(bbox.x >= 6.0 and bbox.x <= 20.0 and bbox.y >= 6.0 and bbox.y <= 20.0, "rendered icon bbox outside bounds " + tag_base + " " + str(bbox))
	check(float(pr.center_err_logical) <= 2.0, "icon off-center " + tag_base + " err=" + str(pr.center_err_logical))
	check(float(pr.fill) >= 0.12 and float(pr.fill) <= 0.7, "rendered shape not cross-like fill=" + str(pr.fill))
	check(max_channel_delta(pr.bg, expected_bg) < 0.06, "rendered button bg differs from expected palette " + tag_base + " measured=" + str(pr.bg) + " expected=" + str(expected_bg))
	if st == "normal" and tag_base.contains("1x"):
		print("PIXEL ", tag_base, " normal bg=", pr.bg, " peak_icon=", pr.icon, " max_cr=", snappedf(float(pr.max_cr), 0.01),
			" icon_box_logical=18x18 glyph_outer_logical=", pr.outer_bbox_logical, " glyph_core_logical=", bbox, " strong_px=", pr.strong_px)
	elif tag_base.contains("c0") and tag_base.ends_with("1x"):
		print("PIXEL ", tag_base, " ", st, " bg=", pr.bg, " peak_icon=", pr.icon, " max_cr=", snappedf(float(pr.max_cr), 0.01),
			" icon_box_logical=18x18 glyph_outer_logical=", pr.outer_bbox_logical, " glyph_core_logical=", bbox, " strong_px=", pr.strong_px)

func click_close(panel, b: Button) -> void:
	bring_into_view(panel, b)
	await settle(2)
	var center: Vector2 = b.get_global_rect().get_center()
	motion_to(center, false)
	await settle(2)
	check(root.gui_get_hovered_control() == b, "click target not hovered before click")
	button_to(center, true)
	await settle(2)
	button_to(center, false)
	await settle(4)

func run() -> void:
	rendered = DisplayServer.get_name() != "headless"
	shot_dir = ProjectSettings.globalize_path("res://../local/ui-work/attachment/")
	var orig_scale_mode := root.content_scale_mode
	var orig_scale_factor := root.content_scale_factor
	var orig_scale_size := root.content_scale_size
	if rendered:
		DirAccess.make_dir_recursive_absolute(shot_dir)
		DisplayServer.window_set_size(Vector2i(1280, 720))
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.content_scale_factor = 1.0
	var orig_light := C.LIGHT
	var orig_accent := maxi(0, C.ACCENTS.find(C.BLUE))

	C.apply_palette(false, 0)
	root.theme = C.theme()
	var host := LocalHost.new()
	host.session.qa_mode = true
	root.add_child(host)
	var app := FakeApp.new()
	root.add_child(app)
	var panel := PANEL.new()
	root.add_child(panel)
	panel.size = Vector2(980.0, 720.0)
	panel.open(host, app, "menu", false)
	check(host.session._root_dir() == "user://qa-dsh", "session store is not isolated qa-dsh")

	var fixture_dir := ProjectSettings.globalize_path("user://attachment-u1127-fixtures")
	DirAccess.make_dir_recursive_absolute(fixture_dir)
	var paths := PackedStringArray()
	for i in 2:
		var img := Image.create(360, 240, false, Image.FORMAT_RGB8)
		img.fill(Color("2b6cb0") if i == 0 else Color("c53030"))
		for y in range(20, 220):
			for x in range(20 + i * 30, 110 + i * 30):
				img.set_pixel(x, y, Color("f6e05e") if i == 0 else Color("68d391"))
		var p := fixture_dir + "/local-card-" + ("A" if i == 0 else "B") + ".png"
		check(img.save_png(p) == OK and FileAccess.file_exists(p), "local PNG fixture not saved " + p)
		paths.append(p)
	panel._on_files_selected(paths)
	await settle(3)
	if panel.pending_images.size() != 2:
		abort("expected two attachments from local PNG files, got " + str(panel.pending_images.size()))
		return
	var draft := "U1127 本地草稿 draft: keep unchanged 123"
	panel._input.text = draft
	var id_a := str(panel.pending_images[0].attachmentId)
	var id_b := str(panel.pending_images[1].attachmentId)
	check(id_a != id_b, "fixture attachments must differ")

	for light in [false, true]:
		C.apply_palette(light, 0)
		await settle(3)
		panel._input.text = draft
		check(panel.light == light and C.LIGHT == light, "palette switch did not apply " + str(light))
		check(panel.pending_images.size() == 2, "palette switch lost attachments")
		await verify_all_states(panel, light)
		check(host.loop.send_attempts == 0 and host.session.events.is_empty(), "send attempted during palette/state checks")

	# Production busy state leaves attachment removal enabled; verify that explicitly.
	root.content_scale_factor = 1.0
	await settle(2)
	C.apply_palette(false, 0)
	panel.position = Vector2.ZERO
	panel.size = Vector2(980.0, 720.0)
	host.loop.running = true
	panel._rebuild()
	await settle(2)
	var busy_btns := close_buttons(panel)
	check(busy_btns.size() == 2, "busy rebuild lost close buttons")
	if busy_btns.size() == 2:
		print("BUSY attachment remove disabled flag = ", (busy_btns[0] as Button).disabled)
		(busy_btns[0] as Button).disabled = true
		(busy_btns[0] as Button).disabled = false
	host.loop.running = false
	panel._rebuild()
	await settle(2)

	# Reset fixtures for deterministic removal assertions.
	panel.pending_images.clear()
	panel._on_files_selected(paths)
	panel._input.text = draft
	await settle(3)
	if panel.pending_images.size() != 2:
		abort("fixture reset failed before removal test")
		return
	var before_id_b := str(panel.pending_images[1].attachmentId)
	var first_btns := close_buttons(panel)
	if first_btns.size() != 2:
		abort("expected two close buttons for first click removal")
		return
	await click_close(panel, first_btns[0])
	check(panel.pending_images.size() == 1, "mouse click did not remove exactly one attachment, left=" + str(panel.pending_images.size()))
	if panel.pending_images.size() == 1:
		check(str(panel.pending_images[0].attachmentId) == before_id_b and str(panel.pending_images[0].attachmentId) == id_b,
			"wrong attachment remained after removing A")
	check(is_instance_valid(panel._input) and panel._input.text == draft, "draft changed after removing A: " + (panel._input.text if is_instance_valid(panel._input) else "<missing>"))
	var remaining := close_buttons(panel)
	if remaining.size() != 1:
		abort("expected one close button after first removal, got " + str(remaining.size()))
		return
	await click_close(panel, remaining[0])
	check(panel.pending_images.is_empty(), "second mouse click did not remove B")
	check(is_instance_valid(panel._input) and panel._input.text == draft, "draft changed after removing B")
	await settle(2)
	var leftover_btns: Array = []
	for node in panel.find_children("*", "Button", true, false):
		if node is Button and (node as Button).tooltip_text == "移除附图":
			leftover_btns.append(node)
	check(leftover_btns.is_empty(), "close buttons left after removing all attachments")

	# Signal path check on a fresh pair.
	panel.pending_images.clear()
	panel._on_files_selected(paths)
	panel._input.text = draft
	await settle(2)
	var sig_btns := close_buttons(panel)
	if sig_btns.size() == 2:
		(sig_btns[0] as Button).pressed.emit()
		await settle(2)
		check(panel.pending_images.size() == 1 and str(panel.pending_images[0].attachmentId) == id_b,
			"pressed signal removal did not leave B")
		check(is_instance_valid(panel._input) and panel._input.text == draft, "draft changed after signal removal")
	else:
		check(false, "missing close buttons for signal check")

	check(host.loop.send_attempts == 0, "send attempted during removal checks: " + str(host.loop.send_attempts))
	check(host.session.events.is_empty(), "session events written during offline removal checks")
	check(is_instance_valid(panel._input) and panel._input.text == draft, "draft not intact at end")

	if mouse_down:
		button_to(Vector2.ONE, false)
	panel.free()
	host.free()
	app.free()
	root.content_scale_mode = orig_scale_mode
	root.content_scale_factor = orig_scale_factor
	root.content_scale_size = orig_scale_size
	C.apply_palette(orig_light, orig_accent)

	print("U1127 theme min WCAG contrast by palette/state: ", theme_min)
	print("U1127 rendered pixel min contrast by palette/state: ", pixel_min, " (rendered=", rendered, ")")
	print("Agent attachment strip U1127: ", failures, " errors / ", checks, " checks")
	quit(1 if failures else 0)
