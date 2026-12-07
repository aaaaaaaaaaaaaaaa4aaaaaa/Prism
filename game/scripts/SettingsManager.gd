## Autoload "Settings": every player option, persisted to user://settings.cfg.
## Values are applied live (volume, FPS) and saved automatically (debounced).
extends Node

signal setting_changed(key: String, value: Variant)

enum ControlMode { TRACKPAD, DIRECT }

const PATH := "user://settings.cfg"
const HIT_SOUNDS := ["Tick", "Clap", "Soft", "Off"]
const FPS_CHOICES := ["60", "90", "120", "Uncapped"]
const FPS_VALUES := [60, 90, 120, 0]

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
	"controls/haptics": true,
	"display/target_fps": 2,
	"display/glow": 1.0,
	"display/fov_kick": true,
	"display/fov_kick_strength": 1.0,
	"display/cursor_trail": true,
	"display/hit_error_bar": true,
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
	"play/ranked": true,
	"play/no_fail": false,
	"play/speed": 1.0,
	"library/sort": 0,
	"library/filter": 0,
	"library/min_stars": 0.0,
}

## Drives the settings drawer UI (and its search). Sections in display order.
const SECTIONS := [
	{"id": "audio", "title": "Audio & Sync", "icon": "audio"},
	{"id": "controls", "title": "Controls & Feel", "icon": "controls"},
	{"id": "display", "title": "Display & Visuals", "icon": "display"},
	{"id": "profile", "title": "Profile & Data", "icon": "profile"},
]
const SCHEMA := [
	{"key": "audio/master_volume", "label": "Master Volume", "type": "slider", "min": 0.0, "max": 1.0, "step": 0.01, "fmt": "pct"},
	{"key": "audio/music_volume", "label": "Music Volume", "type": "slider", "min": 0.0, "max": 1.0, "step": 0.01, "fmt": "pct"},
	{"key": "audio/sfx_volume", "label": "Hit SFX Volume", "type": "slider", "min": 0.0, "max": 1.0, "step": 0.01, "fmt": "pct"},
	{"key": "audio/hit_sound", "label": "Hit Sound Style", "type": "choice", "options": HIT_SOUNDS},
	{"key": "audio/offset_ms", "label": "Audio Offset", "type": "slider", "min": -200, "max": 200, "step": 1, "fmt": "ms_signed", "hint": "Positive if notes feel early. Use Tap to Calibrate below."},
	{"key": "controls/mode", "label": "Control Mode", "type": "choice", "options": ["Relative Trackpad", "Direct Touch"]},
	{"key": "controls/sensitivity", "label": "Cursor Sensitivity", "type": "slider", "min": 0.5, "max": 3.0, "step": 0.05, "fmt": "x"},
	{"key": "controls/use_map_approach", "label": "Use Each Map's Approach Time", "type": "toggle"},
	{"key": "controls/approach_ms", "label": "Approach Time", "type": "slider", "min": 300, "max": 1500, "step": 25, "fmt": "ms"},
	{"key": "controls/hit_window_ms", "label": "Hit Window", "type": "slider", "min": 60, "max": 200, "step": 5, "fmt": "ms_pm", "hint": "How late a note can still be hit. Wider is easier."},
	{"key": "controls/haptics", "label": "Haptic Vibration", "type": "toggle"},
	{"key": "display/target_fps", "label": "Target FPS", "type": "choice", "options": FPS_CHOICES},
	{"key": "display/glow", "label": "Tunnel Glow Intensity", "type": "slider", "min": 0.0, "max": 2.0, "step": 0.05, "fmt": "x"},
	{"key": "display/fov_kick", "label": "Camera FOV Kick", "type": "toggle"},
	{"key": "display/fov_kick_strength", "label": "FOV Kick Strength", "type": "slider", "min": 0.0, "max": 2.0, "step": 0.05, "fmt": "x"},
	{"key": "display/cursor_trail", "label": "Cursor Trail", "type": "toggle"},
	{"key": "display/hit_error_bar", "label": "Hit Error Bar (ms)", "type": "toggle"},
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
		if String(item["key"]).begins_with(section + "/"):
			out.append(item)
	return out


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
