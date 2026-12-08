## Online Song Hub: searches public osu! beatmap mirrors (NeriNyan first, then
## Nekoha, catboy.best, osu.direct), downloads the .osz, reads it with ZIPReader,
## converts the hardest difficulty into Prism Normal/Hard maps on-device and
## installs them into user://beatmaps/ for instant play. No login needed.
extends Control

const UI = preload("res://scripts/ui_theme.gd")
const P = preload("res://scripts/palette.gd")
const OsuParser = preload("res://scripts/osu_parser.gd")
const MapBuilder = preload("res://scripts/map_builder.gd")

## [label, online search text, catalog genres]
const GENRE_PILLS := [
	["All", "", []], ["Nightcore", "nightcore", ["Nightcore"]],
	["J-Core / Camellia", "camellia", ["J-Core", "Camellia"]], ["Breakcore", "breakcore", ["Breakcore", "Speedcore"]],
	["DnB", "drum and bass", ["DnB"]], ["Anime", "tv size", ["Anime Openings"]], ["Vocaloid", "vocaloid", ["Vocaloid"]],
	["Hardstyle", "hardstyle", ["Hardstyle", "Frenchcore"]], ["Touhou", "touhou", ["Touhou Remix"]],
	["Chiptune", "chiptune", ["Chiptune"]], ["Electronic", "electronic", ["Electronic", "Dubstep"]],
]
const COVER_URLS := ["https://assets.ppy.sh/beatmaps/%d/covers/list@2x.jpg",
	"https://assets.ppy.sh/beatmaps/%d/covers/list.jpg", "https://assets.ppy.sh/beatmaps/%d/covers/card.jpg"]
const CATALOG_PATH := "res://data/catalog.json"
const PAGE_SIZE := 40
const THUMB_DIR := "user://cache/covers"
const THUMB_WORKERS := 4
const UA := ["User-Agent: Prism/2.0 (Godot)", "Accept: application/json"]
const CACHE := "user://cache"
const MAX_AUDIO := 15 * 1024 * 1024

## Each mirror: name, search URL builder, list of download URL builders.
var MIRRORS := [
	{"name": "NeriNyan",
		"search": func(q: String) -> String: return "https://api.nerinyan.moe/search?q=%s&s=ranked,loved&m=0&sort=plays_desc&ps=40" % q.uri_encode(),
		"dl": [func(id: int) -> String: return "https://api.nerinyan.moe/d/%d?noVideo=true&noBg=true&noHitsound=true&noStoryboard=true" % id]},
	{"name": "Nekoha",
		"search": func(q: String) -> String: return "https://mirror.nekoha.moe/api/search?q=%s&query=%s&status=ranked,loved&mode=0&sort=plays_desc&amount=40" % [q.uri_encode(), q.uri_encode()],
		"dl": [func(id: int) -> String: return "https://mirror.nekoha.moe/api/d/%d?noVideo=1" % id,
			func(id: int) -> String: return "https://mirror.nekoha.moe/d/%d" % id]},
	{"name": "catboy",
		"search": func(q: String) -> String: return "https://catboy.best/api/v2/search?query=%s&status=1&mode=0&limit=40" % q.uri_encode(),
		"dl": [func(id: int) -> String: return "https://catboy.best/d/%dn" % id]},
	{"name": "osu.direct",
		"search": func(q: String) -> String: return "https://osu.direct/api/v2/search?q=%s&status=1&mode=0&amount=40" % q.uri_encode(),
		"dl": [func(id: int) -> String: return "https://osu.direct/api/d/%d?noVideo=1" % id]},
]

var shell: Node
var _search: LineEdit
var _status: Label
var _grid: GridContainer
var _fast_chip: Button
var _http_search: HTTPRequest
var _http_dl: HTTPRequest
var _query := ""
var _mirror_i := 0
var _results: Array = []
var _cards := {}             # set_id -> {button, bar, label}
var _dl_queue: Array = []    # set ids waiting
var _dl_set := {}            # current download set dict
var _pills: Array[Button] = []
var _thumb_queue: Array = []      # [set_id, holder Control]
var _thumb_free: Array[HTTPRequest] = []
var catalog_path := CATALOG_PATH   # tests point this at a sample catalog
var _offline_fails := 0
var _catalog: Array = []
var _popular: Array = []    # most-played songs, in rank order (catalog "popular")
var _extreme: Array = []    # famous 6+ star maps, in rank order (catalog "extreme")
var _known := {}            # set id -> set dict (catalog + search results)
var _mode := "popular"      # "popular" (top songs), "library" (~500-song catalog) or "search" (live)
var _genre_filter: Array = []
var _shown := PAGE_SIZE
var _mode_chips: Array[Button] = []
var _bulk_btn: Button
var _dl_order: Array = []   # [mirror_index, url_index]; the last pair that worked moves to the front
var _dl_try := 0


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(CACHE)
	DirAccess.make_dir_recursive_absolute(THUMB_DIR)
	for i in THUMB_WORKERS:
		var hr := HTTPRequest.new()
		hr.timeout = 15.0
		hr.use_threads = true
		add_child(hr)
		_thumb_free.append(hr)
	_http_search = HTTPRequest.new()
	_http_search.timeout = 20.0
	_http_search.use_threads = true
	_http_search.request_completed.connect(_on_search_done)
	add_child(_http_search)
	_http_dl = HTTPRequest.new()
	_http_dl.timeout = 120.0
	_http_dl.use_threads = true
	_http_dl.body_size_limit = 60 * 1024 * 1024
	_http_dl.request_completed.connect(_on_download_done)
	add_child(_http_dl)
	_load_catalog()
	if _popular.is_empty():
		_mode = "library" if not _catalog.is_empty() else "search"
	_build()
	_start_search("")


func _load_catalog() -> void:
	if not FileAccess.file_exists(catalog_path):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(catalog_path))
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	for e in parsed.get("songs", []):
		var s := {"id": int(e["id"]), "title": str(e.get("t", "")), "artist": str(e.get("a", "")),
			"creator": str(e.get("c", "")), "status": str(e.get("s", "")), "bpm": float(e.get("bpm", 0)),
			"length": float(e.get("len", 0)), "stars": float(e.get("st", 0)), "plays": int(e.get("p", 0)),
			"genre": str(e.get("g", ""))}
		_catalog.append(s)
		_known[s["id"]] = s
	for list_key in ["popular", "extreme"]:
		var dest: Array = _popular if list_key == "popular" else _extreme
		for e in parsed.get(list_key, []):
			var id := int(e["id"])
			var s: Dictionary = _known.get(id, {})
			if s.is_empty():
				s = {"id": id, "title": str(e.get("t", "")), "artist": str(e.get("a", "")),
					"creator": str(e.get("c", "")), "status": str(e.get("s", "")), "bpm": float(e.get("bpm", 0)),
					"length": float(e.get("len", 0)), "stars": float(e.get("st", 0)), "plays": int(e.get("p", 0)),
					"genre": str(e.get("g", list_key.capitalize()))}
				_known[id] = s
			s["rank_" + list_key] = int(e.get("r", dest.size() + 1))
			dest.append(s)


func _build() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	add_child(margin)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	margin.add_child(v)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	v.add_child(head)
	var hic := UI.icon("hub", 30, P.MAGENTA)
	hic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(hic)
	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", -2)
	head.add_child(hv)
	hv.add_child(UI.label("Online Song Hub", 26, P.ICE))
	hv.add_child(UI.label("Ranked and loved osu! sets, converted to 3x3 on download.", 14, P.STEEL))
	head.add_child(UI.spacer())
	_search = LineEdit.new()
	_search.placeholder_text = "Search songs, artists, mappers"
	_search.custom_minimum_size = Vector2(380, 48)
	_search.clear_button_enabled = true
	_search.text_submitted.connect(func(t: String) -> void: _start_search(t))
	head.add_child(_search)
	var go := UI.icon_button("search", "Search", 17, P.ICE, 48)
	UI.style_accent(go, P.CYAN)
	go.pressed.connect(func() -> void: _start_search(_search.text))
	head.add_child(go)

	var modes := HBoxContainer.new()
	modes.add_theme_constant_override("separation", 8)
	v.add_child(modes)
	var mgroup := ButtonGroup.new()
	for m in [["popular", "POPULAR  ·  TOP %d" % _popular.size()], ["extreme", "EXTREME  ·  6+ STARS"],
			["library", "LIBRARY  ·  %d songs" % _catalog.size()], ["search", "SEARCH ONLINE"]]:
		if (m[0] == "popular" and _popular.is_empty()) or (m[0] == "extreme" and _extreme.is_empty()):
			continue
		var accent: Color = P.GOLD if m[0] == "popular" else (P.CRIMSON if m[0] == "extreme" else P.CYAN)
		var mc := UI.chip(m[1], _mode == m[0], accent, 15)
		mc.button_group = mgroup
		mc.disabled = m[0] == "library" and _catalog.is_empty()
		var key: String = m[0]
		mc.set_meta("mode", key)
		mc.pressed.connect(func() -> void:
			_mode = key
			_start_search(_search.text))
		modes.add_child(mc)
		_mode_chips.append(mc)
	modes.add_child(UI.spacer())
	_fast_chip = UI.chip("140+ BPM only", true, P.GOLD, 15)
	_fast_chip.toggled.connect(func(_on: bool) -> void: _start_search(_search.text))
	modes.add_child(_fast_chip)
	_bulk_btn = UI.icon_button("download", "Download next 10", 15, P.ICE, 44)
	_bulk_btn.tooltip_text = "Queue the songs in this list that you don't have yet"
	_bulk_btn.pressed.connect(_bulk_download)
	modes.add_child(_bulk_btn)

	var chips := HFlowContainer.new()
	chips.add_theme_constant_override("h_separation", 8)
	chips.add_theme_constant_override("v_separation", 8)
	v.add_child(chips)
	var group := ButtonGroup.new()
	for g in GENRE_PILLS:
		var b := UI.chip(g[0], g[1] == "", P.MAGENTA, 15)
		b.button_group = group
		var q: String = g[1]
		var gs: Array = g[2]
		b.pressed.connect(func() -> void:
			_genre_filter = gs
			if _ranked_mode():   # genres live in the Library: jump there
				_mode = "library"
				for mc in _mode_chips:
					(mc as Button).set_pressed_no_signal(mc.get_meta("mode", "") == "library")
			if _mode == "search":
				_search.text = q
			_start_search(_search.text if _mode == "library" else q))
		chips.add_child(b)
		_pills.append(b)

	_status = UI.label("", 15, P.STEEL)
	v.add_child(_status)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	_grid = GridContainer.new()
	_grid.columns = 2 if get_viewport_rect().size.x >= 1100 else 1
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 10)
	scroll.add_child(_grid)


# ------------------------------------------------------------------ search

func _start_search(q: String) -> void:
	_query = q.strip_edges()
	_mirror_i = 0
	_results.clear()
	_shown = PAGE_SIZE
	_update_bulk_label()
	if _mode in ["library", "popular", "extreme"]:
		_filter_catalog()
		return
	_render()
	_search_next_mirror()


## Library mode: filter the bundled catalog locally (no network needed to browse).
func _filter_catalog() -> void:
	var q := _query.to_lower()
	var popular := _ranked_mode()
	var fast := _fast_chip.button_pressed and not popular
	for s in _ranked_list() if popular else _catalog:
		if not popular and not _genre_filter.is_empty() and not (s["genre"] in _genre_filter):
			continue
		if fast and float(s["bpm"]) < 140.0:
			continue
		if q != "" and not ("%s %s %s %s" % [s["title"], s["artist"], s["creator"], s["genre"]]).to_lower().contains(q):
			continue
		_results.append(s)
	if popular:
		var have := 0
		for s in _ranked_list():
			if _installed(s):
				have += 1
		if _mode == "extreme":
			_status.text = "%d sets at 6+ stars, most played first. Play them on Insane. %d installed." % [_extreme.size(), have]
		else:
			_status.text = "Top %d by plays. %d installed. Download all grabs the rest." % [_popular.size(), have]
	else:
		_status.text = "%d songs%s. DOWNLOAD one, or queue 10." % [
			_results.size(), "" if _genre_filter.is_empty() else " (" + ", ".join(_genre_filter) + ")"]
	_status.add_theme_color_override("font_color", P.STEEL)
	_render()


func _search_next_mirror() -> void:
	if _mirror_i >= MIRRORS.size():
		_status.text = "No mirror answered. Check your internet connection and try again."
		_status.add_theme_color_override("font_color", P.CRIMSON)
		return
	var m: Dictionary = MIRRORS[_mirror_i]
	_status.text = "Searching %s for %s..." % [m["name"], ("\"%s\"" % _query) if _query != "" else "popular maps"]
	_status.add_theme_color_override("font_color", P.STEEL)
	_http_search.cancel_request()
	var url: String = (m["search"] as Callable).call(_query)
	if _http_search.request(url, PackedStringArray(UA)) != OK:
		_mirror_i += 1
		_search_next_mirror()


func _on_search_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var parsed: Variant = null
	if result == HTTPRequest.RESULT_SUCCESS and code == 200:
		parsed = JSON.parse_string(body.get_string_from_utf8())
	var sets: Array = []
	for raw in _unwrap(parsed):
		var s := _normalize(raw)
		if not s.is_empty():
			sets.append(s)
	if sets.is_empty():
		_mirror_i += 1
		_search_next_mirror()
		return
	_results = sets
	for st in sets:
		_known[st["id"]] = st
	_status.text = "%d sets from %s" % [sets.size(), MIRRORS[_mirror_i]["name"]]
	_render()


static func _unwrap(data: Variant) -> Array:
	if typeof(data) == TYPE_ARRAY:
		return data
	if typeof(data) == TYPE_DICTIONARY:
		for k in ["data", "beatmapsets", "results", "sets", "items"]:
			if typeof(data.get(k)) == TYPE_ARRAY:
				return data[k]
	return []


static func _pick(d: Dictionary, keys: Array, def: Variant = null) -> Variant:
	for k in keys:
		if d.has(k) and d[k] != null and str(d[k]) != "":
			return d[k]
	return def


static func _normalize(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {}
	var d: Dictionary = raw
	var sid: Variant = _pick(d, ["id", "beatmapset_id", "SetID", "SetId"])
	if sid == null:
		return {}
	var maps: Array = _pick(d, ["beatmaps", "ChildrenBeatmaps"], [])
	var max_stars := 0.0
	var length := 0.0
	var bpm := float(_pick(d, ["bpm", "BPM"], 0.0))
	var std := false
	for b in maps:
		if typeof(b) != TYPE_DICTIONARY:
			continue
		var mode: Variant = _pick(b, ["mode_int", "Mode", "mode"], 0)
		if str(mode) in ["0", "osu"]:
			std = true
			max_stars = maxf(max_stars, float(_pick(b, ["difficulty_rating", "DifficultyRating", "stars"], 0.0)))
		length = maxf(length, float(_pick(b, ["total_length", "TotalLength", "hit_length"], 0.0)))
		bpm = maxf(bpm, float(_pick(b, ["bpm", "BPM"], 0.0)))
	if not maps.is_empty() and not std:
		return {}
	return {
		"id": int(sid), "title": str(_pick(d, ["title", "Title"], "?")), "artist": str(_pick(d, ["artist", "Artist"], "?")),
		"creator": str(_pick(d, ["creator", "Creator"], "?")), "status": str(_pick(d, ["status", "ranked", "RankedStatus"], "")),
		"bpm": bpm, "length": length, "stars": max_stars, "plays": int(_pick(d, ["play_count", "playcount", "PlayCount"], 0)),
	}


# ------------------------------------------------------------------ results

func _render() -> void:
	for c in _grid.get_children():
		c.queue_free()
	_cards.clear()
	var fast := _fast_chip.button_pressed and not _ranked_mode()
	var shown := 0
	var hidden_more := false
	for s in _results:
		if fast and float(s["bpm"]) > 0.0 and float(s["bpm"]) < 140.0:
			continue
		if shown >= _shown:
			hidden_more = true
			break
		_grid.add_child(_result_card(s))
		shown += 1
	if hidden_more:
		var more := UI.button("LOAD MORE", 17, P.CYAN)
		more.pressed.connect(func() -> void:
			_shown += PAGE_SIZE
			_render())
		_grid.add_child(more)
	if not _results.is_empty() and shown == 0:
		_grid.add_child(UI.label("Nothing at 140+ BPM. Turn the filter off or search again.", 16, P.STEEL))


# ------------------------------------------------------------------ cover thumbnails

func _queue_thumb(id: int, holder: Control) -> void:
	var cached := "%s/%d.jpg" % [THUMB_DIR, id]
	if FileAccess.file_exists(cached):
		_set_thumb(holder, FileAccess.get_file_as_bytes(cached))
		return
	_thumb_queue.append([id, holder])
	_pump_thumbs()


func _pump_thumbs() -> void:
	while not _thumb_queue.is_empty() and not _thumb_free.is_empty():
		var job: Array = _thumb_queue.pop_front()
		if not is_instance_valid(job[1]):
			continue
		var hr: HTTPRequest = _thumb_free.pop_back()
		var id: int = job[0]
		var holder: Control = job[1]
		var attempt: int = job[2] if job.size() > 2 else 0
		var cb := func(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
			_thumb_free.append(hr)
			if result == HTTPRequest.RESULT_SUCCESS and code == 200 and body.size() > 100:
				var f := FileAccess.open("%s/%d.jpg" % [THUMB_DIR, id], FileAccess.WRITE)
				if f:
					f.store_buffer(body)
					f.close()
				if is_instance_valid(holder):
					_set_thumb(holder, body)
			elif attempt + 1 < COVER_URLS.size() and is_instance_valid(holder):
				_thumb_queue.push_front([id, holder, attempt + 1])   # try the next cover size
			_pump_thumbs.call_deferred()
		hr.request_completed.connect(cb, CONNECT_ONE_SHOT)
		if hr.request(COVER_URLS[attempt] % id, PackedStringArray(UA)) != OK:
			hr.request_completed.disconnect(cb)
			_thumb_free.append(hr)


func _set_thumb(holder: Control, bytes: PackedByteArray) -> void:
	var img := Image.new()
	if img.load_jpg_from_buffer(bytes) != OK:
		return
	for c in holder.get_children():
		c.queue_free()
	holder.add_child(UI.texture_cover(ImageTexture.create_from_image(img), Vector2(84, 84), 12))


func _installed(s: Dictionary) -> bool:
	return SongLibrary.has_set(MapBuilder.slugify("%s_%s" % [s["artist"], s["title"]]))


func _result_card(s: Dictionary) -> Control:
	var pc := PanelContainer.new()
	pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var col := UI.difficulty_color(float(s["stars"]))
	var sb := UI.accent_box(col, 0.1, 16, 0.4)
	sb.border_width_left = 5
	pc.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	pc.add_child(h)
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(84, 84)
	holder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(UI.cover(str(s["id"]), float(s["stars"]), 84))
	h.add_child(holder)
	_queue_thumb(int(s["id"]), holder)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", -1)
	h.add_child(v)
	var rank_key := "rank_" + _mode
	var t := UI.label(("#%d  " % int(s[rank_key]) if s.has(rank_key) else "") + String(s["title"]), 19, P.ICE)
	t.clip_text = true
	t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(t)
	var a := UI.label("%s  ·  mapped by %s" % [s["artist"], s["creator"]], 14, P.STEEL)
	a.clip_text = true
	v.add_child(a)
	var info := HBoxContainer.new()
	info.add_theme_constant_override("separation", 12)
	v.add_child(info)
	info.add_child(UI.label("%d BPM" % roundi(s["bpm"]), 14, P.GOLD if float(s["bpm"]) >= 140.0 else P.STEEL))
	info.add_child(UI.label(UI.format_time(int(float(s["length"]) * 1000.0)), 14, P.STEEL))
	info.add_child(UI.label("up to %.1f stars (osu!)" % float(s["stars"]), 14, col))
	var status := String(s["status"]).to_lower()
	if status in ["1", "ranked", "2", "approved"]:
		info.add_child(UI.label("RANKED", 12, P.CYAN))
	elif status in ["4", "loved"]:
		info.add_child(UI.label("LOVED", 12, P.MAGENTA))
	var bar := UI.progress(0.0, P.CYAN, 6)
	bar.visible = false
	v.add_child(bar)
	var btn := UI.button("", 16, P.CYAN)
	btn.custom_minimum_size = Vector2(140, 52)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(btn)
	var id: int = s["id"]
	_cards[id] = {"button": btn, "bar": bar, "set": s}
	_set_card_state(id, "installed" if _installed(s) else ("queued" if id in _dl_queue or _dl_set.get("id", -1) == id else "idle"))
	btn.pressed.connect(func() -> void: _on_card_button(id))
	return pc


func _set_card_state(id: int, state: String) -> void:
	if not _cards.has(id):
		return
	var c: Dictionary = _cards[id]
	var b: Button = c["button"]
	var bar: ProgressBar = c["bar"]
	match state:
		"idle":
			b.text = "DOWNLOAD"
			b.disabled = false
			UI.style_accent(b, P.CYAN)
			bar.visible = false
		"queued":
			b.text = "QUEUED"
			b.disabled = true
		"downloading":
			b.text = "..."
			b.disabled = true
			bar.visible = true
		"installed":
			b.text = "PLAY"
			b.disabled = false
			UI.style_accent(b, P.GOLD)
			bar.visible = false
		"failed":
			b.text = "RETRY"
			b.disabled = false
			UI.style_accent(b, P.CRIMSON)
			bar.visible = false


func _on_card_button(id: int) -> void:
	var s: Dictionary = _known.get(id, _cards[id]["set"])
	if _installed(s):
		var key := MapBuilder.slugify("%s_%s" % [s["artist"], s["title"]])
		var diffs := SongLibrary.difficulties_of(key)
		if not diffs.is_empty():
			SongLibrary.select_id(diffs[-1]["id"])
		shell.go("maps")
		return
	if id in _dl_queue or _dl_set.get("id", -1) == id:
		return
	_dl_queue.append(id)
	_set_card_state(id, "queued")
	if _dl_set.is_empty():
		_next_download()


# ------------------------------------------------------------------ download + install

func _next_download() -> void:
	_dl_set = {}
	if _dl_queue.is_empty():
		return
	var id: int = _dl_queue.pop_front()
	_dl_set = _known.get(id, {"id": id, "title": str(id), "artist": ""})
	if _dl_order.is_empty():
		for mi in MIRRORS.size():
			for ui in (MIRRORS[mi]["dl"] as Array).size():
				_dl_order.append([mi, ui])
	_dl_try = 0
	_set_card_state(id, "downloading")
	_request_download()


func _request_download() -> void:
	var id: int = _dl_set["id"]
	while _dl_try < _dl_order.size():
		var pair: Array = _dl_order[_dl_try]
		var m: Dictionary = MIRRORS[pair[0]]
		var url: String = ((m["dl"] as Array)[pair[1]] as Callable).call(id)
		_http_dl.download_file = "%s/%d.osz" % [CACHE, id]
		_status.text = "Downloading \"%s\" from %s..." % [_dl_set.get("title", id), m["name"]]
		if _http_dl.request(url, PackedStringArray(UA)) == OK:
			return
		_dl_try += 1
	if _offline_fails >= 2:
		_fail_download("you look offline. Check your connection and try again")
	else:
		_fail_download("no mirror has this set right now")


func _process(_delta: float) -> void:
	if _dl_set.is_empty():
		return
	var id: int = _dl_set["id"]
	if _cards.has(id):
		var total := _http_dl.get_body_size()
		var got := _http_dl.get_downloaded_bytes()
		var bar: ProgressBar = _cards[id]["bar"]
		bar.value = float(got) / float(total) if total > 0 else fmod(Time.get_ticks_msec() / 1500.0, 1.0)
		(_cards[id]["button"] as Button).text = "%.1f MB" % (got / 1048576.0)


func _on_download_done(result: int, code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	var path := "%s/%d.osz" % [CACHE, int(_dl_set["id"])]
	var ok := result == HTTPRequest.RESULT_SUCCESS and code == 200 and FileAccess.file_exists(path)
	if ok:
		var f := FileAccess.open(path, FileAccess.READ)
		ok = f != null and f.get_length() > 4 and f.get_buffer(2).get_string_from_ascii() == "PK"
		if f:
			f.close()
	if not ok:
		DirAccess.remove_absolute(path)
		if result in [HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CANT_RESOLVE, HTTPRequest.RESULT_NO_RESPONSE]:
			_offline_fails += 1
		_dl_try += 1
		_request_download()
		return
	if _dl_try > 0:  # remember the mirror that worked
		var good: Array = _dl_order[_dl_try]
		_dl_order.remove_at(_dl_try)
		_dl_order.push_front(good)
	_install(path)


func _install(path: String) -> void:
	var id: int = _dl_set["id"]
	_offline_fails = 0
	var got := OsuParser.read_osz(path)
	DirAccess.remove_absolute(path)   # never keep the archive
	if got.has("error"):
		_fail_download(got["error"])
		return
	var audio: PackedByteArray = got["audio_bytes"]
	if audio.size() > MAX_AUDIO:
		_fail_download("audio is larger than 15 MB")
		return
	var ext := String(got["audio_name"]).get_extension().to_lower()
	got["osu"]["genre"] = String(_dl_set.get("genre", ""))
	var ids := SongLibrary.install_osu(got["osu"], audio, ext if ext in ["ogg", "mp3"] else "mp3",
		"osu! beatmapset %d" % id, got.get("cover_bytes", PackedByteArray()))
	if ids.is_empty():
		_fail_download("map too short to convert")
		return
	SongLibrary.scan()
	_status.text = "Installed \"%s\" (%d difficulties). Tap PLAY or open Maps." % [_dl_set.get("title", ""), ids.size()]
	_status.add_theme_color_override("font_color", P.CYAN)
	_set_card_state(id, "installed")
	UI.toast(self, "Installed %s" % _dl_set.get("title", ""))
	if ProfileManager.unlock("collector"):
		UI.toast(self, "Achievement unlocked: Collector", P.GOLD)
	_next_download()


func _fail_download(reason: String) -> void:
	var id: int = _dl_set.get("id", -1)
	_offline_fails = 0
	_status.text = "Download failed: %s" % reason
	_status.add_theme_color_override("font_color", P.CRIMSON)
	UI.toast(self, "Couldn't get \"%s\": %s." % [String(_dl_set.get("title", "song")).left(40), reason], P.CRIMSON)
	_set_card_state(id, "failed")
	_next_download()


## Queue the next 10 songs in the current list that are not installed or queued yet.
## Popular and Extreme are fixed, ranked lists (no genre/BPM filters, Download all).
func _ranked_mode() -> bool:
	return _mode == "popular" or _mode == "extreme"


func _ranked_list() -> Array:
	return _extreme if _mode == "extreme" else _popular


func _update_bulk_label() -> void:
	if _bulk_btn == null:
		return
	for c in _bulk_btn.find_children("*", "Label", true, false):
		(c as Label).text = "Download all" if _ranked_mode() else "Download next 10"


func _bulk_download() -> void:
	var added := 0
	var limit := 100000 if _ranked_mode() else 10
	for s in _results:
		if added >= limit:
			break
		var id: int = s["id"]
		if _installed(s) or id in _dl_queue or _dl_set.get("id", -1) == id:
			continue
		_known[id] = s
		_dl_queue.append(id)
		_set_card_state(id, "queued")
		added += 1
	UI.toast(self, "Queued %d songs (they download one by one, keep the Hub open)" % added if added > 0 else "Everything here is already installed")
	if added > 0 and _dl_set.is_empty():
		_next_download()


func handle_back() -> bool:
	return false
