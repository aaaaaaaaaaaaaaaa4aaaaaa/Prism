## Autoload "Settings": every player option, persisted to user://settings.cfg.
## Values are applied live (volume, FPS) and saved automatically (debounced).
extends Node

signal setting_changed(key: String, value: Variant)

enum ControlMode { TRACKPAD, DIRECT, JOYSTICK }

const PATH := "user://settings.cfg"
const HIT_SOUNDS := ["Prism", "Click", "Pop", "Kick", "Rim", "Tick", "Clap", "Soft", "Off"]
const FPS_CHOICES := ["60", "90", "120", "Uncapped"]
const FPS_VALUES := [60, 90, 120, 0]
const CONTROL_MODES := ["Relative Trackpad", "Direct Touch / Swipe", "Side Joystick"]
const CONTROL_SHORT := ["Trackpad", "Direct", "Joystick"]
const CURSOR_STYLES := ["Prism Orb", "Soft Glow", "Crisp Dot", "Star", "Ring", "Crosshair", "Square", "Diamond", "Comet", "Custom Image"]
const NOTE_STYLES := ["Neon Square", "Solid", "Thin Frame", "Gradient", "Directional", "Circle", "Hexagon", "Diamond", "Orb", "Brackets", "Custom Image"]
const HIT_EFFECTS := ["Burst", "Shockwave", "Burst + Shockwave", "None"]
const CURSOR_CUSTOM := 9
const NOTE_CUSTOM := 10
const GRID_STYLES := ["None", "Corners", "Border", "Full Grid"]
## Swatches offered by "color" settings (brand palette + a few extras).
const SWATCHES := ["#00F0FF", "#FF2A85", "#FFE600", "#F4F7FF", "#FF334B", "#A54BFF", "#2EE59D", "#FF8A3D"]

const DEFAULTS := {
	"audio/master_volume": 1.0,
	"audio/music_volume": 0.85,
	"audio/sfx_volume": 0.7,
	"audio/offset_ms": 0,
	"audio/hit_sound": 0,
	"audio/menu_music": 0.55,
	"audio/ui_sounds": true,
	"controls/mode": 0,
	"controls/sensitivity": 1.4,
	"controls/approach_ms": 750,
	"controls/use_map_approach": true,
	"controls/hit_window_ms": 130,
	"controls/hitbox": 0.12,
	"controls/haptics": true,
	"controls/smoothing": 0.35,
	"controls/joy_side": 1,
	"meta/settings_rev": 5,
	"meta/onboarded": false,
	"controls/joy_radius": 120,
	"controls/joy_deadzone": 0.08,
	"controls/joy_curve": 1.3,
	"controls/joy_response": 0,
	"controls/joy_floating": true,
	"controls/joy_speed": 6.0,
	"controls/gamepad": true,
	"display/target_fps": 2,
	"display/glow": 0.6,
	"display/render_scale": 1.0,
	"display/fov_kick": true,
	"display/fov_kick_strength": 1.0,
	"display/cursor_trail": true,
	"display/hit_error_bar": true,
	"hud/combo": true,
	"hud/accuracy": true,
	"hud/grade": true,
	"hud/score": true,
	"hud/counters": false,
	"hud/progress": true,
	"skin/cursor_style": 0,
	"skin/cursor_image": "",
	"skin/cursor_scale": 1.0,
	"skin/cursor_color": "#FFE600",
	"skin/trail_color": "#00F0FF",
	"skin/trail_length": 0.14,
	"skin/note_style": 0,
	"skin/note_image": "",
	"skin/note_color": "#FF2A85",
	"skin/note_size": 1.0,
	"visuals/tunnel_speed": 1.0,
	"visuals/beat_pulse": 1.0,
	"display/camera_follow": 1.0,
	"display/grid_motion": 1.0,
	"display/miss_flash": 1.0,
	"hud/judgements": true,
	"skin/grid_style": 1,
	"skin/hit_effect": 2,
	"skin/grid_color": "#00F0FF",
	"visuals/tunnel": true,
	"visuals/chevron": false,
	"visuals/rays": false,
	"visuals/nebula": false,
	"visuals/stars": false,
	"visuals/aurora": false,
	"visuals/hexgrid": false,
	"visuals/image": false,
	"visuals/image_path": "",
	"visuals/tint_r": 1.0,
	"visuals/tint_g": 1.0,
	"visuals/tint_b": 1.0,
	"visuals/tint_a": 0.6,
	"visuals/cover_backdrop": true,
	"visuals/dim": 0.72,
	"play/ranked": true,
	"play/no_fail": false,
	"play/speed": 1.0,
	"play/hidden": false,
	"play/mirror": false,
	"library/sort": 0,
	"library/filter": 0,
	"library/min_stars": 0.0,
}

## Drives the settings drawer UI (and its search). Sections in display order.
const SECTIONS := [
	{"id": "presets", "title": "Presets", "icon": "star"},
	{"id": "gameplay", "title": "Gameplay & Timing", "icon": "play"},
	{"id": "controls", "title": "Controls", "icon": "controls"},
	{"id": "skin", "title": "Visuals & Skins", "icon": "visuals"},
	{"id": "hud", "title": "HUD & Readability", "icon": "display"},
	{"id": "audio", "title": "Audio & Sync", "icon": "audio"},
	{"id": "profile", "title": "Profile & Data", "icon": "profile"},
]
const SCHEMA := [
	{"section": "gameplay", "key": "controls/use_map_approach", "label": "Use Map AR", "type": "toggle", "hint": "Each map sets its own approach rate. Off = your AR below."},
	{"section": "gameplay", "key": "controls/approach_ms", "label": "Approach Rate (AR)", "type": "slider", "min": 300, "max": 1500, "step": 25, "fmt": "ms"},
	{"section": "gameplay", "key": "controls/hit_window_ms", "label": "Hit Window", "type": "slider", "min": 60, "max": 200, "step": 5, "fmt": "ms_pm", "hint": "Timing leniency. Wider = easier, lower PP ceiling."},
	{"section": "gameplay", "key": "controls/hitbox", "label": "Hitbox Padding", "type": "slider", "min": 0.0, "max": 0.35, "step": 0.01, "fmt": "cells", "hint": "Extra reach around each note, in cells."},
	{"section": "gameplay", "key": "play/no_fail", "label": "No Fail", "type": "toggle"},
	{"section": "gameplay", "key": "play/ranked", "label": "Ranked (earn PP)", "type": "toggle", "hint": "Off = casual. Scores stay out of your PP."},
	{"section": "controls", "key": "controls/mode", "label": "Control Mode", "type": "choice", "options": CONTROL_MODES},
	{"section": "controls", "key": "controls/sensitivity", "label": "Sensitivity", "type": "slider", "min": 0.5, "max": 3.0, "step": 0.05, "fmt": "x", "hint": "Trackpad speed; stick reach and speed."},
	{"section": "controls", "key": "controls/smoothing", "label": "Cursor Smoothing", "type": "slider", "min": 0.0, "max": 1.0, "step": 0.05, "fmt": "pct", "hint": "0% = raw input. Higher = smoother glide, a hair of lag."},
	{"section": "controls", "key": "controls/joy_side", "label": "Joystick Side", "type": "choice", "options": ["Left", "Right"]},
	{"section": "controls", "key": "controls/joy_response", "label": "Joystick Response", "type": "choice", "options": ["Position (aim)", "Velocity (steer)"]},
	{"section": "controls", "key": "controls/joy_floating", "label": "Floating Stick", "type": "toggle"},
	{"section": "controls", "key": "controls/joy_radius", "label": "Stick Radius", "type": "slider", "min": 60, "max": 220, "step": 5, "fmt": "px"},
	{"section": "controls", "key": "controls/joy_deadzone", "label": "Stick Deadzone", "type": "slider", "min": 0.0, "max": 0.4, "step": 0.01, "fmt": "pct"},
	{"section": "controls", "key": "controls/joy_curve", "label": "Stick Curve", "type": "slider", "min": 1.0, "max": 3.0, "step": 0.05, "fmt": "x", "hint": "Above 1 = finer aim near centre."},
	{"section": "controls", "key": "controls/joy_speed", "label": "Steer Speed", "type": "slider", "min": 2.0, "max": 14.0, "step": 0.5, "fmt": "cps"},
	{"section": "controls", "key": "controls/gamepad", "label": "Controller", "type": "toggle", "hint": "Left stick aims. Start pauses, Back retries."},
	{"section": "controls", "key": "controls/haptics", "label": "Haptics", "type": "toggle"},
	{"section": "skin", "key": "skin/grid_style", "label": "Grid Style", "type": "choice", "options": GRID_STYLES},
	{"section": "skin", "key": "skin/grid_color", "label": "Grid Color", "type": "color"},
	{"section": "skin", "key": "skin/note_style", "label": "Note Style", "type": "choice", "options": NOTE_STYLES},
	{"section": "skin", "key": "skin/note_color", "label": "Note Color", "type": "color"},
	{"section": "skin", "key": "skin/note_size", "label": "Note Size", "type": "slider", "min": 0.6, "max": 1.3, "step": 0.05, "fmt": "x", "hint": "Visual only. Hitbox Padding sets reach."},
	{"section": "skin", "key": "skin/hit_effect", "label": "Hit Effect", "type": "choice", "options": HIT_EFFECTS},
	{"section": "skin", "key": "skin/cursor_style", "label": "Cursor Style", "type": "choice", "options": CURSOR_STYLES},
	{"section": "skin", "key": "skin/cursor_color", "label": "Cursor Color", "type": "color"},
	{"section": "skin", "key": "skin/cursor_scale", "label": "Cursor Size", "type": "slider", "min": 0.5, "max": 2.0, "step": 0.05, "fmt": "x"},
	{"section": "skin", "key": "display/cursor_trail", "label": "Cursor Trail", "type": "toggle"},
	{"section": "skin", "key": "skin/trail_color", "label": "Trail Color", "type": "color"},
	{"section": "skin", "key": "skin/trail_length", "label": "Trail Length", "type": "slider", "min": 0.04, "max": 0.4, "step": 0.01, "fmt": "s"},
	{"section": "skin", "key": "visuals/cover_backdrop", "label": "Cover Backdrop", "type": "toggle"},
	{"section": "skin", "key": "visuals/dim", "label": "Background Dim", "type": "slider", "min": 0.0, "max": 0.95, "step": 0.01, "fmt": "pct"},
	{"section": "skin", "key": "visuals/tunnel_speed", "label": "Tunnel Speed", "type": "slider", "min": 0.0, "max": 3.0, "step": 0.1, "fmt": "x"},
	{"section": "skin", "key": "visuals/beat_pulse", "label": "Beat Pulse", "type": "slider", "min": 0.0, "max": 2.0, "step": 0.05, "fmt": "x", "hint": "How hard the tunnel throbs on the beat."},
	{"section": "skin", "key": "display/camera_follow", "label": "Camera Follow", "type": "slider", "min": 0.0, "max": 2.0, "step": 0.05, "fmt": "x", "hint": "View leans toward the cursor. 0 = locked."},
	{"section": "skin", "key": "display/grid_motion", "label": "Plane Motion", "type": "slider", "min": 0.0, "max": 1.5, "step": 0.05, "fmt": "x", "hint": "Grid lean, hit recoil and cursor stretch. 0 = rock solid."},
	{"section": "skin", "key": "display/miss_flash", "label": "Miss Flash", "type": "slider", "min": 0.0, "max": 1.0, "step": 0.05, "fmt": "pct"},
	{"section": "skin", "key": "display/glow", "label": "Bloom", "type": "slider", "min": 0.0, "max": 2.0, "step": 0.05, "fmt": "x"},
	{"section": "skin", "key": "display/render_scale", "label": "Render Scale (3D)", "type": "slider", "min": 0.5, "max": 1.0, "step": 0.05, "fmt": "pct", "hint": "Lower = higher FPS on weak phones. UI stays sharp."},
	{"section": "skin", "key": "display/target_fps", "label": "Target FPS", "type": "choice", "options": FPS_CHOICES},
	{"section": "hud", "key": "hud/combo", "label": "Combo", "type": "toggle"},
	{"section": "hud", "key": "hud/accuracy", "label": "Accuracy", "type": "toggle"},
	{"section": "hud", "key": "hud/grade", "label": "Grade", "type": "toggle"},
	{"section": "hud", "key": "hud/score", "label": "Score", "type": "toggle"},
	{"section": "hud", "key": "hud/judgements", "label": "Judgements", "type": "toggle"},
	{"section": "hud", "key": "hud/counters", "label": "Hit Counters", "type": "toggle"},
	{"section": "hud", "key": "hud/progress", "label": "Progress + HP Bars", "type": "toggle"},
	{"section": "hud", "key": "display/hit_error_bar", "label": "Hit Error Meter", "type": "toggle"},
	{"section": "hud", "key": "display/fov_kick", "label": "FOV Kick", "type": "toggle"},
	{"section": "hud", "key": "display/fov_kick_strength", "label": "FOV Kick Strength", "type": "slider", "min": 0.0, "max": 2.0, "step": 0.05, "fmt": "x"},
	{"section": "audio", "key": "audio/master_volume", "label": "Master", "type": "slider", "min": 0.0, "max": 1.0, "step": 0.01, "fmt": "pct"},
	{"section": "audio", "key": "audio/music_volume", "label": "Music", "type": "slider", "min": 0.0, "max": 1.0, "step": 0.01, "fmt": "pct"},
	{"section": "audio", "key": "audio/sfx_volume", "label": "Hitsounds", "type": "slider", "min": 0.0, "max": 1.0, "step": 0.01, "fmt": "pct"},
	{"section": "audio", "key": "audio/hit_sound", "label": "Hitsound", "type": "choice", "options": HIT_SOUNDS},
	{"section": "audio", "key": "audio/menu_music", "label": "Menu Music", "type": "slider", "min": 0.0, "max": 1.0, "step": 0.01, "fmt": "pct"},
	{"section": "audio", "key": "audio/ui_sounds", "label": "UI Clicks", "type": "toggle"},
	{"section": "audio", "key": "audio/offset_ms", "label": "Universal Offset", "type": "slider", "min": -200, "max": 200, "step": 1, "fmt": "ms_signed", "hint": "Notes feel early? Go positive. Or tap to calibrate."},
]

## Built-in presets: each one is a bundle of settings applied in one tap.
const PRESET_PATH := "user://presets.json"
const BUILTIN_PRESETS := {
	"Balanced": {"controls/mode": 0, "controls/sensitivity": 1.4, "controls/hit_window_ms": 130, "controls/hitbox": 0.12,
		"controls/use_map_approach": true, "skin/grid_style": 1, "visuals/tunnel": true, "display/glow": 0.6,
		"display/fov_kick": true, "display/cursor_trail": true, "hud/counters": false},
	"Pro Trackpad": {"controls/smoothing": 0.15, "controls/mode": 0, "controls/sensitivity": 1.9, "controls/hit_window_ms": 105, "controls/hitbox": 0.06,
		"skin/grid_style": 1,
	"skin/hit_effect": 2, "skin/cursor_style": 2, "skin/note_style": 2, "visuals/tunnel": false, "display/glow": 0.5,
		"display/fov_kick": false, "hud/counters": true, "display/hit_error_bar": true, "skin/trail_length": 0.08},
	"Joystick Aim": {"controls/mode": 2, "controls/joy_response": 0, "controls/sensitivity": 1.25, "controls/joy_deadzone": 0.1,
		"controls/joy_curve": 1.4, "controls/joy_floating": true, "controls/joy_radius": 130, "controls/hitbox": 0.16,
		"controls/hit_window_ms": 140},
	"Joystick Steer": {"controls/mode": 2, "controls/joy_response": 1, "controls/joy_speed": 7.0, "controls/sensitivity": 1.2,
		"controls/joy_deadzone": 0.12, "controls/joy_curve": 1.6, "controls/joy_floating": false, "controls/hitbox": 0.18},
	"Direct Touch Casual": {"controls/smoothing": 0.55, "controls/mode": 1, "controls/hit_window_ms": 165, "controls/hitbox": 0.22, "play/no_fail": true,
		"play/ranked": false, "controls/use_map_approach": false, "controls/approach_ms": 950, "skin/grid_style": 3},
	"Minimal": {"visuals/tunnel": false, "visuals/chevron": false, "visuals/rays": false, "visuals/nebula": false,
		"visuals/cover_backdrop": true, "visuals/dim": 0.85, "skin/grid_style": 1, "skin/note_style": 2,
		"skin/cursor_style": 1, "display/glow": 0.4, "display/fov_kick": false, "hud/progress": false, "hud/grade": false},
	"Max Visuals": {"visuals/tunnel_speed": 1.6, "visuals/beat_pulse": 1.5, "visuals/tunnel": true, "visuals/rays": true, "visuals/nebula": true, "display/glow": 1.6,
		"skin/note_style": 3, "skin/cursor_style": 0, "skin/trail_length": 0.26, "display/fov_kick": true,
		"display/fov_kick_strength": 1.5, "visuals/dim": 0.6, "skin/grid_style": 2},
	"Insane Ready": {"controls/smoothing": 0.2, "controls/use_map_approach": true, "skin/note_size": 0.9,
		"display/fov_kick": false, "display/miss_flash": 0.4, "hud/judgements": false, "display/camera_follow": 0.6,
		"visuals/beat_pulse": 0.6, "skin/trail_length": 0.1, "display/hit_error_bar": true},
	"Cinematic": {"visuals/tunnel_speed": 1.3, "visuals/beat_pulse": 1.6, "display/camera_follow": 1.6,
		"visuals/aurora": true, "visuals/stars": true, "display/glow": 1.4, "skin/trail_length": 0.3, "skin/hit_effect": 2},
	"Battery Saver": {"display/render_scale": 0.7, "visuals/tunnel_speed": 0.6, "display/target_fps": 0, "display/glow": 0.0, "visuals/tunnel": false, "visuals/rays": false,
		"visuals/nebula": false,
	"visuals/stars": false,
	"visuals/aurora": false,
	"visuals/hexgrid": false, "visuals/chevron": false, "visuals/cover_backdrop": false, "display/cursor_trail": false},
}
## Keys never stored in presets (library state, per-run mods).
const PRESET_SKIP := ["library/", "play/speed"]

var path := PATH
var preset_path := PRESET_PATH
var values := {}
var _dirty := false
var _save_timer: Timer


func _ready() -> void:
	_save_timer = Timer.new()
	_save_timer.one_shot = true
	_save_timer.wait_time = 0.4
	_save_timer.timeout.connect(save_settings)
	add_child(_save_timer)
	load_settings()


func load_settings() -> void:
	values = DEFAULTS.duplicate(true)
	var cfg := ConfigFile.new()
	if cfg.load(path) == OK:
		for key in DEFAULTS:
			var parts: PackedStringArray = String(key).split("/")
			if cfg.has_section_key(parts[0], parts[1]):
				values[key] = _coerce(key, cfg.get_value(parts[0], parts[1]))
		# Rev 2: the side joystick moved to the right by default (most players aim
		# with the right thumb), so older saves that still had Left move over once.
		if not cfg.has_section_key("meta", "onboarded"):
			values["meta/onboarded"] = true   # existing players skip first-launch setup
		var rev := int(cfg.get_value("meta", "settings_rev", 1))
		if rev < 2:
			values["controls/joy_side"] = 1
		if rev < 3 and cfg.has_section_key("audio", "hit_sound"):
			# Rev 3 reordered the hit sounds (new default "Prism"). Old default Click -> Prism.
			var old_map := {0: 0, 1: 5, 2: 6, 3: 7, 4: 8}
			values["audio/hit_sound"] = int(old_map.get(int(cfg.get_value("audio", "hit_sound")), 0))
		if rev < 4:
			# Rev 4 added note/cursor styles before "Custom Image": keep custom skins selected.
			if int(values["skin/note_style"]) == 7:
				values["skin/note_style"] = NOTE_CUSTOM
			if int(values["skin/cursor_style"]) == 6:
				values["skin/cursor_style"] = CURSOR_CUSTOM
		if rev < 5 and is_equal_approx(float(values["display/glow"]), 1.0):
			values["display/glow"] = 0.6   # rev 5: calmer default bloom (only if never changed)
	values["meta/settings_rev"] = DEFAULTS["meta/settings_rev"]
	apply_all()


func save_settings() -> void:
	var cfg := ConfigFile.new()
	for key in values:
		var parts: PackedStringArray = String(key).split("/")
		cfg.set_value(parts[0], parts[1], values[key])
	cfg.save(path)
	_dirty = false


func get_value(key: String) -> Variant:
	return values.get(key, DEFAULTS.get(key))


func set_value(key: String, value: Variant) -> void:
	if not DEFAULTS.has(key):
		push_warning("Prism: unknown setting " + key)
		return
	value = _coerce(key, value)
	if values.get(key) == value:
		return
	values[key] = value
	_apply(key)
	setting_changed.emit(key, value)
	_dirty = true
	if is_inside_tree():
		_save_timer.start()
	else:
		save_settings()


func reset_all() -> void:
	values = DEFAULTS.duplicate(true)
	apply_all()
	save_settings()
	for key in values:
		setting_changed.emit(key, values[key])


func _coerce(key: String, value: Variant) -> Variant:
	var def: Variant = DEFAULTS[key]
	match typeof(def):
		TYPE_BOOL:
			return bool(value)
		TYPE_INT:
			return int(value)
		TYPE_FLOAT:
			return float(value)
		TYPE_STRING:
			return str(value)
	return value


func apply_all() -> void:
	for key in values:
		_apply(key)


func _apply(key: String) -> void:
	match key:
		"audio/master_volume":
			AudioServer.set_bus_volume_db(0, linear_to_db_safe(float(values[key])))
		"display/target_fps":
			Engine.max_fps = FPS_VALUES[clampi(int(values[key]), 0, FPS_VALUES.size() - 1)]
		"display/render_scale":
			# 3D resolution: below 100% renders the tunnel at fewer pixels (big GPU/battery
			# saving on phones); the UI stays sharp.
			var tree := Engine.get_main_loop() as SceneTree
			if tree != null and tree.root != null:
				tree.root.scaling_3d_scale = clampf(float(values[key]), 0.5, 1.0)


# ---- presets ---------------------------------------------------------------

## Color themes: note, cursor, trail and grid colors plus the background tint, in one tap.
const COLOR_THEMES := {
	"Prism": ["#FF2A85", "#FFE600", "#00F0FF", "#00F0FF", [1.0, 1.0, 1.0]],
	"Sunset": ["#FF6B3D", "#FFD166", "#FF2A85", "#FFB347", [1.0, 0.75, 0.6]],
	"Mint": ["#2EE59D", "#F4F7FF", "#00F0FF", "#2EE59D", [0.7, 1.0, 0.9]],
	"Vaporwave": ["#FF71CE", "#01CDFE", "#B967FF", "#05FFA1", [0.9, 0.7, 1.0]],
	"Mono": ["#F4F7FF", "#F4F7FF", "#8A94B0", "#8A94B0", [0.85, 0.85, 0.9]],
	"Inferno": ["#FF334B", "#FFE600", "#FF8A3D", "#FF334B", [1.0, 0.55, 0.45]],
	"Ocean": ["#3DA5FF", "#B4F8FF", "#00F0FF", "#3D7BFF", [0.55, 0.8, 1.0]],
	"Sakura": ["#FFB7D5", "#FFFFFF", "#FF7EB9", "#FFB7D5", [1.0, 0.8, 0.9]],
	"Toxic": ["#B6FF00", "#00F0FF", "#B6FF00", "#6BFF3D", [0.75, 1.0, 0.6]],
}


func apply_theme(theme_name: String) -> bool:
	if not COLOR_THEMES.has(theme_name):
		return false
	var t: Array = COLOR_THEMES[theme_name]
	set_value("skin/note_color", t[0])
	set_value("skin/cursor_color", t[1])
	set_value("skin/trail_color", t[2])
	set_value("skin/grid_color", t[3])
	set_value("visuals/tint_r", t[4][0])
	set_value("visuals/tint_g", t[4][1])
	set_value("visuals/tint_b", t[4][2])
	return true


func user_presets() -> Dictionary:
	if not FileAccess.file_exists(preset_path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(preset_path))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


func _write_user_presets(d: Dictionary) -> void:
	var f := FileAccess.open(preset_path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(d, "\t"))
		f.close()


## Applies a built-in or saved preset. Returns false if the name is unknown.
func apply_preset(preset_name: String) -> bool:
	var values_to_set: Dictionary = BUILTIN_PRESETS.get(preset_name, {})
	if values_to_set.is_empty():
		values_to_set = user_presets().get(preset_name, {})
	if values_to_set.is_empty():
		return false
	for k in values_to_set:
		if DEFAULTS.has(k):
			set_value(k, values_to_set[k])
	return true


## Saves every current setting (except library state / speed) under `preset_name`.
func save_preset(preset_name: String) -> void:
	var snap := {}
	for k in values:
		var skip := false
		for prefix in PRESET_SKIP:
			if String(k).begins_with(prefix):
				skip = true
		if not skip:
			snap[k] = values[k]
	var d := user_presets()
	d[preset_name.strip_edges().substr(0, 24)] = snap
	_write_user_presets(d)


func delete_preset(preset_name: String) -> void:
	var d := user_presets()
	d.erase(preset_name)
	_write_user_presets(d)


func schema_for(section: String) -> Array:
	var out: Array = []
	for item in SCHEMA:
		if String(item.get("section", String(item["key"]).get_slice("/", 0))) == section:
			out.append(item)
	return out


func color(key: String) -> Color:
	return Color.from_string(String(get_value(key)), Color.WHITE)


static func format_value(item: Dictionary, v: Variant) -> String:
	match String(item.get("fmt", "")):
		"pct":
			return "%d%%" % roundi(float(v) * 100.0)
		"x":
			return "%.2fx" % float(v)
		"ms":
			return "%d ms" % int(v)
		"ms_signed":
			return "%+d ms" % int(v)
		"ms_pm":
			return "±%d ms" % int(v)
		"px":
			return "%d px" % int(v)
		"s":
			return "%d ms" % roundi(float(v) * 1000.0)
		"cps":
			return "%.1f cells/s" % float(v)
		"cells":
			return "+%.2f cells" % float(v)
	return str(v)


# ---- convenience accessors used by gameplay ------------------------------

func control_mode() -> int:
	return int(values["controls/mode"])


func sensitivity() -> float:
	return float(values["controls/sensitivity"])


func offset_ms() -> int:
	return int(values["audio/offset_ms"])


func music_db() -> float:
	return linear_to_db_safe(float(values["audio/music_volume"]))


func sfx_db() -> float:
	return linear_to_db_safe(float(values["audio/sfx_volume"]))


func effective_approach_ms(map_approach_ms: int) -> int:
	if bool(values["controls/use_map_approach"]) and map_approach_ms > 0:
		return clampi(map_approach_ms, 300, 1500)
	return int(values["controls/approach_ms"])


static func linear_to_db_safe(v: float) -> float:
	if v <= 0.001:
		return -80.0
	return linear_to_db(v)
