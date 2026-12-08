## Developer / showcase build switches.
##
## The dev APK ("Prism Dev", com.prism.rhythm.dev) is exported from the same
## project with the custom feature tag "dev"; every dev-only control checks
## Dev.enabled(), so the normal Prism.apk never shows them. The session
## options below live only in memory: each launch of the dev build starts clean.
extends RefCounted

## Autoplay: a perfect bot steers the cursor (runs never touch PP, stats or achievements).
static var auto_play := false
## Clean / showcase: hides the whole HUD for recordings.
static var clean_hud := false
## Start each run part-way into the song (0.0 .. 0.9 of its length).
static var start_at := 0.0
## FPS / frame-time overlay in the corner of every screen.
static var show_fps := false

const START_STEPS := [0.0, 0.25, 0.5, 0.75]


static func enabled() -> bool:
	return OS.has_feature("dev") or bool(ProjectSettings.get_setting("prism/dev_force", false))


## Build details written by CI into res://data/build_info.json (commit, run number, flavor).
static func build_info() -> Dictionary:
	var path := "res://data/build_info.json"
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


static func next_start_step() -> float:
	var i := START_STEPS.find(start_at)
	start_at = START_STEPS[(i + 1) % START_STEPS.size()]
	return start_at


## Mods dictionary entries for a run started from Song Select.
static func run_mods() -> Dictionary:
	if not enabled():
		return {}
	return {"auto": auto_play, "clean": clean_hud, "start_at": start_at}
