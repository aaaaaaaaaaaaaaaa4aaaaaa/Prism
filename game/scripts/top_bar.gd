## Compact top utility strip: active profile pill (PP + tier), navigation, clock.
extends PanelContainer

const UI = preload("res://scripts/ui_theme.gd")
const P = preload("res://scripts/palette.gd")
const Rank = preload("res://scripts/RankCalculator.gd")

const NAV := [
	["home", "home", "Home"], ["maps", "maps", "Maps"], ["hub", "hub", "Online Hub"],
	["visuals", "visuals", "Skins"], ["settings", "settings", "Settings"], ["info", "info", "Info"],
]

var shell: Node
var _pill_box: HBoxContainer
var _nav: Dictionary = {}
var _clock: Label
var _clock_t := 0.0


func _ready() -> void:
	custom_minimum_size = Vector2(0, 72)
	var sb := UI.flat_box(Color(P.VOID, 0.72))
	sb.border_color = Color(P.CYAN, 0.12)
	sb.border_width_bottom = 1
	sb.content_margin_left = 20
	sb.content_margin_right = 20
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	add_theme_stylebox_override("panel", sb)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	add_child(row)

	var pill := Button.new()
	pill.focus_mode = Control.FOCUS_NONE
	pill.custom_minimum_size = Vector2(300, 54)
	var pill_style := UI.glass_box(27, 0.85, 0.3)
	pill.add_theme_stylebox_override("normal", pill_style)
	pill.add_theme_stylebox_override("hover", UI.glass_box(27, 0.95, 0.7))
	pill.add_theme_stylebox_override("pressed", UI.accent_box(P.CYAN, 0.2, 27))
	pill.pressed.connect(func() -> void: shell.go("profiles"))
	row.add_child(pill)
	_pill_box = HBoxContainer.new()
	_pill_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pill_box.offset_left = 8
	_pill_box.offset_right = -14
	_pill_box.add_theme_constant_override("separation", 10)
	_pill_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_child(_pill_box)

	row.add_child(UI.spacer())
	for item in NAV:
		var b := UI.icon_button(item[1], item[2], 16, P.ICE, 52)
		var key: String = item[0]
		b.pressed.connect(func() -> void:
			if key == "settings":
				shell.open_settings()
			else:
				shell.go(key))
		row.add_child(b)
		_nav[key] = b
	if preload("res://scripts/dev.gd").enabled():
		var dev := UI.label("DEV", 14, P.VOID)
		dev.tooltip_text = "Prism Dev build"
		var pc := PanelContainer.new()
		var dsb := UI.flat_box(P.GOLD, 10)
		dsb.content_margin_left = 10
		dsb.content_margin_right = 10
		dsb.content_margin_top = 2
		dsb.content_margin_bottom = 2
		pc.add_theme_stylebox_override("panel", dsb)
		pc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pc.add_child(dev)
		row.add_child(pc)
	var clock_box := HBoxContainer.new()
	clock_box.add_theme_constant_override("separation", 6)
	clock_box.custom_minimum_size = Vector2(92, 0)
	clock_box.alignment = BoxContainer.ALIGNMENT_END
	row.add_child(clock_box)
	var ci := UI.icon("clock", 18, P.STEEL)
	ci.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	clock_box.add_child(ci)
	_clock = UI.label("", 17, P.STEEL)
	clock_box.add_child(_clock)

	ProfileManager.profiles_changed.connect(_refresh_profile)
	_refresh_profile()
	_update_clock()


func _process(delta: float) -> void:
	_clock_t += delta
	if _clock_t > 5.0:
		_clock_t = 0.0
		_update_clock()


func _update_clock() -> void:
	var t := Time.get_time_dict_from_system()
	_clock.text = "%02d:%02d" % [t["hour"], t["minute"]]


func _refresh_profile() -> void:
	for c in _pill_box.get_children():
		c.queue_free()
	var p := ProfileManager.active()
	if p.is_empty():
		return
	var av := UI.avatar(p["name"], p["badge_color"], 38)
	av.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_pill_box.add_child(av)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", -2)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pill_box.add_child(col)
	var n := UI.label(p["name"], 18, P.ICE)
	n.clip_text = true
	col.add_child(n)
	col.add_child(UI.label(UI.format_pp(float(p["total_pp"])), 14, P.STEEL))
	var badge := UI.tier_badge(Rank.tier_info(float(p["total_pp"])), 13)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_pill_box.add_child(badge)


func set_active(key: String) -> void:
	for k in _nav:
		var b: Button = _nav[k]
		var flat := UI.flat_box(Color(0, 0, 0, 0), 18, 0)
		var hover := UI.flat_box(Color(P.PANEL_SOLID, 0.7), 18, 0)
		b.add_theme_stylebox_override("hover", hover)
		b.add_theme_stylebox_override("pressed", UI.accent_box(P.CYAN, 0.25, 18))
		if k == key:
			var on := UI.accent_box(P.CYAN, 0.16, 18, 0.55)
			on.shadow_color = Color(P.CYAN, 0.18)
			on.shadow_size = 10
			b.add_theme_stylebox_override("normal", on)
		else:
			b.add_theme_stylebox_override("normal", flat)
