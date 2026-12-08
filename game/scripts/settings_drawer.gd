## Slide-out Options drawer: live search, category rail, schema-driven rows that
## apply + save instantly, an inline tap calibrator, and profile/data actions.
extends Control

const UI = preload("res://scripts/ui_theme.gd")
const P = preload("res://scripts/palette.gd")
const Dev = preload("res://scripts/dev.gd")
const Sfx = preload("res://scripts/sfx.gd")

const CREDITS_TEXT := """[b]Prism[/b]
Made with the Godot Engine (MIT license, godotengine.org).

[b]Fonts[/b]
Inter by Rasmus Andersson, and Chakra Petch by Cadson Demak. Both use the SIL Open Font License 1.1. License texts ship inside the app.

[b]Music[/b]
Prism Drive, Glass Horizon and Voltage Bloom are original tracks, synthesised from code for Prism.
Songs from the Online Hub are community osu! beatmaps. They download straight from public mirrors to your phone, for your personal play. The songs and maps belong to their artists and mappers. Cover thumbnails come from assets.ppy.sh.

[b]Privacy[/b]
No account, no ads, no analytics, no tracking.
Your profiles, scores, settings and downloaded songs stay on this device: profiles.json, settings.cfg and the beatmaps folder.
Prism only goes online when you use the Online Hub. Then the mirror and cover servers see a normal download request from your connection.
To erase everything, use Reset Scores and Reset Settings above, or uninstall the app."""
const CAL_BEATS := 16
const CAL_INTERVAL := 0.5
const CAL_LEAD := 1.0

var shell: Node
var start_section := ""

var _panel: PanelContainer
var _scroll: ScrollContainer
var _content: VBoxContainer
var _search: LineEdit
var _rows: Array = []          # [{node, text, section}]
var _headers := {}             # section id -> header node
var _rail := {}                # section id -> button
var _widgets := {}             # setting key -> [control, value_label]
var _closing := false

var _cal_player: AudioStreamPlayer
var _cal_status: Label
var _cal_tap: Button
var _cal_start: Button
var _cal_running := false
var _cal_offsets: Array[float] = []


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(P.VOID, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(func(e: InputEvent) -> void:
		if (e is InputEventMouseButton or e is InputEventScreenTouch) and e.pressed:
			shell.close_settings())
	add_child(dim)

	var width := clampf(get_viewport_rect().size.x * 0.5, 600.0, 780.0)
	_panel = PanelContainer.new()
	var sb := UI.flat_box(Color(P.PANEL_SOLID, 0.97))
	sb.border_color = Color(P.CYAN, 0.25)
	sb.border_width_right = 1
	_panel.add_theme_stylebox_override("panel", sb)
	_panel.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	var inset: Vector4 = UiFx.safe_insets(get_viewport())
	_panel.offset_top = inset.y
	_panel.offset_bottom = -inset.w
	width += inset.x   # the rail grows under a left-side cutout instead of being cut off
	_panel.offset_right = width
	add_child(_panel)

	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 0)
	_panel.add_child(h)
	h.add_child(_build_rail())
	var main := MarginContainer.new()
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "right", "top", "bottom"]:
		main.add_theme_constant_override("margin_" + side, 20 if side != "top" else 18)
	h.add_child(main)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	main.add_child(v)
	v.add_child(UI.label("Options", 32, P.ICE))
	v.add_child(UI.label("Changes apply and save instantly.", 15, P.STEEL))
	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 10)
	v.add_child(srow)
	var sic := UI.icon("search", 24, P.ICE)
	sic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	srow.add_child(sic)
	_search = LineEdit.new()
	_search.placeholder_text = "Type to search settings"
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.custom_minimum_size = Vector2(0, 48)
	_search.clear_button_enabled = true
	_search.text_changed.connect(_filter)
	srow.add_child(_search)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(_scroll)
	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 8)
	_scroll.add_child(_content)
	for sec in _sections():
		_build_section(sec)

	_cal_player = AudioStreamPlayer.new()
	_cal_player.stream = Sfx.metronome(CAL_BEATS, CAL_INTERVAL, CAL_LEAD)
	_cal_player.finished.connect(_finish_calibration)
	add_child(_cal_player)
	Settings.setting_changed.connect(_on_setting_changed)

	_panel.position.x = -width
	var tw := create_tween()
	tw.tween_property(_panel, "position:x", 0.0, 0.34).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	if start_section != "":
		_jump_to.call_deferred(start_section)


## Settings sections, plus the Developer section in the dev build.
func _sections() -> Array:
	var out: Array = Settings.SECTIONS.duplicate()
	if Dev.enabled():
		out.append({"id": "dev", "title": "Developer", "icon": "info"})
	return out


func _build_rail() -> Control:
	var pc := PanelContainer.new()
	var rail_sb := UI.flat_box(Color(P.VOID, 0.6))
	rail_sb.content_margin_left = UiFx.safe_insets(get_viewport()).x
	pc.add_theme_stylebox_override("panel", rail_sb)
	pc.custom_minimum_size = Vector2(84, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	pc.add_child(v)
	v.add_child(UI.spacer(false))
	for sec in _sections():
		var b := UI.icon_button(sec["icon"], "", 22, P.ICE, 64)
		b.tooltip_text = sec["title"]
		b.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
		var id: String = sec["id"]
		b.pressed.connect(func() -> void: _jump_to(id))
		v.add_child(b)
		_rail[id] = b
	v.add_child(UI.spacer(false))
	var back := Button.new()
	back.focus_mode = Control.FOCUS_NONE
	back.custom_minimum_size = Vector2(84, 72)
	back.add_theme_stylebox_override("normal", UI.flat_box(P.MAGENTA, 0))
	back.add_theme_stylebox_override("hover", UI.flat_box(P.MAGENTA.lightened(0.15), 0))
	back.add_theme_stylebox_override("pressed", UI.flat_box(P.MAGENTA.darkened(0.2), 0))
	var bv := VBoxContainer.new()
	bv.set_anchors_preset(Control.PRESET_FULL_RECT)
	bv.alignment = BoxContainer.ALIGNMENT_CENTER
	bv.add_theme_constant_override("separation", 0)
	bv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	back.add_child(bv)
	var bic := UI.icon("back", 22, P.ICE)
	bic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	bv.add_child(bic)
	var bl := UI.label("Back", 15, P.ICE)
	bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bv.add_child(bl)
	back.pressed.connect(func() -> void: shell.close_settings())
	v.add_child(back)
	return pc


func _build_section(sec: Dictionary) -> void:
	var id: String = sec["id"]
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	var hic := UI.icon(sec["icon"], 20, P.CYAN)
	hic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(hic)
	head.add_child(UI.label(String(sec["title"]).to_upper(), 18, P.CYAN))
	var hm := MarginContainer.new()
	hm.add_theme_constant_override("margin_top", 12)
	hm.add_child(head)
	_content.add_child(hm)
	_headers[id] = hm
	for item in Settings.schema_for(id):
		_add_row(_setting_row(item), "%s %s %s" % [item["label"], item.get("hint", ""), sec["title"]], id)
		if item["key"] == "audio/offset_ms":
			_add_row(_calibrator_row(), "tap calibrate calibration offset latency sync " + String(sec["title"]), id)
	if id == "presets":
		_add_row(_presets_row(), "presets preset sensitivity joystick trackpad direct casual pro minimal visuals battery save load", id)
	if id == "skin":
		_add_row(_action_row("Skins, Cursors & Backgrounds", "Import images, pick presets and watch the live preview.", "OPEN", Color("a54bff"),
			func() -> void: shell.go("visuals")), "skins custom cursor notes background image import preview", id)
	if id == "dev":
		_build_dev_rows(id)
	if id == "profile":
		_add_row(_action_row("Profile Switcher & Creator", "Create, switch, rename or delete local profiles.", "OPEN", P.CYAN,
			func() -> void: shell.go("profiles")), "profile switch create rename delete", id)
		_add_row(_career_row(), "career stats total pp rank tier plays", id)
		_add_row(_action_row("First-Time Setup", "Aim style, tap-to-sync offset and your name. About 20 seconds.", "RUN", P.CYAN,
			func() -> void:
				shell.close_settings()
				shell.show_onboarding()), "setup onboarding calibrate offset tutorial name control mode", id)
		_add_row(_action_row("Credits & Privacy", "Licenses, music sources and what stays on your phone.", "VIEW", P.STEEL,
			func() -> void: UI.info_modal(self, "Credits & Privacy", CREDITS_TEXT)), "credits privacy license about fonts music data", id)
		_add_row(_action_row("Reset Settings", "Restore every option to its default.", "RESET", P.CRIMSON,
			func() -> void: UI.confirm(self, "Reset all settings?", "Every option returns to its default value. Scores and profiles are kept.", "Reset", Settings.reset_all)),
			"reset settings defaults", id)
		_add_row(_action_row("Reset Scores", "Erase the active profile's scores, PP and history.", "RESET", P.CRIMSON,
			func() -> void: UI.confirm(self, "Reset scores for %s?" % ProfileManager.active()["name"], "Best scores, PP, rank and run history of this profile are erased. This cannot be undone.", "Erase", func() -> void: ProfileManager.reset_scores(ProfileManager.active()["id"]))),
			"reset scores pp history erase", id)


func _build_dev_rows(id: String) -> void:
	var info := Dev.build_info()
	var built := "Local build" if info.is_empty() else "Build #%s  ·  commit %s" % [info.get("run", "?"), String(info.get("commit", "?")).left(7)]
	var pc := _row_panel()
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	pc.add_child(v)
	v.add_child(UI.label("Prism Dev  ·  v%s" % ProjectSettings.get_setting("application/config/version", ""), 18, P.GOLD))
	v.add_child(UI.label(built + "  ·  same game as Prism.apk, plus these tools", 13, P.STEEL))
	_add_row(pc, "developer dev build version commit", id)
	_add_row(_dev_toggle("Autoplay", "A perfect bot plays every run. Runs are never saved.",
		func() -> bool: return Dev.auto_play, func(on: bool) -> void: Dev.auto_play = on),
		"developer autoplay auto bot showcase", id)
	_add_row(_dev_toggle("Clean HUD", "Hide the whole HUD for recordings. Tap or Back pauses.",
		func() -> bool: return Dev.clean_hud, func(on: bool) -> void: Dev.clean_hud = on),
		"developer clean hud hide showcase record", id)
	_add_row(_dev_toggle("FPS Overlay", "Frame rate and frame time in the top-left corner.",
		func() -> bool: return Dev.show_fps, func(on: bool) -> void: Dev.show_fps = on),
		"developer fps frame rate performance overlay", id)
	_add_row(_action_row("Start Point", "Runs begin part-way into the song (also on the FROM chip in Song Select).",
		"FROM START" if Dev.start_at <= 0.0 else "FROM %d%%" % roundi(Dev.start_at * 100.0), P.GOLD, func() -> void: pass),
		"developer start point seek practice", id)
	var start_btn := _last_action_button(id)
	start_btn.pressed.connect(func() -> void:
		Dev.next_start_step()
		start_btn.text = "FROM START" if Dev.start_at <= 0.0 else "FROM %d%%" % roundi(Dev.start_at * 100.0))
	_add_row(_action_row("Unlock All Achievements", "Unlock every achievement on the active profile, for screenshots.", "UNLOCK", P.GOLD,
		func() -> void: UI.confirm(self, "Unlock all achievements?", "Every achievement on %s is marked as earned. Reset Scores clears them again." % ProfileManager.active().get("name", ""), "Unlock", func() -> void: ProfileManager.unlock_all())),
		"developer unlock achievements all", id)


## The button of the row most recently added to a section.
func _last_action_button(section: String) -> Button:
	for i in range(_rows.size() - 1, -1, -1):
		if _rows[i]["section"] == section:
			var found := (_rows[i]["node"] as Node).find_children("*", "Button", true, false)
			if not found.is_empty():
				return found[-1]
	return null


func _dev_toggle(title: String, desc: String, getter: Callable, setter: Callable) -> Control:
	var row := _action_row(title, desc, "", P.GOLD, func() -> void: pass)
	var b: Button = row.find_children("*", "Button", true, false)[-1]
	var paint := func() -> void:
		b.text = "ON" if getter.call() else "OFF"
		b.modulate = Color.WHITE if getter.call() else Color(1, 1, 1, 0.55)
	paint.call()
	b.pressed.connect(func() -> void:
		setter.call(not getter.call())
		paint.call())
	return row


func _add_row(node: Control, text: String, section: String) -> void:
	_content.add_child(node)
	_rows.append({"node": node, "text": text.to_lower(), "section": section})


func _row_panel() -> PanelContainer:
	var pc := PanelContainer.new()
	var sb := UI.glass_box(12, 0.5, 0.08)
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	pc.add_theme_stylebox_override("panel", sb)
	return pc


func _setting_row(item: Dictionary) -> Control:
	var key: String = item["key"]
	var pc := _row_panel()
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	pc.add_child(v)
	var top := HBoxContainer.new()
	v.add_child(top)
	var name_l := UI.label(item["label"], 18, P.ICE)
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(name_l)
	var value: Variant = Settings.get_value(key)
	match String(item["type"]):
		"slider":
			var vl := UI.label(Settings.format_value(item, value), 17, P.CYAN)
			top.add_child(vl)
			var s := HSlider.new()
			s.min_value = item["min"]
			s.max_value = item["max"]
			s.step = item["step"]
			s.value = value
			s.custom_minimum_size = Vector2(0, 36)
			s.focus_mode = Control.FOCUS_NONE
			s.value_changed.connect(func(val: float) -> void:
				Settings.set_value(key, val)
				vl.text = Settings.format_value(item, Settings.get_value(key)))
			v.add_child(s)
			_widgets[key] = [s, vl]
			if key == "controls/approach_ms":
				s.editable = not bool(Settings.get_value("controls/use_map_approach"))
		"toggle":
			var cb := CheckButton.new()
			cb.button_pressed = bool(value)
			cb.focus_mode = Control.FOCUS_NONE
			cb.toggled.connect(func(on: bool) -> void: Settings.set_value(key, on))
			top.add_child(cb)
			_widgets[key] = [cb, null]
		"choice":
			var opts: Array = item["options"]
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 6)
			v.add_child(row)
			var group := ButtonGroup.new()
			var btns: Array = []
			for i in opts.size():
				var c := UI.chip(opts[i], int(value) == i, P.CYAN, 15)
				c.button_group = group
				c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				c.toggled.connect(func(on: bool) -> void:
					if on:
						Settings.set_value(key, i))
				row.add_child(c)
				btns.append(c)
			_widgets[key] = [btns, null]
		"color":
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 8)
			v.add_child(row)
			var sw: Array = []
			for hex in Settings.SWATCHES:
				var b := _swatch(hex, String(value).to_lower() == String(hex).to_lower())
				var hx: String = hex
				b.pressed.connect(func() -> void: Settings.set_value(key, hx))
				row.add_child(b)
				sw.append(b)
			_widgets[key] = [sw, null]
	if item.has("hint"):
		var hl := UI.label(item["hint"], 13, P.STEEL)
		hl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(hl)
	return pc


const PRESET_INFO := {
	"Balanced": "Default feel: trackpad, corner grid, tunnel on.",
	"Pro Trackpad": "Fast trackpad, tight windows, minimal visuals, counters on.",
	"Joystick Aim": "Side joystick, position aim, floating stick.",
	"Joystick Steer": "Side joystick, velocity steering, fixed stick.",
	"Direct Touch Casual": "Tap the grid, wide windows, No Fail, casual.",
	"Minimal": "No tunnel or layers, thin notes, dimmed cover only.",
	"Max Visuals": "Every effect on: rays, nebula, strong glow, long trail.",
	"Battery Saver": "60 FPS, 70% render scale, no glow or backdrop layers.",
	"Insane Ready": "Clean reads for hard maps: smaller notes, calm camera, no judgement text.",
	"Cinematic": "Fast tunnel, big beat pulse, swaying camera, stars + aurora.",
}


func _presets_row() -> Control:
	var pc := _row_panel()
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	pc.add_child(v)
	v.add_child(UI.label("One tap sets a whole loadout. Tweak freely after.", 14, P.STEEL))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	v.add_child(grid)
	for preset_name in Settings.BUILTIN_PRESETS:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 66)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var inner := VBoxContainer.new()
		inner.set_anchors_preset(Control.PRESET_FULL_RECT)
		inner.offset_left = 14
		inner.offset_top = 8
		inner.offset_right = -10
		inner.add_theme_constant_override("separation", 0)
		inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(inner)
		inner.add_child(UI.label(preset_name, 17, P.CYAN))
		var d := UI.label(PRESET_INFO.get(preset_name, ""), 12, P.STEEL)
		d.clip_text = true
		d.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		inner.add_child(d)
		var pn: String = preset_name
		b.pressed.connect(func() -> void:
			Settings.apply_preset(pn)
			UI.toast(self, "Preset applied: %s" % pn))
		grid.add_child(b)
	v.add_child(UI.label("Color themes", 16, P.ICE))
	var themes := HFlowContainer.new()
	themes.add_theme_constant_override("h_separation", 8)
	themes.add_theme_constant_override("v_separation", 8)
	v.add_child(themes)
	for theme_name in Settings.COLOR_THEMES:
		var cols: Array = Settings.COLOR_THEMES[theme_name]
		var tb := UI.chip(theme_name, false, Color(cols[0]), 15)
		tb.toggle_mode = false
		var tn: String = theme_name
		tb.pressed.connect(func() -> void:
			Settings.apply_theme(tn)
			UI.toast(self, "Theme applied: %s" % tn))
		themes.add_child(tb)
	v.add_child(UI.label("Your presets", 16, P.ICE))
	var mine := Settings.user_presets()
	if mine.is_empty():
		v.add_child(UI.label("None saved yet.", 13, P.STEEL))
	for preset_name in mine:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var apply := UI.button(preset_name, 16, P.MAGENTA)
		apply.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var pn: String = preset_name
		apply.pressed.connect(func() -> void:
			Settings.apply_preset(pn)
			UI.toast(self, "Preset applied: %s" % pn))
		row.add_child(apply)
		var del := UI.icon_button("trash", "", 16, P.CRIMSON, 48)
		del.pressed.connect(func() -> void:
			Settings.delete_preset(pn)
			_rebuild_presets(pc))
		row.add_child(del)
		v.add_child(row)
	var save_row := HBoxContainer.new()
	save_row.add_theme_constant_override("separation", 8)
	v.add_child(save_row)
	var le := LineEdit.new()
	le.placeholder_text = "Preset name"
	le.max_length = 24
	le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	le.custom_minimum_size = Vector2(0, 48)
	save_row.add_child(le)
	var save := UI.button("SAVE CURRENT", 16, P.CYAN)
	save.pressed.connect(func() -> void:
		var n := le.text.strip_edges()
		if n == "":
			n = "My Preset %d" % (Settings.user_presets().size() + 1)
		Settings.save_preset(n)
		UI.toast(self, "Saved preset: %s" % n)
		_rebuild_presets(pc))
	save_row.add_child(save)
	pc.set_meta("presets_row", true)
	return pc


func _rebuild_presets(old: Control) -> void:
	var idx := old.get_index()
	var fresh := _presets_row()
	_content.add_child(fresh)
	_content.move_child(fresh, idx)
	for r in _rows:
		if r["node"] == old:
			r["node"] = fresh
	old.queue_free()


func _swatch(hex: String, on: bool) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(44, 44)
	b.set_meta("hex", hex)
	_style_swatch(b, on)
	return b


func _style_swatch(b: Button, on: bool) -> void:
	var c := Color(String(b.get_meta("hex")))
	var sb := UI.accent_box(c, 0.9, 22, 1.0)
	sb.border_color = P.ICE if on else Color(c, 0.6)
	sb.set_border_width_all(3 if on else 1)
	for st in ["normal", "hover", "pressed", "hover_pressed"]:
		b.add_theme_stylebox_override(st, sb)


func _on_setting_changed(key: String, value: Variant) -> void:
	if key == "audio/hit_sound":   # let the player hear the style they just picked
		var preview := AudioStreamPlayer.new()
		preview.stream = Sfx.hit_sound_style(int(value))
		preview.volume_db = Settings.sfx_db()
		add_child(preview)
		if preview.stream != null:
			preview.play()
		preview.finished.connect(preview.queue_free)
		get_tree().create_timer(1.0).timeout.connect(func() -> void:
			if is_instance_valid(preview):
				preview.queue_free())
	if key == "controls/use_map_approach" and _widgets.has("controls/approach_ms"):
		(_widgets["controls/approach_ms"][0] as HSlider).editable = not bool(value)
	# Keep widgets in sync when something else changes a value (reset, calibrator).
	if not _widgets.has(key):
		return
	var w: Array = _widgets[key]
	if w[0] is HSlider:
		var s: HSlider = w[0]
		if not is_equal_approx(s.value, float(value)):
			s.set_value_no_signal(float(value))
			for item in Settings.SCHEMA:
				if item["key"] == key and w[1] != null:
					(w[1] as Label).text = Settings.format_value(item, value)
	elif w[0] is CheckButton:
		(w[0] as CheckButton).set_pressed_no_signal(bool(value))
	elif w[0] is Array and not (w[0] as Array).is_empty() and (w[0] as Array)[0].has_meta("hex"):
		for b in w[0]:
			_style_swatch(b, String(b.get_meta("hex")).to_lower() == String(value).to_lower())
	elif w[0] is Array:
		var btns: Array = w[0]
		if int(value) < btns.size():
			(btns[int(value)] as Button).set_pressed_no_signal(true)
			for i in btns.size():
				(btns[i] as Button).set_pressed_no_signal(i == int(value))


func _action_row(title: String, desc: String, btn_text: String, accent: Color, cb: Callable) -> Control:
	var pc := _row_panel()
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	pc.add_child(h)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 0)
	h.add_child(v)
	v.add_child(UI.label(title, 18, P.ICE))
	var d := UI.label(desc, 13, P.STEEL)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(d)
	var b := UI.button(btn_text, 16, accent)
	b.custom_minimum_size.x = 110
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.pressed.connect(cb)
	h.add_child(b)
	return pc


func _career_row() -> Control:
	var p := ProfileManager.active()
	var pc := _row_panel()
	var v := VBoxContainer.new()
	pc.add_child(v)
	v.add_child(UI.label("Career — %s" % p["name"], 18, P.ICE))
	var g := GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", 24)
	v.add_child(g)
	for pair in [["Total PP", UI.format_pp(float(p["total_pp"]))], ["Rank", p["rank_tier"]],
			["Plays", str(int(p["play_count"]))], ["Hits", str(int(p["total_hits"]))],
			["Misses", str(int(p["total_misses"]))], ["Best Acc", "%.2f%%" % (float(p["best_accuracy"]) * 100.0)]]:
		var c := VBoxContainer.new()
		c.add_theme_constant_override("separation", -2)
		c.add_child(UI.label(pair[0], 12, P.STEEL))
		c.add_child(UI.label(pair[1], 17, P.ICE))
		g.add_child(c)
	return pc


func _calibrator_row() -> Control:
	var pc := _row_panel()
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	pc.add_child(v)
	v.add_child(UI.label("Tap to Calibrate", 18, P.ICE))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	v.add_child(h)
	_cal_start = UI.button("START", 17, P.MAGENTA)
	_cal_start.custom_minimum_size.x = 120
	_cal_start.pressed.connect(_start_calibration)
	h.add_child(_cal_start)
	_cal_tap = UI.button("TAP ON THE BEAT", 20, P.CYAN)
	_cal_tap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cal_tap.custom_minimum_size.y = 64
	_cal_tap.disabled = true
	_cal_tap.button_down.connect(_on_tap)
	h.add_child(_cal_tap)
	_cal_status = UI.label("Hit START and tap with the 16 clicks. Your average lands in Universal Offset.", 13, P.STEEL)
	_cal_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_cal_status)
	return pc


# ------------------------------------------------------------------ search + nav

func _filter(text: String) -> void:
	var q := text.strip_edges().to_lower()
	var visible_sections := {}
	for r in _rows:
		var show := q == "" or String(r["text"]).contains(q)
		(r["node"] as Control).visible = show
		if show:
			visible_sections[r["section"]] = true
	for id in _headers:
		(_headers[id] as Control).visible = visible_sections.has(id)


func _jump_to(id: String) -> void:
	_search.text = ""
	_filter("")
	# Wait for the container layout so header positions are real.
	await get_tree().process_frame
	await get_tree().process_frame
	if _headers.has(id):
		var target: Control = _headers[id]
		_scroll.scroll_vertical = int(target.position.y)
	for k in _rail:
		var b: Button = _rail[k]
		if k == id:
			b.add_theme_stylebox_override("normal", UI.accent_box(P.CYAN, 0.18, 12))
		else:
			b.add_theme_stylebox_override("normal", StyleBoxEmpty.new())


func close() -> void:
	if _closing:
		return
	_closing = true
	_cal_player.stop()
	Settings.save_settings()
	var tw := create_tween()
	tw.tween_property(_panel, "position:x", -_panel.size.x, 0.2).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(self, "modulate:a", 0.0, 0.18)
	tw.tween_callback(queue_free)


# ------------------------------------------------------------------ calibrator

func _audio_time() -> float:
	return _cal_player.get_playback_position() + AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency()


func _start_calibration() -> void:
	_cal_offsets.clear()
	_cal_running = true
	_cal_tap.disabled = false
	_cal_start.disabled = true
	_cal_status.text = "Listening... tap on every click."
	_cal_player.volume_db = Settings.linear_to_db_safe(maxf(float(Settings.get_value("audio/sfx_volume")), 0.5))
	_cal_player.play()


func _on_tap() -> void:
	if not _cal_running:
		return
	var t := _audio_time() - CAL_LEAD
	var k := roundi(t / CAL_INTERVAL)
	if k < 2 or k >= CAL_BEATS:
		return
	var err := t - k * CAL_INTERVAL
	if absf(err) < CAL_INTERVAL * 0.45:
		_cal_offsets.append(err)
		_cal_status.text = "Tap %d: %+d ms" % [_cal_offsets.size(), roundi(err * 1000.0)]


func _finish_calibration() -> void:
	_cal_running = false
	_cal_tap.disabled = true
	_cal_start.disabled = false
	if _cal_offsets.size() < 4:
		_cal_status.text = "Not enough taps. Try again."
		return
	var sorted := _cal_offsets.duplicate()
	sorted.sort()
	var trim := sorted.size() / 5
	var sum := 0.0
	var cnt := 0
	for i in range(trim, sorted.size() - trim):
		sum += sorted[i]
		cnt += 1
	var ms := clampi(roundi(sum / maxi(cnt, 1) * 1000.0), -200, 200)
	Settings.set_value("audio/offset_ms", ms)
	_cal_status.text = "Calibrated: %+d ms from %d taps (saved)." % [ms, _cal_offsets.size()]
