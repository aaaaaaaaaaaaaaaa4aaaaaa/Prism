## Autoload: discovers beatmaps in res://beatmaps and user://beatmaps and loads audio.
extends Node

const ROOTS: Array[String] = ["res://beatmaps", "user://beatmaps"]
const AUDIO_EXTS: Array[String] = ["ogg", "mp3", "wav"]

var songs: Array[Dictionary] = []
var selected_index: int = 0
var last_result: Dictionary = {}


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute("user://beatmaps")
	scan()


func scan() -> void:
	songs.clear()
	for root in ROOTS:
		var dir := DirAccess.open(root)
		if dir == null:
			continue
		var subdirs: PackedStringArray = dir.get_directories()
		for sub in subdirs:
			var song := _read_song(root + "/" + sub)
			if not song.is_empty():
				songs.append(song)
	songs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["starter"] != b["starter"]:
			return a["starter"]
		return String(a["title"]).naturalnocasecmp_to(String(b["title"])) < 0)
	selected_index = clampi(selected_index, 0, maxi(songs.size() - 1, 0))


func _read_song(folder: String) -> Dictionary:
	var map_path := folder + "/map.json"
	if not FileAccess.file_exists(map_path):
		return {}
	var text := FileAccess.get_file_as_string(map_path)
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("Prism: invalid map.json in " + folder)
		return {}
	var data: Dictionary = parsed
	var audio_path := _find_audio(folder)
	if audio_path == "":
		push_warning("Prism: no audio in " + folder)
		return {}
	var raw_notes: Array = data.get("notes", [])
	var notes: Array[Dictionary] = []
	var offset_ms := int(data.get("offset_ms", 0))
	for n in raw_notes:
		if typeof(n) != TYPE_DICTIONARY:
			continue
		var nd: Dictionary = n
		notes.append({
			"t": (float(nd.get("time_ms", 0)) + offset_ms) / 1000.0,
			"x": clampi(int(nd.get("x", 1)), 0, 2),
			"y": clampi(int(nd.get("y", 1)), 0, 2),
		})
	notes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["t"] < b["t"])
	if notes.is_empty():
		return {}
	return {
		"folder": folder,
		"audio_path": audio_path,
		"title": str(data.get("title", folder.get_file())),
		"artist": str(data.get("artist", "Unknown")),
		"bpm": float(data.get("bpm", 120.0)),
		"difficulty": float(data.get("difficulty", 1.0)),
		"approach_time_ms": int(data.get("approach_time_ms", 750)),
		"preview_ms": int(data.get("preview_ms", -1)),
		"duration_ms": int(data.get("duration_ms", int(notes[-1]["t"] * 1000.0) + 2000)),
		"notes": notes,
		"starter": folder.get_file() == "starter_track",
	}


func _find_audio(folder: String) -> String:
	var files: PackedStringArray = DirAccess.get_files_at(folder)
	var best := ""
	for f in files:
		var name := f
		# Exported builds list imported resources as "<file>.import" / "<file>.remap".
		if name.ends_with(".import"):
			name = name.trim_suffix(".import")
		elif name.ends_with(".remap"):
			name = name.trim_suffix(".remap")
		var ext := name.get_extension().to_lower()
		if ext in AUDIO_EXTS:
			var candidate := folder + "/" + name
			if folder.begins_with("user://") and ext == "wav":
				continue
			if best == "" or ext == "ogg":
				best = candidate
	return best


func load_stream(song: Dictionary) -> AudioStream:
	var path: String = song.get("audio_path", "")
	if path == "":
		return null
	if path.begins_with("res://"):
		if ResourceLoader.exists(path):
			var res := load(path)
			if res is AudioStream:
				return res
		return null
	var ext := path.get_extension().to_lower()
	if ext == "ogg":
		return AudioStreamOggVorbis.load_from_file(path)
	if ext == "mp3":
		var mp3 := AudioStreamMP3.new()
		mp3.data = FileAccess.get_file_as_bytes(path)
		return mp3
	# Runtime-loaded WAV is not supported in Godot 4.3; ship .ogg/.mp3 in user://beatmaps.
	return null


func selected() -> Dictionary:
	if songs.is_empty():
		return {}
	return songs[clampi(selected_index, 0, songs.size() - 1)]
