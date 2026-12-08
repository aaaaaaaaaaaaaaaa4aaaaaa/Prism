## Skins & Visuals: tabbed customizer (Background / Cursor / Notes & Grid / HUD)
## with image import into user://skins/<kind>/ and a live autoplay preview
## whose side panels mirror the HUD toggles.
extends Control

const UI = preload("res://scripts/ui_theme.gd")
const P = preload("res://scripts/palette.gd")
const StageScript = preload("res://scripts/stage.gd")
const Skins = preload("res://scripts/skins.gd")

const TABS := ["Background", "Cursor", "Notes & Grid", "HUD"]
const LAYERS := [
	["visuals/tunnel", "Tunnel BG", "Octagonal prism tunnel depth"],
	["visuals/chevron", "Chevron BG", "Scrolling chevron pattern"],
	["visuals/rays", "Rays", "Rotating light rays that pulse on the beat"],
	["visuals/nebula", "Nebula", "Procedural space clouds and stars"],
	["visuals/stars", "Starfield Warp", "Stars rushing past at hyperspeed"],
	["visuals/aurora", "Aurora", "Soft flowing light bands that pulse on the beat"],
	["visuals/hexgrid", "Hex Grid", "A faint drifting honeycomb"],
	["visuals/image", "Image Layer", "Your own picture behind the tunnel"],
	["visuals/cover_backdrop", "Song Cover", "The song's artwork as a dimmed backdrop in gameplay"],
]
const HUD_ITEMS := [
	["hud/combo", "Combo counter"], ["hud/accuracy", "Accuracy %"], ["hud/grade", "Grade badge"],
	["hud/score", "Score"], ["hud/counters", "Misses / notes counters"], ["hud/progress", "Progress & health bars"],
	["display/hit_error_bar", "Millisecond hit-error bar"], ["display/fov_kick", "Camera FOV pulse"],
]

var shell: Node
var _tab := 0
var _tab_chips: Array[Button] = []
var _content: VBoxContainer
var _stage: StageScript
var _ring_box: Control
var _ring_mat: ShaderMaterial
var _combo_l: Label
var _grade_l: Label
var _acc_l: Label
var _score_l: Label
var _miss_l: Label
var _notes_l: Label
var _stat_titles := {}
var _file_dialog: FileDialog
var _import_kind := ""


func _ready() -> void:
	Skins.ensure_dirs()
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	add_child(margin)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 10)
	margin.add_child(outer)
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 18)
	outer.add_child(row)
	row.add_child(_build_left())
	row.add_child(_build_preview())
	outer.add_child(_build_helper())
	Settings.setting_changed.connect(_on_setting)
	_show_tab(0)
	_refresh_preview_hud()


# ------------------------------------------------------------------ left column

func _build_left() -> Control:
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(430, 0)
	v.add_theme_constant_override("separation", 10)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 6)
	v.add_child(tabs)
	var group := ButtonGroup.new()
	for i in TABS.size():
		var c := UI.chip(TABS[i], i == 0, P.CYAN, 15)
		c.button_group = group
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var idx := i
		c.pressed.connect(func() -> void: _show_tab(idx))
		tabs.add_child(c)
		_tab_chips.append(c)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 10)
	scroll.add_child(_content)
	return v


func _show_tab(i: int) -> void:
	_tab = i
	if i < _tab_chips.size() and not _tab_chips[i].button_pressed:
		_tab_chips[i].button_pressed = true
	for c in _content.get_children():
		c.queue_free()
	match i:
		0:
			_build_background_tab()
		1:
			_build_cursor_tab()
		2:
			_build_notes_tab()
		3:
			_build_hud_tab()


func _build_background_tab() -> void:
	_content.add_child(UI.section_title("Background layers  ·  stackable"))
	for l in LAYERS:
		_content.add_child(_layer_card(l[0], l[1], l[2]))
	_content.add_child(_library("backgrounds", "visuals/image_path", "visuals/image"))
	_content.add_child(UI.section_title("Tint (image layer)"))
	for t in [["R", "visuals/tint_r", P.CRIMSON], ["G", "visuals/tint_g", Color("2ee59d")],
			["B", "visuals/tint_b", Color("3d7bff")], ["Opacity", "visuals/tint_a", P.ICE]]:
		_content.add_child(_slider_row(t[0], t[1], 0.0, 1.0, 0.01, t[2]))
	_content.add_child(UI.section_title("Brightness"))
	_content.add_child(_slider_row("Dim", "visuals/dim", 0.0, 0.95, 0.01))
	_content.add_child(_slider_row("Glow", "display/glow", 0.0, 2.0, 0.05))


func _build_cursor_tab() -> void:
	_content.add_child(UI.section_title("Cursor style"))
	_content.add_child(_choice_flow("skin/cursor_style", Settings.CURSOR_STYLES))
	_content.add_child(_library("cursors", "skin/cursor_image", "", "skin/cursor_style", Settings.CURSOR_CUSTOM))
	_content.add_child(UI.section_title("Cursor color"))
	_content.add_child(_swatches("skin/cursor_color"))
	_content.add_child(_slider_row("Size", "skin/cursor_scale", 0.5, 2.0, 0.05))
	_content.add_child(UI.section_title("Trail"))
	_content.add_child(_toggle("display/cursor_trail", "Cursor trail"))
	_content.add_child(_slider_row("Length", "skin/trail_length", 0.04, 0.4, 0.01))
	_content.add_child(_swatches("skin/trail_color"))


func _build_notes_tab() -> void:
	_content.add_child(UI.section_title("Note style"))
	_content.add_child(_choice_flow("skin/note_style", Settings.NOTE_STYLES))
	_content.add_child(_library("notes", "skin/note_image", "", "skin/note_style", Settings.NOTE_CUSTOM))
	_content.add_child(UI.section_title("Note color"))
	_content.add_child(_swatches("skin/note_color"))
	_content.add_child(UI.section_title("Hit effect"))
	_content.add_child(_choice_flow("skin/hit_effect", Settings.HIT_EFFECTS))
	_content.add_child(UI.section_title("Grid  ·  minimal by default"))
	_content.add_child(_choice_flow("skin/grid_style", Settings.GRID_STYLES))
	_content.add_child(_swatches("skin/grid_color"))


func _build_hud_tab() -> void:
	_content.add_child(UI.section_title("Gameplay HUD"))
	for h in HUD_ITEMS:
		_content.add_child(_toggle(h[0], h[1]))
	_content.add_child(_slider_row("FOV pulse", "display/fov_kick_strength", 0.0, 2.0, 0.05))


# ------------------------------------------------------------------ widgets

func _layer_card(key: String, title: String, desc: String) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 68)
	b.button_pressed = bool(Settings.get_value(key))
	_style_card(b, b.button_pressed)
	b.toggled.connect(func(on: bool) -> void:
		Settings.set_value(key, on)
		_style_card(b, on))
	var inner := VBoxContainer.new()
	inner.set_anchors_preset(Control.PRESET_FULL_RECT)
	inner.offset_left = 18
	inner.offset_top = 10
	inner.add_theme_constant_override("separation", 0)
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(inner)
	inner.add_child(UI.label(title, 19, P.ICE))
	inner.add_child(UI.label(desc, 13, P.STEEL))
	return b


func _style_card(b: Button, on: bool) -> void:
	var sb := UI.accent_box(P.CYAN, 0.12, 14, 0.9) if on else UI.glass_box(14, 0.7, 0.2)
	for st in ["normal", "hover", "pressed", "hover_pressed"]:
		b.add_theme_stylebox_override(st, sb)


func _toggle(key: String, text: String) -> CheckButton:
	var cb := CheckButton.new()
	cb.text = text
	cb.button_pressed = bool(Settings.get_value(key))
	cb.focus_mode = Control.FOCUS_NONE
	cb.toggled.connect(func(on: bool) -> void: Settings.set_value(key, on))
	return cb


func _choice_flow(key: String, options: Array) -> HFlowContainer:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 6)
	flow.add_theme_constant_override("v_separation", 6)
	var group := ButtonGroup.new()
	for i in options.size():
		var c := UI.chip(options[i], int(Settings.get_value(key)) == i, P.CYAN, 15)
		c.button_group = group
		var idx := i
		c.pressed.connect(func() -> void: Settings.set_value(key, idx))
		flow.add_child(c)
	return flow


func _swatches(key: String) -> HFlowContainer:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 8)
	var current := String(Settings.get_value(key)).to_lower()
	for hex in Settings.SWATCHES:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(42, 42)
		var c := Color(hex)
		var on := current == String(hex).to_lower()
		var sb := UI.accent_box(c, 0.9, 21, 1.0)
		sb.border_color = P.ICE if on else Color(c, 0.6)
		sb.set_border_width_all(3 if on else 1)
		for st in ["normal", "hover", "pressed"]:
			b.add_theme_stylebox_override(st, sb)
		var hx: String = hex
		b.pressed.connect(func() -> void:
			Settings.set_value(key, hx)
			_show_tab(_tab))
		flow.add_child(b)
	return flow


func _slider_row(text: String, key: String, mn: float, mx: float, step: float, col: Color = P.CYAN) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	var l := UI.label(text, 15, P.STEEL)
	l.custom_minimum_size = Vector2(80, 0)
	h.add_child(l)
	var s := HSlider.new()
	s.min_value = mn
	s.max_value = mx
	s.step = step
	s.value = float(Settings.get_value(key))
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.custom_minimum_size = Vector2(0, 34)
	s.focus_mode = Control.FOCUS_NONE
	var fill := UI.flat_box(col, 4)
	fill.content_margin_top = 4
	fill.content_margin_bottom = 4
	s.add_theme_stylebox_override("grabber_area", fill)
	s.add_theme_stylebox_override("grabber_area_highlight", fill)
	var fmt := func(val: float) -> String: return ("%d%%" % roundi(val * 100.0)) if mx <= 1.0 else ("%.2fx" % val)
	if key == "skin/trail_length":
		fmt = func(val: float) -> String: return "%d ms" % roundi(val * 1000.0)
	var vl := UI.label(fmt.call(s.value), 14, P.ICE)
	vl.custom_minimum_size = Vector2(58, 0)
	vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	s.value_changed.connect(func(val: float) -> void:
		Settings.set_value(key, val)
		vl.text = fmt.call(val))
	h.add_child(s)
	h.add_child(vl)
	return h


## Image library of user://skins/<kind>/ with Import + Remove.
## Picking an image sets `path_key`; optionally turns on `enable_key` or sets `style_key` = custom_style.
func _library(kind: String, path_key: String, enable_key: String, style_key: String = "", custom_style: int = -1) -> Control:
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", UI.glass_box(14, 0.55, 0.15))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	pc.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	head.add_child(UI.label("Custom %s" % kind.trim_suffix("s"), 16, P.ICE))
	head.add_child(UI.spacer())
	var imp := UI.icon_button("image", "Import Image", 15, P.ICE, 44)
	imp.pressed.connect(func() -> void: _import(kind))
	head.add_child(imp)
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 8)
	flow.add_theme_constant_override("v_separation", 8)
	v.add_child(flow)
	var current := String(Settings.get_value(path_key))
	var files := Skins.list(kind)
	if files.is_empty():
		var hint := UI.label("No images yet. Import a PNG or JPG; it is copied to user://skins/%s/." % kind, 13, P.STEEL)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(hint)
	for path in files:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(72, 72)
		b.tooltip_text = path.get_file()
		var on: bool = path == current
		var sb := UI.accent_box(P.CYAN if on else P.STEEL, 0.15 if on else 0.05, 12, 1.0 if on else 0.3)
		sb.content_margin_left = 6
		sb.content_margin_right = 6
		sb.content_margin_top = 6
		sb.content_margin_bottom = 6
		for st in ["normal", "hover", "pressed"]:
			b.add_theme_stylebox_override(st, sb)
		var tex := Skins.texture(path)
		if tex:
			var thumb := UI.texture_cover(tex, Vector2(60, 60), 8)
			thumb.set_anchors_preset(Control.PRESET_FULL_RECT)
			thumb.offset_left = 6
			thumb.offset_top = 6
			thumb.offset_right = -6
			thumb.offset_bottom = -6
			b.add_child(thumb)
		var p: String = path
		b.pressed.connect(func() -> void:
			Settings.set_value(path_key, p)
			if enable_key != "":
				Settings.set_value(enable_key, true)
			if style_key != "":
				Settings.set_value(style_key, custom_style)
			_show_tab(_tab))
		flow.add_child(b)
	if current != "" and current in files:
		var rm := UI.icon_button("trash", "Remove selected", 14, P.CRIMSON, 40)
		rm.pressed.connect(func() -> void:
			Skins.remove(current)
			Settings.set_value(path_key, "")
			if style_key != "" and int(Settings.get_value(style_key)) == custom_style:
				Settings.set_value(style_key, 0)
			_show_tab(_tab))
		v.add_child(rm)
	return pc


func _import(kind: String) -> void:
	_import_kind = kind
	if OS.get_name() == "Android":
		OS.request_permissions()
	if _file_dialog == null:
		_file_dialog = FileDialog.new()
		_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_file_dialog.use_native_dialog = true
		_file_dialog.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp ; Images"])
		_file_dialog.file_selected.connect(_on_image_chosen)
		add_child(_file_dialog)
	_file_dialog.title = "Import %s image" % kind.trim_suffix("s")
	_file_dialog.popup_centered_ratio(0.8)


func _on_image_chosen(path: String) -> void:
	var dest := Skins.import_image(path, _import_kind)
	if dest == "":
		UI.toast(self, "Could not read that image", P.CRIMSON)
		return
	match _import_kind:
		"backgrounds":
			Settings.set_value("visuals/image_path", dest)
			Settings.set_value("visuals/image", true)
		"cursors":
			Settings.set_value("skin/cursor_image", dest)
			Settings.set_value("skin/cursor_style", Settings.CURSOR_CUSTOM)
		"notes":
			Settings.set_value("skin/note_image", dest)
			Settings.set_value("skin/note_style", Settings.NOTE_CUSTOM)
	_show_tab(_tab)
	UI.toast(self, "Imported %s" % dest.get_file())


# ------------------------------------------------------------------ preview

func _build_preview() -> Control:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	var title := UI.label("Live Preview  ·  autoplay", 15, P.ICE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var h := HBoxContainer.new()
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	h.add_theme_constant_override("separation", 10)
	v.add_child(h)

	var left := _side_panel()
	h.add_child(left)
	_ring_box = Control.new()
	_ring_box.custom_minimum_size = Vector2(84, 84)
	_ring_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var ring := ColorRect.new()
	ring.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ring_mat = ShaderMaterial.new()
	_ring_mat.shader = preload("res://shaders/ring.gdshader")
	ring.material = _ring_mat
	_ring_box.add_child(ring)
	_combo_l = UI.label("0x", 20, P.ICE)
	_combo_l.set_anchors_preset(Control.PRESET_FULL_RECT)
	_combo_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_combo_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_ring_box.add_child(_combo_l)
	left.get_child(0).add_child(_ring_box)
	_grade_l = _stat(left, "grade", "GRADE", "SS", 30)
	_acc_l = _stat(left, "accuracy", "ACCURACY", "100%", 18)

	var frame := PanelContainer.new()
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var fsb := UI.accent_box(P.MAGENTA, 0.0, 12, 0.6)
	for side in ["left", "right", "top", "bottom"]:
		fsb.set("content_margin_" + side, 2)
	frame.add_theme_stylebox_override("panel", fsb)
	h.add_child(frame)
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(svc)
	var sv := SubViewport.new()
	sv.own_world_3d = true
	sv.gui_disable_input = true
	svc.add_child(sv)
	_stage = StageScript.new()
	_stage.autopilot = true
	_stage.stats_changed.connect(_on_stats)
	sv.add_child(_stage)
	# Show the starter song's cover so the "Song Cover" layer can be previewed.
	if not SongLibrary.songs.is_empty():
		_stage.set_cover.call_deferred(SongLibrary.cover_texture(SongLibrary.selected()))

	var right := _side_panel()
	h.add_child(right)
	_score_l = _stat(right, "score", "SCORE", "0", 20)
	_miss_l = _stat(right, "counters", "MISSES", "0", 20)
	_notes_l = _stat(right, "counters", "NOTES", "0/0", 20)
	return panel


func _side_panel() -> PanelContainer:
	var pc := PanelContainer.new()
	pc.custom_minimum_size = Vector2(118, 0)
	pc.add_theme_stylebox_override("panel", UI.accent_box(P.MAGENTA, 0.1, 14, 0.3))
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 12)
	pc.add_child(v)
	return pc


func _stat(panel: PanelContainer, hud_key: String, title: String, value: String, size: int) -> Label:
	var v: VBoxContainer = panel.get_child(0)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	v.add_child(box)
	var t := UI.label(title, 12, P.STEEL)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	var l := UI.label(value, size, P.ICE)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(l)
	if not _stat_titles.has(hud_key):
		_stat_titles[hud_key] = []
	_stat_titles[hud_key].append(box)
	return l


func _refresh_preview_hud() -> void:
	_ring_box.visible = bool(Settings.get_value("hud/combo"))
	for k in _stat_titles:
		for box in _stat_titles[k]:
			(box as Control).visible = bool(Settings.get_value("hud/" + k))


func _build_helper() -> Control:
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", UI.glass_box(14, 0.9, 0.25))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	pc.add_child(h)
	var ic := UI.icon("prism_brand", 40, P.MAGENTA)
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(ic)
	var t := UI.label("Pick presets or import your own cursor, note and background images. Everything stacks, saves instantly and shows in the preview.", 15, P.ICE)
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(t)
	var reset := UI.button("Reset", 17)
	reset.custom_minimum_size.x = 110
	reset.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	reset.pressed.connect(func() -> void: UI.confirm(self, "Reset skins?", "Background layers, cursor, notes, grid and HUD go back to the defaults. Imported images stay in your library.", "Reset", _reset))
	h.add_child(reset)
	var done := UI.button("Done", 17, P.CYAN)
	done.custom_minimum_size.x = 110
	done.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	done.pressed.connect(func() -> void: shell.go("home"))
	h.add_child(done)
	return pc


func _reset() -> void:
	for k in Settings.DEFAULTS:
		var ks := String(k)
		if ks.begins_with("visuals/") or ks.begins_with("skin/") or ks.begins_with("hud/") \
				or ks in ["display/glow", "display/cursor_trail", "display/hit_error_bar", "display/fov_kick", "display/fov_kick_strength"]:
			Settings.set_value(ks, Settings.DEFAULTS[k])
	_show_tab(_tab)


func _on_setting(key: String, _v: Variant) -> void:
	if key.begins_with("hud/"):
		_refresh_preview_hud()


func _on_stats(s: Dictionary) -> void:
	_combo_l.text = "%dx" % int(s["combo"])
	_ring_mat.set_shader_parameter("value", clampf(float(s["combo"]) / 50.0, 0.0, 1.0))
	_grade_l.text = s["grade"]
	_grade_l.add_theme_color_override("font_color", UI.grade_color(s["grade"]))
	_acc_l.text = "%.1f%%" % (float(s["accuracy"]) * 100.0)
	_score_l.text = str(int(s["score"]))
	_miss_l.text = str(int(s["misses"]))
	_notes_l.text = "%d/%d" % [int(s["hits"]), int(s["notes"])]
