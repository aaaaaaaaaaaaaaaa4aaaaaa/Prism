## First-launch setup (about 20 seconds, skippable at every step):
## 1. pick how you aim, 2. tap 4 beats to set the audio offset, 3. name your profile.
extends Control

signal finished

const UI = preload("res://scripts/ui_theme.gd")
const P = preload("res://scripts/palette.gd")
const Sfx = preload("res://scripts/sfx.gd")

const BEATS := 8            # 4 count-in clicks, then 4 to tap on
const INTERVAL := 0.5       # 120 BPM
const LEAD := 0.8
const TAP_FROM := 4

const MODES := [
	[0, "TRACKPAD", "Drag anywhere. The cursor follows your thumb's motion, so it never covers the grid."],
	[1, "DIRECT", "The cursor sits under your finger. Swipe across the grid."],
	[2, "SIDE STICK", "A thumbstick on the right edge. Push to aim."],
]

var _step := 0
var _body: VBoxContainer
var _dots: Array[Control] = []
var _player: AudioStreamPlayer
var _taps: Array[float] = []
var _tap_running := false
var _tap_btn: Button
var _tap_status: Label
var _name_edit: LineEdit
var measured_offset_ms := 0
var _offset_set := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color(P.VOID, 0.97)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(cc)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UI.card_box(14, 0.98))
	panel.custom_minimum_size = Vector2(760, 440)
	cc.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 16)
	panel.add_child(col)
	var head := HBoxContainer.new()
	col.add_child(head)
	var dots := HBoxContainer.new()
	dots.add_theme_constant_override("separation", 8)
	dots.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dots.alignment = BoxContainer.ALIGNMENT_BEGIN
	head.add_child(dots)
	for i in 3:
		var d := Panel.new()
		d.custom_minimum_size = Vector2(28, 4)
		d.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		dots.add_child(d)
		_dots.append(d)
	var skip := UI.button("Skip setup", 15)
	skip.flat = true
	skip.pressed.connect(_finish)
	head.add_child(skip)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 14)
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(_body)
	_player = AudioStreamPlayer.new()
	_player.stream = Sfx.metronome(BEATS, INTERVAL, LEAD)
	_player.finished.connect(_end_taps)
	add_child(_player)
	UI.pop_in(panel)
	_show_step(0)


func _show_step(i: int) -> void:
	_step = i
	for k in _dots.size():
		_dots[k].add_theme_stylebox_override("panel", UI.flat_box(P.CYAN if k <= i else P.LINE_HI, 2))
	for c in _body.get_children():
		c.queue_free()
	match i:
		0:
			_mode_step()
		1:
			_sync_step()
		2:
			_name_step()


func _title(text: String, sub: String) -> void:
	_body.add_child(UI.label(text, 34, P.ICE))
	var s := UI.label(sub, 16, P.STEEL)
	s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(s)


func _mode_step() -> void:
	_title("How do you aim?", "Pick one. You can switch any time in Settings.")
	for m in MODES:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 74)
		var current := int(Settings.get_value("controls/mode")) == int(m[0])
		b.add_theme_stylebox_override("normal", UI.accent_box(P.CYAN, 0.2 if current else 0.0, 10, 0.9 if current else 0.0))
		b.add_theme_stylebox_override("hover", UI.accent_box(P.CYAN, 0.1, 10, 0.6))
		b.add_theme_stylebox_override("pressed", UI.accent_box(P.CYAN, 0.3, 10))
		var v := VBoxContainer.new()
		v.set_anchors_preset(Control.PRESET_FULL_RECT)
		v.offset_left = 18
		v.offset_top = 10
		v.offset_right = -14
		v.add_theme_constant_override("separation", 0)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(v)
		v.add_child(UI.label(m[1], 19, P.ICE))
		var d := UI.label(m[2], 14, P.STEEL)
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(d)
		var mode: int = m[0]
		b.pressed.connect(func() -> void:
			Settings.set_value("controls/mode", mode)
			_show_step(1))
		_body.add_child(b)


func _sync_step() -> void:
	_title("Tap the beat", "Four count-in clicks, then tap the big button on the next four. This sets your offset.")
	_tap_btn = UI.button("TAP", 28, P.CYAN)
	_tap_btn.custom_minimum_size = Vector2(0, 140)
	_tap_btn.button_down.connect(on_tap)
	_tap_btn.disabled = true
	_body.add_child(_tap_btn)
	_tap_status = UI.label("", 15, P.STEEL)
	_tap_status.add_theme_font_override("font", UI.tabular_font())
	_body.add_child(_tap_status)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_END
	_body.add_child(row)
	var go := UI.button("Start", 17, P.CYAN)
	go.custom_minimum_size.x = 140
	go.pressed.connect(start_taps)
	row.add_child(go)
	var next := UI.button("Next", 17)
	next.custom_minimum_size.x = 120
	next.pressed.connect(func() -> void:
		_player.stop()
		_show_step(2))
	row.add_child(next)
	_tap_status.text = "Press Start, then listen."


func start_taps() -> void:
	_taps.clear()
	_tap_running = true
	if _tap_btn:
		_tap_btn.disabled = false
	if _tap_status:
		_tap_status.text = "1 · 2 · 3 · 4 ... now tap"
	_player.volume_db = Settings.linear_to_db_safe(maxf(float(Settings.get_value("audio/sfx_volume")), 0.5))
	_player.play()


func _audio_time() -> float:
	return _player.get_playback_position() + AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency()


## Registers one tap at song time `t` (seconds from the stream start; defaults to now).
func on_tap(t: float = -1.0) -> void:
	if not _tap_running:
		return
	if t < 0.0:
		t = _audio_time()
	t -= LEAD
	var k := roundi(t / INTERVAL)
	if k < TAP_FROM or k >= BEATS:
		return
	var err := t - k * INTERVAL
	if absf(err) < INTERVAL * 0.45:
		_taps.append(err)
		if Settings.get_value("controls/haptics"):
			Input.vibrate_handheld(10)
		if _tap_status:
			_tap_status.text = "Tap %d/4   %+d ms" % [_taps.size(), roundi(err * 1000.0)]


func _end_taps() -> void:
	_tap_running = false
	if _tap_btn:
		_tap_btn.disabled = true
	apply_taps()


## Median tap error -> universal offset. Needs 3+ taps; returns true if applied.
func apply_taps() -> bool:
	if _taps.size() < 3:
		if _tap_status:
			_tap_status.text = "Missed a few. Press Start to try again, or Next to skip."
		return false
	var sorted := _taps.duplicate()
	sorted.sort()
	var med: float = sorted[sorted.size() / 2]
	measured_offset_ms = clampi(roundi(med * 1000.0), -200, 200)
	Settings.set_value("audio/offset_ms", measured_offset_ms)
	_offset_set = true
	if _tap_status:
		_tap_status.text = "Offset set: %+d ms. Nice." % measured_offset_ms
	return true


func _name_step() -> void:
	_title("Your name", "Shown on your profile and the local leaderboard.")
	_name_edit = LineEdit.new()
	_name_edit.text = String(ProfileManager.active().get("name", "Player"))
	_name_edit.max_length = 20
	_name_edit.custom_minimum_size = Vector2(0, 56)
	_name_edit.select_all_on_focus = true
	_name_edit.text_submitted.connect(func(_t: String) -> void: _finish())
	_body.add_child(_name_edit)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	_body.add_child(row)
	var done := UI.button("Let's play", 18, P.CYAN)
	done.custom_minimum_size.x = 180
	done.pressed.connect(_finish)
	row.add_child(done)


func _finish() -> void:
	_player.stop()
	if _name_edit != null and _name_edit.text.strip_edges() != "":
		var p := ProfileManager.active()
		if not p.is_empty() and String(p["name"]) != _name_edit.text.strip_edges():
			ProfileManager.rename(p["id"], _name_edit.text.strip_edges())
	Settings.set_value("meta/onboarded", true)
	Settings.save_settings()
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.2).set_trans(Tween.TRANS_EXPO)
	tw.tween_callback(func() -> void:
		finished.emit()
		queue_free())
