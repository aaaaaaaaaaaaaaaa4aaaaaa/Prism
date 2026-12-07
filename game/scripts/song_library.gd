## Autoload "SongLibrary": discovers beatmaps in res://beatmaps and user://beatmaps,
## loads their audio and installs converted downloads.
extends Node

signal library_changed

const MapBuilder = preload("res://scripts/map_builder.gd")
const ROOTS: Array[String] = ["res://beatmaps", "user://beatmaps"]
const AUDIO_EXTS: Array[String] = ["ogg", "mp3", "wav"]

var songs: Array[Dictionary] = []
var selected_index: int = 0
var last_result: Dictionary = {}


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute("user://beatmaps")
	scan()


func scan() -> void:
	var keep_id := ""
	if not songs.is_empty():
		keep_id = selected().get("id", "")
	songs.clear()
	for root in ROOTS:
		var dir := DirAccess.open(root)
		if dir == null:
			continue
		for sub in dir.get_directories():
			var song := read_song(root + "/" + sub)
			if not song.is_empty():
				songs.append(song)
	songs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["starter"] != b["starter"]:
			return a["starter"]
		var c := String(a["title"]).naturalnocasecmp_to(String(b["title"]))
		if c != 0:
			return c < 0
		return float(a["difficulty"]) < float(b["difficulty"]))
	selected_index = 0
	if keep_id != "":
		select_id(keep_id)
	library_changed.emit()


func read_song(folder: String) -> Dictionary:
	var map_path := folder + "/map.json"
	if not FileAccess.file_exists(map_path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(map_path))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("Prism: invalid map.json in " + folder)
		return {}
	var data: Dictionary = parsed
	var audio_path := ""
	if data.has("audio"):
		audio_path = (folder + "/" + str(data["audio"])).simplify_path()
		if folder.begins_with("res://") and not audio_path.begins_with("res://"):
			audio_path = "res://" + audio_path.trim_prefix("res:/")
	else:
		audio_path = _find_audio(folder)
	if audio_path == "":
		push_warning("Prism: no audio in " + folder)
		return {}
	var notes: Array[Dictionary] = []
	var offset_ms := int(data.get("offset_ms", 0))
	for n in data.get("notes", []):
		if typeof(n) != TYPE_DICTIONARY:
			continue
		notes.append({
			"t": (float(n.get("time_ms", 0)) + offset_ms) / 1000.0,
			"x": clampi(int(n.get("x", 1)), 0, 2),
			"y": clampi(int(n.get("y", 1)), 0, 2),
		})
	notes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["t"] < b["t"])
	if notes.is_empty():
		return {}
	var is_user := folder.begins_with("user://")
	var folder_name := folder.get_file()
	var source := str(data.get("source", ""))
	return {
		"id": folder_name,
		"folder": folder,
		"audio_path": audio_path,
		"title": str(data.get("title", folder_name)),
		"artist": str(data.get("artist", "Unknown")),
		"version": str(data.get("version", "Normal")),
		"creator": str(data.get("creator", "Prism Auto-Mapper")),
		"set_key": str(data.get("set_key", folder_name)),
		"source": source,
		"source_tag": "Downloaded" if is_user else ("Bundled" if folder_name.begins_with("starter_track") else "Song Pack"),
		"bpm": float(data.get("bpm", 120.0)),
		"difficulty": float(data.get("difficulty", 1.0)),
		"approach_time_ms": int(data.get("approach_time_ms", 750)),
		"preview_ms": int(data.get("preview_ms", -1)),
		"duration_ms": int(data.get("duration_ms", int(notes[-1]["t"] * 1000.0) + 2000)),
		"notes": notes,
		"starter": folder_name.begins_with("starter_track"),
		"is_user": is_user,
	}


func _find_audio(folder: String) -> String:
	var best := ""
	for f in DirAccess.get_files_at(folder):
		var name := f
		# Exported builds list imported resources as "<file>.import" / "<file>.remap".
		if name.ends_with(".import"):
			name = name.trim_suffix(".import")
		elif name.ends_with(".remap"):
			name = name.trim_suffix(".remap")
		var ext := name.get_extension().to_lower()
		if ext in AUDIO_EXTS:
			if folder.begins_with("user://") and ext == "wav":
				continue
			if best == "" or ext == "ogg":
				best = folder + "/" + name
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
	if not FileAccess.file_exists(path):
		return null
	match path.get_extension().to_lower():
		"ogg":
			return AudioStreamOggVorbis.load_from_file(path)
		"mp3":
			var mp3 := AudioStreamMP3.new()
			mp3.data = FileAccess.get_file_as_bytes(path)
			return mp3
	return null  # runtime WAV loading is not available in Godot 4.3


func selected() -> Dictionary:
	if songs.is_empty():
		return {}
	return songs[clampi(selected_index, 0, songs.size() - 1)]


func select_id(id: String) -> bool:
	for i in songs.size():
		if songs[i]["id"] == id:
			selected_index = i
			return true
	return false


## All difficulties that share a set (song), easiest first.
func difficulties_of(set_key: String) -> Array:
	var out: Array = []
	for s in songs:
		if s["set_key"] == set_key:
			out.append(s)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["difficulty"]) < float(b["difficulty"]))
	return out


func has_set(set_key: String) -> bool:
	for s in songs:
		if s["set_key"] == set_key:
			return true
	return false


## Writes a downloaded osu! difficulty into user://beatmaps as Prism maps.
## Returns the installed map ids (empty on failure).
func install_osu(osu: Dictionary, audio_bytes: PackedByteArray, audio_ext: String, source: String) -> Array:
	var set_key := MapBuilder.slugify("%s_%s" % [osu["artist"], osu["title"]])
	var base := "user://beatmaps/" + set_key
	var audio_dir := base + "_normal"
	DirAccess.make_dir_recursive_absolute(audio_dir)
	var audio_file := audio_dir + "/audio." + audio_ext
	var f := FileAccess.open(audio_file, FileAccess.WRITE)
	if f == null:
		return []
	f.store_buffer(audio_bytes)
	f.close()
	var duration := 0.0
	var stream := load_stream({"audio_path": audio_file})
	if stream != null:
		duration = stream.get_length()
	var maps := MapBuilder.maps_from_osu(osu, duration, source, set_key)
	var ids: Array = []
	for m in maps:
		var dir := base + "_" + String(m["version"]).to_lower()
		DirAccess.make_dir_recursive_absolute(dir)
		if dir != audio_dir:
			m["audio"] = "../%s/audio.%s" % [audio_dir.get_file(), audio_ext]
		var mf := FileAccess.open(dir + "/map.json", FileAccess.WRITE)
		if mf == null:
			continue
		mf.store_string(JSON.stringify(m, "  "))
		mf.close()
		ids.append(dir.get_file())
	if ids.is_empty():
		_remove_dir(audio_dir)
	return ids


func delete_user_set(set_key: String) -> void:
	for s in difficulties_of(set_key):
		if s["is_user"]:
			_remove_dir(s["folder"])
	scan()


func _remove_dir(dir: String) -> void:
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + f)
	DirAccess.remove_absolute(dir)
