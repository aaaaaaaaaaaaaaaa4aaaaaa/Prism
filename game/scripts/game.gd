## Gameplay: audio-synced notes on the shared Stage, judgement, health, HUD,
## pause overlay and results (with PP + rank progress).
extends Node

signal exit_requested
signal retry_requested

const P = preload("res://scripts/palette.gd")
const UI = preload("res://scripts/ui_theme.gd")
const Sfx = preload("res://scripts/sfx.gd")
const Rank = preload("res://scripts/RankCalculator.gd")
const StageScript = preload("res://scripts/stage.gd")
const JoystickScript = preload("res://scripts/joystick.gd")
const Dev = preload("res://scripts/dev.gd")

enum State { PREROLL, PLAYING, FINISHED }
enum NoteState { PENDING, HIT, MISSED, HOLDING }

const HOLD_RELEASE_GRACE := 0.15   # seconds the cursor may leave a hold before it breaks

const CURSOR_LIMIT := 1.75
const EARLY_TOLERANCE := 0.018

## Song dictionary from SongLibrary (set before adding to the tree).
var song: Dictionary = {}
## {ranked: bool, no_fail: bool, speed: float}
var mods: Dictionary = {"ranked": true, "no_fail": false, "speed": 1.0}

var stage: StageScript
var _state := State.PREROLL
var _paused := false
var _failed := false
var _notes: Array[Dictionary] = []
var _note_state := PackedByteArray()
var _note_mesh: Array = []
var _active: Array[int] = []
var _next_spawn := 0
var _approach := 0.75
var _offset := 0.0
var _preroll := 1.5
var _last_audio_time := -100.0
var _finish_timer := -1.0
var _bpm := 120.0
var _clock := 0.0
var _speed := 1.0
var _hit_window := 0.13
var _perfect := 0.05
var _great := 0.09
var _haptics := true
var _hit_half := 0.62
var _mode := 0
var _pad_was_active := false
var _offsets: Array[float] = []    # hit timing (s, real time) for the results breakdown
var _fail_tween: Tween
var _joy: JoystickScript
var _counters_label: Label

var _cursor := Vector2.ZERO
var _aim := Vector2.ZERO          # raw aim from input; _cursor glides toward it (cursor smoothing)
var _smooth_k := 60.0
var _miss_flash_amt := 1.0
var _direct_target := Vector2.ZERO
var _has_direct_target := false

var _score := 0
var _combo := 0
var _max_combo := 0
var _acc_points := 0
var _judged := 0
var _health := 1.0
var _counts := {"perfect": 0, "great": 0, "ok": 0, "miss": 0, "hold": 0, "hold_total": 0}
var _total_judgments := 0
var _hold_mesh := {}     # note index -> MeshInstance3D
var _hold_out := {}      # note index -> seconds the cursor has been off the hold
var _hidden := false
# Dev build: autoplay bot, clean HUD, start part-way through the song.
var _auto := false
var _clean := false
var _start_s := 0.0
var _auto_i := 0
var _auto_from := Vector2.ZERO
var _auto_from_t := -1.0

var _music: AudioStreamPlayer
var _hit_player: AudioStreamPlayer
var _hold_player: AudioStreamPlayer
var _miss_player: AudioStreamPlayer

var _hud: Control
var _score_label: Label
var _acc_label: Label
var _grade_label: Label
var _combo_label: Label
var _judge_label: Label
var _progress: ProgressBar
var _health_bar: ProgressBar
var _flash_rect: ColorRect
var _error_bar: HitErrorBar
var _ms_label: Label
var _pause_overlay: Control = null
var _results_overlay: Control = null
var _judge_tween: Tween
var _outro_tween: Tween
var _outro_started := false
var _outro_rect: ColorRect
var _skip_btn: Button
var _audio_failed := false
var _count_label: Label = null
var _count_tween: Tween
var _offset_hint_ms := 0
var _hud_widgets: Array = []      # HUD children (not overlays) faded by the outro / CLEAN mode
var _combo_tween: Tween


func _ready() -> void:
	stage = StageScript.new()
	add_child(stage)
	_load_song()
	_build_audio()
	_build_hud()
	stage.set_cover(SongLibrary.cover_texture(song))
	if _audio_failed:
		_paused = true
		UI.toast(_hud, "This song's audio won't decode. Re-download it from the Hub.", P.CRIMSON)
		get_tree().create_timer(2.2).timeout.connect(func() -> void: exit_requested.emit())


# ---------------------------------------------------------------- setup

func _load_song() -> void:
	var mirror := bool(mods.get("mirror", false))
	_hidden = bool(mods.get("hidden", false))
	if Dev.enabled():
		_auto = bool(mods.get("auto", false))
		_clean = bool(mods.get("clean", false))
		var src: Array = song.get("notes", [])
		var frac := clampf(float(mods.get("start_at", 0.0)), 0.0, 0.9)
		if frac > 0.0 and not src.is_empty():
			_start_s = maxf(0.0, float(src[-1]["t"]) * frac)
	for n in song.get("notes", []):
		if _start_s > 0.0 and float(n["t"]) < _start_s + 1.0:
			continue
		var nn: Dictionary = n.duplicate()
		if mirror:
			nn["x"] = 2.0 - float(nn["x"])
		_notes.append(nn)
	_total_judgments = _notes.size()
	for n in _notes:
		if float(n.get("h", 0.0)) > 0.0:
			_total_judgments += 1
			_counts["hold_total"] += 1
	_note_state.resize(_notes.size())
	_note_state.fill(NoteState.PENDING)
	_note_mesh.resize(_notes.size())
	_speed = clampf(float(mods.get("speed", 1.0)), 0.5, 2.0)
	# Approach, windows and latency are felt in real time; the song clock runs at _speed.
	_approach = Settings.effective_approach_ms(int(song.get("approach_time_ms", 750))) / 1000.0 * _speed
	_offset = Settings.offset_ms() / 1000.0 * _speed
	_hit_window = int(Settings.get_value("controls/hit_window_ms")) / 1000.0 * _speed
	_perfect = _hit_window * 0.38
	_great = _hit_window * 0.7
	_haptics = bool(Settings.get_value("controls/haptics"))
	_hit_half = 0.5 + float(Settings.get_value("controls/hitbox"))
	_mode = int(mods.get("control_mode", Settings.control_mode()))
	# 0 -> near-instant (k=90/s), 1 -> very smooth (k=12/s).
	_miss_flash_amt = float(Settings.get_value("display/miss_flash"))
	_smooth_k = lerpf(90.0, 12.0, clampf(float(Settings.get_value("controls/smoothing")), 0.0, 1.0))
	_bpm = maxf(float(song.get("bpm", 120.0)), 1.0)
	_reset_preroll()


## Count-in before the music starts: long enough for the first note's approach.
func _reset_preroll() -> void:
	var first_t: float = _notes[0]["t"] if not _notes.is_empty() else _start_s + 2.0
	_preroll = clampf(_approach + 1.2 * _speed - (first_t - _start_s), 0.8, 4.0)
	_auto_i = 0
	_auto_from = Vector2.ZERO
	_auto_from_t = _start_s - 1.0


func _build_audio() -> void:
	_music = AudioStreamPlayer.new()
	_music.stream = SongLibrary.load_stream(song)
	if _music.stream == null and String(song.get("audio_path", "")) != "":
		# Corrupt audio: say so and back out instead of playing a silent map.
		_audio_failed = true
	_music.volume_db = Settings.music_db()
	_music.pitch_scale = _speed
	_music.finished.connect(_on_music_finished)
	add_child(_music)
	_hit_player = AudioStreamPlayer.new()
	_hit_player.stream = Sfx.hit_sound_style(int(Settings.get_value("audio/hit_sound")))
	_hold_player = AudioStreamPlayer.new()
	_hold_player.stream = Sfx.hold_done_sound() if _hit_player.stream != null else null
	_hold_player.volume_db = Settings.sfx_db() - 3.0
	add_child(_hold_player)
	_hit_player.max_polyphony = 6
	_hit_player.volume_db = Settings.sfx_db()
	add_child(_hit_player)
	_miss_player = AudioStreamPlayer.new()
	_miss_player.stream = Sfx.miss_sound()
	_miss_player.volume_db = Settings.sfx_db() - 2.0
	add_child(_miss_player)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_hud = Control.new()
	_hud.theme = UI.make_theme()
	_hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_hud)
	UiFx.apply_safe_area(_hud, 8.0)   # score, pause and joystick stay clear of cutouts

	_flash_rect = ColorRect.new()
	_flash_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash_rect.color = Color(P.CRIMSON, 0.0)
	_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_flash_rect)

	var top := VBoxContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.add_theme_constant_override("separation", 0)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(top)
	_progress = UI.progress(0.0, P.CYAN, 4)
	top.add_child(_progress)
	_health_bar = UI.progress(1.0, Color(P.MAGENTA, 0.85), 4)
	top.add_child(_health_bar)

	var info := VBoxContainer.new()
	info.position = Vector2(28, 20)
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_theme_constant_override("separation", 0)
	_hud.add_child(info)
	_score_label = UI.label("0000000", 34, P.ICE)
	info.add_child(_score_label)
	var acc_row := HBoxContainer.new()
	acc_row.add_theme_constant_override("separation", 10)
	acc_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(acc_row)
	_grade_label = UI.label("SS", 20, P.GOLD)
	acc_row.add_child(_grade_label)
	_acc_label = UI.label("100.00%", 20, P.STEEL)
	acc_row.add_child(_acc_label)
	var tags: PackedStringArray = []
	if not mods.get("ranked", true):
		tags.append("CASUAL")
	if mods.get("no_fail", false):
		tags.append("NF")
	if not is_equal_approx(_speed, 1.0):
		tags.append("%.2fx" % _speed)
	if mods.get("hidden", false):
		tags.append("HD")
	if mods.get("mirror", false):
		tags.append("MR")
	if _auto:
		tags.append("AUTO")
	if _start_s > 0.0:
		tags.append("FROM %d:%02d" % [int(_start_s) / 60, int(_start_s) % 60])
	var title := UI.label("%s  ·  %s [%s]%s" % [song.get("title", ""), song.get("artist", ""),
		song.get("version", ""), ("   " + " ".join(tags)) if not tags.is_empty() else ""], 15, P.STEEL)
	info.add_child(title)

	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 10)
	btns.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	btns.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	btns.offset_top = 20
	btns.offset_right = -24
	_hud.add_child(btns)
	var restart := UI.icon_button("restart", "", 22, P.ICE, 60)
	restart.pressed.connect(restart_run)
	btns.add_child(restart)
	var pause := UI.icon_button("pause", "", 22, P.ICE, 60)
	pause.pressed.connect(_pause)
	btns.add_child(pause)

	_combo_label = UI.label("", 46, P.ICE)
	_combo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_combo_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_combo_label.offset_left = -200
	_combo_label.offset_right = 200
	_combo_label.offset_top = -112
	_combo_label.offset_bottom = -50
	_combo_label.pivot_offset = Vector2(200, 31)
	_hud.add_child(_combo_label)

	_judge_label = UI.label("", 26, P.CYAN)
	_judge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_judge_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_judge_label.offset_left = -200
	_judge_label.offset_right = 200
	_judge_label.offset_top = 26
	_judge_label.offset_bottom = 64
	_judge_label.modulate.a = 0.0
	_hud.add_child(_judge_label)

	_error_bar = HitErrorBar.new()
	_error_bar.window = _hit_window / _speed
	_error_bar.perfect = _perfect / _speed
	_error_bar.great = _great / _speed
	_error_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_error_bar.offset_left = -170
	_error_bar.offset_right = 170
	_error_bar.offset_top = -34
	_error_bar.offset_bottom = -16
	_error_bar.visible = bool(Settings.get_value("display/hit_error_bar"))
	_hud.add_child(_error_bar)
	_ms_label = UI.label("", 15, P.STEEL)
	_ms_label.add_theme_font_override("font", UI.tabular_font())
	_ms_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ms_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_ms_label.offset_left = -80
	_ms_label.offset_right = 80
	_ms_label.offset_top = -58
	_ms_label.offset_bottom = -36
	_ms_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ms_label.visible = _error_bar.visible
	_hud.add_child(_ms_label)
	# Tabular (fixed-width) figures: score, accuracy, combo and ms never jitter.
	for num in [_score_label, _acc_label, _combo_label]:
		(num as Label).add_theme_font_override("font", UI.tabular_font())
	_acc_label.custom_minimum_size.x = 84
	_acc_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	_counters_label = UI.label("", 16, P.STEEL)
	_counters_label.add_theme_font_override("font", UI.tabular_font())
	_counters_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_counters_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_counters_label.offset_left = -260
	_counters_label.offset_right = -28
	_counters_label.offset_top = 92
	_counters_label.offset_bottom = 140
	_hud.add_child(_counters_label)

	_joy = JoystickScript.new()
	_joy.set_anchors_preset(Control.PRESET_FULL_RECT)
	_joy.configure()
	_joy.visible = _mode == Settings.ControlMode.JOYSTICK and not _auto
	_hud.add_child(_joy)
	_skip_btn = UI.button("SKIP INTRO  ›", 18, P.CYAN)
	_skip_btn.custom_minimum_size = Vector2(220, 56)
	_skip_btn.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_skip_btn.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_skip_btn.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_skip_btn.offset_bottom = -90
	_skip_btn.visible = false
	_skip_btn.pressed.connect(_skip_intro)
	_hud.add_child(_skip_btn)
	_outro_rect = ColorRect.new()
	_outro_rect.color = Color(P.VOID, 0.0)
	_outro_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_outro_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_outro_rect)
	_hud_widgets = _hud.get_children()
	_apply_hud_toggles()


func _apply_hud_toggles() -> void:
	_score_label.visible = bool(Settings.get_value("hud/score"))
	_acc_label.visible = bool(Settings.get_value("hud/accuracy"))
	_grade_label.visible = bool(Settings.get_value("hud/grade"))
	_combo_label.visible = bool(Settings.get_value("hud/combo"))
	_counters_label.visible = bool(Settings.get_value("hud/counters"))
	_progress.visible = bool(Settings.get_value("hud/progress"))
	_health_bar.visible = _progress.visible
	_judge_label.visible = bool(Settings.get_value("hud/judgements"))
	if _clean:   # dev showcase: nothing but the tunnel (tap or Back pauses); menus still show
		for w in _hud_widgets:
			if w != _outro_rect:
				(w as CanvasItem).visible = false


# ---------------------------------------------------------------- timing

func _audio_time() -> float:
	if _state == State.PREROLL:
		return _start_s - _preroll
	if _music.stream == null:
		return _clock
	if not _music.playing:
		return _last_audio_time
	var t := _music.get_playback_position() + (AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency()) * _speed
	_last_audio_time = maxf(t, _last_audio_time)  # never run backwards
	return _last_audio_time


func _song_time() -> float:
	return _audio_time() - _offset


# ---------------------------------------------------------------- loop

func _process(delta: float) -> void:
	if _paused:
		return
	var sd := delta * _speed
	if _state == State.PREROLL:
		_preroll -= sd
		if _preroll <= 0.0:
			_preroll = 0.0
			_state = State.PLAYING
			_last_audio_time = _start_s
			_clock = _start_s
			if _music.stream != null:
				_music.play(_start_s)
	if _state == State.PLAYING:
		_clock += sd
	var t := _song_time()
	_update_cursor(delta)
	if _state == State.FINISHED:
		_clear_notes()
	else:
		_update_notes(t)
	stage.update_fx(delta, t, _bpm)
	_flash_rect.color = Color(P.CRIMSON, stage.miss_flash_amount() * 0.18 * _miss_flash_amt)
	_update_hud(t)
	_skip_btn.visible = _can_skip(t)
	if _state == State.PLAYING and _finish_timer < 0.0 and _judged >= _total_judgments:
		_start_outro(0.5)
	_tail_fade()
	if _finish_timer > 0.0:
		_finish_timer -= delta
		if _finish_timer <= 0.0:
			_finish()


func _update_cursor(delta: float) -> void:
	if _auto:
		_cursor = _auto_target(_song_time())
		_aim = _cursor
		stage.set_cursor(_cursor, delta)
		return
	var sens := Settings.sensitivity()
	if _mode == Settings.ControlMode.DIRECT and _has_direct_target:
		_aim = _direct_target
	elif _mode == Settings.ControlMode.JOYSTICK:
		_aim = _apply_stick(_aim, _joy.value, _joy.active, sens, delta)
	# Physical controller: left stick (works alongside any touch mode).
	if bool(Settings.get_value("controls/gamepad")) and not Input.get_connected_joypads().is_empty():
		var dev: int = Input.get_connected_joypads()[0]
		var raw := Vector2(Input.get_joy_axis(dev, JOY_AXIS_LEFT_X), -Input.get_joy_axis(dev, JOY_AXIS_LEFT_Y))
		var v := JoystickScript.shape(raw, maxf(float(Settings.get_value("controls/joy_deadzone")), 0.12), float(Settings.get_value("controls/joy_curve")))
		if v != Vector2.ZERO or _pad_was_active:
			_aim = _apply_stick(_aim, v, true, sens, delta)
		_pad_was_active = v != Vector2.ZERO
	_aim = _aim.clamp(Vector2(-CURSOR_LIMIT, -CURSOR_LIMIT), Vector2(CURSOR_LIMIT, CURSOR_LIMIT))
	# Touch events arrive at uneven times; easing toward the aim every frame removes
	# the jitter. Smoothing 0 = raw, higher = silkier (a few ms of glide).
	_cursor = _cursor.lerp(_aim, 1.0 - exp(-delta * _smooth_k))
	stage.set_cursor(_cursor, delta)


## Autoplay bot: glide from the last note to the next one with an eased curve,
## arriving a little early, and sit on hold notes until their beam ends.
func _auto_target(t: float) -> Vector2:
	for idx in _active:
		if _note_state[idx] == NoteState.HOLDING:
			var hn: Dictionary = _notes[idx]
			_auto_from = _note_pos(hn)
			_auto_from_t = float(hn["t"]) + float(hn.get("h", 0.0))
			return _auto_from
	while _auto_i < _notes.size() and _note_state[_auto_i] != NoteState.PENDING:
		_auto_i += 1
	if _auto_i >= _notes.size():
		return _cursor.lerp(Vector2.ZERO, 0.02)
	var n: Dictionary = _notes[_auto_i]
	var span := maxf(float(n["t"]) - _auto_from_t, 0.001)
	var k := clampf((t - _auto_from_t) / span / 0.8, 0.0, 1.0)
	return _auto_from.lerp(_note_pos(n), k * k * (3.0 - 2.0 * k))


static func _note_pos(n: Dictionary) -> Vector2:
	return Vector2(float(n["x"]) - 1.0, float(n["y"]) - 1.0)


## Position response maps stick deflection onto the grid (centre = middle cell);
## velocity response steers the cursor like a thumbstick camera.
func _apply_stick(cur: Vector2, v: Vector2, held: bool, sens: float, delta: float) -> Vector2:
	if int(Settings.get_value("controls/joy_response")) == 1:
		return cur + v * float(Settings.get_value("controls/joy_speed")) * sens * 0.7 * delta
	if not held:
		return cur
	return cur.lerp(v * 1.5 * sens, 1.0 - exp(-delta * 40.0))


func _update_notes(t: float) -> void:
	while _next_spawn < _notes.size() and float(_notes[_next_spawn]["t"]) - _approach <= t:
		var idx := _next_spawn
		_next_spawn += 1
		if _note_state[idx] != NoteState.PENDING:
			continue
		_note_mesh[idx] = stage.acquire_note()
		if float(_notes[idx].get("h", 0.0)) > 0.0:
			_hold_mesh[idx] = stage.acquire_hold()
		_active.append(idx)
	var delta := get_process_delta_time()
	var i := 0
	while i < _active.size():
		var idx: int = _active[i]
		var n: Dictionary = _notes[idx]
		var nt: float = n["t"]
		var h: float = float(n.get("h", 0.0))
		var dt := t - nt
		var npos := Vector2(float(n["x"]) - 1.0, float(n["y"]) - 1.0)
		var on_note := absf(_cursor.x - npos.x) <= _hit_half and absf(_cursor.y - npos.y) <= _hit_half
		if _note_state[idx] == NoteState.PENDING and _state == State.PLAYING:
			if dt >= (0.0 if _auto else -EARLY_TOLERANCE) and on_note:
				_register_hit(idx, dt, npos)
			elif dt > _hit_window:
				_register_miss(idx)
				if h > 0.0:
					_judge_hold_tail(idx, false, npos)   # a missed head also loses the hold
		elif _note_state[idx] == NoteState.HOLDING and _state == State.PLAYING:
			if t >= nt + h:
				_judge_hold_tail(idx, true, npos)
			elif on_note:
				_hold_out[idx] = 0.0
			else:
				_hold_out[idx] = float(_hold_out.get(idx, 0.0)) + delta
				if _hold_out[idx] > HOLD_RELEASE_GRACE:
					_judge_hold_tail(idx, false, npos)
		var m: MeshInstance3D = _note_mesh[idx]
		var state: int = _note_state[idx]
		var remove := state == NoteState.HIT
		if not remove:
			var holding := state == NoteState.HOLDING
			var z: float = 0.0 if holding else stage.SPAWN_Z * ((nt - t) / _approach)
			var progress := 1.0 - (nt - t) / _approach
			var fade := smoothstep(0.0, 0.22, progress)
			if _hidden and state == NoteState.PENDING:
				fade *= 1.0 - smoothstep(0.5, 0.78, progress)
			if state == NoteState.MISSED:
				var since := (dt - _hit_window) if h <= 0.0 else (t - nt - h * 0.25)
				fade *= clampf(1.0 - since * 4.0, 0.0, 1.0) * 0.6
				remove = fade <= 0.0 or (h <= 0.0 and z > 3.0)
			var ndir := Vector2.ZERO
			if idx + 1 < _notes.size():
				var nx: Dictionary = _notes[idx + 1]
				ndir = Vector2(float(nx["x"]) - float(n["x"]), float(nx["y"]) - float(n["y"]))
			stage.place_note(m, npos, z, fade, (0.6 if holding else clampf(1.0 - absf(dt) * 10.0, 0.0, 1.0) * 0.5), ndir)
			if _hold_mesh.has(idx):
				var z_tail: float = minf(stage.SPAWN_Z * ((nt + h - t) / _approach), z)
				stage.place_hold(_hold_mesh[idx], npos, z, z_tail, fade, holding)
		if remove:
			stage.release_note(m)
			_note_mesh[idx] = null
			_release_hold(idx)
			_active.remove_at(i)
		else:
			i += 1


func _release_hold(idx: int) -> void:
	if _hold_mesh.has(idx):
		stage.release_hold(_hold_mesh[idx])
		_hold_mesh.erase(idx)
	_hold_out.erase(idx)


## Second judgement of a hold note: held to the end (perfect) or let go (miss).
func _judge_hold_tail(idx: int, completed: bool, npos: Vector2) -> void:
	_judged += 1
	_hold_out.erase(idx)
	if completed:
		_note_state[idx] = NoteState.HIT
		_counts["hold"] += 1
		_combo += 1
		_max_combo = maxi(_max_combo, _combo)
		_acc_points += 300
		_score += int(300 * (1.0 + minf(_combo, 100) / 100.0))
		stage.hit_fx(npos)
		if _hold_player.stream != null:
			_hold_player.play()
		_show_judgement("HOLD", P.GOLD)
		_bump_combo()
	else:
		var was_holding: bool = _note_state[idx] == NoteState.HOLDING
		_note_state[idx] = NoteState.MISSED
		_counts["miss"] += 1
		if was_holding:
			_combo = 0
			_combo_label.text = ""
			stage.miss_fx()
			if _haptics:
				Input.vibrate_handheld(35)
			_show_judgement("RELEASED", P.CRIMSON)


func _clear_notes() -> void:
	for idx in _active:
		stage.release_note(_note_mesh[idx])
		_note_mesh[idx] = null
		_release_hold(idx)
	_active.clear()


func _register_hit(idx: int, dt: float, npos: Vector2) -> void:
	_auto_from = npos
	_auto_from_t = float(_notes[idx]["t"])
	_note_state[idx] = NoteState.HOLDING if float(_notes[idx].get("h", 0.0)) > 0.0 else NoteState.HIT
	var late := absf(dt)
	var value := 300
	var text := "PERFECT"
	var col := P.CYAN
	if late > _great:
		value = 50
		text = "OK"
		col = P.STEEL
		_counts["ok"] += 1
	elif late > _perfect:
		value = 100
		text = "GREAT"
		col = P.GOLD
		_counts["great"] += 1
	else:
		_counts["perfect"] += 1
	_combo += 1
	_max_combo = maxi(_max_combo, _combo)
	_judged += 1
	_acc_points += value
	_score += int(value * (1.0 + minf(_combo, 100) / 100.0))
	_health = minf(1.0, _health + (0.03 if value == 300 else 0.015))
	if _hit_player.stream != null:
		# Tiny pitch variation keeps fast streams from sounding like a machine gun;
		# GREAT/OK hits sound slightly duller than PERFECT.
		_hit_player.pitch_scale = randf_range(0.97, 1.03) * (1.0 if value == 300 else 0.92)
		_hit_player.play()
	if _haptics:
		Input.vibrate_handheld(8)
	stage.hit_fx(npos)
	_offsets.append(dt / _speed)
	_error_bar.add_hit(dt / _speed, col)
	_ms_label.text = "%+d ms" % roundi(dt / _speed * 1000.0)
	_ms_label.add_theme_color_override("font_color", Color(col, 0.85))
	_show_judgement(text, col)
	_bump_combo()


func _register_miss(idx: int) -> void:
	_auto_from = _note_pos(_notes[idx])
	_auto_from_t = float(_notes[idx]["t"])
	_note_state[idx] = NoteState.MISSED
	_judged += 1
	_counts["miss"] += 1
	if _combo >= 5:
		_miss_player.play()
	if _haptics:
		Input.vibrate_handheld(35)
	_combo = 0
	_health -= 0.12
	stage.miss_fx()
	_show_judgement("MISS", P.CRIMSON)
	_combo_label.text = ""
	if _health <= 0.0:
		_health = 0.0
		if not mods.get("no_fail", false) and _state == State.PLAYING and not _failed:
			_fail()


func _update_hud(t: float) -> void:
	_score_label.text = "%07d" % _score
	var acc := _accuracy()
	_acc_label.text = "%.2f%%" % (acc * 100.0)
	var g := Rank.grade_for(acc, int(_counts["miss"]))
	_grade_label.text = g
	_grade_label.add_theme_color_override("font_color", UI.grade_color(g))
	var dur := maxf(float(song.get("duration_ms", 1000)) / 1000.0, 1.0)
	_progress.value = clampf(t / dur, 0.0, 1.0)
	_health_bar.value = lerpf(_health_bar.value, _health, 0.25)
	if _counters_label.visible:
		_counters_label.text = "MISSES %d\nNOTES %d/%d" % [_counts["miss"], _judged - int(_counts["miss"]), _total_judgments]


func _accuracy() -> float:
	if _judged == 0:
		return 1.0
	return float(_acc_points) / float(_judged * 300)


func _show_judgement(text: String, col: Color) -> void:
	_judge_label.text = text
	_judge_label.add_theme_color_override("font_color", col)
	_judge_label.modulate.a = 1.0
	if _judge_tween:
		_judge_tween.kill()
	_judge_tween = create_tween()
	_judge_tween.tween_property(_judge_label, "modulate:a", 0.0, 0.45).set_delay(0.12)


func _bump_combo() -> void:
	_combo_label.text = "%dx" % _combo if _combo >= 2 else ""
	_combo_label.add_theme_color_override("font_color", P.GOLD if _combo >= 50 else P.ICE)
	if _combo_tween:
		_combo_tween.kill()
	_combo_label.scale = Vector2(1.15, 1.15)
	_combo_tween = create_tween()
	_combo_tween.tween_property(_combo_label, "scale", Vector2.ONE, 0.12)


func _on_music_finished() -> void:
	if _state == State.FINISHED:
		return
	for idx in _notes.size():
		var npos := Vector2(float(_notes[idx]["x"]) - 1.0, float(_notes[idx]["y"]) - 1.0)
		if _note_state[idx] == NoteState.PENDING:
			_register_miss(idx)
			if float(_notes[idx].get("h", 0.0)) > 0.0:
				_judge_hold_tail(idx, false, npos)
		elif _note_state[idx] == NoteState.HOLDING:
			_judge_hold_tail(idx, true, npos)
	if _finish_timer < 0.0:
		_start_outro(0.0)


## Long intros: a SKIP button appears while the first note is 4+ s away.
func _can_skip(t: float) -> bool:
	return _state == State.PLAYING and not _paused and _judged == 0 and not _notes.is_empty() \
		and float(_notes[0]["t"]) - t > 4.0


func _skip_intro() -> void:
	if not _can_skip(_song_time()):
		return
	var target := float(_notes[0]["t"]) - 2.0 * _speed + _offset   # audio time, 2 s before the first note
	if _music.stream != null:
		_music.seek(target)
	_last_audio_time = target
	_clock = target
	_skip_btn.visible = false


## End of a run: instead of cutting straight to results, the music fades out,
## the HUD dissolves and the tunnel dims, then the results card fades in.
func _start_outro(wait: float) -> void:
	if _outro_started or _failed:
		return
	_outro_started = true
	if _outro_tween:
		_outro_tween.kill()
	_outro_tween = create_tween()
	_outro_tween.tween_interval(wait)
	var playing := _music.playing
	_outro_tween.tween_property(_outro_rect, "color:a", 0.55, 1.8).set_trans(Tween.TRANS_SINE)
	if playing:
		_outro_tween.parallel().tween_property(_music, "volume_db", -45.0, 2.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	for w in _hud_widgets:
		if w != _outro_rect and w != _flash_rect:
			_outro_tween.parallel().tween_property(w, "modulate:a", 0.0, 1.2)
	_outro_tween.tween_callback(_finish)


## Songs whose audio stops abruptly (clips, cut recordings) fade over their last
## 1.5 s instead of ending in a hard cut.
func _tail_fade() -> void:
	if _outro_started or _failed or _music.stream == null or not _music.playing:
		return
	var remaining := (_music.stream.get_length() - _music.get_playback_position()) / maxf(_speed, 0.01)
	if remaining < 1.5:
		_music.volume_db = Settings.music_db() + linear_to_db(maxf(remaining / 1.5, 0.001))


func _fail() -> void:
	_failed = true
	_fail_tween = create_tween()
	_fail_tween.tween_property(_music, "pitch_scale", 0.3, 0.9)
	_fail_tween.parallel().tween_property(_music, "volume_db", -40.0, 0.9)
	_finish_timer = 0.9
	_show_judgement("FAILED", P.CRIMSON)


# ---------------------------------------------------------------- input

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventJoypadButton and event.pressed:
		match event.button_index:
			JOY_BUTTON_START:
				if _paused:
					_resume()
				else:
					_pause()
			JOY_BUTTON_BACK:
				restart_run()
			JOY_BUTTON_A:
				if _paused:
					_resume()
		return
	if event is InputEventKey and event.pressed:
		if event.keycode == KEY_ESCAPE:
			_pause()
		elif event.keycode == KEY_QUOTELEFT:
			restart_run()
		return
	if _paused or _state == State.FINISHED:
		return
	if _auto:
		# The bot steers; a tap just pauses (handy when the HUD is hidden).
		if event is InputEventScreenTouch and event.pressed:
			_pause()
		return
	match _mode:
		Settings.ControlMode.TRACKPAD:
			if event is InputEventScreenDrag:
				var vp := get_viewport().get_visible_rect().size
				var px_per_unit := minf(vp.x, vp.y) * 0.55 / 3.0
				var rel: Vector2 = event.relative
				_aim += Vector2(rel.x, -rel.y) / px_per_unit * Settings.sensitivity()
		Settings.ControlMode.DIRECT:
			if event is InputEventScreenTouch and event.pressed:
				_set_direct(event.position)
			elif event is InputEventScreenDrag:
				_set_direct(event.position)
		Settings.ControlMode.JOYSTICK:
			if event is InputEventScreenTouch:
				if event.pressed and not _joy.active and _joy.owns(event.position):
					_joy.press(event.index, event.position)
				elif not event.pressed and event.index == _joy.touch_index:
					_joy.release()
			elif event is InputEventScreenDrag and event.index == _joy.touch_index:
				_joy.move(event.position)


func _set_direct(screen_pos: Vector2) -> void:
	var cam: Camera3D = stage.camera
	var hit: Variant = Plane(Vector3(0, 0, 1), 0.0).intersects_ray(cam.project_ray_origin(screen_pos), cam.project_ray_normal(screen_pos))
	if hit != null:
		var h: Vector3 = hit
		_direct_target = Vector2(h.x, h.y)
		_has_direct_target = true


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		if _state != State.FINISHED and not _paused:
			_pause()


func handle_back() -> bool:
	if _results_overlay != null:
		exit_requested.emit()
	elif _paused:
		_resume()
	else:
		_pause()
	return true


# ---------------------------------------------------------------- instant restart

## Restarts the run in place (no scene reload): same stage, same loaded audio.
func restart_run() -> void:
	if _fail_tween:
		_fail_tween.kill()
	_clear_notes()
	_note_state.fill(NoteState.PENDING)
	_next_spawn = 0
	_score = 0
	_combo = 0
	_max_combo = 0
	_acc_points = 0
	_judged = 0
	_health = 1.0
	_failed = false
	_finish_timer = -1.0
	if _count_tween:
		_count_tween.kill()
	if _count_label != null:
		_count_label.queue_free()
		_count_label = null
	_outro_started = false
	if _outro_tween:
		_outro_tween.kill()
	_outro_rect.color.a = 0.0
	for w in _hud_widgets:
		(w as CanvasItem).modulate.a = 1.0
	_offsets.clear()
	_hold_out.clear()
	for k in _counts:
		if k != "hold_total":
			_counts[k] = 0
	_music.stop()
	_music.stream_paused = false
	_music.pitch_scale = _speed
	_music.volume_db = Settings.music_db()
	_clock = 0.0
	_last_audio_time = -100.0
	_reset_preroll()
	_state = State.PREROLL
	_paused = false
	for o in [_pause_overlay, _results_overlay]:
		if o != null and is_instance_valid(o):
			o.queue_free()
	_pause_overlay = null
	_results_overlay = null
	_combo_label.text = ""
	_health_bar.value = 1.0
	_error_bar.clear()
	_ms_label.text = ""
	if _joy.active:
		_joy.release()


# ---------------------------------------------------------------- overlays

func _pause() -> void:
	if _paused or _state == State.FINISHED or _outro_started:
		return
	_paused = true
	_music.stream_paused = true
	_pause_overlay = _overlay_panel(520)
	var v: VBoxContainer = _pause_overlay.get_meta("box")
	var t := UI.label("PAUSED", 40, P.CYAN)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var resume := UI.button("RESUME", 24, P.CYAN)
	resume.custom_minimum_size.y = 64
	resume.pressed.connect(_resume)
	v.add_child(resume)
	var restart := UI.button("RESTART", 20)
	restart.pressed.connect(restart_run)
	v.add_child(restart)
	var quit := UI.button("SONG SELECT", 20)
	quit.pressed.connect(func() -> void: exit_requested.emit())
	v.add_child(quit)
	# Quick tweaks without leaving the run.
	v.add_child(UI.section_title("Quick settings"))
	var sens_row := HBoxContainer.new()
	sens_row.add_theme_constant_override("separation", 10)
	v.add_child(sens_row)
	sens_row.add_child(UI.label("Sensitivity", 15, P.STEEL))
	var sens := HSlider.new()
	sens.min_value = 0.5
	sens.max_value = 3.0
	sens.step = 0.05
	sens.value = Settings.sensitivity()
	sens.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sens.custom_minimum_size = Vector2(0, 36)
	sens.focus_mode = Control.FOCUS_NONE
	var sens_l := UI.label("%.2fx" % sens.value, 15, P.ICE)
	sens.value_changed.connect(func(val: float) -> void:
		Settings.set_value("controls/sensitivity", val)
		sens_l.text = "%.2fx" % val)
	sens_row.add_child(sens)
	sens_row.add_child(sens_l)
	if _mode == Settings.ControlMode.JOYSTICK:
		var side := UI.chip("Joystick: %s side" % ("Left" if int(Settings.get_value("controls/joy_side")) == 0 else "Right"), true, P.CYAN, 15)
		side.toggle_mode = false
		side.pressed.connect(func() -> void:
			Settings.set_value("controls/joy_side", 1 - int(Settings.get_value("controls/joy_side")))
			_joy.configure()
			side.text = "Joystick: %s side" % ("Left" if int(Settings.get_value("controls/joy_side")) == 0 else "Right"))
		v.add_child(side)


## Resume after a 3-2-1 count so the player can re-centre their thumb.
## Each digit punches in with a BACK spring; the run is still paused while it counts.
func _resume() -> void:
	if not _paused or _count_label != null:
		return
	if _pause_overlay:
		_pause_overlay.queue_free()
		_pause_overlay = null
	if _state != State.PLAYING:   # nothing to sync during the pre-roll
		_paused = false
		_music.stream_paused = false
		return
	_count_label = UI.label("3", 120, P.ICE)
	_count_label.add_theme_font_override("font", UI.display_font())
	_count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_count_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_count_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_count_label)
	_count_tween = create_tween()
	for n in [3, 2, 1]:
		_count_tween.tween_callback(func() -> void:
			_count_label.text = str(n)
			_count_label.pivot_offset = _count_label.size * 0.5
			_count_label.scale = Vector2(1.35, 1.35)
			_count_label.modulate.a = 1.0
			if _haptics:
				Input.vibrate_handheld(8))
		_count_tween.tween_property(_count_label, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_count_tween.parallel().tween_property(_count_label, "modulate:a", 0.35, 0.45).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
		_count_tween.tween_interval(0.15)
	_count_tween.tween_callback(_end_countdown)


func _end_countdown() -> void:
	if _count_label != null:
		_count_label.queue_free()
		_count_label = null
	_paused = false
	_music.stream_paused = false


func _overlay_panel(width: float) -> Control:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(P.VOID, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UI.glass_box(22, 0.92, 0.25))
	panel.custom_minimum_size = Vector2(width, 0)
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_child(v)
	root.set_meta("box", v)
	_hud.add_child(root)
	UI.pop_in(panel)
	return root


func _finish() -> void:
	if _state == State.FINISHED:
		return
	_state = State.FINISHED
	var acc := _accuracy()
	var hits := int(_counts["perfect"]) + int(_counts["great"]) + int(_counts["ok"])
	var run := {
		"map_id": song.get("id", ""), "title": song.get("title", ""), "artist": song.get("artist", ""),
		"version": song.get("version", ""), "stars": float(song.get("difficulty", 1.0)),
		"accuracy": acc, "score": _score, "max_combo": _max_combo, "total_notes": _total_judgments, "hidden": _hidden,
		"holds_completed": int(_counts["hold"]), "genre": song.get("genre", ""),
		"hits": hits, "misses": int(_counts["miss"]), "failed": _failed, "mirror": bool(mods.get("mirror", false)),
		"ranked": bool(mods.get("ranked", true)), "no_fail": bool(mods.get("no_fail", false)), "speed": _speed,
	}
	# Autoplay and part-song runs are showcase runs: scored on screen, never saved.
	var showcase := _auto or _start_s > 0.0
	var summary: Dictionary = ProfileManager.preview_run(run) if showcase else ProfileManager.record_run(run)
	SongLibrary.last_result = summary
	if not _failed:
		var tw := create_tween()
		tw.tween_property(_music, "volume_db", -60.0, 1.5)
	_show_results(summary, acc)


func _show_results(summary: Dictionary, acc: float) -> void:
	_results_overlay = _overlay_panel(760)
	_results_overlay.modulate.a = 0.0
	var fade_in := _results_overlay.create_tween()
	fade_in.tween_property(_results_overlay, "modulate:a", 1.0, 0.45).set_trans(Tween.TRANS_SINE)
	var v: VBoxContainer = _results_overlay.get_meta("box")
	var grade := String(summary["grade"])
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 28)
	top.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(top)
	top.add_child(UI.label(grade, 104, UI.grade_color(grade)))
	var meta := VBoxContainer.new()
	meta.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(meta)
	meta.add_child(UI.label(str(song.get("title", "")), 26, P.ICE))
	meta.add_child(UI.label("%s  ·  [%s]  ·  %.1f stars" % [song.get("artist", ""), song.get("version", ""), float(song.get("difficulty", 0))], 16, P.STEEL))
	for ach in summary.get("unlocked", []):
		meta.add_child(UI.label("Unlocked: %s" % ach, 16, P.GOLD))
	if _failed:
		meta.add_child(UI.label("FAILED  ·  0 PP", 18, P.CRIMSON))
	elif summary["new_best"]:
		meta.add_child(UI.label("NEW PERSONAL BEST", 18, P.GOLD))

	var stats := GridContainer.new()
	stats.columns = 4
	stats.add_theme_constant_override("h_separation", 36)
	stats.add_theme_constant_override("v_separation", 2)
	v.add_child(stats)
	for pair in [["SCORE", "%07d" % _score], ["ACCURACY", "%.2f%%" % (acc * 100.0)],
			["MAX COMBO", "%dx" % _max_combo], ["PP", "%.1f" % float(summary["pp"])]]:
		var cell := VBoxContainer.new()
		cell.add_child(UI.label(pair[0], 13, P.STEEL))
		cell.add_child(UI.label(pair[1], 24, P.ICE))
		stats.add_child(cell)
	var timing := ""
	if not _offsets.is_empty():
		var mean := 0.0
		for o in _offsets:
			mean += o
		mean /= _offsets.size()
		var vsum := 0.0
		for o in _offsets:
			vsum += (o - mean) * (o - mean)
		var ur := sqrt(vsum / _offsets.size()) * 10000.0
		timing = "      AVG %+d ms  ·  UR %.0f" % [roundi(mean * 1000.0), ur]
		_offset_hint_ms = roundi(mean * 1000.0) if (not _auto and _offsets.size() >= 20) else 0
	var holds_txt := "   ·   HOLDS %d/%d" % [_counts["hold"], _counts["hold_total"]] if int(_counts["hold_total"]) > 0 else ""
	var counts := UI.label("PERFECT %d   ·   GREAT %d   ·   OK %d   ·   MISS %d%s%s" % [_counts["perfect"], _counts["great"], _counts["ok"], _counts["miss"], holds_txt, timing], 15, P.STEEL)
	counts.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(counts)
	if absi(_offset_hint_ms) >= 6:
		# Consistently early/late: one tap moves the global audio offset by the average.
		var fix := UI.button("Avg %d ms %s  ·  tap to apply %+d ms offset" % [absi(_offset_hint_ms), "late" if _offset_hint_ms > 0 else "early", _offset_hint_ms], 14, P.GOLD)
		fix.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var delta_ms := _offset_hint_ms
		fix.pressed.connect(func() -> void:
			var nv := clampi(Settings.offset_ms() + delta_ms, -300, 300)
			Settings.set_value("audio/offset_ms", nv)
			fix.text = "Offset set to %+d ms" % nv
			fix.disabled = true)
		v.add_child(fix)

	var rank_panel := PanelContainer.new()
	rank_panel.add_theme_stylebox_override("panel", UI.glass_box(14, 0.6, 0.15))
	v.add_child(rank_panel)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 6)
	rank_panel.add_child(rv)
	var rrow := HBoxContainer.new()
	rrow.add_theme_constant_override("separation", 12)
	rv.add_child(rrow)
	var new_tier: Dictionary = summary["new_tier"]
	var old_tier: Dictionary = summary["old_tier"]
	rrow.add_child(UI.tier_badge(new_tier, 16))
	var delta := float(summary["new_total"]) - float(summary["old_total"])
	rrow.add_child(UI.label("%s  (%+.1f)" % [UI.format_pp(float(summary["new_total"])), delta], 18, P.ICE))
	rrow.add_child(UI.spacer())
	var ranked: bool = summary["ranked"]
	var rank_text := "RANKED" if ranked else "CASUAL — not counted"
	if summary.get("preview", false):
		rank_text = "SHOWCASE (autoplay / part-song) — not saved"
	rrow.add_child(UI.label(rank_text, 14, P.GOLD if summary.get("preview", false) else (P.CYAN if ranked else P.STEEL)))
	var start_v := float(old_tier["progress"]) if int(old_tier["index"]) == int(new_tier["index"]) else 0.0
	var bar := UI.progress(start_v, new_tier["color"], 10)
	rv.add_child(bar)
	var next_text := "MAX TIER" if String(new_tier["next_name"]) == "" else "%.0f pp to %s" % [float(new_tier["to_next"]), new_tier["next_name"]]
	if summary["tier_up"]:
		next_text = "RANK UP!  " + next_text
	rv.add_child(UI.label(next_text, 14, P.GOLD if summary["tier_up"] else P.STEEL))
	var tw := create_tween()
	tw.tween_property(bar, "value", float(new_tier["progress"]), 1.2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT).set_delay(0.3)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(row)
	var retry := UI.button("RETRY", 22, P.CYAN)
	retry.custom_minimum_size.x = 200
	retry.pressed.connect(restart_run)
	row.add_child(retry)
	var back := UI.button("SONG SELECT", 22)
	back.custom_minimum_size.x = 220
	back.pressed.connect(func() -> void: exit_requested.emit())
	row.add_child(back)


## Millisecond hit-error bar: zones for PERFECT / GREAT / OK and fading ticks.
class HitErrorBar extends Control:
	const PAL = preload("res://scripts/palette.gd")
	var window := 0.13
	var perfect := 0.05
	var great := 0.09
	var _ticks: Array = []   # [offset_s, color, age]

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func clear() -> void:
		_ticks.clear()
		queue_redraw()

	func add_hit(offset_s: float, col: Color) -> void:
		_ticks.append([offset_s, col, 0.0])
		if _ticks.size() > 30:
			_ticks.pop_front()

	func _process(delta: float) -> void:
		for t in _ticks:
			t[2] += delta
		while not _ticks.is_empty() and _ticks[0][2] > 3.0:
			_ticks.pop_front()
		queue_redraw()

	func _draw() -> void:
		var w := size.x
		var h := size.y
		var cx := w * 0.5
		var sx := w * 0.5 / window
		var mid := h * 0.5
		draw_rect(Rect2(cx - window * sx, mid - 2, window * 2 * sx, 4), Color(PAL.STEEL, 0.35))
		draw_rect(Rect2(cx - great * sx, mid - 2, great * 2 * sx, 4), Color(PAL.GOLD, 0.45))
		draw_rect(Rect2(cx - perfect * sx, mid - 2, perfect * 2 * sx, 4), Color(PAL.CYAN, 0.6))
		draw_rect(Rect2(cx - 1, 0, 2, h), Color(PAL.ICE, 0.8))
		for t in _ticks:
			var x := cx + clampf(t[0], -window, window) * sx
			var c: Color = t[1]
			draw_rect(Rect2(x - 1.5, 2, 3, h - 4), Color(c, clampf(1.0 - t[2] / 3.0, 0.0, 1.0)))
