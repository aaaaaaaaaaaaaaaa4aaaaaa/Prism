## Parses osu! .osu difficulty files and reads .osz archives (ZIPReader) on-device.
extends RefCounted


static func parse(text: String) -> Dictionary:
	var section := ""
	var kv := {"General": {}, "Metadata": {}, "Difficulty": {}}
	var timing: Array = []    # [time_ms, beat_length, uninherited]
	var objects: Array = []   # [time_ms, x, y, type, end_ms, slides, pixel_length]
	var background := ""
	for raw in text.split("\n"):
		var line := raw.strip_edges()
		if line == "" or line.begins_with("//"):
			continue
		if line.begins_with("[") and line.ends_with("]"):
			section = line.substr(1, line.length() - 2)
			continue
		if kv.has(section):
			var idx := line.find(":")
			if idx > 0:
				kv[section][line.substr(0, idx).strip_edges()] = line.substr(idx + 1).strip_edges()
		elif section == "Events":
			var e := line.split(",")
			if background == "" and e.size() >= 3 and (e[0] == "0" or e[0] == "Background") and e[1].strip_edges() == "0":
				background = e[2].strip_edges().trim_prefix("\"").trim_suffix("\"")
		elif section == "TimingPoints":
			var p := line.split(",")
			if p.size() >= 2 and p[0].is_valid_float() and p[1].is_valid_float():
				var bl := p[1].to_float()
				var unin := (p[6].strip_edges() == "1") if p.size() > 6 else bl > 0.0
				timing.append([p[0].to_float(), bl, unin and bl > 0.0])
		elif section == "HitObjects":
			var p := line.split(",")
			if p.size() >= 4 and p[2].is_valid_float():
				var t := p[2].to_float()
				var typ := p[3].to_int()
				var end_t := t
				var slides := 1
				var length := 0.0
				if typ & 2 and p.size() >= 8:
					slides = maxi(1, p[6].to_int())
					length = p[7].to_float()
				elif typ & 8 and p.size() >= 6:
					end_t = p[5].to_float()
				objects.append([t, int(p[0].to_float()), int(p[1].to_float()), typ, end_t, slides, length])
	objects.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	_slider_ends(objects, timing, String(kv["Difficulty"].get("SliderMultiplier", "1.4")).to_float())
	var g: Dictionary = kv["General"]
	var m: Dictionary = kv["Metadata"]
	var d: Dictionary = kv["Difficulty"]
	return {
		"audio": String(g.get("AudioFilename", "")),
		"mode": String(g.get("Mode", "0")).to_int(),
		"preview_ms": String(g.get("PreviewTime", "-1")).to_int(),
		"title": String(m.get("Title", m.get("TitleUnicode", ""))),
		"artist": String(m.get("Artist", m.get("ArtistUnicode", ""))),
		"creator": String(m.get("Creator", "")),
		"version": String(m.get("Version", "")),
		"set_id": String(m.get("BeatmapSetID", "")),
		"title_unicode": String(m.get("TitleUnicode", "")),
		"artist_unicode": String(m.get("ArtistUnicode", "")),
		"source": String(m.get("Source", "")),
		"tags": String(m.get("Tags", "")),
		"background": background,
		"od": String(d.get("OverallDifficulty", "5")).to_float(),
		"timing": timing,
		"objects": objects,
	}


## Slider end = start + length / (multiplier * 100 * SV) * beatLength * slides.
static func _slider_ends(objects: Array, timing: Array, multiplier: float) -> void:
	if multiplier <= 0.0:
		multiplier = 1.4
	for o in objects:
		if not (int(o[3]) & 2) or float(o[6]) <= 0.0:
			continue
		var t: float = o[0]
		var bl := 500.0
		var sv := 1.0
		for tp in timing:
			if float(tp[0]) > t + 1.0:
				break
			if tp[2]:
				bl = tp[1]
				sv = 1.0
			elif float(tp[1]) < 0.0:
				sv = clampf(-100.0 / float(tp[1]), 0.1, 10.0)
		o[4] = t + float(o[6]) / (multiplier * 100.0 * sv) * bl * float(o[5])


## [bpm, offset_ms] of the red timing point that lasts the longest.
static func main_bpm(osu: Dictionary) -> Array:
	var red: Array = []
	for t in osu["timing"]:
		if t[2]:
			red.append(t)
	if red.is_empty():
		return [120.0, 0.0]
	var objs: Array = osu["objects"]
	var end_t: float = objs[-1][0] if not objs.is_empty() else float(red[-1][0]) + 60000.0
	var best_bl: float = red[0][1]
	var best_off: float = red[0][0]
	var best_dur := -1.0
	for i in red.size():
		var nxt: float = red[i + 1][0] if i + 1 < red.size() else maxf(end_t, red[i][0])
		var dur: float = nxt - float(red[i][0])
		if dur > best_dur:
			best_dur = dur
			best_bl = red[i][1]
			best_off = red[i][0]
	return [snappedf(60000.0 / best_bl, 0.001), best_off]


## Density-based "hardness" used to pick the hardest difficulty.
static func hardness(osu: Dictionary) -> float:
	var objs: Array = osu["objects"]
	if objs.size() < 2:
		return 0.0
	var secs := maxf((float(objs[-1][0]) - float(objs[0][0])) / 1000.0, 1.0)
	return objs.size() / secs * (1.0 + float(osu["od"]) / 10.0)


## Opens an .osz and returns {osu, audio_name, audio_bytes} or {error}.
static func read_osz(zip_path: String) -> Dictionary:
	var zr := ZIPReader.new()
	if zr.open(zip_path) != OK:
		return {"error": "not a valid .osz archive"}
	var files := zr.get_files()
	var best := {}
	var best_h := -1.0
	for f in files:
		if not f.to_lower().ends_with(".osu"):
			continue
		var parsed := parse(zr.read_file(f).get_string_from_utf8())
		if parsed["objects"].is_empty():
			continue
		var h := hardness(parsed) + (1000.0 if int(parsed["mode"]) == 0 else 0.0)
		if h > best_h:
			best_h = h
			best = parsed
	if best.is_empty():
		zr.close()
		return {"error": "no playable difficulty"}
	var want := String(best["audio"]).to_lower()
	var audio_name := ""
	var biggest := 0
	for f in files:
		var lf := f.to_lower()
		if lf == want:
			audio_name = f
			break
		if lf.ends_with(".mp3") or lf.ends_with(".ogg"):
			var size := zr.read_file(f).size()
			if size > biggest:
				biggest = size
				audio_name = f
	if audio_name == "":
		zr.close()
		return {"error": "no audio in archive"}
	var bytes := zr.read_file(audio_name)
	# Cover: the [Events] background, else the largest image in the archive.
	var cover_name := ""
	var bg := String(best["background"]).to_lower()
	var biggest_img := 0
	for f in files:
		var lf := f.to_lower()
		if bg != "" and lf == bg:
			cover_name = f
			break
		if lf.ends_with(".jpg") or lf.ends_with(".jpeg") or lf.ends_with(".png"):
			var n := zr.read_file(f).size()
			if n > biggest_img:
				biggest_img = n
				cover_name = f
	var cover := zr.read_file(cover_name) if cover_name != "" else PackedByteArray()
	zr.close()
	return {"osu": best, "audio_name": audio_name, "audio_bytes": bytes, "cover_name": cover_name, "cover_bytes": cover}
