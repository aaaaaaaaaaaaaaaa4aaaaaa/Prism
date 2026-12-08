## Skin / asset folders: user://skins/cursors, user://skins/notes, user://skins/backgrounds.
## Images dropped or imported there show up immediately in the customizer.
extends RefCounted

const ROOT := "user://skins"
const KINDS := ["cursors", "notes", "backgrounds"]
const IMAGE_EXTS := ["png", "jpg", "jpeg", "webp"]
const MAX_SIZE := {"cursors": 256, "notes": 256, "backgrounds": 1920}

static var _cache := {}
static var _thumbs := {}
static var _pending := {}    # key -> Array[Callable] waiting for a background decode


static func dir_for(kind: String) -> String:
	return "%s/%s" % [ROOT, kind]


static func ensure_dirs() -> void:
	for k in KINDS:
		DirAccess.make_dir_recursive_absolute(dir_for(k))


## Image files in user://skins/<kind>/, sorted by name.
static func list(kind: String) -> Array:
	var out: Array = []
	var dir := dir_for(kind)
	for f in DirAccess.get_files_at(dir):
		if f.get_extension().to_lower() in IMAGE_EXTS:
			out.append(dir + "/" + f)
	out.sort()
	return out


## Copies (and downsizes) an image from anywhere on the device into the skin folder.
## Returns the new path, or "" if the file is not a readable image.
static func import_image(src: String, kind: String) -> String:
	var img := Image.load_from_file(src)
	if img == null or img.is_empty():
		return ""
	var limit: int = MAX_SIZE.get(kind, 512)
	var longest := maxi(img.get_width(), img.get_height())
	if longest > limit:
		var s := float(limit) / longest
		img.resize(maxi(1, int(img.get_width() * s)), maxi(1, int(img.get_height() * s)), Image.INTERPOLATE_LANCZOS)
	ensure_dirs()
	var dest := "%s/%s.png" % [dir_for(kind), src.get_file().get_basename().validate_filename()]
	if img.save_png(dest) != OK:
		return ""
	_cache.erase(dest)
	return dest


static func remove(path: String) -> void:
	DirAccess.remove_absolute(path)
	_cache.erase(path)


## Texture from a res:// or user:// image path (cached). Null if missing.
static func texture(path: String) -> Texture2D:
	if path == "":
		return null
	if _cache.has(path):
		return _cache[path]
	var tex: Texture2D = null
	if path.begins_with("res://"):
		if ResourceLoader.exists(path):
			tex = load(path) as Texture2D
	elif FileAccess.file_exists(path):
		var img := Image.load_from_file(path)
		if img != null and not img.is_empty():
			img.generate_mipmaps()
			tex = ImageTexture.create_from_image(img)
	if tex != null:
		_cache[path] = tex
	return tex


## Small square thumbnail (center-cropped) for list cards. Keeps only the small
## copy in memory instead of the full 512 px cover for every card.
static func thumbnail(path: String, px: int = 128) -> Texture2D:
	if path == "":
		return null
	var key := "%s@%d" % [path, px]
	if _thumbs.has(key):
		return _thumbs[key]
	var img: Image = null
	if _cache.has(path):
		img = (_cache[path] as Texture2D).get_image()
	elif path.begins_with("res://"):
		if ResourceLoader.exists(path):
			var t := load(path) as Texture2D
			if t != null:
				img = t.get_image()
	elif FileAccess.file_exists(path):
		img = Image.load_from_file(path)
	if img == null or img.is_empty():
		return null
	if img.is_compressed():
		img.decompress()
	var scale := float(px) / float(mini(img.get_width(), img.get_height()))
	if scale < 1.0:
		img.resize(maxi(px, roundi(img.get_width() * scale)), maxi(px, roundi(img.get_height() * scale)), Image.INTERPOLATE_LANCZOS)
	var side := mini(img.get_width(), img.get_height())
	img = img.get_region(Rect2i((img.get_width() - side) / 2, (img.get_height() - side) / 2, side, side))
	var tex := ImageTexture.create_from_image(img)
	_thumbs[key] = tex
	return tex


## Cached thumbnail now, or null + a background decode that calls `done(tex)` on the
## main thread when ready (done(null) if the file is missing or corrupt).
## res:// covers are imported textures and load synchronously.
static func thumbnail_async(path: String, px: int, done: Callable) -> Texture2D:
	var key := "%s@%d" % [path, px]
	if path == "" or _thumbs.has(key) or not path.begins_with("user://"):
		return thumbnail(path, px)
	if _pending.has(key):
		(_pending[key] as Array).append(done)
		return null
	_pending[key] = [done]
	var abs_path := ProjectSettings.globalize_path(path)
	WorkerThreadPool.add_task(func() -> void:
		var img := Image.load_from_file(abs_path) if FileAccess.file_exists(path) else null
		if img != null and not img.is_empty():
			var sc := float(px) / float(mini(img.get_width(), img.get_height()))
			if sc < 1.0:
				img.resize(maxi(px, roundi(img.get_width() * sc)), maxi(px, roundi(img.get_height() * sc)), Image.INTERPOLATE_BILINEAR)
			var side := mini(img.get_width(), img.get_height())
			img = img.get_region(Rect2i((img.get_width() - side) / 2, (img.get_height() - side) / 2, side, side))
		else:
			img = null
		_finish_async.call_deferred(key, img))
	return null


static func _finish_async(key: String, img: Image) -> void:
	var tex: Texture2D = ImageTexture.create_from_image(img) if img != null else null
	if tex != null:
		_thumbs[key] = tex
	for cb in _pending.get(key, []):
		if (cb as Callable).is_valid():
			(cb as Callable).call(tex)
	_pending.erase(key)
