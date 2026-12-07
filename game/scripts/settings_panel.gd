## Settings overlay: offset calibration, sensitivity, approach time, control mode.
extends Control

signal closed

const P = preload("res://scripts/palette.gd")
const UI = preload("res://scripts/ui_theme.gd")
const Sfx = preload("res://scripts/sfx.gd")

const CAL_BEATS := 16
const CAL_INTERVAL := 0.5
const CAL_LEAD := 1.0

var _offset_slider: HSlider
var _offset_value: Label
var _sens_value: Label
var _approach_slider: HSlider
var _approach_value: Label
var _cal_player: AudioStreamPlayer
var _cal_button: Button
var _tap_button: Button
var _cal_status: Label
var _cal_running := false
var _cal_offsets: Array[float] = []


func _ready() -> void:
	theme = UI.make_theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(P.VOID, 0.82)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UI.glass_box(22, 0.92, 0.25))
	panel.custom_minimum_size = Vector2(980, 0)
	center.add_child(panel)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(940, 560)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 14)
	scroll.add_child(v)

	var head := HBoxContainer.new()
	v.add_child(head)
	head.add_child(UI.label("SETTINGS", 30, P.CYAN))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	var done := UI.button("DONE", 20, P.CYAN)
	done.pressed.connect(close)
	head.add_child(done)

	# --- Control mode
	v.add_child(_section("CONTROL MODE"))
	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 12)
	v.add_child(mode_row)
	var group := ButtonGroup.new()
	var names := ["Relative Trackpad", "Direct Touch"]
	for i in names.size():
		var b := UI.button(names[i], 20)
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = Settings.control_mode == i
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.toggled.connect(func(on: bool) -> void:
			if on:
				Settings.control_mode = i
				Settings.save_settings())
		mode_row.add_child(b)

	# --- Sensitivity
	v.add_child(_section("CURSOR SENSITIVITY  (trackpad mode)"))
	var sens := _slider_row(v, 0.5, 3.0, 0.05, Settings.sensitivity)
	_sens_value = sens[1]
	_sens_value.text = "%.2fx" % Settings.sensitivity
	(sens[0] as HSlider).value_changed.connect(func(val: float) -> void:
		Settings.sensitivity = val
		_sens_value.text = "%.2fx" % val
		Settings.save_settings())

	# --- Approach time
	v.add_child(_section("APPROACH TIME"))
	var use_map := CheckBox.new()
	use_map.text = "Use each beatmap's approach time"
	use_map.button_pressed = Settings.use_map_approach
	use_map.focus_mode = Control.FOCUS_NONE
	v.add_child(use_map)
	var ap := _slider_row(v, 300, 1500, 25, Settings.approach_time_ms)
	_approach_slider = ap[0]
	_approach_value = ap[1]
	_approach_value.text = "%d ms" % Settings.approach_time_ms
	_approach_slider.editable = not Settings.use_map_approach
	_approach_slider.value_changed.connect(func(val: float) -> void:
		Settings.approach_time_ms = int(val)
		_approach_value.text = "%d ms" % int(val)
		Settings.save_settings())
	use_map.toggled.connect(func(on: bool) -> void:
		Settings.use_map_approach = on
		_approach_slider.editable = not on
		Settings.save_settings())

	# --- Audio offset
	v.add_child(_section("AUDIO OFFSET  (positive if notes feel early)"))
	var off := _slider_row(v, -200, 200, 1, Settings.audio_offset_ms)
	_offset_slider = off[0]
	_offset_value = off[1]
	_offset_value.text = "%+d ms" % Settings.audio_offset_ms
	_offset_slider.value_changed.connect(func(val: float) -> void:
		Settings.audio_offset_ms = int(val)
		_offset_value.text = "%+d ms" % int(val)
		Settings.save_settings())

	var cal_row := HBoxContainer.new()
	cal_row.add_theme_constant_override("separation", 12)
	v.add_child(cal_row)
	_cal_button = UI.button("START TAP CALIBRATOR", 20, P.MAGENTA)
	_cal_button.pressed.connect(_start_calibration)
	cal_row.add_child(_cal_button)
	_tap_button = UI.button("TAP", 26, P.CYAN)
	_tap_button.custom_minimum_size = Vector2(220, 0)
	_tap_button.disabled = true
	_tap_button.button_down.connect(_on_tap)
	cal_row.add_child(_tap_button)
	_cal_status = UI.label("Tap along with the clicks; your average error becomes the offset.", 16, P.STEEL)
	_cal_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_cal_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cal_row.add_child(_cal_status)

	# --- Volume
	v.add_child(_section("MUSIC VOLUME"))
	var mv := _slider_row(v, 0.0, 1.0, 0.01, Settings.music_volume)
	(mv[1] as Label).text = "%d%%" % roundi(Settings.music_volume * 100.0)
	(mv[0] as HSlider).value_changed.connect(func(val: float) -> void:
		Settings.music_volume = val
		(mv[1] as Label).text = "%d%%" % roundi(val * 100.0)
		Settings.save_settings())
	v.add_child(_section("HIT SOUND VOLUME"))
	var fx := _slider_row(v, 0.0, 1.0, 0.01, Settings.sfx_volume)
	(fx[1] as Label).text = "%d%%" % roundi(Settings.sfx_volume * 100.0)
	(fx[0] as HSlider).value_changed.connect(func(val: float) -> void:
		Settings.sfx_volume = val
		(fx[1] as Label).text = "%d%%" % roundi(val * 100.0)
		Settings.save_settings())

	_cal_player = AudioStreamPlayer.new()
	_cal_player.stream = Sfx.metronome(CAL_BEATS, CAL_INTERVAL, CAL_LEAD)
	_cal_player.finished.connect(_finish_calibration)
	add_child(_cal_player)


func _section(text: String) -> Label:
	var l := UI.label(text, 15, P.STEEL)
	return l


func _slider_row(parent: Control, mn: float, mx: float, step: float, value: float) -> Array:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	parent.add_child(row)
	var s := HSlider.new()
	s.min_value = mn
	s.max_value = mx
	s.step = step
	s.value = value
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.custom_minimum_size = Vector2(0, 40)
	s.focus_mode = Control.FOCUS_NONE
	row.add_child(s)
	var l := UI.label("", 20, P.ICE)
	l.custom_minimum_size = Vector2(110, 0)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(l)
	return [s, l]


func _audio_time() -> float:
	return _cal_player.get_playback_position() + AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency()


func _start_calibration() -> void:
	_cal_offsets.clear()
	_cal_running = true
	_tap_button.disabled = false
	_cal_button.disabled = true
	_cal_status.text = "Listening... tap on every click."
	_cal_player.volume_db = Settings.linear_to_db_safe(maxf(Settings.sfx_volume, 0.5))
	_cal_player.play()


func _on_tap() -> void:
	if not _cal_running:
		return
	var t := _audio_time() - CAL_LEAD
	var k := roundi(t / CAL_INTERVAL)
	if k < 2 or k >= CAL_BEATS:
		return  # ignore the first couple of beats while the player finds the groove
	var err := t - k * CAL_INTERVAL
	if absf(err) < CAL_INTERVAL * 0.45:
		_cal_offsets.append(err)
		_cal_status.text = "Tap %d: %+d ms" % [_cal_offsets.size(), roundi(err * 1000.0)]


func _finish_calibration() -> void:
	_cal_running = false
	_tap_button.disabled = true
	_cal_button.disabled = false
	if _cal_offsets.size() < 4:
		_cal_status.text = "Not enough taps. Try again."
		return
	var sorted := _cal_offsets.duplicate()
	sorted.sort()
	# Trimmed mean drops the outliers on either side.
	var trim := sorted.size() / 5
	var sum := 0.0
	var cnt := 0
	for i in range(trim, sorted.size() - trim):
		sum += sorted[i]
		cnt += 1
	var ms := roundi(sum / maxi(cnt, 1) * 1000.0)
	ms = clampi(ms, -200, 200)
	_offset_slider.value = ms
	_cal_status.text = "Calibrated: %+d ms from %d taps." % [ms, _cal_offsets.size()]


func close() -> void:
	_cal_player.stop()
	Settings.save_settings()
	closed.emit()
