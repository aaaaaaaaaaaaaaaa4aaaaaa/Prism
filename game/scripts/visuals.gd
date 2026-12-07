## Visual customizer: toggleable background layer cards (Tunnel, Chevron, Rays,
## Nebula, Image + RGB/opacity tint) on the left, a live autoplay mini gameplay
## preview with combo ring / grade / accuracy / score panels on the right.
extends Control

const UI = preload("res://scripts/ui_theme.gd")
const P = preload("res://scripts/palette.gd")
const StageScript = preload("res://scripts/stage.gd")

const LAYERS := [
	["visuals/tunnel", "Tunnel BG", "Octagonal prism tunnel depth"],
	["visuals/chevron", "Chevron BG", "Scrolling chevron pattern"],
	["visuals/rays", "Rays", "Rotating light rays that pulse on the beat"],
	["visuals/nebula", "Nebula", "Procedural space clouds and stars"],
	["visuals/image", "Image Layer", "Your own picture behind the tunnel"],
]
const BG_DIR := "user://backgrounds"

var shell: Node
var _stage: StageScript
var _cards := {}
var _image_box: VBoxContainer
var _image_list: HFlowContainer
var _ring_mat: ShaderMaterial
var _combo_l: Label
var _grade_l: Label
var _acc_l: Label
var _score_l: Label
var _miss_l: Label
var _notes_l: Label
var _file_dialog: FileDialog


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(BG_DIR)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	add_child(margin)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 12)
	margin.add_child(outer)
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 18)
	outer.add_child(row)
	row.add_child(_build_cards())
	row.add_child(_build_preview())
	outer.add_child(_build_helper())
	Settings.setting_changed.connect(_on_setting)
	_refresh_cards()


func _build_cards() -> Control:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(380, 0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 10)
	scroll.add_child(v)
	v.add_child(UI.section_title("Background layers  ·  stackable"))
	for l in LAYERS:
		var key: String = l[0]
		var b := Button.new()
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 74)
		b.button_pressed = bool(Settings.get_value(key))
		b.toggled.connect(func(on: bool) -> void: Settings.set_value(key, on))
		var inner := VBoxContainer.new()
		inner.set_anchors_preset(Control.PRESET_FULL_RECT)
		inner.offset_left = 18
		inner.offset_top = 12
		inner.add_theme_constant_override("separation", 0)
		inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(inner)
		inner.add_child(UI.label(l[1], 20, P.ICE))
		inner.add_child(UI.label(l[2], 14, P.STEEL))
		v.add_child(b)
		_cards[key] = b
		if key == "visuals/image":
			v.add_child(_build_image_box())
	v.add_child(UI.section_title("Look & feel"))
	v.add_child(_slider_row("Glow intensity", "display/glow", 0.0, 2.0, 0.05))
	var trail := CheckButton.new()
	trail.text = "Cursor trail"
	trail.button_pressed = bool(Settings.get_value("display/cursor_trail"))
	trail.focus_mode = Control.FOCUS_NONE
	trail.toggled.connect(func(on: bool) -> void: Settings.set_value("display/cursor_trail", on))
	v.add_child(trail)
	return scroll


func _build_image_box() -> Control:
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", UI.glass_box(14, 0.55, 0.15))
	_image_box = VBoxContainer.new()
	_image_box.add_theme_constant_override("separation", 6)
	pc.add_child(_image_box)
	var head := HBoxContainer.new()
	_image_box.add_child(head)
	head.add_child(UI.label("Layers", 16, P.ICE))
	head.add_child(UI.spacer())
	var imp := UI.icon_button("image", "Import Image", 16, P.ICE, 44)
	imp.pressed.connect(_import_image)
	head.add_child(imp)
	_image_list = HFlowContainer.new()
	_image_list.add_theme_constant_override("h_separation", 6)
	_image_list.add_theme_constant_override("v_separation", 6)
	_image_box.add_child(_image_list)
	_image_box.add_child(UI.label("Tint", 16, P.ICE))
	for t in [["R", "visuals/tint_r", P.CRIMSON], ["G", "visuals/tint_g", Color("2ee59d")],
			["B", "visuals/tint_b", Color("3d7bff")], ["Opacity", "visuals/tint_a", P.ICE]]:
		_image_box.add_child(_slider_row(t[0], t[1], 0.0, 1.0, 0.01, t[2]))
	_refresh_images()
	return pc


func _slider_row(text: String, key: String, mn: float, mx: float, step: float, col: Color = P.CYAN) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	var l := UI.label(text, 15, P.STEEL)
	l.custom_minimum_size = Vector2(70 if text.length() < 8 else 120, 0)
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
	var vl := UI.label(fmt.call(s.value), 14, P.ICE)
	vl.custom_minimum_size = Vector2(48, 0)
	vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	s.value_changed.connect(func(val: float) -> void:
		Settings.set_value(key, val)
		vl.text = fmt.call(val))
	h.add_child(s)
	h.add_child(vl)
	return h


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
	var ring_box := Control.new()
	ring_box.custom_minimum_size = Vector2(84, 84)
	ring_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var ring := ColorRect.new()
	ring.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ring_mat = ShaderMaterial.new()
	_ring_mat.shader = preload("res://shaders/ring.gdshader")
	ring.material = _ring_mat
	ring_box.add_child(ring)
	_combo_l = UI.label("0x", 20, P.ICE)
	_combo_l.set_anchors_preset(Control.PRESET_FULL_RECT)
	_combo_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_combo_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	ring_box.add_child(_combo_l)
	left.get_child(0).add_child(ring_box)
	_grade_l = _stat(left, "GRADE", "SS", 30)
	_acc_l = _stat(left, "ACCURACY", "100%", 18)

	var frame := PanelContainer.new()
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var fsb := UI.accent_box(P.MAGENTA, 0.0, 12, 0.6)
	fsb.content_margin_left = 2
	fsb.content_margin_right = 2
	fsb.content_margin_top = 2
	fsb.content_margin_bottom = 2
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

	var right := _side_panel()
	h.add_child(right)
	_score_l = _stat(right, "SCORE", "0", 20)
	_miss_l = _stat(right, "MISSES", "0", 20)
	_notes_l = _stat(right, "NOTES", "0/0", 20)
	return panel


func _side_panel() -> PanelContainer:
	var pc := PanelContainer.new()
	pc.custom_minimum_size = Vector2(120, 0)
	pc.add_theme_stylebox_override("panel", UI.accent_box(P.MAGENTA, 0.1, 14, 0.3))
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 14)
	pc.add_child(v)
	return pc


func _stat(panel: PanelContainer, title: String, value: String, size: int) -> Label:
	var v: VBoxContainer = panel.get_child(0)
	var t := UI.label(title, 12, P.STEEL)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var l := UI.label(value, size, P.ICE)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(l)
	return l


func _build_helper() -> Control:
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", UI.glass_box(14, 0.9, 0.25))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	pc.add_child(h)
	var ic := UI.icon("prism", 40, P.MAGENTA)
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(ic)
	var t := UI.label("Choose background effects. They stack, and you can change them later in Settings. Toggle the cards on the left and watch the preview on the right.", 16, P.ICE)
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(t)
	var reset := UI.button("Reset", 17)
	reset.custom_minimum_size.x = 110
	reset.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	reset.pressed.connect(_reset)
	h.add_child(reset)
	var done := UI.button("Done", 17, P.CYAN)
	done.custom_minimum_size.x = 110
	done.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	done.pressed.connect(func() -> void: shell.go("home"))
	h.add_child(done)
	return pc


func _reset() -> void:
	for k in Settings.DEFAULTS:
		if String(k).begins_with("visuals/") or k == "display/glow" or k == "display/cursor_trail":
			Settings.set_value(k, Settings.DEFAULTS[k])
	shell.go("visuals")


func _on_setting(key: String, _v: Variant) -> void:
	if key.begins_with("visuals/"):
		_refresh_cards()


func _refresh_cards() -> void:
	for key in _cards:
		var b: Button = _cards[key]
		var on := bool(Settings.get_value(key))
		b.set_pressed_no_signal(on)
		var sb := UI.accent_box(P.CYAN, 0.12, 14, 0.9) if on else UI.glass_box(14, 0.7, 0.2)
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", sb)
		b.add_theme_stylebox_override("pressed", sb)
		b.add_theme_stylebox_override("hover_pressed", sb)
	if _image_box:
		_image_box.get_parent().visible = bool(Settings.get_value("visuals/image"))


func _on_stats(s: Dictionary) -> void:
	_combo_l.text = "%dx" % int(s["combo"])
	_ring_mat.set_shader_parameter("value", clampf(float(s["combo"]) / 50.0, 0.0, 1.0))
	_grade_l.text = s["grade"]
	_grade_l.add_theme_color_override("font_color", UI.grade_color(s["grade"]))
	_acc_l.text = "%.1f%%" % (float(s["accuracy"]) * 100.0)
	_score_l.text = str(int(s["score"]))
	_miss_l.text = str(int(s["misses"]))
	_notes_l.text = "%d/%d" % [int(s["hits"]), int(s["notes"])]


# ------------------------------------------------------------------ image import

func _refresh_images() -> void:
	for c in _image_list.get_children():
		c.queue_free()
	var current := String(Settings.get_value("visuals/image_path"))
	var files := DirAccess.get_files_at(BG_DIR)
	if files.is_empty():
		_image_list.add_child(UI.label("No images yet. Import a PNG or JPG.", 14, P.STEEL))
	for f in files:
		var path := BG_DIR + "/" + f
		var c := UI.chip(f.get_basename().substr(0, 22), path == current, P.CYAN, 14)
		c.pressed.connect(func() -> void:
			Settings.set_value("visuals/image_path", path)
			Settings.set_value("visuals/image", true)
			_refresh_images())
		_image_list.add_child(c)


func _import_image() -> void:
	if OS.get_name() == "Android":
		OS.request_permissions()
	if _file_dialog == null:
		_file_dialog = FileDialog.new()
		_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_file_dialog.use_native_dialog = true
		_file_dialog.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp ; Images"])
		_file_dialog.title = "Import background image"
		_file_dialog.file_selected.connect(_on_image_chosen)
		add_child(_file_dialog)
	_file_dialog.popup_centered_ratio(0.8)


func _on_image_chosen(path: String) -> void:
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		UI.toast(self, "Could not read that image", P.CRIMSON)
		return
	if img.get_width() > 1920:
		img.resize(1920, int(1920.0 * img.get_height() / img.get_width()))
	var dest := "%s/%s.png" % [BG_DIR, path.get_file().get_basename().validate_filename()]
	img.save_png(dest)
	Settings.set_value("visuals/image_path", dest)
	Settings.set_value("visuals/image", true)
	_refresh_images()
	UI.toast(self, "Image layer added")
