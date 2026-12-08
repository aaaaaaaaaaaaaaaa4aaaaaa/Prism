## Main menu: brand block + rank card on the left, bold action pills on the right,
## over the live 3D tunnel running behind the shell.
extends Control

const UI = preload("res://scripts/ui_theme.gd")
const P = preload("res://scripts/palette.gd")
const Rank = preload("res://scripts/RankCalculator.gd")

var shell: Node


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 56)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_bottom", 28)
	add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 40)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(row)

	# Left: brand + rank card
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	left.add_theme_constant_override("separation", 10)
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(left)
	var brand := HBoxContainer.new()
	brand.add_theme_constant_override("separation", 16)
	left.add_child(brand)
	var logo := UI.icon("prism_brand", 72, P.MAGENTA)
	logo.set("line_width", 2.6)
	brand.add_child(logo)
	var title := UI.label("PRISM", 76, P.ICE)
	title.add_theme_font_override("font", UI.display_font(14))
	brand.add_child(title)
	left.add_child(UI.label("Aim the light. Ride the beat.", 22, P.STEEL))
	left.add_child(_rank_card())
	var recent := _recent_row()
	if recent != null:
		left.add_child(recent)

	# Right: action pills
	var pills := VBoxContainer.new()
	pills.custom_minimum_size = Vector2(430, 0)
	pills.alignment = BoxContainer.ALIGNMENT_CENTER
	pills.add_theme_constant_override("separation", 12)
	row.add_child(pills)
	var items := [
		["play", "PLAY", "Pick a map and go", P.CYAN, func() -> void: shell.go("maps")],
		["hub", "SONG HUB", "Download Nightcore & electronic maps", P.MAGENTA, func() -> void: shell.go("hub")],
		["trophy", "PROFILES & RANK", "Career stats, PP and tiers", P.GOLD, func() -> void: shell.go("profiles")],
		["visuals", "SKINS & VISUALS", "Cursors, notes, backgrounds + live preview", Color("a54bff"), func() -> void: shell.go("visuals")],
		["settings", "SETTINGS", "Audio, controls, display", P.STEEL, func() -> void: shell.open_settings()],
		["exit", "EXIT", "", P.CRIMSON, func() -> void: get_tree().quit()],
	]
	for i in items.size():
		var it: Array = items[i]
		var pill := _pill(it[0], it[1], it[2], it[3], i == 0)
		pill.pressed.connect(it[4])
		pills.add_child(pill)
		pill.modulate.a = 0.0
		var tw := pill.create_tween()
		tw.tween_interval(0.05 * i)
		tw.tween_property(pill, "modulate:a", 1.0, 0.25)


func _pill(icon_name: String, text: String, hint: String, accent: Color, big: bool) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 84 if big else 62)
	var r := 42 if big else 31
	b.add_theme_stylebox_override("normal", UI.accent_box(accent, 0.22 if big else 0.1, r, 0.55))
	b.add_theme_stylebox_override("hover", UI.accent_box(accent, 0.32, r))
	b.add_theme_stylebox_override("pressed", UI.accent_box(accent, 0.45, r))
	b.add_theme_stylebox_override("hover_pressed", UI.accent_box(accent, 0.45, r))
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 28
	row.offset_right = -24
	row.add_theme_constant_override("separation", 18)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(row)
	var ic := UI.icon(icon_name, 34 if big else 26, accent.lerp(P.ICE, 0.25))
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(ic)
	var col := VBoxContainer.new()
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col.add_theme_constant_override("separation", -2)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(col)
	col.add_child(UI.label(text, 30 if big else 22, P.ICE))
	if hint != "":
		col.add_child(UI.label(hint, 14, P.STEEL))
	return b


## "Jump back in": covers of the last maps played; tap one to open it in Maps.
func _recent_row() -> Control:
	var hist: Array = ProfileManager.active().get("history", [])
	var seen := {}
	var items: Array = []
	for h in hist:
		var id: String = h.get("map_id", "")
		if id == "" or seen.has(id):
			continue
		seen[id] = true
		for sng in SongLibrary.songs:
			if sng["id"] == id:
				items.append(sng)
				break
		if items.size() >= 5:
			break
	if items.is_empty():
		return null
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	v.add_child(UI.section_title("Jump back in"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	v.add_child(row)
	for sng in items:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(92, 118)
		b.tooltip_text = "%s [%s]" % [sng["title"], sng["version"]]
		for st in ["normal", "hover", "pressed", "hover_pressed"]:
			b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
		var col := VBoxContainer.new()
		col.set_anchors_preset(Control.PRESET_FULL_RECT)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_theme_constant_override("separation", 4)
		b.add_child(col)
		col.add_child(UI.song_cover(sng, 92, 16))
		var t := UI.label(String(sng["title"]), 12, P.STEEL)
		t.clip_text = true
		t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		t.custom_minimum_size = Vector2(92, 0)
		col.add_child(t)
		var sid: String = sng["id"]
		b.pressed.connect(func() -> void:
			SongLibrary.select_id(sid)
			shell.go("maps"))
		row.add_child(b)
	return v


func _rank_card() -> PanelContainer:
	var p := ProfileManager.active()
	var info := Rank.tier_info(float(p.get("total_pp", 0.0)))
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(0, 0)
	card.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	card.add_theme_stylebox_override("panel", UI.glass_box(18, 0.8, 0.25))
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(420, 0)
	v.add_theme_constant_override("separation", 8)
	card.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	v.add_child(head)
	head.add_child(UI.avatar(p.get("name", "P"), p.get("badge_color", "#00F0FF"), 46))
	var who := VBoxContainer.new()
	who.add_theme_constant_override("separation", -2)
	head.add_child(who)
	who.add_child(UI.label("Welcome back, %s" % p.get("name", "Player"), 20, P.ICE))
	who.add_child(UI.label("%d plays  ·  best %.2f%%" % [int(p.get("play_count", 0)), float(p.get("best_accuracy", 0.0)) * 100.0], 14, P.STEEL))
	var tier_row := HBoxContainer.new()
	tier_row.add_theme_constant_override("separation", 12)
	v.add_child(tier_row)
	tier_row.add_child(UI.tier_badge(info, 16))
	tier_row.add_child(UI.label(UI.format_pp(float(p.get("total_pp", 0.0))), 20, P.ICE))
	v.add_child(UI.progress(float(info["progress"]), info["color"], 8))
	var nxt := "Top tier reached" if String(info["next_name"]) == "" else "%.0f pp to %s" % [float(info["to_next"]), info["next_name"]]
	v.add_child(UI.label(nxt, 14, P.STEEL))
	return card
