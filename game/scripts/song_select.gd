## Song select: map inspector (cover, stats, difficulty chips, preview scrubber,
## mods, PLAY, favourites, details / local leaderboard) and a searchable,
## colour-coded song list with filters, star slider and sorting.
extends Control

const UI = preload("res://scripts/ui_theme.gd")
const P = preload("res://scripts/palette.gd")
const Dev = preload("res://scripts/dev.gd")
const Rank = preload("res://scripts/RankCalculator.gd")

const FILTERS := ["All", "Favorites", "Downloaded", "Bundled"]
const SORTS := ["Title", "Artist", "Stars", "BPM", "Length", "Recently Played"]
const SPEEDS := [0.75, 1.0, 1.25, 1.5]

var shell: Node

# inspector
var _cover_slot: Control
var _title: Label
var _artist: Label
var _mapper: Label
var _diff_label: Label
var _stats_row: HBoxContainer
var _diff_chips: HBoxContainer
var _play_icon: Control
var _scrub: HSlider
var _time_now: Label
var _time_total: Label
var _fav_btn: Button
var _ranked_chip: Button
var _nf_chip: Button
var _speed_chip: Button
var _ctrl_chip: Button
var _tab_details: Button
var _tab_scores: Button
var _tab_body: VBoxContainer
var _play_btn: Button

# list
var _search: LineEdit
var _filter_chips: Array[Button] = []
var _sort: OptionButton
var _min_stars: HSlider
var _min_label: Label
var _list: VBoxContainer
var _empty: Label
var _cards := {}        # set_key -> {wrap: MarginContainer, button: Button}

var _preview: AudioStreamPlayer
var _scrubbing := false
var _preview_tween: Tween
var _current: Dictionary = {}


func _ready() -> void:
	_preview = AudioStreamPlayer.new()
	add_child(_preview)
	_build()
	SongLibrary.library_changed.connect(_on_library_changed)
	_rebuild_list()
	var sel := SongLibrary.selected()
	if not sel.is_empty():
		_select(sel, false)


func _exit_tree() -> void:
	_preview.stop()


# ------------------------------------------------------------------ layout

func _build() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	margin.add_child(row)
	row.add_child(_build_inspector())
	row.add_child(_build_list())


func _build_inspector() -> Control:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = 0.95
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)
	v.add_child(head)
	_cover_slot = Control.new()
	_cover_slot.custom_minimum_size = Vector2(132, 132)
	head.add_child(_cover_slot)
	var meta := VBoxContainer.new()
	meta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	meta.add_theme_constant_override("separation", 0)
	head.add_child(meta)
	_title = UI.label("", 28, P.ICE)
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title.clip_text = true
	meta.add_child(_title)
	_artist = UI.label("", 19, P.STEEL)
	_artist.clip_text = true
	meta.add_child(_artist)
	_mapper = UI.label("", 14, P.STEEL)
	_mapper.clip_text = true
	meta.add_child(_mapper)
	_diff_label = UI.label("", 17, P.CYAN)
	meta.add_child(_diff_label)
	_stats_row = HBoxContainer.new()
	_stats_row.add_theme_constant_override("separation", 14)
	meta.add_child(_stats_row)

	_diff_chips = HBoxContainer.new()
	_diff_chips.add_theme_constant_override("separation", 8)
	v.add_child(_diff_chips)

	# Preview scrubber
	var scrub_row := HBoxContainer.new()
	scrub_row.add_theme_constant_override("separation", 10)
	v.add_child(scrub_row)
	var pp_btn := Button.new()
	pp_btn.focus_mode = Control.FOCUS_NONE
	pp_btn.custom_minimum_size = Vector2(48, 44)
	var pp_center := CenterContainer.new()
	pp_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	pp_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pp_btn.add_child(pp_center)
	_play_icon = UI.icon("pause", 18, P.ICE)
	pp_center.add_child(_play_icon)
	pp_btn.pressed.connect(_toggle_preview)
	scrub_row.add_child(pp_btn)
	_time_now = UI.label("0:00", 15, P.STEEL)
	scrub_row.add_child(_time_now)
	_scrub = HSlider.new()
	_scrub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scrub.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_scrub.custom_minimum_size = Vector2(0, 36)
	_scrub.focus_mode = Control.FOCUS_NONE
	_scrub.step = 0.0
	_scrub.drag_started.connect(func() -> void: _scrubbing = true)
	_scrub.drag_ended.connect(func(_changed: bool) -> void:
		_scrubbing = false
		if _preview.stream != null:
			_preview.play(_scrub.value))
	scrub_row.add_child(_scrub)
	_time_total = UI.label("0:00", 15, P.STEEL)
	scrub_row.add_child(_time_total)

	# Mods (pre-run toggles)
	var mods := HFlowContainer.new()
	mods.add_theme_constant_override("h_separation", 8)
	mods.add_theme_constant_override("v_separation", 8)
	v.add_child(mods)
	_ranked_chip = UI.chip("RANKED", bool(Settings.get_value("play/ranked")), P.CYAN)
	_ranked_chip.toggled.connect(func(on: bool) -> void:
		Settings.set_value("play/ranked", on)
		_ranked_chip.text = "RANKED" if on else "CASUAL")
	_ranked_chip.text = "RANKED" if _ranked_chip.button_pressed else "CASUAL"
	mods.add_child(_ranked_chip)
	_nf_chip = UI.chip("NF", bool(Settings.get_value("play/no_fail")), P.GOLD)
	_nf_chip.toggled.connect(func(on: bool) -> void: Settings.set_value("play/no_fail", on))
	mods.add_child(_nf_chip)
	_speed_chip = UI.chip("", true, P.MAGENTA)
	_speed_chip.toggle_mode = false
	_speed_chip.pressed.connect(_cycle_speed)
	mods.add_child(_speed_chip)
	_update_speed_chip()
	_ctrl_chip = UI.chip("", true, Color("a54bff"))
	_ctrl_chip.toggle_mode = false
	_ctrl_chip.pressed.connect(func() -> void:
		Settings.set_value("controls/mode", (Settings.control_mode() + 1) % Settings.CONTROL_SHORT.size())
		_update_ctrl_chip())
	mods.add_child(_ctrl_chip)
	_update_ctrl_chip()
	var hd := UI.chip("HD", bool(Settings.get_value("play/hidden")), P.CYAN)
	hd.tooltip_text = "Hidden: notes fade out before they arrive (+6% PP)"
	hd.toggled.connect(func(on: bool) -> void: Settings.set_value("play/hidden", on))
	mods.add_child(hd)
	var mr := UI.chip("MR", bool(Settings.get_value("play/mirror")), P.CYAN)
	mr.tooltip_text = "Mirror: flips the map left to right"
	mr.toggled.connect(func(on: bool) -> void: Settings.set_value("play/mirror", on))
	mods.add_child(mr)
	var ctl := UI.icon_button("controls", "Controls", 15, P.ICE, 44)
	ctl.tooltip_text = "Joystick, sensitivity and control settings"
	ctl.pressed.connect(func() -> void: shell.open_settings("controls"))
	mods.add_child(ctl)
	if Dev.enabled():
		_add_dev_chips(mods)

	var play_row := HBoxContainer.new()
	play_row.add_theme_constant_override("separation", 10)
	v.add_child(play_row)
	_play_btn = UI.icon_button("play", "PLAY", 30, P.ICE, 70)
	_play_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UI.style_accent(_play_btn, P.CYAN)
	_play_btn.pressed.connect(_play)
	play_row.add_child(_play_btn)
	_fav_btn = UI.icon_button("heart_outline", "", 24, P.MAGENTA, 70)
	_fav_btn.custom_minimum_size.x = 76
	_fav_btn.pressed.connect(_toggle_fav)
	play_row.add_child(_fav_btn)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	v.add_child(tabs)
	var group := ButtonGroup.new()
	_tab_details = UI.chip("Details", true)
	_tab_details.button_group = group
	_tab_details.toggled.connect(func(_on: bool) -> void: _fill_tab())
	tabs.add_child(_tab_details)
	_tab_scores = UI.chip("Local Scores", false)
	_tab_scores.button_group = group
	_tab_scores.toggled.connect(func(_on: bool) -> void: _fill_tab())
	tabs.add_child(_tab_scores)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	_tab_body = VBoxContainer.new()
	_tab_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tab_body.add_theme_constant_override("separation", 6)
	scroll.add_child(_tab_body)
	return panel


func _build_list() -> Control:
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_stretch_ratio = 1.05
	v.add_theme_constant_override("separation", 8)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	v.add_child(top)
	_search = LineEdit.new()
	_search.placeholder_text = "Search maps, artists, mappers"
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.custom_minimum_size = Vector2(0, 46)
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_t: String) -> void: _rebuild_list())
	top.add_child(_search)
	_sort = OptionButton.new()
	_sort.focus_mode = Control.FOCUS_NONE
	_sort.custom_minimum_size = Vector2(190, 46)
	for s in SORTS:
		_sort.add_item("Sort: " + s)
	_sort.select(clampi(int(Settings.get_value("library/sort")), 0, SORTS.size() - 1))
	_sort.item_selected.connect(func(i: int) -> void:
		Settings.set_value("library/sort", i)
		_rebuild_list())
	top.add_child(_sort)
	var shuffle := UI.icon_button("restart", "Random", 15, P.ICE, 46)
	shuffle.tooltip_text = "Pick a random song from this list"
	shuffle.pressed.connect(_random_song)
	top.add_child(shuffle)

	var chips := HBoxContainer.new()
	chips.add_theme_constant_override("separation", 6)
	v.add_child(chips)
	var fgroup := ButtonGroup.new()
	var cur_filter := int(Settings.get_value("library/filter"))
	for i in FILTERS.size():
		var c := UI.chip(FILTERS[i], i == cur_filter, P.CYAN, 15)
		c.button_group = fgroup
		c.toggled.connect(func(on: bool) -> void:
			if on:
				Settings.set_value("library/filter", i)
				_rebuild_list())
		chips.add_child(c)
		_filter_chips.append(c)
	chips.add_child(UI.spacer())
	var star_ic := UI.icon("star", 16, P.GOLD)
	star_ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chips.add_child(star_ic)
	_min_label = UI.label("", 14, P.STEEL)
	_min_label.custom_minimum_size = Vector2(52, 0)
	chips.add_child(_min_label)
	_min_stars = HSlider.new()
	_min_stars.min_value = 0.0
	_min_stars.max_value = 9.0
	_min_stars.step = 0.5
	_min_stars.value = float(Settings.get_value("library/min_stars"))
	_min_stars.custom_minimum_size = Vector2(150, 40)
	_min_stars.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_min_stars.focus_mode = Control.FOCUS_NONE
	_min_stars.value_changed.connect(func(val: float) -> void:
		Settings.set_value("library/min_stars", val)
		_rebuild_list())
	chips.add_child(_min_stars)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 8)
	scroll.add_child(_list)
	_empty = UI.label("No maps here. Clear the search or grab some from the Hub.", 18, P.STEEL)
	_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_empty)
	return v


# ------------------------------------------------------------------ list

func _sets() -> Dictionary:
	var sets := {}
	for s in SongLibrary.songs:
		var k: String = s["set_key"]
		if not sets.has(k):
			sets[k] = []
		sets[k].append(s)
	return sets


func _rebuild_list() -> void:
	for c in _list.get_children():
		c.queue_free()
	_cards.clear()
	_min_label.text = "%.1f+" % _min_stars.value
	var q := _search.text.strip_edges().to_lower()
	var filter := int(Settings.get_value("library/filter"))
	var min_s := _min_stars.value
	var rows: Array = []
	var sets := _sets()
	var recent := {}
	var hist: Array = ProfileManager.active().get("history", [])
	for i in hist.size():
		var mid: String = hist[i]["map_id"]
		if not recent.has(mid):
			recent[mid] = i
	for k in sets:
		var diffs: Array = sets[k]
		var first: Dictionary = diffs[0]
		var max_s := 0.0
		var last_played := 99999
		for d in diffs:
			max_s = maxf(max_s, float(d["difficulty"]))
			last_played = mini(last_played, int(recent.get(d["id"], 99999)))
		if max_s < min_s:
			continue
		if q != "":
			var hay := ("%s %s %s %s" % [first["title"], first["artist"], first["creator"], first["source"]]).to_lower()
			if not hay.contains(q):
				continue
		match filter:
			1:
				if not ProfileManager.is_favorite(k):
					continue
			2:
				if not first["is_user"]:
					continue
			3:
				if first["is_user"]:
					continue
		rows.append({"key": k, "diffs": diffs, "first": first, "max": max_s, "recent": last_played})
	var sort := int(Settings.get_value("library/sort"))
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var fa: Dictionary = a["first"]
		var fb: Dictionary = b["first"]
		match sort:
			1:
				return String(fa["artist"]).naturalnocasecmp_to(fb["artist"]) < 0
			2:
				return float(a["max"]) < float(b["max"])
			3:
				return float(fa["bpm"]) < float(fb["bpm"])
			4:
				return int(fa["duration_ms"]) < int(fb["duration_ms"])
			5:
				return int(a["recent"]) < int(b["recent"])
		return String(fa["title"]).naturalnocasecmp_to(fb["title"]) < 0)
	for i in rows.size():
		var card := _make_card(rows[i])
		_list.add_child(card)
		if i < 14:   # first screenful glides in, staggered (expo ease-out)
			card.modulate.a = 0.0
			var inner: Control = card.get_child(0)
			inner.position.x = 28.0
			var tw := card.create_tween().set_parallel()
			tw.tween_property(card, "modulate:a", 1.0, 0.22).set_delay(i * 0.018)
			tw.tween_property(inner, "position:x", 0.0, 0.42).set_delay(i * 0.018).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	_empty.visible = rows.is_empty()
	_highlight_card()


func _make_card(r: Dictionary) -> Control:
	var first: Dictionary = r["first"]
	var col := UI.difficulty_color(float(r["max"]))
	var wrap := MarginContainer.new()
	wrap.add_theme_constant_override("margin_left", 30)
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 96)
	b.add_theme_stylebox_override("normal", _card_style(col, false))
	b.add_theme_stylebox_override("hover", _card_style(col, true))
	b.add_theme_stylebox_override("pressed", _card_style(col, true))
	wrap.add_child(b)
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 12
	row.offset_right = -14
	row.offset_top = 10
	row.offset_bottom = -10
	row.add_theme_constant_override("separation", 14)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(row)
	var cov := UI.song_cover(first, 72)
	cov.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(cov)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	v.add_theme_constant_override("separation", 1)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(v)
	var t := UI.label("%s - %s" % [first["artist"], first["title"]], 19, P.ICE)
	t.clip_text = true
	t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(t)
	var tag: String = first["genre"] if String(first["genre"]) != "" else first["source_tag"]
	var m := UI.label("Mapped by %s  ·  %s" % [first["creator"], tag], 14, P.ICE.darkened(0.25))
	m.clip_text = true
	v.add_child(m)
	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 3)
	srow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(srow)
	var stars := float(r["max"])
	for k in 5:
		var on := stars >= (k + 1) * 2.0 - 1.0
		srow.add_child(UI.icon("star", 14, col if on else Color(P.STEEL, 0.35)))
	var diffs: Array = r["diffs"]
	srow.add_child(UI.label("  %.2f stars  ·  %s  ·  %d diff%s" % [stars, UI.format_time(first["duration_ms"]),
		diffs.size(), "" if diffs.size() == 1 else "s"], 14, P.ICE.darkened(0.25)))
	if ProfileManager.is_favorite(r["key"]):
		var h := UI.icon("heart", 20, P.MAGENTA)
		h.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(h)
	var key: String = r["key"]
	b.pressed.connect(func() -> void: _on_card(key))
	_cards[key] = {"wrap": wrap, "button": b, "color": col}
	wrap.set_meta("set_key", key)
	return wrap


## Resting cards are plain charcoal with a 1px structural border; the difficulty
## colour stays in the stars and cover. The selected card takes the colour:
## tinted fill, coloured border and a 3px spine.
func _card_style(col: Color, active: bool) -> StyleBoxFlat:
	var sb := UI.glass_box(10, 0.97, 0.0)
	sb.bg_color = P.PANEL_SOLID.lerp(col, 0.16) if active else P.PANEL_SOLID
	sb.border_color = col if active else P.LINE
	sb.border_width_left = 3 if active else 1
	sb.content_margin_top = 0
	sb.content_margin_bottom = 0
	return sb


func _highlight_card() -> void:
	var key: String = _current.get("set_key", "")
	for k in _cards:
		var c: Dictionary = _cards[k]
		var on: bool = k == key
		var wrap: MarginContainer = c["wrap"]
		wrap.add_theme_constant_override("margin_left", 0 if on else 30)
		var b: Button = c["button"]
		b.add_theme_stylebox_override("normal", _card_style(c["color"], on))


func _on_card(key: String) -> void:
	if key == _current.get("set_key", ""):
		_play()  # tapping the active card again starts it
		return
	var diffs := SongLibrary.difficulties_of(key)
	if diffs.is_empty():
		return
	# Pick the difficulty closest to the current star level.
	var target := float(_current.get("difficulty", 4.0))
	var best: Dictionary = diffs[0]
	for d in diffs:
		if absf(float(d["difficulty"]) - target) < absf(float(best["difficulty"]) - target):
			best = d
	_select(best, true)


## Random pick among the songs currently listed (respects search, filters and stars).
func _random_song() -> void:
	var keys: Array = []
	for c in _list.get_children():
		if c.has_meta("set_key"):
			keys.append(c.get_meta("set_key"))
	if keys.is_empty():
		return
	var cur: String = _current.get("set_key", "")
	if keys.size() > 1:
		keys.erase(cur)
	_on_card(keys[randi() % keys.size()])


# ------------------------------------------------------------------ inspector

func _select(song: Dictionary, restart_preview: bool) -> void:
	var same_set: bool = song.get("set_key", "") == _current.get("set_key", "")
	_current = song
	SongLibrary.select_id(song["id"])
	for c in _cover_slot.get_children():
		c.queue_free()
	var cov := UI.song_cover(song, 132)
	_cover_slot.add_child(cov)
	_title.text = song["title"]
	_artist.text = song["artist"]
	var extra: PackedStringArray = []
	for k in ["genre", "song_source"]:
		if String(song.get(k, "")) != "":
			extra.append(song[k])
	extra.append(song["source_tag"])
	_mapper.text = "Mapped by %s  ·  %s" % [song["creator"], "  ·  ".join(extra)]
	var uni := String(song.get("title_unicode", ""))
	_title.tooltip_text = uni
	var stars := float(song["difficulty"])
	var col := UI.difficulty_color(stars)
	_diff_label.text = "< %s >" % song["version"]
	_diff_label.add_theme_color_override("font_color", col)
	for c in _stats_row.get_children():
		c.queue_free()
	_stat(_stats_row, "star", "%.2f" % stars, col)
	_stat(_stats_row, "maps", "%d notes" % int(song.get("note_count", 0)), P.ICE)
	_stat(_stats_row, "clock", UI.format_time(song["duration_ms"]), P.ICE)
	_stat(_stats_row, "audio", "%d BPM" % roundi(song["bpm"]), P.ICE)
	for c in _diff_chips.get_children():
		c.queue_free()
	var group := ButtonGroup.new()
	for d in SongLibrary.difficulties_of(song["set_key"]):
		var dc := UI.chip("%s  %.1f" % [d["version"], d["difficulty"]], d["id"] == song["id"], UI.difficulty_color(float(d["difficulty"])), 15)
		dc.button_group = group
		var dd: Dictionary = d
		dc.pressed.connect(func() -> void:
			if dd["id"] != _current.get("id", ""):
				_select(dd, false))
		_diff_chips.add_child(dc)
	var ap := find_child("ApproachLabel", true, false) as Label
	if ap:
		ap.text = "AR %d ms" % Settings.effective_approach_ms(int(song["approach_time_ms"]))
	_update_fav()
	_fill_tab()
	_highlight_card()
	if restart_preview or not same_set or _preview.stream == null:
		_start_preview(song)


func _stat(parent: Control, icon_name: String, text: String, col: Color) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 4)
	var ic := UI.icon(icon_name, 15, col)
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(ic)
	h.add_child(UI.label(text, 15, col))
	parent.add_child(h)


func _fill_tab() -> void:
	for c in _tab_body.get_children():
		c.queue_free()
	if _current.is_empty():
		return
	if _tab_scores.button_pressed:
		var rows := ProfileManager.leaderboard(_current["id"])
		if rows.is_empty():
			_tab_body.add_child(UI.label("No scores yet.", 16, P.STEEL))
		for i in rows.size():
			_tab_body.add_child(_score_row(i + 1, rows[i]))
		return
	var best := ProfileManager.best_for(_current["id"])
	var lines := [
		["Source", String(_current["source"]) if String(_current["source"]) != "" else _current["source_tag"]],
		["Approach", "%d ms (map: %d ms)" % [Settings.effective_approach_ms(int(_current["approach_time_ms"])), int(_current["approach_time_ms"])]],
		["Your best", "—" if best.is_empty() else "%s  ·  %.2f%%  ·  %d  ·  %s" % [best.get("best_grade", "-"), float(best.get("best_accuracy", 0)) * 100.0, int(best.get("best_score", 0)), UI.format_pp(float(best.get("best_pp", 0)))]],
		["Plays", str(int(best.get("plays", 0)))],
		["PP if SS", UI.format_pp(Rank.play_pp(float(_current["difficulty"]), 1.0, int(_current.get("note_count", 0)), int(_current.get("note_count", 0)), "SS", _speed()))],
	]
	for l in lines:
		var r := HBoxContainer.new()
		var k := UI.label(l[0], 15, P.STEEL)
		k.custom_minimum_size = Vector2(110, 0)
		r.add_child(k)
		var val := UI.label(l[1], 15, P.ICE)
		val.clip_text = true
		val.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r.add_child(val)
		_tab_body.add_child(r)


func _score_row(rank: int, r: Dictionary) -> Control:
	var pc := PanelContainer.new()
	var sb := UI.glass_box(10, 0.55, 0.4 if r.get("is_active", false) else 0.1)
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	sb.content_margin_left = 10
	pc.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	pc.add_child(h)
	var n := UI.label("#%d" % rank, 16, P.STEEL)
	n.custom_minimum_size = Vector2(34, 0)
	h.add_child(n)
	h.add_child(UI.avatar(r["profile"], r["badge_color"], 28))
	var name_l := UI.label(r["profile"], 15, P.ICE)
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_l.clip_text = true
	h.add_child(name_l)
	h.add_child(UI.label("%dx" % int(r["max_combo"]), 14, P.STEEL))
	h.add_child(UI.label("%.2f%%" % (float(r["accuracy"]) * 100.0), 14, P.ICE))
	h.add_child(UI.label("%07d" % int(r["score"]), 15, P.ICE))
	var g := UI.label(String(r["grade"]), 16, UI.grade_color(String(r["grade"])))
	g.custom_minimum_size = Vector2(30, 0)
	h.add_child(g)
	h.add_child(UI.label("%.0f pp" % float(r["pp"]) if r.get("ranked", true) else "casual", 13, P.STEEL))
	return pc


# ------------------------------------------------------------------ preview + actions

func _start_preview(song: Dictionary) -> void:
	_preview.stop()
	var stream := SongLibrary.load_stream(song)
	if stream == null:
		_preview.stream = null
		return
	_preview.stream = stream
	var length := stream.get_length()
	_scrub.max_value = maxf(length, 1.0)
	_time_total.text = UI.format_time(int(length * 1000.0))
	var start := float(song["preview_ms"]) / 1000.0
	if start < 0.0 or start > length - 5.0:
		start = length * 0.35
	_preview.volume_db = -40.0
	_preview.play(start)
	if _preview_tween:
		_preview_tween.kill()
	_preview_tween = create_tween()
	_preview_tween.tween_property(_preview, "volume_db", Settings.music_db() - 2.0, 0.8)
	_play_icon.set("icon", "pause")


func _toggle_preview() -> void:
	if _preview.stream == null:
		return
	if _preview.playing and not _preview.stream_paused:
		_preview.stream_paused = true
		_play_icon.set("icon", "play")
	else:
		if not _preview.playing:
			_preview.play(_scrub.value)
		_preview.stream_paused = false
		_play_icon.set("icon", "pause")


func _process(_delta: float) -> void:
	if _preview.playing and not _scrubbing:
		var pos := _preview.get_playback_position()
		_scrub.set_value_no_signal(pos)
		_time_now.text = UI.format_time(int(pos * 1000.0))


func _speed() -> float:
	return float(Settings.get_value("play/speed"))


func _cycle_speed() -> void:
	var i := SPEEDS.find(_speed())
	Settings.set_value("play/speed", SPEEDS[(i + 1) % SPEEDS.size()] if i >= 0 else 1.0)
	_update_speed_chip()
	_fill_tab()


func _update_speed_chip() -> void:
	var s := _speed()
	_speed_chip.text = "SPEED %.2fx" % s
	var on := not is_equal_approx(s, 1.0)
	_speed_chip.add_theme_stylebox_override("normal", UI.accent_box(P.MAGENTA if on else P.STEEL, 0.25 if on else 0.08, 22, 0.6 if on else 0.35))
	_speed_chip.add_theme_color_override("font_color", P.ICE if on else P.STEEL)


func _update_ctrl_chip() -> void:
	_ctrl_chip.text = "CTRL: " + Settings.CONTROL_SHORT[clampi(Settings.control_mode(), 0, Settings.CONTROL_SHORT.size() - 1)]


func _toggle_fav() -> void:
	if _current.is_empty():
		return
	ProfileManager.toggle_favorite(_current["set_key"])
	_update_fav()
	if int(Settings.get_value("library/filter")) == 1:
		_rebuild_list()


func _update_fav() -> void:
	var on := ProfileManager.is_favorite(_current.get("set_key", ""))
	for c in _fav_btn.get_children():
		for ic in c.get_children():
			ic.set("icon", "heart" if on else "heart_outline")


func _play() -> void:
	if _current.is_empty():
		return
	_preview.stop()
	shell.start_game(_current, {
		"ranked": bool(Settings.get_value("play/ranked")),
		"no_fail": bool(Settings.get_value("play/no_fail")),
		"speed": _speed(),
		"control_mode": Settings.control_mode(),
		"hidden": bool(Settings.get_value("play/hidden")),
		"mirror": bool(Settings.get_value("play/mirror")),
	}.merged(Dev.run_mods()))


## Dev build only: autoplay bot, clean (HUD-less) showcase and start point.
func _add_dev_chips(parent: Control) -> void:
	var gold := P.GOLD
	var auto := UI.chip("AUTO", Dev.auto_play, gold)
	auto.tooltip_text = "Autoplay: a perfect bot plays the map (never saved)"
	auto.toggled.connect(func(on: bool) -> void: Dev.auto_play = on)
	parent.add_child(auto)
	var clean := UI.chip("CLEAN", Dev.clean_hud, gold)
	clean.tooltip_text = "Hide the whole HUD for recordings (tap or Back pauses)"
	clean.toggled.connect(func(on: bool) -> void: Dev.clean_hud = on)
	parent.add_child(clean)
	var start := UI.chip("", true, gold)
	start.toggle_mode = false
	var label_start := func() -> void:
		start.text = "FROM START" if Dev.start_at <= 0.0 else "FROM %d%%" % roundi(Dev.start_at * 100.0)
	label_start.call()
	start.tooltip_text = "Start the run part-way into the song"
	start.pressed.connect(func() -> void:
		Dev.next_start_step()
		label_start.call())
	parent.add_child(start)


func _on_library_changed() -> void:
	_rebuild_list()
	if not SongLibrary.selected().is_empty():
		_select(SongLibrary.selected(), false)
