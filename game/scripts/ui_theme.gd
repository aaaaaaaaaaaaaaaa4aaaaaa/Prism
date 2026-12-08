## Prism glassmorphic dark theme + small widget factories shared by every screen.
extends RefCounted

const P = preload("res://scripts/palette.gd")
const Icon = preload("res://scripts/icon.gd")
const Rank = preload("res://scripts/RankCalculator.gd")

const FONT_BODY := preload("res://fonts/Inter-Medium.ttf")
const FONT_DISPLAY := preload("res://fonts/InterDisplay-Bold.ttf")

const DIFF_STOPS := [
	[1.0, Color("2ee59d")], [3.0, Color("00f0ff")], [4.5, Color("ffe600")],
	[6.0, Color("ff2a85")], [7.5, Color("a54bff")], [9.0, Color("ff334b")],
]


static func glass_box(radius: int = 20, alpha: float = 0.8, border_alpha: float = 0.25) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(P.PANEL_SOLID, alpha)
	sb.border_color = Color(P.CYAN, border_alpha * 0.8)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.anti_aliasing = true
	sb.corner_detail = 10
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	return sb


static func accent_box(color: Color, fill_alpha: float, radius: int = 14, border: float = 0.9) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(color, fill_alpha)
	sb.border_color = Color(color, border)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.anti_aliasing = true
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	return sb


static func flat_box(color: Color, radius: int = 0, margin: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(radius)
	sb.anti_aliasing = true
	sb.content_margin_left = margin
	sb.content_margin_right = margin
	sb.content_margin_top = margin
	sb.content_margin_bottom = margin
	return sb


## Glass panel with a soft drop shadow for depth.
static func card_box(radius: int = 22, alpha: float = 0.82) -> StyleBoxFlat:
	var sb := glass_box(radius, alpha, 0.18)
	sb.shadow_color = Color(0, 0, 0, 0.38)
	sb.shadow_size = 16
	sb.shadow_offset = Vector2(0, 6)
	return sb


## Letter-spaced bold display font for big headings.
static func display_font(spacing: int = 0) -> FontVariation:
	var fv := FontVariation.new()
	fv.base_font = FONT_DISPLAY
	fv.spacing_glyph = spacing
	return fv


static func make_theme() -> Theme:
	var th := Theme.new()
	th.default_font = FONT_BODY
	th.default_font_size = 20
	th.set_color("font_color", "Label", P.ICE)

	var normal := glass_box(14, 0.8, 0.25)
	var hover := glass_box(14, 0.9, 0.6)
	var pressed := accent_box(P.CYAN, 0.22)
	for t in ["Button", "OptionButton", "MenuButton"]:
		th.set_stylebox("normal", t, normal)
		th.set_stylebox("hover", t, hover)
		th.set_stylebox("pressed", t, pressed)
		th.set_stylebox("hover_pressed", t, pressed)
		th.set_stylebox("focus", t, StyleBoxEmpty.new())
		th.set_stylebox("disabled", t, glass_box(14, 0.4, 0.1))
		th.set_color("font_color", t, P.ICE)
		th.set_color("font_hover_color", t, P.CYAN)
		th.set_color("font_pressed_color", t, P.CYAN)
		th.set_color("font_hover_pressed_color", t, P.CYAN)
		th.set_color("font_focus_color", t, P.ICE)
		th.set_color("font_disabled_color", t, P.STEEL)

	for t in ["CheckBox", "CheckButton"]:
		for st in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
			var e := StyleBoxEmpty.new()
			e.content_margin_top = 6
			e.content_margin_bottom = 6
			th.set_stylebox(st, t, e)
		th.set_color("font_color", t, P.ICE)
		th.set_color("font_hover_color", t, P.CYAN)
		th.set_color("font_pressed_color", t, P.ICE)
		th.set_color("font_hover_pressed_color", t, P.CYAN)
		th.set_color("font_focus_color", t, P.ICE)
	th.set_icon("checked", "CheckButton", switch_texture(true))
	th.set_icon("unchecked", "CheckButton", switch_texture(false))
	th.set_icon("checked_disabled", "CheckButton", switch_texture(true))
	th.set_icon("unchecked_disabled", "CheckButton", switch_texture(false))

	th.set_stylebox("panel", "PanelContainer", card_box())
	th.set_stylebox("panel", "Panel", card_box())
	th.set_stylebox("panel", "PopupMenu", glass_box(12, 0.97, 0.4))
	th.set_stylebox("hover", "PopupMenu", accent_box(P.CYAN, 0.2, 8))
	th.set_color("font_color", "PopupMenu", P.ICE)
	th.set_color("font_hover_color", "PopupMenu", P.CYAN)
	th.set_font_size("font_size", "PopupMenu", 20)

	var le := glass_box(12, 0.85, 0.3)
	le.content_margin_left = 14
	th.set_stylebox("normal", "LineEdit", le)
	th.set_stylebox("focus", "LineEdit", accent_box(P.CYAN, 0.08, 12))
	th.set_color("font_color", "LineEdit", P.ICE)
	th.set_color("font_placeholder_color", "LineEdit", Color(P.STEEL, 0.8))
	th.set_color("caret_color", "LineEdit", P.CYAN)

	var track := flat_box(Color(P.STEEL, 0.25), 4)
	track.content_margin_top = 4
	track.content_margin_bottom = 4
	var fill := flat_box(P.CYAN, 4)
	fill.content_margin_top = 4
	fill.content_margin_bottom = 4
	th.set_stylebox("slider", "HSlider", track)
	th.set_stylebox("grabber_area", "HSlider", fill)
	th.set_stylebox("grabber_area_highlight", "HSlider", fill)
	th.set_icon("grabber", "HSlider", circle_texture(26, P.ICE, P.CYAN))
	th.set_icon("grabber_highlight", "HSlider", circle_texture(30, P.CYAN, P.ICE))
	th.set_icon("grabber_disabled", "HSlider", circle_texture(22, P.STEEL, P.STEEL))

	var sc := flat_box(Color(P.CYAN, 0.35), 3)
	sc.content_margin_left = 3
	sc.content_margin_right = 3
	for st in ["grabber", "grabber_highlight", "grabber_pressed"]:
		th.set_stylebox(st, "VScrollBar", sc)
	th.set_stylebox("scroll", "VScrollBar", StyleBoxEmpty.new())

	th.set_stylebox("background", "ProgressBar", flat_box(Color(P.STEEL, 0.2), 4))
	th.set_stylebox("fill", "ProgressBar", flat_box(P.CYAN, 4))
	return th


static func circle_texture(size: int, fill_color: Color, ring_color: Color) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c := (size - 1) * 0.5
	var r := size * 0.5 - 1.0
	for y in size:
		for x in size:
			var d := Vector2(x - c, y - c).length()
			var col := ring_color if d > r - 3.0 else fill_color
			img.set_pixel(x, y, Color(col, clampf(r - d + 0.5, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)


static func switch_texture(on: bool) -> ImageTexture:
	var w := 52
	var h := 28
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var track_col := Color(P.CYAN, 0.45) if on else Color(P.STEEL, 0.3)
	var knob_col := P.ICE if on else P.STEEL
	var kx := w - h * 0.5 if on else h * 0.5
	for y in h:
		for x in w:
			var px := clampf(x, h * 0.5, w - h * 0.5)
			var d := Vector2(x - px, y - h * 0.5 + 0.5).length()
			var a := clampf(h * 0.5 - d, 0.0, 1.0)
			var col := Color(track_col, track_col.a * a)
			var kd := Vector2(x - kx + 0.5, y - h * 0.5 + 0.5).length()
			if kd < h * 0.5 - 3.0:
				col = Color(knob_col, clampf(h * 0.5 - 3.0 - kd, 0.0, 1.0))
			img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)


# ------------------------------------------------------------------ factories

static func label(text: String, size: int, color: Color = P.ICE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if size >= 24:
		l.add_theme_font_override("font", FONT_DISPLAY)
	return l


static func button(text: String, size: int = 20, accent: Color = Color(0, 0, 0, 0)) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size.y = 48
	if accent.a > 0.0:
		style_accent(b, accent)
	return b


static func style_accent(b: Button, accent: Color) -> void:
	b.add_theme_stylebox_override("normal", accent_box(accent, 0.16))
	b.add_theme_stylebox_override("hover", accent_box(accent, 0.28))
	b.add_theme_stylebox_override("pressed", accent_box(accent, 0.4))
	b.add_theme_stylebox_override("hover_pressed", accent_box(accent, 0.4))
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(k, P.ICE)


static func icon(name: String, size: float = 24.0, color: Color = P.ICE) -> Control:
	var i = Icon.new()
	i.icon = name
	i.color = color
	i.custom_minimum_size = Vector2(size, size)
	return i


## Button with a vector icon and optional text.
static func icon_button(icon_name: String, text: String = "", font_size: int = 18,
		color: Color = P.ICE, height: float = 48.0) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = text
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	var ic := icon(icon_name, font_size + 4.0, color)
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(ic)
	var w := font_size + 4.0 + 28.0
	if text != "":
		var l := label(text, font_size, color)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(l)
		w += ThemeDB.fallback_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 10.0
	b.add_child(row)
	b.custom_minimum_size = Vector2(maxf(w, height), height)
	b.set_meta("label_color", color)
	return b


## Toggle "chip" (filter chips, mod toggles).
static func chip(text: String, on: bool, accent: Color = P.CYAN, size: int = 17) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.button_pressed = on
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 44)
	b.add_theme_font_size_override("font_size", size)
	var off := accent_box(P.STEEL, 0.08, 22, 0.35)
	var onb := accent_box(accent, 0.25, 22)
	b.add_theme_stylebox_override("normal", off)
	b.add_theme_stylebox_override("hover", accent_box(accent, 0.12, 22, 0.6))
	b.add_theme_stylebox_override("pressed", onb)
	b.add_theme_stylebox_override("hover_pressed", onb)
	b.add_theme_color_override("font_color", P.STEEL)
	b.add_theme_color_override("font_hover_color", P.ICE)
	b.add_theme_color_override("font_pressed_color", P.ICE)
	b.add_theme_color_override("font_hover_pressed_color", P.ICE)
	return b


static func progress(value: float, color: Color = P.CYAN, height: float = 8.0) -> ProgressBar:
	var pb := ProgressBar.new()
	pb.min_value = 0.0
	pb.max_value = 1.0
	pb.step = 0.0
	pb.value = value
	pb.show_percentage = false
	pb.custom_minimum_size = Vector2(0, height)
	pb.add_theme_stylebox_override("fill", flat_box(color, int(height / 2.0)))
	pb.add_theme_stylebox_override("background", flat_box(Color(P.STEEL, 0.2), int(height / 2.0)))
	pb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return pb


static func tier_badge(info: Dictionary, font_size: int = 15) -> PanelContainer:
	var pc := PanelContainer.new()
	var c: Color = info["color"]
	var sb := accent_box(c, 0.18, 10)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	pc.add_theme_stylebox_override("panel", sb)
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := label(String(info["name"]).to_upper(), font_size, c)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pc.add_child(l)
	return pc


## Round badge with the profile's initial.
static func avatar(profile_name: String, color_hex: String, size: float = 40.0) -> Control:
	var pc := PanelContainer.new()
	var c := Color(color_hex)
	var sb := accent_box(c, 0.25, int(size / 2.0), 1.0)
	sb.content_margin_left = 0
	sb.content_margin_right = 0
	sb.content_margin_top = 0
	sb.content_margin_bottom = 0
	pc.add_theme_stylebox_override("panel", sb)
	pc.custom_minimum_size = Vector2(size, size)
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := label(profile_name.substr(0, 1).to_upper(), int(size * 0.5), P.ICE)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pc.add_child(l)
	return pc


static func cover(seed_text: String, stars: float, size: float) -> ColorRect:
	var cr := ColorRect.new()
	cr.custom_minimum_size = Vector2(size, size)
	cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/cover.gdshader")
	var h := float(absi(seed_text.hash()) % 1000)
	mat.set_shader_parameter("seed", h)
	mat.set_shader_parameter("color_a", difficulty_color(stars))
	mat.set_shader_parameter("color_b", P.MAGENTA if int(h) % 2 == 0 else Color("a54bff"))
	cr.material = mat
	return cr


## Song artwork: the map's cover.jpg when present (rounded, cover-fit), otherwise
## the procedural neon cover. `song` is a SongLibrary entry.
static func song_cover(song: Dictionary, size: float, radius: int = 12) -> Control:
	var tex: Texture2D = null
	var lib = Engine.get_main_loop().root.get_node_or_null("SongLibrary") if Engine.get_main_loop() else null
	if lib != null:   # cards up to 160 px use a small thumbnail instead of the full cover
		tex = lib.cover_thumb(song, 256) if size <= 160.0 else lib.cover_texture(song)
	if tex == null:
		return cover(String(song.get("set_key", song.get("title", ""))), float(song.get("difficulty", 3.0)), size)
	return texture_cover(tex, Vector2(size, size), radius)


static func texture_cover(tex: Texture2D, box: Vector2, radius: int = 12) -> Control:
	var frame := PanelContainer.new()
	frame.custom_minimum_size = box
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	var sb := flat_box(P.PANEL_SOLID, radius)
	frame.add_theme_stylebox_override("panel", sb)
	var tr := TextureRect.new()
	tr.texture = tex
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(tr)
	return frame


static func grade_color(g: String) -> Color:
	match g:
		"SS":
			return P.GOLD
		"S":
			return P.CYAN
		"A":
			return Color("2ee59d")
		"B":
			return Color("a54bff")
		"C":
			return P.MAGENTA
		"F":
			return P.CRIMSON
	return P.STEEL


static func difficulty_color(stars: float) -> Color:
	if stars <= DIFF_STOPS[0][0]:
		return DIFF_STOPS[0][1]
	for i in range(1, DIFF_STOPS.size()):
		if stars <= DIFF_STOPS[i][0]:
			var a: Array = DIFF_STOPS[i - 1]
			var b: Array = DIFF_STOPS[i]
			return (a[1] as Color).lerp(b[1], (stars - a[0]) / (b[0] - a[0]))
	return DIFF_STOPS[-1][1]


static func format_time(ms: int) -> String:
	var s := maxi(ms, 0) / 1000
	return "%d:%02d" % [s / 60, s % 60]


static func format_pp(pp: float) -> String:
	return "%s pp" % String.num(pp, 0 if pp >= 100.0 else 1)


static func spacer(horizontal: bool = true) -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if horizontal:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c


static func section_title(text: String) -> Label:
	var l := label(text.to_upper(), 14, P.STEEL)
	return l


## Modal glass confirmation. Calls on_yes when confirmed.
static func confirm(parent: Control, title: String, text: String, yes_text: String, on_yes: Callable) -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(P.VOID, 0.75)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(cc)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", glass_box(20, 0.96, 0.35))
	panel.custom_minimum_size = Vector2(520, 0)
	cc.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	panel.add_child(v)
	v.add_child(label(title, 26, P.ICE))
	var body := label(text, 18, P.STEEL)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(body)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 12)
	v.add_child(row)
	var cancel := button("Cancel", 18)
	cancel.custom_minimum_size.x = 140
	cancel.pressed.connect(root.queue_free)
	row.add_child(cancel)
	var yes := button(yes_text, 18, P.CRIMSON)
	yes.custom_minimum_size.x = 160
	yes.pressed.connect(func() -> void:
		root.queue_free()
		on_yes.call())
	row.add_child(yes)
	parent.add_child(root)


## Short message that fades out at the bottom of `parent`.
static func toast(parent: Control, text: String, color: Color = P.CYAN) -> void:
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", accent_box(color, 0.2, 16))
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := label(text, 18, P.ICE)
	pc.add_child(l)
	parent.add_child(pc)
	pc.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	pc.grow_horizontal = Control.GROW_DIRECTION_BOTH
	pc.grow_vertical = Control.GROW_DIRECTION_BEGIN
	pc.offset_bottom = -28
	var tw := pc.create_tween()
	tw.tween_interval(1.8)
	tw.tween_property(pc, "modulate:a", 0.0, 0.5)
	tw.tween_callback(pc.queue_free)
