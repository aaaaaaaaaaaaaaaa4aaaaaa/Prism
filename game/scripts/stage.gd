## Shared 3D world: background layers, neon prism tunnel, 3x3 grid, cursor + trail,
## note pool and hit FX. Used by gameplay, the menu background and the visual
## customizer preview. With `autopilot = true` it plays a fake chart by itself and
## reports live stats, which the preview HUD reads.
extends Node3D

signal stats_changed(stats: Dictionary)

const P = preload("res://scripts/palette.gd")
const TrailScript = preload("res://scripts/cursor_trail.gd")
const Skins = preload("res://scripts/skins.gd")
const Rank = preload("res://scripts/RankCalculator.gd")

const SPAWN_Z := -40.0
const NOTE_SIZE := 0.86
const BASE_FOV := 62.0
const TUNNEL_RADIUS := 6.5
const CAMERA_Z := 4.4

var autopilot := false
var camera: Camera3D
var env: Environment
var tunnel: MeshInstance3D
var tunnel_mat: ShaderMaterial
var _beat_pulse_amt := 1.0
# Tactile plane: the grid leans with cursor velocity and recoils (damped spring)
# toward the hit cell; the cursor stretches along its motion.
var grid_node: MeshInstance3D
var _cur_vel := Vector2.ZERO
var _tilt := Vector2.ZERO
var _rec := 0.0           # recoil depth (spring position)
var _rec_v := 0.0         # recoil spring velocity
var _rec_dir := Vector2.ZERO
var _motion := 1.0
var _cursor_scale := 1.0
var _follow := 0.14
var grid_mat: ShaderMaterial
var backdrop_mat: ShaderMaterial
var cursor_mesh: MeshInstance3D
var trail  # cursor_trail.gd (MeshInstance3D)
var cursor := Vector2.ZERO

var _note_quad: QuadMesh
var _note_material: ShaderMaterial
var _note_image_material: ShaderMaterial
var _active_note_material: ShaderMaterial
var _cursor_material: ShaderMaterial
var _cursor_image_material: ShaderMaterial
var _cover: Texture2D = null
var _pool: Array[MeshInstance3D] = []
var _hold_box: BoxMesh
var _hold_material: ShaderMaterial
var _hold_pool: Array[MeshInstance3D] = []
var _bursts: Array[CPUParticles3D] = []
var _waves: Array = []          # [MeshInstance3D, age]
var _wave_material: ShaderMaterial
var _burst_i := 0
var _hit_flash := 0.0
var _miss_flash := 0.0
var _fov_kick := 0.0
var _hit_pulse := 0.0
var _image_key := ""

# autopilot state
var _ap_time := 0.0
var _ap_next := 1.0
var _ap_notes: Array = []          # [{t, pos: Vector2, mesh, done}]
var _ap_rng := RandomNumberGenerator.new()
var _ap_prev := Vector2i(1, 1)
var stats := {}


func _ready() -> void:
	_build()
	apply_visuals()
	Settings.setting_changed.connect(_on_setting_changed)
	reset_stats()


func _on_setting_changed(key: String, _v: Variant) -> void:
	if key.begins_with("visuals/") or key.begins_with("display/") or key.begins_with("skin/"):
		apply_visuals()


func _build() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_CANVAS
	env.background_canvas_max_layer = -1
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0, 0, 0)
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.glow_enabled = true
	env.glow_strength = 1.0
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 0.6
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var bg_layer := CanvasLayer.new()
	bg_layer.layer = -10
	add_child(bg_layer)
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop_mat = ShaderMaterial.new()
	backdrop_mat.shader = preload("res://shaders/backdrop.gdshader")
	bg.material = backdrop_mat
	bg_layer.add_child(bg)

	camera = Camera3D.new()
	camera.fov = BASE_FOV
	camera.near = 0.05
	camera.far = 120.0
	camera.position = Vector3(0, 0, CAMERA_Z)
	add_child(camera)
	camera.current = true

	tunnel = MeshInstance3D.new()
	tunnel.mesh = _make_tunnel_mesh(8, TUNNEL_RADIUS, -70.0, 4.0)
	tunnel_mat = ShaderMaterial.new()
	tunnel_mat.shader = preload("res://shaders/tunnel.gdshader")
	tunnel.material_override = tunnel_mat
	tunnel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tunnel.rotation.z = PI / 8.0
	add_child(tunnel)

	var grid := MeshInstance3D.new()
	var gq := QuadMesh.new()
	gq.size = Vector2(3.2, 3.2)
	grid.mesh = gq
	grid_mat = ShaderMaterial.new()
	grid_mat.shader = preload("res://shaders/grid.gdshader")
	grid_mat.set_shader_parameter("extent", 1.6)
	grid.material_override = grid_mat
	grid.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(grid)
	grid_node = grid

	_note_quad = QuadMesh.new()
	_note_quad.size = Vector2(NOTE_SIZE, NOTE_SIZE)
	_note_material = ShaderMaterial.new()
	_note_material.shader = preload("res://shaders/note.gdshader")
	_note_image_material = ShaderMaterial.new()
	_note_image_material.shader = preload("res://shaders/note_image.gdshader")
	_active_note_material = _note_material
	for i in 32:
		_pool.append(_new_note_mesh())
	_hold_box = BoxMesh.new()
	_hold_box.size = Vector3(NOTE_SIZE, NOTE_SIZE, 1.0)
	_hold_material = ShaderMaterial.new()
	_hold_material.shader = preload("res://shaders/hold.gdshader")

	trail = MeshInstance3D.new()
	trail.set_script(TrailScript)
	add_child(trail)
	cursor_mesh = MeshInstance3D.new()
	var cq := QuadMesh.new()
	cq.size = Vector2(0.34, 0.34)
	cursor_mesh.mesh = cq
	_cursor_material = ShaderMaterial.new()
	_cursor_material.shader = preload("res://shaders/cursor.gdshader")
	_cursor_image_material = ShaderMaterial.new()
	_cursor_image_material.shader = preload("res://shaders/cursor_image.gdshader")
	cursor_mesh.material_override = _cursor_material
	cursor_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cursor_mesh.position = Vector3(0, 0, 0.03)
	add_child(cursor_mesh)

	for i in 8:
		_bursts.append(_make_burst())
	_wave_material = ShaderMaterial.new()
	_wave_material.shader = preload("res://shaders/shockwave.gdshader")
	var wq := QuadMesh.new()
	wq.size = Vector2(1, 1)
	for i in 6:
		var w := MeshInstance3D.new()
		w.mesh = wq
		w.material_override = _wave_material
		w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		w.visible = false
		add_child(w)
		_waves.append([w, 9.0])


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
		var quad := [
			[Vector2(u0, 0.0), Vector3(p0.x, p0.y, z_far)], [Vector2(u1, 0.0), Vector3(p1.x, p1.y, z_far)],
			[Vector2(u1, 1.0), Vector3(p1.x, p1.y, z_near)], [Vector2(u0, 0.0), Vector3(p0.x, p0.y, z_far)],
			[Vector2(u1, 1.0), Vector3(p1.x, p1.y, z_near)], [Vector2(u0, 1.0), Vector3(p0.x, p0.y, z_near)],
		]
		for v in quad:
			st.set_uv(v[0])
			st.add_vertex(v[1])
	return st.commit()


func _new_note_mesh() -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = _note_quad
	m.material_override = _active_note_material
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


# ------------------------------------------------------------------ visuals

func apply_visuals() -> void:
	var glow := float(Settings.get_value("display/glow"))
	env.glow_enabled = glow > 0.01
	env.glow_intensity = 0.75 * glow
	tunnel.visible = bool(Settings.get_value("visuals/tunnel"))
	_apply_skin()
	for k in ["chevron", "rays", "nebula", "stars", "aurora", "hexgrid"]:
		backdrop_mat.set_shader_parameter(k, 1.0 if bool(Settings.get_value("visuals/" + k)) else 0.0)
	# Image layer: the player's own background wins, else the song cover (if enabled).
	var tint := Color(float(Settings.get_value("visuals/tint_r")), float(Settings.get_value("visuals/tint_g")),
		float(Settings.get_value("visuals/tint_b")), float(Settings.get_value("visuals/tint_a")))
	var tex: Texture2D = null
	var key := ""
	var path := String(Settings.get_value("visuals/image_path"))
	if bool(Settings.get_value("visuals/image")) and path != "":
		tex = Skins.texture(path)
		key = path
	if tex == null and _cover != null and bool(Settings.get_value("visuals/cover_backdrop")):
		tex = _cover
		key = "cover"
		tint = Color(1, 1, 1, 1)
	if tex != null and key != _image_key:
		backdrop_mat.set_shader_parameter("image_tex", tex)
		backdrop_mat.set_shader_parameter("image_size", Vector2(tex.get_width(), tex.get_height()))
	_image_key = key
	backdrop_mat.set_shader_parameter("tint", tint)
	backdrop_mat.set_shader_parameter("brightness", 1.0 - float(Settings.get_value("visuals/dim")))
	backdrop_mat.set_shader_parameter("image_on", 1.0 if tex != null else 0.0)


## Gameplay sets the song's cover art as an optional dimmed backdrop.
func set_cover(tex: Texture2D) -> void:
	_cover = tex
	_image_key = ""
	apply_visuals()


func _apply_skin() -> void:
	# Grid
	grid_mat.set_shader_parameter("style", int(Settings.get_value("skin/grid_style")))
	grid_mat.set_shader_parameter("line_color", Settings.color("skin/grid_color"))
	# Notes
	var note_style := int(Settings.get_value("skin/note_style"))
	var note_tex: Texture2D = null
	if note_style == Settings.NOTE_CUSTOM:
		note_tex = Skins.texture(String(Settings.get_value("skin/note_image")))
	var mat := _note_material
	if note_tex != null:
		mat = _note_image_material
		mat.set_shader_parameter("tex", note_tex)
		mat.set_shader_parameter("tint", Color.WHITE)
	else:
		_note_material.set_shader_parameter("style", note_style if note_style < Settings.NOTE_CUSTOM else 0)
		_note_material.set_shader_parameter("note_color", Settings.color("skin/note_color"))
	_wave_material.set_shader_parameter("color", Settings.color("skin/grid_color"))
	_hold_material.set_shader_parameter("note_color", Settings.color("skin/note_color"))
	if mat != _active_note_material:
		_active_note_material = mat
		for child in get_children():
			if child is MeshInstance3D and child.mesh == _note_quad:
				child.material_override = mat
	# Cursor
	var cur_style := int(Settings.get_value("skin/cursor_style"))
	var cur_col := Settings.color("skin/cursor_color")
	var cur_tex: Texture2D = null
	if cur_style == Settings.CURSOR_CUSTOM:
		cur_tex = Skins.texture(String(Settings.get_value("skin/cursor_image")))
	if cur_tex != null:
		_cursor_image_material.set_shader_parameter("tex", cur_tex)
		_cursor_image_material.set_shader_parameter("tint", Color.WHITE)
		cursor_mesh.material_override = _cursor_image_material
	else:
		_cursor_material.set_shader_parameter("style", cur_style if cur_style < Settings.CURSOR_CUSTOM else 0)
		_cursor_material.set_shader_parameter("core_color", cur_col)
		_cursor_material.set_shader_parameter("rim_color", Settings.color("skin/trail_color"))
		cursor_mesh.material_override = _cursor_material
	var sc := float(Settings.get_value("skin/cursor_scale"))
	_cursor_scale = sc
	cursor_mesh.scale = Vector3(sc, sc, 1.0)
	_motion = float(Settings.get_value("display/grid_motion"))
	var ns := NOTE_SIZE * clampf(float(Settings.get_value("skin/note_size")), 0.4, 1.6)
	_note_quad.size = Vector2(ns, ns)
	_hold_box.size = Vector3(ns, ns, 1.0)
	tunnel_mat.set_shader_parameter("scroll_speed", 1.4 * float(Settings.get_value("visuals/tunnel_speed")))
	_beat_pulse_amt = float(Settings.get_value("visuals/beat_pulse"))
	_follow = 0.14 * float(Settings.get_value("display/camera_follow"))
	# Trail
	trail.visible = bool(Settings.get_value("display/cursor_trail"))
	trail.lifetime = float(Settings.get_value("skin/trail_length"))
	if trail.trail_material:
		trail.trail_material.set_shader_parameter("head_color", cur_col)
		trail.trail_material.set_shader_parameter("tail_color", Settings.color("skin/trail_color"))


# ------------------------------------------------------------------ API for gameplay

func set_cursor(v: Vector2, delta: float) -> void:
	if delta > 0.0:
		_cur_vel = _cur_vel.lerp((v - cursor) / delta, 1.0 - exp(-delta * 18.0))
	cursor = v
	cursor_mesh.position = Vector3(v.x, v.y, 0.03)
	# Momentum: stretch the cursor up to 30% along its direction of travel.
	var speed := _cur_vel.length()
	var stretch := 1.0 + clampf(speed * 0.025, 0.0, 0.3) * _motion
	if speed > 0.5:
		cursor_mesh.rotation.z = atan2(_cur_vel.y, _cur_vel.x)
	cursor_mesh.scale = Vector3(_cursor_scale * stretch, _cursor_scale / sqrt(stretch), 1.0)
	trail.push_point(Vector3(v.x, v.y, 0.02), delta)
	grid_mat.set_shader_parameter("cursor", v)
	var target := Vector3(v.x * _follow, v.y * _follow, CAMERA_Z)
	camera.position = camera.position.lerp(target, 1.0 - exp(-delta * 8.0))


func acquire_note() -> MeshInstance3D:
	var m: MeshInstance3D = _pool.pop_back() if not _pool.is_empty() else _new_note_mesh()
	m.visible = true
	return m


func release_note(m: MeshInstance3D) -> void:
	if m == null:
		return
	m.visible = false
	_pool.append(m)


func acquire_hold() -> MeshInstance3D:
	var m: MeshInstance3D
	if _hold_pool.is_empty():
		m = MeshInstance3D.new()
		m.mesh = _hold_box
		m.material_override = _hold_material
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(m)
	else:
		m = _hold_pool.pop_back()
	m.visible = true
	return m


func release_hold(m: MeshInstance3D) -> void:
	if m == null:
		return
	m.visible = false
	_hold_pool.append(m)


## Hold body from z_head (nearer the camera) back to z_tail.
func place_hold(m: MeshInstance3D, grid_pos: Vector2, z_head: float, z_tail: float, fade: float, active: bool) -> void:
	var length := maxf(z_head - z_tail, 0.001)
	m.position = Vector3(grid_pos.x, grid_pos.y, (z_head + z_tail) * 0.5)
	m.scale = Vector3(1.0, 1.0, length)
	m.set_instance_shader_parameter("fade", fade)
	m.set_instance_shader_parameter("active", 1.0 if active else 0.0)


func place_note(m: MeshInstance3D, grid_pos: Vector2, z: float, fade: float, flash: float, dir: Vector2 = Vector2.ZERO) -> void:
	m.position = Vector3(grid_pos.x, grid_pos.y, z)
	m.set_instance_shader_parameter("fade", fade)
	m.set_instance_shader_parameter("flash", flash)
	m.set_instance_shader_parameter("dir", dir)


func hit_fx(grid_pos: Vector2) -> void:
	_rec_v -= 2.6          # kick the recoil spring: the plane gives under the hit
	_rec_dir = grid_pos
	_hit_flash = 1.0
	_hit_pulse = 1.0
	if bool(Settings.get_value("display/fov_kick")):
		_fov_kick = 1.0
	var effect := int(Settings.get_value("skin/hit_effect"))
	if effect == 0 or effect == 2:
		var b := _bursts[_burst_i]
		_burst_i = (_burst_i + 1) % _bursts.size()
		b.position = Vector3(grid_pos.x, grid_pos.y, 0.05)
		b.restart()
	if effect == 1 or effect == 2:
		var oldest: Array = _waves[0]
		for wv in _waves:
			if float(wv[1]) > float(oldest[1]):
				oldest = wv
		oldest[1] = 0.0
		var wm: MeshInstance3D = oldest[0]
		wm.position = Vector3(grid_pos.x, grid_pos.y, 0.04)
		wm.visible = true


## Damped spring (k=190, c=15: one small overshoot) for recoil, smoothed lean for tilt.
func _update_plane(delta: float) -> void:
	if grid_node == null:
		return
	var dt := minf(delta, 1.0 / 30.0)
	_rec_v += (-190.0 * _rec - 15.0 * _rec_v) * dt
	_rec += _rec_v * dt
	var lean := Vector2(clampf(_cur_vel.x * 0.01, -0.05, 0.05), clampf(_cur_vel.y * 0.01, -0.05, 0.05))
	_tilt = _tilt.lerp(lean, 1.0 - exp(-dt * 10.0))
	var m := _motion
	grid_node.position.z = _rec * 0.05 * m
	grid_node.rotation.x = (-_tilt.y + _rec_dir.y * _rec * 0.035) * m
	grid_node.rotation.y = (_tilt.x - _rec_dir.x * _rec * 0.035) * m


func miss_fx() -> void:
	_miss_flash = 1.0


func miss_flash_amount() -> float:
	return _miss_flash


func update_fx(delta: float, t: float, bpm: float) -> void:
	_update_plane(delta)
	for wv in _waves:
		if float(wv[1]) < 1.0:
			wv[1] = float(wv[1]) + delta * 3.2
			var wm: MeshInstance3D = wv[0]
			var sc := 0.7 + float(wv[1]) * 1.6
			wm.scale = Vector3(sc, sc, 1.0)
			wm.set_instance_shader_parameter("age", float(wv[1]))
			if float(wv[1]) >= 1.0:
				wm.visible = false
	_hit_flash = maxf(_hit_flash - delta * 5.0, 0.0)
	_miss_flash = maxf(_miss_flash - delta * 3.0, 0.0)
	_fov_kick = maxf(_fov_kick - delta * 7.0, 0.0)
	_hit_pulse = maxf(_hit_pulse - delta * 4.0, 0.0)
	var kick := 1.8 * float(Settings.get_value("display/fov_kick_strength"))
	camera.fov = BASE_FOV + kick * _fov_kick * _fov_kick
	grid_mat.set_shader_parameter("hit_flash", _hit_flash)
	grid_mat.set_shader_parameter("miss_flash", _miss_flash)
	var beat_pulse := 0.0
	if t > 0.0:
		beat_pulse = pow(1.0 - fposmod(t * bpm / 60.0, 1.0), 4.0) * _beat_pulse_amt
	var glow := float(Settings.get_value("display/glow"))
	tunnel_mat.set_shader_parameter("pulse", clampf(beat_pulse * 0.55 + _hit_pulse * 0.5, 0.0, 1.0))
	tunnel_mat.set_shader_parameter("intensity", (0.3 + beat_pulse * 0.12) * clampf(0.4 + glow * 0.6, 0.2, 1.6))
	backdrop_mat.set_shader_parameter("pulse", beat_pulse)


# ------------------------------------------------------------------ autopilot preview

func reset_stats() -> void:
	stats = {"score": 0, "combo": 0, "max_combo": 0, "hits": 0, "misses": 0, "notes": 0,
		"acc_points": 0, "accuracy": 1.0, "grade": "SS"}


func _process(delta: float) -> void:
	if not autopilot:
		return
	_ap_time += delta
	var t := _ap_time
	var bpm := 150.0
	var beat := 60.0 / bpm
	var approach := 0.75
	while _ap_next < t + approach:
		var gap_beats: float = [0.5, 0.5, 1.0, 0.5, 0.25][_ap_rng.randi() % 5]
		var step := Vector2i(_ap_rng.randi_range(-1, 1), _ap_rng.randi_range(-1, 1))
		if gap_beats >= 1.0:
			step *= 2
		var nxt := Vector2i(clampi(_ap_prev.x + step.x, 0, 2), clampi(_ap_prev.y + step.y, 0, 2))
		if nxt == _ap_prev:
			nxt = Vector2i(2 - _ap_prev.x, _ap_prev.y)
		var npos := Vector2(nxt.x - 1, nxt.y - 1)
		if not _ap_notes.is_empty():
			_ap_notes[-1]["dir"] = npos - _ap_notes[-1]["pos"]
		_ap_prev = nxt
		_ap_notes.append({"t": _ap_next, "pos": npos, "mesh": acquire_note(),
			"done": false, "miss": _ap_rng.randf() < 0.04, "dir": Vector2.ZERO})
		_ap_next += beat * gap_beats
	# Steer toward the next unjudged note.
	var target := cursor
	for n in _ap_notes:
		if not n["done"]:
			target = n["pos"] if not n["miss"] else n["pos"] + Vector2(0.9, 0.0)
			break
	set_cursor(cursor.lerp(target, 1.0 - exp(-delta * 11.0)), delta)
	var i := 0
	while i < _ap_notes.size():
		var n: Dictionary = _ap_notes[i]
		var dt: float = t - float(n["t"])
		var remove := false
		if not n["done"] and dt >= 0.0:
			n["done"] = true
			stats["notes"] += 1
			if n["miss"] or cursor.distance_to(n["pos"]) > 0.7:
				stats["misses"] += 1
				stats["combo"] = 0
				miss_fx()
			else:
				stats["hits"] += 1
				stats["combo"] += 1
				stats["max_combo"] = maxi(stats["max_combo"], stats["combo"])
				stats["acc_points"] += 300
				stats["score"] += int(300 * (1.0 + minf(stats["combo"], 100) / 100.0))
				hit_fx(n["pos"])
				remove = true
			stats["accuracy"] = float(stats["acc_points"]) / float(stats["notes"] * 300)
			stats["grade"] = Rank.grade_for(stats["accuracy"], stats["misses"])
			stats_changed.emit(stats)
		if not remove:
			var z := SPAWN_Z * ((float(n["t"]) - t) / approach)
			var fade := smoothstep(0.0, 0.22, 1.0 - (float(n["t"]) - t) / approach)
			if n["done"]:
				fade *= clampf(1.0 - dt * 4.0, 0.0, 1.0) * 0.6
				remove = fade <= 0.0
			place_note(n["mesh"], n["pos"], z, fade, 0.0, n["dir"])
		if remove:
			release_note(n["mesh"])
			_ap_notes.remove_at(i)
		else:
			i += 1
	if stats["notes"] >= 400:
		reset_stats()
	update_fx(delta, t, bpm)
