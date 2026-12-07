## Builds the Prism glassmorphic dark theme and small UI helpers.
extends RefCounted

const P = preload("res://scripts/palette.gd")


static func glass_box(radius: int = 18, alpha: float = 0.8, border_alpha: float = 0.25) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(P.PANEL_SOLID, alpha)
	sb.border_color = Color(P.CYAN, border_alpha)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.anti_aliasing = true
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	return sb


static func accent_box(color: Color, fill_alpha: float, radius: int = 14) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(color, fill_alpha)
	sb.border_color = Color(color, 0.9)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.anti_aliasing = true
	sb.content_margin_left = 20
	sb.content_margin_right = 20
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	return sb


static func make_theme() -> Theme:
	var th := Theme.new()
	th.default_font_size = 22

	# Labels
	th.set_color("font_color", "Label", P.ICE)

	# Buttons
	var normal := glass_box(14, 0.8, 0.25)
	var hover := glass_box(14, 0.9, 0.6)
	var pressed := accent_box(P.CYAN, 0.22)
	var focus := StyleBoxEmpty.new()
	for t in ["Button", "OptionButton"]:
		th.set_stylebox("normal", t, normal)
		th.set_stylebox("hover", t, hover)
		th.set_stylebox("pressed", t, pressed)
		th.set_stylebox("hover_pressed", t, pressed)
		th.set_stylebox("focus", t, focus)
		th.set_stylebox("disabled", t, glass_box(14, 0.4, 0.1))
		th.set_color("font_color", t, P.ICE)
		th.set_color("font_hover_color", t, P.CYAN)
		th.set_color("font_pressed_color", t, P.CYAN)
		th.set_color("font_hover_pressed_color", t, P.CYAN)
		th.set_color("font_focus_color", t, P.ICE)
		th.set_color("font_disabled_color", t, P.STEEL)

	# Check boxes: flat, no button chrome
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

	# Panels
	th.set_stylebox("panel", "PanelContainer", glass_box())
	th.set_stylebox("panel", "Panel", glass_box())

	# Popup menus (OptionButton dropdown)
	th.set_stylebox("panel", "PopupMenu", glass_box(12, 0.97, 0.4))
	th.set_stylebox("hover", "PopupMenu", accent_box(P.CYAN, 0.2, 8))
	th.set_color("font_color", "PopupMenu", P.ICE)
	th.set_color("font_hover_color", "PopupMenu", P.CYAN)

	# Sliders
	var track := StyleBoxFlat.new()
	track.bg_color = Color(P.STEEL, 0.25)
	track.set_corner_radius_all(4)
	track.content_margin_top = 4
	track.content_margin_bottom = 4
	var fill := StyleBoxFlat.new()
	fill.bg_color = P.CYAN
	fill.set_corner_radius_all(4)
	fill.content_margin_top = 4
	fill.content_margin_bottom = 4
	th.set_stylebox("slider", "HSlider", track)
	th.set_stylebox("grabber_area", "HSlider", fill)
	th.set_stylebox("grabber_area_highlight", "HSlider", fill)
	th.set_icon("grabber", "HSlider", circle_texture(26, P.ICE, P.CYAN))
	th.set_icon("grabber_highlight", "HSlider", circle_texture(30, P.CYAN, P.ICE))

	# Scrollbars: slim and subtle
	var sc := StyleBoxFlat.new()
	sc.bg_color = Color(P.CYAN, 0.35)
	sc.set_corner_radius_all(3)
	sc.content_margin_left = 3
	sc.content_margin_right = 3
	th.set_stylebox("grabber", "VScrollBar", sc)
	th.set_stylebox("grabber_highlight", "VScrollBar", sc)
	th.set_stylebox("grabber_pressed", "VScrollBar", sc)
	th.set_stylebox("scroll", "VScrollBar", StyleBoxEmpty.new())
	return th


static func circle_texture(size: int, fill_color: Color, ring_color: Color) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c := (size - 1) * 0.5
	for y in size:
		for x in size:
			var d := Vector2(x - c, y - c).length()
			var r := size * 0.5 - 1.0
			var a := clampf(r - d + 0.5, 0.0, 1.0)
			var col := ring_color if d > r - 3.0 else fill_color
			img.set_pixel(x, y, Color(col, a))
	return ImageTexture.create_from_image(img)


static func label(text: String, size: int, color: Color = P.ICE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


static func button(text: String, size: int = 22, accent: Color = Color(0, 0, 0, 0)) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	b.focus_mode = Control.FOCUS_NONE
	if accent.a > 0.0:
		b.add_theme_stylebox_override("normal", accent_box(accent, 0.16))
		b.add_theme_stylebox_override("hover", accent_box(accent, 0.28))
		b.add_theme_stylebox_override("pressed", accent_box(accent, 0.4))
		b.add_theme_stylebox_override("hover_pressed", accent_box(accent, 0.4))
		b.add_theme_color_override("font_color", P.ICE)
		b.add_theme_color_override("font_hover_color", P.ICE)
		b.add_theme_color_override("font_pressed_color", P.ICE)
	return b


static func format_time(ms: int) -> String:
	var s := maxi(ms, 0) / 1000
	return "%d:%02d" % [s / 60, s % 60]


static func difficulty_color(stars: float) -> Color:
	var t := clampf((stars - 1.0) / 9.0, 0.0, 1.0)
	if t < 0.5:
		return P.CYAN.lerp(P.GOLD, t * 2.0)
	return P.GOLD.lerp(P.MAGENTA, (t - 0.5) * 2.0)
