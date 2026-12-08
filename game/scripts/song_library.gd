## Autoload "SongLibrary": discovers beatmaps in res://beatmaps and user://beatmaps,
## loads their audio and installs converted downloads.
extends Node

signal library_changed

const MapBuilder = preload("res://scripts/map_builder.gd")
const Skins = preload("res://scripts/skins.gd")
const ROOTS: Array[String] = ["res://beatmaps", "user://beatmaps"]
const AUDIO_EXTS: Array[String] = ["ogg", "mp3", "wav"]

var songs: Array[Dictionary] = []
var selected_index: int = 0
var last_result: Dictionary = {}


var scanned := false

## Library index cache: scanning keeps only metadata (no note arrays) and remembers
## it per map.json, keyed by file size, so later launches skip re-parsing maps.
const INDEX_CACHE := "user://cache/library_index.json"
const INDEX_VERSION := 1
const _INT_KEYS := ["approach_time_ms", "preview_ms", "duration_ms", "note_count"]
var _index := {}          # folder -> {"size": int, "meta": Dictionary}
var _index_dirty := false
var _index_loaded := false


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute("user://beatmaps")


## Scans over several frames, reporting progress (0..1) so a loading screen can animate.
func scan_async(progress: Callable = Callable()) -> void:
	var folders: Array = []
	for root in ROOTS:
		var dir := DirAccess.open(root)
		if dir == null:
			continue
		for sub in dir.get_directories():
			folders.append(root + "/" + sub)
	_load_index()
	var found: Array[Dictionary] = []
	for i in folders.size():
		var song := _meta(folders[i])
		if not song.is_empty():
			found.append(song)
		if i % 12 == 11:
			if progress.is_valid():
				progress.call(float(i + 1) / folders.size())
			await get_tree().process_frame
	songs = found
	_save_index(folders)
	_sort_and_finish("")
	if progress.is_valid():
		progress.call(1.0)


func scan() -> void:
	var keep_id := ""
	if not songs.is_empty():
		keep_id = selected().get("id", "")
	songs.clear()
	_load_index()
	var folders: Array = []
	for root in ROOTS:
		var dir := DirAccess.open(root)
		if dir == null:
			continue
		for sub in dir.get_directories():
			folders.append(root + "/" + sub)
			var song := _meta(root + "/" + sub)
			if not song.is_empty():
				songs.append(song)
	_save_index(folders)
	_sort_and_finish(keep_id)


## Notes are loaded only when a map is played (saves memory and startup time).
func ensure_notes(song: Dictionary) -> Array:
	if not song.has("notes"):
		var full := read_song(String(song.get("folder", "")))
		song["notes"] = full.get("notes", [])
	return song["notes"]


## Frees the note array of a map that is no longer being played.
func drop_notes(song: Dictionary) -> void:
	if song.has("folder"):
		song.erase("notes")


static func _file_size(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_length() if f != null else -1


func _meta(folder: String) -> Dictionary:
	var size := _file_size(folder + "/map.json")
	if size < 0:
		return {}
	var c: Dictionary = _index.get(folder, {})
	if not c.is_empty() and int(c.get("size", -2)) == size:
		var m: Dictionary = (c["meta"] as Dictionary).duplicate()
		for k in _INT_KEYS:
			if m.has(k):
				m[k] = int(m[k])
		return m
	var meta := read_song(folder, false)
	if not meta.is_empty():
		_index[folder] = {"size": size, "meta": meta}
		_index_dirty = true
	return meta


func _load_index() -> void:
	if _index_loaded:
		return
	_index_loaded = true
	if not FileAccess.file_exists(INDEX_CACHE):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(INDEX_CACHE))
	if parsed is Dictionary and int(parsed.get("v", 0)) == INDEX_VERSION and parsed.get("maps") is Dictionary:
		_index = parsed["maps"]


func _save_index(folders: Array) -> void:
	for k in _index.keys():   # forget maps that were deleted
		if not (k in folders):
			_index.erase(k)
			_index_dirty = true
	if not _index_dirty:
		return
	DirAccess.make_dir_recursive_absolute(INDEX_CACHE.get_base_dir())
	var f := FileAccess.open(INDEX_CACHE, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"v": INDEX_VERSION, "maps": _index}))
		_index_dirty = false


func _sort_and_finish(keep_id: String) -> void:
	scanned = true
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


func read_song(folder: String, with_notes: bool = true) -> Dictionary:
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
	var cover_path := ""
	if data.has("cover"):
		cover_path = (folder + "/" + str(data["cover"])).simplify_path()
		if folder.begins_with("res://") and not cover_path.begins_with("res://"):
			cover_path = "res://" + cover_path.trim_prefix("res:/")
	var notes: Array[Dictionary] = []
	var offset_ms := int(data.get("offset_ms", 0))
	var note_count := 0
	var last_ms := 0.0
	for n in data.get("notes", []):
		if typeof(n) == TYPE_DICTIONARY:
			note_count += 1
			last_ms = maxf(last_ms, float(n.get("time_ms", 0)) + offset_ms)
	if note_count == 0:
		return {}
	for n in (data.get("notes", []) if with_notes else []):
		if typeof(n) != TYPE_DICTIONARY:
			continue
		notes.append({
			"t": (float(n.get("time_ms", 0)) + offset_ms) / 1000.0,
			"x": clampf(float(n.get("x", 1)), 0.0, 2.0),
			"y": clampf(float(n.get("y", 1)), 0.0, 2.0),
			"h": maxf(float(n.get("hold_ms", 0)) / 1000.0, 0.0),
		})
	notes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["t"] < b["t"])
	var is_user := folder.begins_with("user://")
	var folder_name := folder.get_file()
	var source := str(data.get("source", ""))
	var out := {
		"id": folder_name,
		"folder": folder,
		"audio_path": audio_path,
		"title": str(data.get("title", folder_name)),
		"artist": str(data.get("artist", "Unknown")),
		"version": str(data.get("version", "Normal")),
		"creator": str(data.get("creator", "Prism Auto-Mapper")),
		"set_key": str(data.get("set_key", folder_name)),
		"source": source,
		"cover_path": cover_path,
		"genre": str(data.get("genre", "")),
		"title_unicode": str(data.get("title_unicode", "")),
		"artist_unicode": str(data.get("artist_unicode", "")),
		"song_source": str(data.get("song_source", "")),
		"source_tag": "Downloaded" if is_user else ("Bundled" if folder_name.begins_with("starter_") else "Song Pack"),
		"bpm": float(data.get("bpm", 120.0)),
		"difficulty": float(data.get("difficulty", 1.0)),
		"approach_time_ms": int(data.get("approach_time_ms", 750)),
		"preview_ms": int(data.get("preview_ms", -1)),
		"duration_ms": int(data.get("duration_ms", int(last_ms) + 2000)),
		"note_count": note_count,
		"starter": folder_name.begins_with("starter_"),
		"is_user": is_user,
	}
	if with_notes:
		out["notes"] = notes
	return out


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


## Cover art texture for a song (cached), or null to fall back to a procedural cover.
func cover_texture(song: Dictionary) -> Texture2D:
	return Skins.texture(String(song.get("cover_path", "")))


## Cover for small UI cards: a cached square thumbnail (256 px for crisp high-DPI).
func cover_thumb(song: Dictionary, px: int = 256) -> Texture2D:
	return Skins.thumbnail(String(song.get("cover_path", "")), px)


func cover_thumb_async(song: Dictionary, px: int, done: Callable) -> Texture2D:
	return Skins.thumbnail_async(String(song.get("cover_path", "")), px, done)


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
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ra := diff_rank(a["version"])
		var rb := diff_rank(b["version"])
		if ra != rb:
			return ra < rb
		return float(a["difficulty"]) < float(b["difficulty"]))
	return out


func has_set(set_key: String) -> bool:
	for s in songs:
		if s["set_key"] == set_key:
			return true
	return false


## Writes a downloaded osu! difficulty into user://beatmaps as Prism maps.
## Returns the installed map ids (empty on failure).
func install_osu(osu: Dictionary, audio_bytes: PackedByteArray, audio_ext: String, source: String,
		cover_bytes: PackedByteArray = PackedByteArray()) -> Array:
	var set_key := MapBuilder.slugify("%s_%s" % [osu["artist"], osu["title"]])
	var base := "user://beatmaps/" + set_key
	var audio_dir := base + "_easy"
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
	var has_cover := _save_cover(cover_bytes, audio_dir + "/cover.jpg")
	var ids: Array = []
	for m in maps:
		var dir := base + "_" + String(m["version"]).to_lower()
		DirAccess.make_dir_recursive_absolute(dir)
		for k in ["title_unicode", "artist_unicode", "tags", "genre"]:
			if String(osu.get(k, "")) != "":
				m[k] = osu[k]
		if String(osu.get("source", "")) != "":
			m["song_source"] = osu["source"]
		if has_cover:
			m["cover"] = "cover.jpg" if dir == audio_dir else "../%s/cover.jpg" % audio_dir.get_file()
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


const DIFF_ORDER := ["Easy", "Medium", "Normal", "Hard", "Tech", "Insane", "Expert"]


## Sort key so difficulty chips read Easy, Medium, Hard, Tech.
static func diff_rank(version: String) -> int:
	var i := DIFF_ORDER.find(version)
	return i if i >= 0 else 50


## Saves archive artwork as a <=512 px JPEG (quality 0.8).
func _save_cover(bytes: PackedByteArray, path: String) -> bool:
	if bytes.is_empty():
		return false
	var img := Image.new()
	var is_png := bytes.size() > 4 and bytes[0] == 0x89 and bytes[1] == 0x50
	var err := img.load_png_from_buffer(bytes) if is_png else img.load_jpg_from_buffer(bytes)
	if err != OK:
		return false
	var longest := maxi(img.get_width(), img.get_height())
	if longest > 512:
		var s := 512.0 / longest
		img.resize(maxi(1, int(img.get_width() * s)), maxi(1, int(img.get_height() * s)), Image.INTERPOLATE_LANCZOS)
	return img.save_jpg(path, 0.8) == OK


func delete_user_set(set_key: String) -> void:
	var audio_dirs := {}
	for s in difficulties_of(set_key):
		if s["is_user"]:
			_remove_dir(s["folder"])
			audio_dirs[String(s["audio_path"]).get_base_dir()] = true
	for d in audio_dirs:
		if DirAccess.dir_exists_absolute(d):
			_remove_dir(d)
	scan()


func _remove_dir(dir: String) -> void:
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + f)
	DirAccess.remove_absolute(dir)
