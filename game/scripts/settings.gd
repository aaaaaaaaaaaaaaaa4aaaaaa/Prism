## Autoload: persistent player settings (user://settings.cfg).
extends Node

signal changed

enum ControlMode { TRACKPAD, DIRECT }

const PATH := "user://settings.cfg"

var audio_offset_ms: int = 0          # positive = audio heard late -> notes judged later
var sensitivity: float = 1.4          # trackpad multiplier, 0.5x .. 3.0x
var approach_time_ms: int = 750       # used when use_map_approach == false
var use_map_approach: bool = true
var control_mode: int = ControlMode.TRACKPAD
var music_volume: float = 0.85
var sfx_volume: float = 0.7


func _ready() -> void:
	load_settings()


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	audio_offset_ms = int(cfg.get_value("audio", "offset_ms", audio_offset_ms))
	music_volume = float(cfg.get_value("audio", "music_volume", music_volume))
	sfx_volume = float(cfg.get_value("audio", "sfx_volume", sfx_volume))
	sensitivity = float(cfg.get_value("input", "sensitivity", sensitivity))
	control_mode = int(cfg.get_value("input", "control_mode", control_mode))
	approach_time_ms = int(cfg.get_value("gameplay", "approach_time_ms", approach_time_ms))
	use_map_approach = bool(cfg.get_value("gameplay", "use_map_approach", use_map_approach))
	_clamp_all()


func save_settings() -> void:
	_clamp_all()
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "offset_ms", audio_offset_ms)
	cfg.set_value("audio", "music_volume", music_volume)
	cfg.set_value("audio", "sfx_volume", sfx_volume)
	cfg.set_value("input", "sensitivity", sensitivity)
	cfg.set_value("input", "control_mode", control_mode)
	cfg.set_value("gameplay", "approach_time_ms", approach_time_ms)
	cfg.set_value("gameplay", "use_map_approach", use_map_approach)
	cfg.save(PATH)
	changed.emit()


func _clamp_all() -> void:
	audio_offset_ms = clampi(audio_offset_ms, -200, 200)
	sensitivity = clampf(sensitivity, 0.5, 3.0)
	approach_time_ms = clampi(approach_time_ms, 300, 1500)
	control_mode = clampi(control_mode, 0, 1)
	music_volume = clampf(music_volume, 0.0, 1.0)
	sfx_volume = clampf(sfx_volume, 0.0, 1.0)


func effective_approach_ms(map_approach_ms: int) -> int:
	if use_map_approach and map_approach_ms > 0:
		return clampi(map_approach_ms, 300, 1500)
	return approach_time_ms


static func linear_to_db_safe(v: float) -> float:
	if v <= 0.001:
		return -80.0
	return linear_to_db(v)
