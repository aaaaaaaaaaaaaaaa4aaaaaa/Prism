## Gameplay: neon prism tunnel, 3x3 hit grid, audio-synced notes, HUD and results.
extends Node3D

signal exit_requested
signal retry_requested

const P = preload("res://scripts/palette.gd")
const UI = preload("res://scripts/ui_theme.gd")
const Sfx = preload("res://scripts/sfx.gd")
const TrailScript = preload("res://scripts/cursor_trail.gd")

enum State { PREROLL, PLAYING, FINISHED }
enum NoteState { PENDING, HIT, MISSED }

const SPAWN_Z := -40.0
const CELL := 1.0
const NOTE_SIZE := 0.86
const CURSOR_LIMIT := 1.75          # cursor may roam slightly outside the grid
const HIT_HALF := 0.5 + 0.12        # note hitbox half-size incl. cursor radius
const EARLY_TOLERANCE := 0.018      # seconds a note may be taken before it lands
const HIT_WINDOW := 0.13            # seconds after landing before it counts as a miss
const PERFECT := 0.05
const GREAT := 0.09
const BASE_FOV := 62.0
const TUNNEL_RADIUS := 6.5
const TUNNEL_NEAR := 4.0
const TUNNEL_FAR := -70.0

## Song dictionary from SongLibrary (set before adding to the tree).
var song: Dictionary = {}

var _state := State.PREROLL
var _paused := false
var _notes: Array[Dictionary] = []
var _note_state := PackedByteArray()
var _note_mesh: Array = []             # index -> MeshInstance3D or null
var _active: Array[int] = []
var _next_spawn := 0
var _approach := 0.75
var _offset := 0.0
var _preroll := 1.5
var _last_audio_time := -100.0
var _finish_timer := -1.0
var _bpm := 120.0
var _clock := 0.0                      # fallback clock if the audio failed to load

var _cursor := Vector2.ZERO            # grid units, +y up
var _direct_target := Vector2.ZERO
var _has_direct_target := false

# Score
var _score := 0
var _combo := 0
var _max_combo := 0
var _acc_points := 0
var _judged := 0
var _counts := {"perfect": 0, "great": 0, "ok": 0, "miss": 0}

# Scene objects
var _camera: Camera3D
var _tunnel_mat: ShaderMaterial
var _grid_mat: ShaderMaterial
var _note_material: ShaderMaterial
var _note_quad: QuadMesh
var _pool: Array[MeshInstance3D] = []
var _cursor_mesh: MeshInstance3D
var _trail: MeshInstance3D
var _bursts: Array[CPUParticles3D] = []
var _burst_i := 0
var _music: AudioStreamPlayer
var _hit_player: AudioStreamPlayer
var _miss_player: AudioStreamPlayer
var _hit_flash := 0.0
var _miss_flash := 0.0
var _fov_kick := 0.0
var _hit_pulse := 0.0

# HUD
var _hud: Control
var _score_label: Label
var _acc_label: Label
var _combo_label: Label
var _judge_label: Label
var _progress: ColorRect
var _flash_rect: ColorRect
var _pause_overlay: Control = null
var _results_overlay: Control = null
var _judge_tween: Tween
var _combo_tween: Tween


func _ready() -> void:
	_load_song()
	_build_world()
	_build_hud()
	set_process(true)


# ---------------------------------------------------------------- setup

func _load_song() -> void:
	var raw: Array = song.get("notes", [])
	for n in raw:
		_notes.append(n)
	_note_state.resize(_notes.size())
	_note_state.fill(NoteState.PENDING)
	_note_mesh.resize(_notes.size())
	_approach = Settings.effective_approach_ms(int(song.get("approach_time_ms", 750))) / 1000.0
	_offset = Settings.audio_offset_ms / 1000.0
	_bpm = maxf(float(song.get("bpm", 120.0)), 1.0)
	var first_t: float = _notes[0]["t"] if not _notes.is_empty() else 2.0
	_preroll = clampf(_approach + 1.2 - first_t, 0.8, 4.0)


func _build_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = P.VOID
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0, 0, 0)
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.glow_strength = 1.0
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 0.6
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	_camera = Camera3D.new()
	_camera.fov = BASE_FOV
	_camera.near = 0.05
	_camera.far = 120.0
	_camera.position = Vector3(0, 0, 4.4)
	add_child(_camera)
	_camera.make_current()

	# Octagonal prism tunnel
	var tunnel := MeshInstance3D.new()
	tunnel.mesh = _make_tunnel_mesh(8, TUNNEL_RADIUS, TUNNEL_FAR, TUNNEL_NEAR)
	_tunnel_mat = ShaderMaterial.new()
	_tunnel_mat.shader = preload("res://shaders/tunnel.gdshader")
	tunnel.material_override = _tunnel_mat
	tunnel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tunnel.rotation.z = PI / 8.0
	add_child(tunnel)

	# 3x3 hit grid at Z = 0
	var grid := MeshInstance3D.new()
	var gq := QuadMesh.new()
	gq.size = Vector2(3.2, 3.2)
	grid.mesh = gq
	_grid_mat = ShaderMaterial.new()
	_grid_mat.shader = preload("res://shaders/grid.gdshader")
	_grid_mat.set_shader_parameter("extent", 1.6)
	grid.material_override = _grid_mat
	grid.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(grid)

	# Notes share one mesh + material; per-note fade via instance uniforms.
	_note_quad = QuadMesh.new()
	_note_quad.size = Vector2(NOTE_SIZE, NOTE_SIZE)
	_note_material = ShaderMaterial.new()
	_note_material.shader = preload("res://shaders/note.gdshader")
	for i in 48:
		_pool.append(_new_note_mesh())

	# Cursor + trail
	_trail = MeshInstance3D.new()
	_trail.set_script(TrailScript)
	add_child(_trail)
	_cursor_mesh = MeshInstance3D.new()
	var cq := QuadMesh.new()
	cq.size = Vector2(0.34, 0.34)
	_cursor_mesh.mesh = cq
	var cm := ShaderMaterial.new()
	cm.shader = preload("res://shaders/cursor.gdshader")
	_cursor_mesh.material_override = cm
	_cursor_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_cursor_mesh.position = Vector3(0, 0, 0.03)
	add_child(_cursor_mesh)

	for i in 8:
		_bursts.append(_make_burst())

	# Audio
	_music = AudioStreamPlayer.new()
	_music.stream = SongLibrary.load_stream(song)
	_music.volume_db = Settings.linear_to_db_safe(Settings.music_volume)
	_music.finished.connect(_on_music_finished)
	add_child(_music)
	_hit_player = AudioStreamPlayer.new()
	_hit_player.stream = Sfx.hit_sound()
	_hit_player.max_polyphony = 6
	_hit_player.volume_db = Settings.linear_to_db_safe(Settings.sfx_volume)
	add_child(_hit_player)
	_miss_player = AudioStreamPlayer.new()
	_miss_player.stream = Sfx.miss_sound()
	_miss_player.volume_db = Settings.linear_to_db_safe(Settings.sfx_volume * 0.8)
	add_child(_miss_player)


func _make_tunnel_mesh(sides: int, radius: float, z_far: float, z_near: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in sides:
		var a0 := TAU * i / sides
		var a1 := TAU * (i + 1) / sides
		var p0 := Vector2(cos(a0), sin(a0)) * radius
		var p1 := Vector2(cos(a1), sin(a1)) * radius
		var u0 := float(i) / sides
		var u1 := float(i + 1) / sides
		var v_far := 0.0
		var v_near := 1.0
		var A := Vector3(p0.x, p0.y, z_far)
		var B := Vector3(p1.x, p1.y, z_far)
		var C := Vector3(p1.x, p1.y, z_near)
		var D := Vector3(p0.x, p0.y, z_near)
		st.set_uv(Vector2(u0, v_far)); st.add_vertex(A)
		st.set_uv(Vector2(u1, v_far)); st.add_vertex(B)
		st.set_uv(Vector2(u1, v_near)); st.add_vertex(C)
		st.set_uv(Vector2(u0, v_far)); st.add_vertex(A)
		st.set_uv(Vector2(u1, v_near)); st.add_vertex(C)
		st.set_uv(Vector2(u0, v_near)); st.add_vertex(D)
	return st.commit()


func _new_note_mesh() -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = _note_quad
	m.material_override = _note_material
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.visible = false
	add_child(m)
	return m


func _make_burst() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = 22
	p.lifetime = 0.45
	p.local_coords = false
	p.direction = Vector3(0, 0, 1)
	p.spread = 180.0
	p.gravity = Vector3.ZERO
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 5.5
	p.damping_min = 5.0
	p.damping_max = 8.0
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.3
	var q := QuadMesh.new()
	q.size = Vector2(0.07, 0.07)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	q.material = mat
	p.mesh = q
	var g := Gradient.new()
	g.set_color(0, Color(P.GOLD, 1.0))
	g.set_color(1, Color(P.MAGENTA, 0.0))
	g.add_point(0.4, Color(P.CYAN, 0.9))
	p.color_ramp = g
	add_child(p)
	return p


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_hud = Control.new()
	_hud.theme = UI.make_theme()
	_hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_hud)

	_flash_rect = ColorRect.new()
	_flash_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash_rect.color = Color(P.CRIMSON, 0.0)
	_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_flash_rect)

	var track := ColorRect.new()
	track.color = Color(P.STEEL, 0.15)
	track.set_anchors_preset(Control.PRESET_TOP_WIDE)
	track.offset_bottom = 4
	track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(track)
	_progress = ColorRect.new()
	_progress.color = P.CYAN
	_progress.position = Vector2.ZERO
	_progress.size = Vector2(0, 4)
	_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_progress)

	var info := VBoxContainer.new()
	info.position = Vector2(28, 18)
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(info)
	_score_label = UI.label("0000000", 34, P.ICE)
	info.add_child(_score_label)
	_acc_label = UI.label("100.00%", 20, P.STEEL)
	info.add_child(_acc_label)
	var title := UI.label("%s  ·  %s" % [song.get("title", ""), song.get("artist", "")], 16, P.STEEL)
	info.add_child(title)

	var pause_btn := UI.button("II", 24)
	pause_btn.custom_minimum_size = Vector2(72, 64)
	pause_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	pause_btn.offset_left = -100
	pause_btn.offset_right = -28
	pause_btn.offset_top = 18
	pause_btn.offset_bottom = 82
	pause_btn.pressed.connect(_pause)
	_hud.add_child(pause_btn)

	_combo_label = UI.label("", 46, P.ICE)
	_combo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_combo_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_combo_label.offset_left = -200
	_combo_label.offset_right = 200
	_combo_label.offset_top = -86
	_combo_label.offset_bottom = -20
	_combo_label.pivot_offset = Vector2(200, 33)
	_hud.add_child(_combo_label)

	_judge_label = UI.label("", 28, P.CYAN)
	_judge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_judge_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_judge_label.offset_left = -200
	_judge_label.offset_right = 200
	_judge_label.offset_top = 22
	_judge_label.offset_bottom = 64
	_judge_label.modulate.a = 0.0
	_hud.add_child(_judge_label)


# ---------------------------------------------------------------- timing

func _audio_time() -> float:
	if _state == State.PREROLL:
		return -_preroll
	if _music.stream == null:
		return _clock
	if not _music.playing:
		return _last_audio_time
	var t := _music.get_playback_position() + AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency()
	# Never run backwards (mix-chunk jitter / latency at start).
	_last_audio_time = maxf(t, _last_audio_time)
	return _last_audio_time


func _song_time() -> float:
	return _audio_time() - _offset


# ---------------------------------------------------------------- loop

func _process(delta: float) -> void:
	if _paused:
		return
	if _state == State.PREROLL:
		_preroll -= delta
		if _preroll <= 0.0:
			_preroll = 0.0
			_state = State.PLAYING
			_last_audio_time = 0.0
			if _music.stream != null:
				_music.play(0.0)
	if _state == State.PLAYING:
		_clock += delta
	var t := _song_time()
	_update_cursor(delta)
	if _state == State.FINISHED:
		_clear_notes()
	else:
		_update_notes(t)
	_update_fx(delta, t)
	_update_hud(t)
	if _state == State.PLAYING and _finish_timer < 0.0 and _all_judged():
		_finish_timer = 1.4
	if _finish_timer > 0.0:
		_finish_timer -= delta
		if _finish_timer <= 0.0:
			_finish()


func _all_judged() -> bool:
	return _judged >= _notes.size()


func _update_cursor(delta: float) -> void:
	if Settings.control_mode == Settings.ControlMode.DIRECT and _has_direct_target:
		# Very light smoothing keeps direct mode responsive but not jittery.
		_cursor = _cursor.lerp(_direct_target, 1.0 - exp(-delta * 45.0))
	_cursor = _cursor.clamp(Vector2(-CURSOR_LIMIT, -CURSOR_LIMIT), Vector2(CURSOR_LIMIT, CURSOR_LIMIT))
	var p := Vector3(_cursor.x, _cursor.y, 0.03)
	_cursor_mesh.position = p
	_trail.push_point(Vector3(_cursor.x, _cursor.y, 0.02), delta)
	_grid_mat.set_shader_parameter("cursor", _cursor)
	# Subtle parallax: the camera leans toward the cursor.
	var target := Vector3(_cursor.x * 0.14, _cursor.y * 0.14, 4.4)
	_camera.position = _camera.position.lerp(target, 1.0 - exp(-delta * 8.0))


func _update_notes(t: float) -> void:
	while _next_spawn < _notes.size() and float(_notes[_next_spawn]["t"]) - _approach <= t:
		var idx := _next_spawn
		_next_spawn += 1
		if _note_state[idx] != NoteState.PENDING:
			continue
		var m: MeshInstance3D = _pool.pop_back() if not _pool.is_empty() else _new_note_mesh()
		_note_mesh[idx] = m
		m.visible = true
		_active.append(idx)

	var i := 0
	while i < _active.size():
		var idx: int = _active[i]
		var n: Dictionary = _notes[idx]
		var nt: float = n["t"]
		var dt := t - nt
		var npos := Vector2(float(n["x"]) - 1.0, float(n["y"]) - 1.0) * CELL
		if _note_state[idx] == NoteState.PENDING and _state != State.PREROLL:
			if dt >= -EARLY_TOLERANCE and absf(_cursor.x - npos.x) <= HIT_HALF and absf(_cursor.y - npos.y) <= HIT_HALF:
				_register_hit(idx, absf(dt), npos)
			elif dt > HIT_WINDOW:
				_register_miss(idx)
		var m: MeshInstance3D = _note_mesh[idx]
		var remove := false
		if _note_state[idx] == NoteState.HIT:
			remove = true
		else:
			var z := SPAWN_Z * ((nt - t) / _approach)
			m.position = Vector3(npos.x, npos.y, z)
			var progress := 1.0 - (nt - t) / _approach
			var fade := smoothstep(0.0, 0.22, progress)
			if _note_state[idx] == NoteState.MISSED:
				fade *= clampf(1.0 - (dt - HIT_WINDOW) * 4.0, 0.0, 1.0) * 0.6
				if fade <= 0.0 or z > 3.0:
					remove = true
			m.set_instance_shader_parameter("fade", fade)
			m.set_instance_shader_parameter("flash", clampf(1.0 - absf(dt) * 10.0, 0.0, 1.0) * 0.5)
		if remove:
			m.visible = false
			_pool.append(m)
			_note_mesh[idx] = null
			_active.remove_at(i)
		else:
			i += 1


func _clear_notes() -> void:
	for idx in _active:
		var m: MeshInstance3D = _note_mesh[idx]
		if m != null:
			m.visible = false
			_pool.append(m)
			_note_mesh[idx] = null
	_active.clear()


func _register_hit(idx: int, late: float, npos: Vector2) -> void:
	_note_state[idx] = NoteState.HIT
	var value := 300
	var text := "PERFECT"
	var col := P.CYAN
	if late > GREAT:
		value = 50
		text = "OK"
		col = P.STEEL
		_counts["ok"] += 1
	elif late > PERFECT:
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
	_hit_flash = 1.0
	_fov_kick = 1.0
	_hit_pulse = 1.0
	_hit_player.play()
	var b := _bursts[_burst_i]
	_burst_i = (_burst_i + 1) % _bursts.size()
	b.position = Vector3(npos.x, npos.y, 0.05)
	b.restart()
	_show_judgement(text, col)
	_bump_combo()


func _register_miss(idx: int) -> void:
	_note_state[idx] = NoteState.MISSED
	_judged += 1
	_counts["miss"] += 1
	if _combo >= 5:
		_miss_player.play()
	_combo = 0
	_miss_flash = 1.0
	_show_judgement("MISS", P.CRIMSON)
	_combo_label.text = ""


func _update_fx(delta: float, t: float) -> void:
	_hit_flash = maxf(_hit_flash - delta * 5.0, 0.0)
	_miss_flash = maxf(_miss_flash - delta * 3.0, 0.0)
	_fov_kick = maxf(_fov_kick - delta * 7.0, 0.0)
	_hit_pulse = maxf(_hit_pulse - delta * 4.0, 0.0)
	_camera.fov = BASE_FOV + 1.8 * _fov_kick * _fov_kick
	_grid_mat.set_shader_parameter("hit_flash", _hit_flash)
	_grid_mat.set_shader_parameter("miss_flash", _miss_flash)
	_flash_rect.color = Color(P.CRIMSON, _miss_flash * 0.18)
	var beat_phase := 0.0
	if t > 0.0:
		beat_phase = fposmod(t * _bpm / 60.0, 1.0)
	var beat_pulse := pow(1.0 - beat_phase, 4.0) if t > 0.0 else 0.0
	_tunnel_mat.set_shader_parameter("pulse", clampf(beat_pulse * 0.55 + _hit_pulse * 0.5, 0.0, 1.0))
	_tunnel_mat.set_shader_parameter("intensity", 0.5 + beat_pulse * 0.15)


func _update_hud(t: float) -> void:
	_score_label.text = "%07d" % _score
	_acc_label.text = "%.2f%%" % (_accuracy() * 100.0)
	var dur := maxf(float(song.get("duration_ms", 1000)) / 1000.0, 1.0)
	var vw := _hud.get_viewport_rect().size.x
	_progress.size = Vector2(vw * clampf(t / dur, 0.0, 1.0), 4)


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
	_combo_label.scale = Vector2(1.18, 1.18)
	_combo_tween = create_tween()
	_combo_tween.tween_property(_combo_label, "scale", Vector2.ONE, 0.12)


func _on_music_finished() -> void:
	# Any notes still pending once the track ends are misses.
	for idx in _notes.size():
		if _note_state[idx] == NoteState.PENDING:
			_register_miss(idx)
	if _finish_timer < 0.0:
		_finish_timer = 1.0


# ---------------------------------------------------------------- input

func _unhandled_input(event: InputEvent) -> void:
	if _paused or _state == State.FINISHED:
		return
	if Settings.control_mode == Settings.ControlMode.TRACKPAD:
		if event is InputEventScreenDrag:
			var vp := get_viewport().get_visible_rect().size
			var px_per_unit := minf(vp.x, vp.y) * 0.55 / 3.0
			var rel: Vector2 = event.relative
			_cursor += Vector2(rel.x, -rel.y) / px_per_unit * Settings.sensitivity
	else:
		if event is InputEventScreenTouch and event.pressed:
			_set_direct(event.position)
		elif event is InputEventScreenDrag:
			_set_direct(event.position)
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_pause()


func _set_direct(screen_pos: Vector2) -> void:
	var origin := _camera.project_ray_origin(screen_pos)
	var dir := _camera.project_ray_normal(screen_pos)
	var hit: Variant = Plane(Vector3(0, 0, 1), 0.0).intersects_ray(origin, dir)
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


# ---------------------------------------------------------------- overlays

func _pause() -> void:
	if _paused or _state == State.FINISHED:
		return
	_paused = true
	_music.stream_paused = true
	_pause_overlay = _overlay_panel()
	var v: VBoxContainer = _pause_overlay.get_meta("box")
	v.add_child(UI.label("PAUSED", 40, P.CYAN))
	var resume := UI.button("RESUME", 26, P.CYAN)
	resume.pressed.connect(_resume)
	v.add_child(resume)
	var restart := UI.button("RESTART", 22)
	restart.pressed.connect(func() -> void: retry_requested.emit())
	v.add_child(restart)
	var quit := UI.button("SONG SELECT", 22)
	quit.pressed.connect(func() -> void: exit_requested.emit())
	v.add_child(quit)


func _resume() -> void:
	if not _paused:
		return
	_paused = false
	if _pause_overlay:
		_pause_overlay.queue_free()
		_pause_overlay = null
	_music.stream_paused = false


func _overlay_panel() -> Control:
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
	panel.add_theme_stylebox_override("panel", UI.glass_box(22, 0.9, 0.25))
	panel.custom_minimum_size = Vector2(520, 0)
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_child(v)
	root.set_meta("box", v)
	_hud.add_child(root)
	return root


func _grade() -> String:
	var acc := _accuracy()
	if _counts["miss"] == 0 and acc >= 0.999:
		return "SS"
	if acc >= 0.95:
		return "S"
	if acc >= 0.90:
		return "A"
	if acc >= 0.80:
		return "B"
	return "C"


func _finish() -> void:
	if _state == State.FINISHED:
		return
	_state = State.FINISHED
	var grade := _grade()
	SongLibrary.last_result = {
		"title": song.get("title", ""), "score": _score, "accuracy": _accuracy(),
		"grade": grade, "max_combo": _max_combo,
	}
	var tw := create_tween()
	tw.tween_property(_music, "volume_db", -40.0, 1.5)
	_results_overlay = _overlay_panel()
	var v: VBoxContainer = _results_overlay.get_meta("box")
	var grade_col := {"SS": P.GOLD, "S": P.CYAN, "A": P.ICE, "B": P.STEEL, "C": P.MAGENTA}
	var gl := UI.label(grade, 96, grade_col[grade])
	gl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(gl)
	var tl := UI.label(str(song.get("title", "")), 24, P.ICE)
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(tl)
	var stats := UI.label("SCORE  %07d\nACCURACY  %.2f%%\nMAX COMBO  %dx" % [_score, _accuracy() * 100.0, _max_combo], 22, P.ICE)
	stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(stats)
	var counts := UI.label("PERFECT %d   ·   GREAT %d   ·   OK %d   ·   MISS %d" % [_counts["perfect"], _counts["great"], _counts["ok"], _counts["miss"]], 17, P.STEEL)
	counts.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(counts)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(row)
	var retry := UI.button("RETRY", 24, P.CYAN)
	retry.pressed.connect(func() -> void: retry_requested.emit())
	row.add_child(retry)
	var back := UI.button("SONG SELECT", 24)
	back.pressed.connect(func() -> void: exit_requested.emit())
	row.add_child(back)
