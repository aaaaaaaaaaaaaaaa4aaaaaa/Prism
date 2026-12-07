## Song select screen: glassy landscape layout with live audio preview.
extends Control

signal play_requested(song: Dictionary)

const P = preload("res://scripts/palette.gd")
const UI = preload("res://scripts/ui_theme.gd")
const SettingsPanelScene := preload("res://scenes/settings_panel.tscn")

var _list: VBoxContainer
var _cards: Array[Button] = []
var _title: Label
var _artist: Label
var _stats: Label
var _diff_label: Label
var _pips: HBoxContainer
var _play: Button
var _preview: AudioStreamPlayer
var _preview_tween: Tween
var _settings_panel: Control = null
var _bg_time := 0.0
var _bg: ColorRect


func _ready() -> void:
	theme = UI.make_theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build()
	_preview = AudioStreamPlayer.new()
	add_child(_preview)
	_populate()


func _build() -> void:
	_bg = ColorRect.new()
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/menu_bg.gdshader")
	_bg.material = mat
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 36 if side in ["left", "right"] else 26)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 18)
	margin.add_child(root)

	# Header
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 16)
	root.add_child(header)
	var logo := UI.label("P R I S M", 40, P.CYAN)
	header.add_child(logo)
	var sub := UI.label("aim  ·  rhythm  ·  tunnel", 18, P.STEEL)
	sub.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(sub)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	var rescan := UI.button("RESCAN", 18)
	rescan.pressed.connect(func() -> void:
		SongLibrary.scan()
		_populate())
	header.add_child(rescan)
	var settings_btn := UI.button("SETTINGS", 18)
	settings_btn.pressed.connect(_open_settings)
	header.add_child(settings_btn)

	# Body
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 22)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body)

	var list_panel := PanelContainer.new()
	list_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_panel.size_flags_stretch_ratio = 1.1
	body.add_child(list_panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list_panel.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 10)
	scroll.add_child(_list)

	var detail := PanelContainer.new()
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(detail)
	var dv := VBoxContainer.new()
	dv.add_theme_constant_override("separation", 12)
	detail.add_child(dv)
	dv.add_child(UI.label("NOW SELECTED", 15, P.STEEL))
	_title = UI.label("", 38, P.ICE)
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dv.add_child(_title)
	_artist = UI.label("", 24, P.STEEL)
	_artist.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dv.add_child(_artist)
	_stats = UI.label("", 20, P.ICE)
	dv.add_child(_stats)
	var diff_row := HBoxContainer.new()
	diff_row.add_theme_constant_override("separation", 12)
	dv.add_child(diff_row)
	_diff_label = UI.label("", 22, P.ICE)
	diff_row.add_child(_diff_label)
	_pips = HBoxContainer.new()
	_pips.add_theme_constant_override("separation", 5)
	_pips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	diff_row.add_child(_pips)
	var grow := Control.new()
	grow.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dv.add_child(grow)
	var hint := UI.label("Drag anywhere to steer the cursor. Touch the magenta notes as they reach the grid.", 16, P.STEEL)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dv.add_child(hint)
	_play = UI.button("PLAY", 34, P.CYAN)
	_play.custom_minimum_size = Vector2(0, 84)
	_play.pressed.connect(_on_play)
	dv.add_child(_play)


func _populate() -> void:
	for c in _list.get_children():
		c.queue_free()
	_cards.clear()
	if SongLibrary.songs.is_empty():
		_list.add_child(UI.label("No beatmaps found.", 22, P.STEEL))
		_play.disabled = true
		return
	_play.disabled = false
	for i in SongLibrary.songs.size():
		var song: Dictionary = SongLibrary.songs[i]
		var card := UI.button("", 20)
		card.alignment = HORIZONTAL_ALIGNMENT_LEFT
		card.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		card.clip_text = true
		card.custom_minimum_size = Vector2(0, 74)
		card.text = "%s\n%s   ·   %d BPM   ·   %.1f" % [song["title"], song["artist"], roundi(song["bpm"]), song["difficulty"]]
		card.pressed.connect(_select.bind(i))
		_list.add_child(card)
		_cards.append(card)
	_select(SongLibrary.selected_index)


func _select(i: int) -> void:
	if SongLibrary.songs.is_empty():
		return
	if i == SongLibrary.selected_index and _preview.playing and _title.text != "":
		_on_play()  # tapping the selected card again starts it
		return
	SongLibrary.selected_index = i
	var song: Dictionary = SongLibrary.songs[i]
	for k in _cards.size():
		var on := k == i
		_cards[k].add_theme_stylebox_override("normal", UI.accent_box(P.CYAN, 0.14) if on else UI.glass_box(14))
		_cards[k].add_theme_color_override("font_color", P.CYAN if on else P.ICE)
	_title.text = song["title"]
	_artist.text = song["artist"]
	var notes: Array = song["notes"]
	_stats.text = "%d BPM    %d notes    %s" % [roundi(song["bpm"]), notes.size(), UI.format_time(song["duration_ms"])]
	var stars: float = song["difficulty"]
	_diff_label.text = "DIFFICULTY  %.1f" % stars
	_diff_label.add_theme_color_override("font_color", UI.difficulty_color(stars))
	for c in _pips.get_children():
		c.queue_free()
	for k in 10:
		var pip := ColorRect.new()
		pip.custom_minimum_size = Vector2(14, 14)
		var lit := float(k) < stars - 0.25
		pip.color = UI.difficulty_color(float(k + 1)) if lit else Color(P.STEEL, 0.2)
		_pips.add_child(pip)
	_start_preview(song)


func _start_preview(song: Dictionary) -> void:
	var stream := SongLibrary.load_stream(song)
	_preview.stop()
	if stream == null:
		return
	_preview.stream = stream
	var start := float(song["preview_ms"]) / 1000.0
	if start < 0.0:
		start = stream.get_length() * 0.35
	_preview.volume_db = -40.0
	_preview.play(start)
	if _preview_tween:
		_preview_tween.kill()
	_preview_tween = create_tween()
	_preview_tween.tween_property(_preview, "volume_db", Settings.linear_to_db_safe(Settings.music_volume * 0.8), 0.8)


func _on_play() -> void:
	var song := SongLibrary.selected()
	if song.is_empty():
		return
	_preview.stop()
	play_requested.emit(song)


func _open_settings() -> void:
	if _settings_panel != null:
		return
	_settings_panel = SettingsPanelScene.instantiate()
	_settings_panel.closed.connect(func() -> void:
		_settings_panel.queue_free()
		_settings_panel = null
		_preview.volume_db = Settings.linear_to_db_safe(Settings.music_volume * 0.8))
	_preview.volume_db = -30.0
	add_child(_settings_panel)


func handle_back() -> bool:
	if _settings_panel != null:
		_settings_panel.close()
		return true
	return false
