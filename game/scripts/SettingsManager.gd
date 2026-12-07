## Autoload "Settings": every player option, persisted to user://settings.cfg.
## Values are applied live (volume, FPS) and saved automatically (debounced).
extends Node

signal setting_changed(key: String, value: Variant)

enum ControlMode { TRACKPAD, DIRECT, JOYSTICK }

const PATH := "user://settings.cfg"
const HIT_SOUNDS := ["Tick", "Clap", "Soft", "Off"]
const FPS_CHOICES := ["60", "90", "120", "Uncapped"]
const FPS_VALUES := [60, 90, 120, 0]
const CONTROL_MODES := ["Relative Trackpad", "Direct Touch / Swipe", "Side Joystick"]
const CONTROL_SHORT := ["Trackpad", "Direct", "Joystick"]
const CURSOR_STYLES := ["Prism Orb", "Soft Glow", "Crisp Dot", "Star", "Custom Image"]
const NOTE_STYLES := ["Neon Square", "Solid", "Thin Frame", "Gradient", "Directional", "Custom Image"]
const GRID_STYLES := ["None", "Corners", "Border", "Full Grid"]
## Swatches offered by "color" settings (brand palette + a few extras).
const SWATCHES := ["#00F0FF", "#FF2A85", "#FFE600", "#F4F7FF", "#FF334B", "#A54BFF", "#2EE59D", "#FF8A3D"]

const DEFAULTS := {
	"audio/master_volume": 1.0,
	"audio/music_volume": 0.85,
	"audio/sfx_volume": 0.7,
	"audio/offset_ms": 0,
	"audio/hit_sound": 0,
	"controls/mode": 0,
	"controls/sensitivity": 1.4,
	"controls/approach_ms": 750,
	"controls/use_map_approach": true,
	"controls/hit_window_ms": 130,
	"controls/hitbox": 0.12,
	"controls/haptics": true,
	"controls/joy_side": 0,
	"controls/joy_radius": 120,
	"controls/joy_deadzone": 0.08,
	"controls/joy_curve": 1.3,
	"controls/joy_response": 0,
	"controls/joy_floating": true,
	"controls/joy_speed": 6.0,
	"controls/gamepad": true,
	"display/target_fps": 2,
	"display/glow": 1.0,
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
	"skin/grid_style": 1,
	"skin/grid_color": "#00F0FF",
	"visuals/tunnel": true,
	"visuals/chevron": false,
	"visuals/rays": false,
	"visuals/nebula": false,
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
	"library/sort": 0,
	"library/filter": 0,
	"library/min_stars": 0.0,
}

## Drives the settings drawer UI (and its search). Sections in display order.
const SECTIONS := [
	{"id": "gameplay", "title": "Gameplay & Timing", "icon": "play"},
	{"id": "controls", "title": "Controls", "icon": "controls"},
	{"id": "skin", "title": "Visuals & Skins", "icon": "visuals"},
	{"id": "hud", "title": "HUD & Readability", "icon": "display"},
	{"id": "audio", "title": "Audio & Sync", "icon": "audio"},
	{"id": "profile", "title": "Profile & Data", "icon": "profile"},
]
const SCHEMA := [
	{"section": "gameplay", "key": "controls/use_map_approach", "label": "Use Each Map's Approach Time", "type": "toggle"},
	{"section": "gameplay", "key": "controls/approach_ms", "label": "Approach Time (AR)", "type": "slider", "min": 300, "max": 1500, "step": 25, "fmt": "ms"},
	{"section": "gameplay", "key": "controls/hit_window_ms", "label": "Hit Window", "type": "slider", "min": 60, "max": 200, "step": 5, "fmt": "ms_pm", "hint": "How late a note can still be hit. Wider is easier."},
	{"section": "gameplay", "key": "controls/hitbox", "label": "Hit Forgiveness", "type": "slider", "min": 0.0, "max": 0.35, "step": 0.01, "fmt": "cells", "hint": "Extra reach around each note, in grid cells (also helps swipes)."},
	{"section": "gameplay", "key": "play/no_fail", "label": "No Fail", "type": "toggle"},
	{"section": "gameplay", "key": "play/ranked", "label": "Ranked Mode (earn PP)", "type": "toggle", "hint": "Turn off for Casual / Practice runs that never change your PP."},
	{"section": "controls", "key": "controls/mode", "label": "Control Mode", "type": "choice", "options": CONTROL_MODES},
	{"section": "controls", "key": "controls/sensitivity", "label": "Sensitivity", "type": "slider", "min": 0.5, "max": 3.0, "step": 0.05, "fmt": "x", "hint": "Trackpad speed, and joystick reach / speed."},
	{"section": "controls", "key": "controls/joy_side", "label": "Joystick Side", "type": "choice", "options": ["Left", "Right"]},
	{"section": "controls", "key": "controls/joy_response", "label": "Joystick Response", "type": "choice", "options": ["Position (aim)", "Velocity (steer)"]},
	{"section": "controls", "key": "controls/joy_floating", "label": "Floating Joystick (starts where you touch)", "type": "toggle"},
	{"section": "controls", "key": "controls/joy_radius", "label": "Joystick Radius", "type": "slider", "min": 60, "max": 220, "step": 5, "fmt": "px"},
	{"section": "controls", "key": "controls/joy_deadzone", "label": "Joystick Deadzone", "type": "slider", "min": 0.0, "max": 0.4, "step": 0.01, "fmt": "pct"},
	{"section": "controls", "key": "controls/joy_curve", "label": "Joystick Curve", "type": "slider", "min": 1.0, "max": 3.0, "step": 0.05, "fmt": "x", "hint": "Above 1 gives finer control near the centre."},
	{"section": "controls", "key": "controls/joy_speed", "label": "Velocity Speed", "type": "slider", "min": 2.0, "max": 14.0, "step": 0.5, "fmt": "cps"},
	{"section": "controls", "key": "controls/gamepad", "label": "Gamepad / Controller Stick", "type": "toggle", "hint": "Bluetooth or USB controllers: left stick aims, Start pauses, Back restarts."},
	{"section": "controls", "key": "controls/haptics", "label": "Haptic Vibration", "type": "toggle"},
	{"section": "skin", "key": "skin/grid_style", "label": "Grid Style", "type": "choice", "options": GRID_STYLES},
	{"section": "skin", "key": "skin/grid_color", "label": "Grid Color", "type": "color"},
	{"section": "skin", "key": "skin/note_style", "label": "Note Style", "type": "choice", "options": NOTE_STYLES},
	{"section": "skin", "key": "skin/note_color", "label": "Note Color", "type": "color"},
	{"section": "skin", "key": "skin/cursor_style", "label": "Cursor Style", "type": "choice", "options": CURSOR_STYLES},
	{"section": "skin", "key": "skin/cursor_color", "label": "Cursor Color", "type": "color"},
	{"section": "skin", "key": "skin/cursor_scale", "label": "Cursor Size", "type": "slider", "min": 0.5, "max": 2.0, "step": 0.05, "fmt": "x"},
	{"section": "skin", "key": "display/cursor_trail", "label": "Cursor Trail", "type": "toggle"},
	{"section": "skin", "key": "skin/trail_color", "label": "Trail Color", "type": "color"},
	{"section": "skin", "key": "skin/trail_length", "label": "Trail Length", "type": "slider", "min": 0.04, "max": 0.4, "step": 0.01, "fmt": "s"},
	{"section": "skin", "key": "visuals/cover_backdrop", "label": "Song Cover as Backdrop", "type": "toggle"},
	{"section": "skin", "key": "visuals/dim", "label": "Background Dim", "type": "slider", "min": 0.0, "max": 0.95, "step": 0.01, "fmt": "pct"},
	{"section": "skin", "key": "display/glow", "label": "Glow Intensity", "type": "slider", "min": 0.0, "max": 2.0, "step": 0.05, "fmt": "x"},
	{"section": "skin", "key": "display/target_fps", "label": "Target FPS", "type": "choice", "options": FPS_CHOICES},
	{"section": "hud", "key": "hud/combo", "label": "Combo Counter", "type": "toggle"},
	{"section": "hud", "key": "hud/accuracy", "label": "Accuracy %", "type": "toggle"},
	{"section": "hud", "key": "hud/grade", "label": "Grade Badge", "type": "toggle"},
	{"section": "hud", "key": "hud/score", "label": "Score", "type": "toggle"},
	{"section": "hud", "key": "hud/counters", "label": "Misses / Notes Counters", "type": "toggle"},
	{"section": "hud", "key": "hud/progress", "label": "Progress & Health Bars", "type": "toggle"},
	{"section": "hud", "key": "display/hit_error_bar", "label": "Hit Error Bar (ms)", "type": "toggle"},
	{"section": "hud", "key": "display/fov_kick", "label": "Camera FOV Pulse", "type": "toggle"},
	{"section": "hud", "key": "display/fov_kick_strength", "label": "FOV Pulse Intensity", "type": "slider", "min": 0.0, "max": 2.0, "step": 0.05, "fmt": "x"},
	{"section": "audio", "key": "audio/master_volume", "label": "Master Volume", "type": "slider", "min": 0.0, "max": 1.0, "step": 0.01, "fmt": "pct"},
	{"section": "audio", "key": "audio/music_volume", "label": "Music Volume", "type": "slider", "min": 0.0, "max": 1.0, "step": 0.01, "fmt": "pct"},
	{"section": "audio", "key": "audio/sfx_volume", "label": "Hit SFX Volume", "type": "slider", "min": 0.0, "max": 1.0, "step": 0.01, "fmt": "pct"},
	{"section": "audio", "key": "audio/hit_sound", "label": "Hit Sound Style", "type": "choice", "options": HIT_SOUNDS},
	{"section": "audio", "key": "audio/offset_ms", "label": "Audio Offset", "type": "slider", "min": -200, "max": 200, "step": 1, "fmt": "ms_signed", "hint": "Positive if notes feel early. Use Tap to Calibrate below."},
]

var path := PATH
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
