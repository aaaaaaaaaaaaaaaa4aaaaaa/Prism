## Headless test suite for Prism's managers and converters.
## Run:  godot --headless --path game -s res://tests/run_tests.gd
## Exits with code 1 if any check fails (CI runs it before exporting the APK).
extends SceneTree

const Rank = preload("res://scripts/RankCalculator.gd")
const ProfileScript = preload("res://scripts/ProfileManager.gd")
const SettingsScript = preload("res://scripts/SettingsManager.gd")
const OsuParser = preload("res://scripts/osu_parser.gd")
const MapBuilder = preload("res://scripts/map_builder.gd")
const Skins = preload("res://scripts/skins.gd")

var passed := 0
var failed := 0
var _group := ""


func check(cond: bool, what: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		printerr("  FAIL [%s] %s" % [_group, what])


func group(name: String) -> void:
	_group = name
	print("- ", name)


func _initialize() -> void:
	test_rank()
	test_pp()
	test_profiles()
	test_settings()
	test_osu()
	test_install()
	test_joystick()
	test_schema()
	test_covers()
	test_skins()
	test_presets()
	test_achievements()
	# Scene-level tests need autoloads and _ready() to have run: wait a couple of frames.
	await process_frame
	await process_frame
	test_dev_autoplay()
	test_popular_hub()
	await process_frame   # let earlier test screens free before timing scans
	await process_frame
	test_library_perf()
	test_overhaul()
	test_release_polish()
	print("\nPrism tests: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


# ------------------------------------------------------------------ tiers

func test_rank() -> void:
	group("rank tiers")
	check(Rank.tier_info(0.0)["name"] == "Unranked", "0 pp is Unranked")
	for i in Rank.TIERS.size():
		var t: Dictionary = Rank.TIERS[i]
		var lo := float(t["min"])
		check(Rank.tier_index(lo) == i, "%s starts exactly at %.0f pp" % [t["name"], lo])
		if i > 0:
			check(Rank.tier_index(lo - 0.01) == i - 1, "just below %s is the previous tier" % t["name"])
	var mid := Rank.tier_info(175.0)   # Silver 100 -> Gold 250
	check(mid["name"] == "Silver" and mid["next_name"] == "Gold", "175 pp: Silver, next Gold")
	check(is_equal_approx(float(mid["progress"]), 0.5), "175 pp is 50% of the way to Gold")
	check(is_equal_approx(float(mid["to_next"]), 75.0), "175 pp needs 75 more")
	var top := Rank.tier_info(99999.0)
	check(top["name"] == "Prism" and top["next_name"] == "" and float(top["progress"]) == 1.0, "top tier caps progress")
	for g in [[1.0, 0, "SS"], [0.999, 1, "S"], [0.96, 0, "S"], [0.92, 0, "A"], [0.85, 0, "B"], [0.5, 0, "C"]]:
		check(Rank.grade_for(g[0], g[1]) == g[2], "grade %.3f/%d misses -> %s" % [g[0], g[1], g[2]])
	check(Rank.grade_for(1.0, 0, true) == "F", "failed run is F")


# ------------------------------------------------------------------ pp

func test_pp() -> void:
	group("performance points")
	var ss5 := Rank.play_pp(5.0, 1.0, 300, 300, "SS")
	var s5 := Rank.play_pp(5.0, 0.97, 300, 300, "S")
	var a5 := Rank.play_pp(5.0, 0.91, 300, 300, "A")
	var ss7 := Rank.play_pp(7.0, 1.0, 300, 300, "SS")
	check(ss5 > s5 and s5 > a5, "higher accuracy pays more (%.1f > %.1f > %.1f)" % [ss5, s5, a5])
	check(s5 / ss5 < 0.8, "accuracy is rewarded steeply (97%% = %.0f%% of SS)" % (s5 / ss5 * 100.0))
	check(ss7 > ss5 * 1.5, "harder maps pay much more")
	check(Rank.play_pp(5.0, 1.0, 150, 300, "SS") < ss5, "broken combo pays less")
	check(Rank.play_pp(5.0, 1.0, 300, 300, "SS", 1.0, true) < ss5, "No Fail pays less")
	check(Rank.play_pp(5.0, 1.0, 300, 300, "SS", 1.25) > ss5, "speed-up pays more")
	check(Rank.play_pp(5.0, 1.0, 300, 300, "SS", 1.0, false, true) == 0.0, "failed run pays 0")
	check(Rank.play_pp(0.0, 1.0, 10, 10, "SS") == 0.0, "zero stars pays 0")
	check(ss5 > 80.0 and ss5 < 200.0, "5-star SS lands in a sensible range (%.1f)" % ss5)
	var total := Rank.total_pp([100.0, 100.0], 0)
	check(is_equal_approx(total, 195.0), "second best play weighted 95%% (got %.2f)" % total)
	check(Rank.total_pp([50.0, 100.0], 0) == Rank.total_pp([100.0, 50.0], 0), "total is order independent")
	var bonus := Rank.total_pp([], 1000)
	check(bonus > 0.0 and bonus <= Rank.MAX_PLAYCOUNT_BONUS, "play-count bonus is small and capped (%.1f)" % bonus)


# ------------------------------------------------------------------ profiles

func _run(map_id: String, acc: float, misses: int, ranked: bool = true, failed_run: bool = false) -> Dictionary:
	return {"map_id": map_id, "title": "T " + map_id, "version": "Hard", "stars": 5.0, "accuracy": acc,
		"score": int(acc * 1000000), "max_combo": 300 - misses * 10, "total_notes": 300,
		"hits": 300 - misses, "misses": misses, "ranked": ranked, "failed": failed_run}


func test_profiles() -> void:
	group("profiles + persistence")
	var path := "user://test_profiles.json"
	for f in [path, path + ".bak", path + ".tmp"]:
		DirAccess.remove_absolute(f)
	var pm = ProfileScript.new()
	pm.path = path
	pm.load_data()
	check(pm.profiles().size() == 1, "a default profile is created")
	var first: Dictionary = pm.active()
	var second: Dictionary = pm.create_profile("  Speedcore Fan With A Very Long Name  ", "#FF2A85")
	check(second["name"].length() <= 20, "names are trimmed to 20 chars")
	check(pm.profiles().size() == 2, "profile created")
	check(pm.switch_to(second["id"]) and pm.active()["id"] == second["id"], "switch active profile")
	check(not pm.delete_profile(second["id"]), "cannot delete the active profile")
	check(pm.rename(second["id"], "Neo"), "rename")
	check(pm.active()["name"] == "Neo", "rename persisted in memory")

	var s1: Dictionary = pm.record_run(_run("map_a", 0.97, 2))
	check(s1["pp"] > 0.0 and s1["ranked"], "ranked run earns PP")
	check(is_equal_approx(float(pm.active()["total_pp"]), float(s1["new_total"])), "total_pp updated")
	var s2: Dictionary = pm.record_run(_run("map_a", 0.90, 6))
	check(not s2["pp_improved"], "worse run does not replace best PP")
	var s3: Dictionary = pm.record_run(_run("map_b", 1.0, 0, false))
	check(s3["pp"] > 0.0 and is_equal_approx(float(s3["new_total"]), float(s2["new_total"])), "casual run does not change total PP")
	pm.record_run(_run("map_c", 0.99, 0, true, true))
	check(float(pm.best_for("map_c").get("best_pp", 0.0)) == 0.0, "failed run gives no best PP")
	check(pm.active()["play_count"] == 4 and pm.active()["history"].size() == 4, "play count + history")
	check(pm.active()["history"][0]["map_id"] == "map_c", "history is newest first")
	check(pm.leaderboard("map_a").size() == 2, "local leaderboard lists both runs")
	check(pm.toggle_favorite("set_x") and pm.is_favorite("set_x"), "favourite toggled on")
	for i in 30:
		pm.record_run(_run("map_%d" % i, 0.95, 1))
	check(pm.active()["history"].size() == 25, "history keeps the last 25 runs")

	var pm2 = ProfileScript.new()
	pm2.path = path
	pm2.load_data()
	check(pm2.profiles().size() == 2, "profiles survive reload")
	check(pm2.active()["name"] == "Neo", "active profile survives reload")
	check(is_equal_approx(float(pm2.active()["total_pp"]), float(pm.active()["total_pp"])), "total PP survives reload")
	check(pm2.is_favorite("set_x"), "favourites survive reload")
	check(pm2.switch_to(first["id"]) and pm2.delete_profile(second["id"]), "delete a non-active profile")
	check(pm2.profiles().size() == 1, "profile deleted")
	pm2.reset_scores(first["id"])
	check(float(pm2.active()["total_pp"]) == 0.0 and pm2.active()["scores"].is_empty(), "reset scores")
	# Corrupt main file: the .bak copy must be used.
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("{not json")
	f.close()
	var pm3 = ProfileScript.new()
	pm3.path = path
	pm3.load_data()
	check(pm3.profiles().size() >= 1, "corrupt file falls back to backup")
	for o in [pm, pm2, pm3]:
		o.free()
	for fp in [path, path + ".bak", path + ".tmp"]:
		DirAccess.remove_absolute(fp)


# ------------------------------------------------------------------ settings

func test_settings() -> void:
	group("settings")
	var path := "user://test_settings.cfg"
	DirAccess.remove_absolute(path)
	var s = SettingsScript.new()
	s.path = path
	s.load_settings()
	check(s.get_value("controls/sensitivity") == 1.4, "defaults loaded")
	s.set_value("controls/sensitivity", 2.25)
	s.set_value("audio/offset_ms", "37")
	s.set_value("display/fov_kick", 0)
	s.set_value("display/target_fps", 1)
	check(typeof(s.get_value("audio/offset_ms")) == TYPE_INT and s.get_value("audio/offset_ms") == 37, "values are coerced to the default's type")
	check(Engine.max_fps == 90, "target FPS applied live")
	var s2 = SettingsScript.new()
	s2.path = path
	s2.load_settings()
	check(is_equal_approx(s2.get_value("controls/sensitivity"), 2.25), "sensitivity persisted")
	check(s2.get_value("display/fov_kick") == false, "toggle persisted")
	check(s2.effective_approach_ms(900) == 900, "map approach used by default")
	s2.set_value("controls/use_map_approach", false)
	check(s2.effective_approach_ms(900) == int(s2.get_value("controls/approach_ms")), "manual approach time")
	s2.reset_all()
	check(s2.get_value("controls/sensitivity") == 1.4, "reset to defaults")
	check(SettingsScript.format_value({"fmt": "ms_signed"}, 12) == "+12 ms", "value formatting")
	Engine.max_fps = 0
	s.free()
	s2.free()
	DirAccess.remove_absolute(path)
	# Old saves (before settings rev 2) had the joystick on the left: moved right once.
	var old := ConfigFile.new()
	old.set_value("controls", "joy_side", 0)
	old.save(path)
	var s3 = SettingsScript.new()
	s3.path = path
	s3.load_settings()
	check(int(s3.get_value("controls/joy_side")) == 1, "old saves move the joystick to the right")
	s3.set_value("controls/joy_side", 0)
	s3.save_settings()
	var s4 = SettingsScript.new()
	s4.path = path
	s4.load_settings()
	check(int(s4.get_value("controls/joy_side")) == 0, "a later choice of Left is kept")
	s3.free()
	s4.free()
	DirAccess.remove_absolute(path)
	# Rev 3: hit sounds reordered around the new default "Prism"; old choices keep their sound.
	for pair in [[0, 0], [1, 5], [2, 6], [3, 7], [4, 8]]:
		var oc := ConfigFile.new()
		oc.set_value("meta", "settings_rev", 2)
		oc.set_value("audio", "hit_sound", pair[0])
		oc.save(path)
		var sm = SettingsScript.new()
		sm.path = path
		sm.load_settings()
		check(int(sm.get_value("audio/hit_sound")) == pair[1], "old hit sound %d -> %s" % [pair[0], SettingsScript.HIT_SOUNDS[pair[1]]])
		sm.free()
	for i in SettingsScript.HIT_SOUNDS.size():
		var snd = load("res://scripts/sfx.gd").hit_sound_style(i)
		check((snd == null) == (SettingsScript.HIT_SOUNDS[i] == "Off"), "hit sound %s builds" % SettingsScript.HIT_SOUNDS[i])
		if snd != null:
			check(snd.get_length() <= 0.13, "hit sound %s is short enough for streams (%.3f s)" % [SettingsScript.HIT_SOUNDS[i], snd.get_length()])
	DirAccess.remove_absolute(path)


# ------------------------------------------------------------------ osu conversion

func _sample_osu(version: String, objects: int, step_ms: float) -> String:
	var lines := ["osu file format v14", "", "[General]", "AudioFilename: audio.mp3", "PreviewTime: 5000", "Mode: 0", "",
		"[Metadata]", "Title:Test Song", "Artist:Test Artist", "Creator:Mapper", "Version:%s" % version, "BeatmapSetID:42", "",
		"[Difficulty]", "OverallDifficulty:8", "SliderMultiplier:1.4", "", "[TimingPoints]", "1000,333.333333333333,4,2,0,60,1,0",
		"30000,-50,4,2,0,60,0,0", "", "[HitObjects]"]
	for i in objects:
		var x := 64 + (i * 97) % 384
		var y := 32 + (i * 53) % 320
		var t := int(1000 + i * step_ms)
		if i % 7 == 3:       # ~1 beat slider -> hold note material
			lines.append("%d,%d,%d,2,0,B|%d:%d,1,150" % [x, y, t, x + 40, y])
		elif i % 11 == 5:    # repeating slider -> Tech rhythm
			lines.append("%d,%d,%d,2,0,B|%d:%d,2,70" % [x, y, t, x + 40, y])
		else:
			lines.append("%d,%d,%d,1,0,0:0:0:0:" % [x, y, t])
	return "\n".join(lines)


func test_osu() -> void:
	group("osu! parsing + 3x3 conversion")
	var osu := OsuParser.parse(_sample_osu("Insane", 400, 83.333))
	check(osu["title"] == "Test Song" and osu["artist"] == "Test Artist" and osu["version"] == "Insane", "metadata")
	check(osu["objects"].size() == 400, "hit objects")
	var bpm_off: Array = OsuParser.main_bpm(osu)
	check(is_equal_approx(bpm_off[0], 180.0) and bpm_off[1] == 1000.0, "BPM %.2f + offset from red timing point" % bpm_off[0])
	var slider: Array = osu["objects"][3]
	check(int(slider[3]) & 2 and float(slider[4]) > float(slider[0]) + 300.0, "slider end time from SliderMultiplier (%.0f ms)" % (float(slider[4]) - float(slider[0])))
	var maps := MapBuilder.maps_from_osu(osu, 40.0, "test", "test_set")
	check(maps.size() == 5, "Easy / Medium / Hard / Tech / Insane generated (%d)" % maps.size())
	if maps.size() == 5:
		var names := []
		for m in maps:
			names.append(m["version"])
		check(names == ["Easy", "Medium", "Hard", "Tech", "Insane"], "difficulty names %s" % str(names))
		check(maps[4]["notes"].size() > maps[2]["notes"].size(), "Insane is denser than Hard (%d vs %d)" % [maps[4]["notes"].size(), maps[2]["notes"].size()])
		check(int(maps[4]["approach_time_ms"]) < int(maps[2]["approach_time_ms"]), "Insane notes approach faster")
		check(float(maps[4]["difficulty"]) > float(maps[2]["difficulty"]), "Insane rates more stars than Hard")
		check(maps[0]["notes"].size() < maps[1]["notes"].size() and maps[1]["notes"].size() < maps[2]["notes"].size(), "note counts rise Easy < Medium < Hard")
		var holds := 0
		for n in maps[1]["notes"]:
			if n.has("hold_ms"):
				holds += 1
		check(holds > 0, "Medium has hold notes from long sliders (%d)" % holds)
		var off := 0
		for n in maps[3]["notes"]:
			if fmod(float(n["x"]), 1.0) != 0.0 or fmod(float(n["y"]), 1.0) != 0.0:
				off += 1
		check(off > maps[3]["notes"].size() / 4, "Tech uses off-grid positions (%d of %d)" % [off, maps[3]["notes"].size()])
		for m in maps:
			var ok_grid := true
			var ok_gap := true
			var ok_tele := true
			var notes: Array = m["notes"]
			for i in notes.size():
				var n: Dictionary = notes[i]
				if n["x"] < 0 or n["x"] > 2 or n["y"] < 0 or n["y"] > 2:
					ok_grid = false
				if i > 0:
					var prev: Dictionary = notes[i - 1]
					var gap: float = (n["time_ms"] - prev["time_ms"]) / 1000.0
					if gap < (0.06 if m["version"] == "Insane" else 0.095):
						ok_gap = false
					if float(prev.get("hold_ms", 0)) > 0.0 and n["time_ms"] < prev["time_ms"] + prev["hold_ms"]:
						ok_gap = false   # nothing may start while a hold is still held
					var dist := Vector2(float(n["x"]) - float(prev["x"]), float(n["y"]) - float(prev["y"]))
					if m["version"] == "Tech":
						if gap < 0.18 and dist.length() > 0.76:
							ok_tele = false
					elif gap < 0.2 and maxf(absf(dist.x), absf(dist.y)) > 1.0:
						ok_tele = false
			check(ok_grid, "%s: every note inside the 3x3 grid" % m["version"])
			check(ok_gap, "%s: dense streams thinned" % m["version"])
			check(ok_tele, "%s: no teleports between rapid notes" % m["version"])
			check(float(m["difficulty"]) >= 1.0 and float(m["difficulty"]) <= 10.0, "%s: stars in 1..10" % m["version"])
	# .osz archive: the hardest difficulty + its audio are picked.
	var zpath := "user://test.osz"
	var zp := ZIPPacker.new()
	zp.open(zpath)
	zp.start_file("easy.osu")
	zp.write_file(_sample_osu("Easy", 60, 666.0).to_utf8_buffer())
	zp.close_file()
	zp.start_file("insane.osu")
	zp.write_file(_sample_osu("Insane", 400, 83.333).to_utf8_buffer())
	zp.close_file()
	zp.start_file("audio.mp3")
	zp.write_file(PackedByteArray([1, 2, 3, 4, 5]))
	zp.close_file()
	zp.start_file("bg.jpg")
	zp.write_file(PackedByteArray([9, 9]))
	zp.close_file()
	zp.close()
	var got := OsuParser.read_osz(zpath)
	check(not got.has("error"), "osz opened")
	if not got.has("error"):
		check(got["osu"]["version"] == "Insane", "hardest difficulty chosen")
		check(got["audio_name"] == "audio.mp3" and got["audio_bytes"].size() == 5, "audio extracted")
	DirAccess.remove_absolute(zpath)
	check(MapBuilder.slugify("Camellia - ΩΩ Ghost!!") == "camellia_ghost", "slugify (%s)" % MapBuilder.slugify("Camellia - ΩΩ Ghost!!"))


func test_install() -> void:
	group("install into user://beatmaps")
	var lib = root.get_node_or_null("SongLibrary")
	if lib == null:
		check(false, "SongLibrary autoload present")
		return
	var osu := OsuParser.parse(_sample_osu("Insane", 300, 120.0))
	osu["title"] = "Prism Test Install"
	var ids: Array = lib.install_osu(osu, PackedByteArray([0, 1, 2]), "mp3", "test")
	check(ids.size() == 5, "five difficulties written (%s)" % str(ids))
	lib.scan()
	var key := MapBuilder.slugify("Test Artist_Prism Test Install")
	var diffs: Array = lib.difficulties_of(key)
	check(diffs.size() == 5, "all difficulties discovered by the library")
	if diffs.size() == 5:
		check(diffs[0]["audio_path"] == diffs[3]["audio_path"], "difficulties share one audio file")
		check(diffs[0]["version"] == "Easy" and diffs[3]["version"] == "Tech" and diffs[4]["version"] == "Insane", "difficulties ordered Easy..Insane")
	lib.delete_user_set(key)
	check(lib.difficulties_of(key).is_empty(), "set removed again")


# ------------------------------------------------------------------ v3 additions

func test_joystick() -> void:
	group("side joystick")
	# Loaded at runtime: joystick.gd references the Settings autoload.
	var Joystick = load("res://scripts/joystick.gd")
	check(Joystick.shape(Vector2(0.05, 0.0), 0.1, 1.0) == Vector2.ZERO, "inside deadzone -> zero")
	var full: Vector2 = Joystick.shape(Vector2(3.0, 0.0), 0.1, 1.3)
	check(is_equal_approx(full.length(), 1.0), "full deflection clamps to 1")
	var mid_lin: float = Joystick.shape(Vector2(0.0, 0.55), 0.1, 1.0).length()
	var mid_curve: float = Joystick.shape(Vector2(0.0, 0.55), 0.1, 2.0).length()
	check(mid_curve < mid_lin, "curve > 1 gives finer control near the centre")
	var d: Vector2 = Joystick.shape(Vector2(0.6, -0.6), 0.1, 1.3)
	check(d.normalized().is_equal_approx(Vector2(0.6, -0.6).normalized()), "direction preserved")
	var stick = Joystick.new()
	stick.size = Vector2(1280, 720)
	stick.radius = 100.0
	stick.deadzone = 0.0
	stick.curve = 1.0
	stick.floating = true
	stick.press(0, Vector2(900, 400))
	stick.move(Vector2(900, 300))          # thumb pushed up the screen
	check(stick.value.y > 0.9 and absf(stick.value.x) < 0.01, "pushing the stick up aims up (not inverted)")
	stick.move(Vector2(1000, 400))         # thumb pushed right
	check(stick.value.x > 0.9 and absf(stick.value.y) < 0.01, "pushing the stick right aims right")
	stick.side = 1
	check(stick.owns(Vector2(1000, 400)) and not stick.owns(Vector2(200, 400)), "right-side stick owns the right half")
	stick.free()


func test_schema() -> void:
	group("settings schema")
	var ids := []
	for sec in SettingsScript.SECTIONS:
		ids.append(sec["id"])
	var ok_keys := true
	var ok_sections := true
	for item in SettingsScript.SCHEMA:
		if not SettingsScript.DEFAULTS.has(item["key"]):
			ok_keys = false
			printerr("    unknown key ", item["key"])
		if not ids.has(item.get("section", "")):
			ok_sections = false
	check(ok_keys, "every schema row has a default")
	check(ok_sections, "every schema row belongs to a section")
	check(SettingsScript.DEFAULTS["skin/grid_style"] == 1, "minimal grid (corners) by default")
	var s = SettingsScript.new()
	s.path = "user://test_settings2.cfg"
	s.load_settings()
	check(s.color("skin/note_color").is_equal_approx(Color("#FF2A85")), "colour settings parse")
	s.set_value("controls/mode", 2)
	check(s.control_mode() == SettingsScript.ControlMode.JOYSTICK, "joystick control mode")
	s.free()
	DirAccess.remove_absolute("user://test_settings2.cfg")


func _jpg(w: int, h: int, col: Color) -> PackedByteArray:
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	img.fill(col)
	return img.save_jpg_to_buffer(0.9)


func test_covers() -> void:
	group("cover artwork")
	var osu_text := _sample_osu("Insane", 300, 120.0).replace("[TimingPoints]", "[Events]\n//Background and Video events\n0,0,\"art.jpg\",0,0\n\n[TimingPoints]")
	var parsed := OsuParser.parse(osu_text)
	check(parsed["background"] == "art.jpg", "[Events] background parsed")
	var zpath := "user://test_cover.osz"
	var zp := ZIPPacker.new()
	zp.open(zpath)
	for f in [["map.osu", osu_text.to_utf8_buffer()], ["audio.mp3", PackedByteArray([1, 2, 3])],
			["art.jpg", _jpg(64, 36, Color.RED)], ["huge_other.jpg", _jpg(800, 600, Color.BLUE)]]:
		zp.start_file(f[0])
		zp.write_file(f[1])
		zp.close_file()
	zp.close()
	var got := OsuParser.read_osz(zpath)
	check(got.get("cover_name", "") == "art.jpg", "the [Events] image wins over a bigger file")
	DirAccess.remove_absolute(zpath)
	var lib = root.get_node_or_null("SongLibrary")
	if lib == null:
		return
	parsed["title"] = "Cover Install Test"
	var ids: Array = lib.install_osu(parsed, PackedByteArray([0, 1, 2]), "mp3", "test", _jpg(1280, 720, Color.GREEN))
	lib.scan()
	var key := MapBuilder.slugify("Test Artist_Cover Install Test")
	var diffs: Array = lib.difficulties_of(key)
	check(ids.size() == 5 and diffs.size() == 5, "installed with cover")
	if diffs.size() == 5:
		check(diffs[0]["cover_path"] == diffs[3]["cover_path"] and String(diffs[0]["cover_path"]).ends_with("cover.jpg"), "difficulties share cover.jpg")
		var tex: Texture2D = lib.cover_texture(diffs[0])
		check(tex != null and maxi(tex.get_width(), tex.get_height()) <= 512, "cover resized to <= 512 px")
	lib.delete_user_set(key)
	var starter: Dictionary = {}
	for s2 in lib.songs:
		if s2["starter"]:
			starter = s2
	check(not starter.is_empty() and lib.cover_texture(starter) != null, "bundled starter track has a cover")


func test_skins() -> void:
	group("skins folder")
	Skins.ensure_dirs()
	var src := "user://test_skin_src.png"
	var img := Image.create(600, 300, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 0.5))
	img.save_png(src)
	var dest := Skins.import_image(src, "cursors")
	check(dest.begins_with("user://skins/cursors/"), "imported into user://skins/cursors")
	check(Skins.list("cursors").has(dest), "listed in the cursor library")
	var tex := Skins.texture(dest)
	check(tex != null and tex.get_width() <= 256, "cursor downsized to <= 256 px")
	check(Skins.import_image("user://does_not_exist.png", "notes") == "", "bad file is rejected")
	Skins.remove(dest)
	check(not Skins.list("cursors").has(dest), "removed from the library")
	DirAccess.remove_absolute(src)


func test_presets() -> void:
	group("presets")
	var s = SettingsScript.new()
	s.path = "user://test_settings3.cfg"
	s.preset_path = "user://test_presets.json"
	DirAccess.remove_absolute(s.preset_path)
	s.load_settings()
	check(s.apply_preset("Joystick Aim") and s.control_mode() == SettingsScript.ControlMode.JOYSTICK, "built-in preset applies")
	s.set_value("controls/sensitivity", 2.6)
	s.save_preset("Mine")
	s.apply_preset("Balanced")
	check(is_equal_approx(s.sensitivity(), 1.4), "another preset changes values")
	check(s.apply_preset("Mine") and is_equal_approx(s.sensitivity(), 2.6), "saved preset restores values")
	check(s.user_presets().has("Mine"), "saved preset listed")
	s.delete_preset("Mine")
	check(not s.user_presets().has("Mine") and not s.apply_preset("Mine"), "preset deleted")
	for k in SettingsScript.BUILTIN_PRESETS:
		for key in SettingsScript.BUILTIN_PRESETS[k]:
			if not SettingsScript.DEFAULTS.has(key):
				check(false, "preset %s uses unknown key %s" % [k, key])
	s.free()
	DirAccess.remove_absolute("user://test_settings3.cfg")
	DirAccess.remove_absolute("user://test_presets.json")


func test_achievements() -> void:
	group("achievements")
	var path := "user://test_profiles_ach.json"
	for f in [path, path + ".bak", path + ".tmp"]:
		DirAccess.remove_absolute(f)
	var pm = ProfileScript.new()
	pm.path = path
	pm.load_data()
	var run := _run("ach_map", 1.0, 0)
	run["version"] = "Tech"
	run["stars"] = 6.5
	run["holds_completed"] = 3
	run["genre"] = "J-Core"
	var sm: Dictionary = pm.record_run(run)
	var got: Array = sm["unlocked"]
	for name in ["First Light", "Full Combo", "Flawless", "Technician", "Star Chaser"]:
		check(name in got, "unlocked %s" % name)
	var again: Dictionary = pm.record_run(run)
	check(not ("First Light" in again["unlocked"]), "achievements unlock only once")
	check(pm.unlock("collector") and not pm.unlock("collector"), "manual unlock is one-shot")
	pm.create_profile("Rival")
	var hof: Array = pm.hall_of_fame()
	check(hof.size() == 2 and hof[0]["total_pp"] >= hof[1]["total_pp"], "hall of fame sorted by PP")
	pm.free()
	for f in [path, path + ".bak", path + ".tmp"]:
		DirAccess.remove_absolute(f)


# ------------------------------------------------------------------ dev build

## Runs a whole map with the autoplay bot (frame by frame, no audio) and checks it
## hits every note and holds every beam, without saving anything to the profile.
func _autoplay(folder: String, extra: Dictionary) -> Node:
	var lib = root.get_node("SongLibrary")
	var song: Dictionary = lib.read_song(folder)
	song["audio_path"] = ""          # no audio: the game falls back to its own clock
	var game = load("res://scenes/game.tscn").instantiate()
	game.song = song
	game.mods = {"ranked": true, "speed": 1.0, "auto": true}.merged(extra, true)
	root.add_child(game)
	var finished: int = game.State.FINISHED
	for i in 60 * 400:
		game._process(1.0 / 60.0)
		if int(game.get("_state")) == finished or bool(game.get("_outro_started")):
			break
	# The end-of-song fade runs on a real-time tween; finish straight away here.
	if bool(game.get("_outro_started")) and int(game.get("_state")) != finished:
		game._finish()
	return game


func test_dev_autoplay() -> void:
	group("dev build: autoplay")
	const Dev = preload("res://scripts/dev.gd")
	ProjectSettings.set_setting("prism/dev_force", false)
	check(not Dev.enabled(), "dev tools are off in the normal build")
	check(Dev.run_mods().is_empty(), "normal build passes no dev mods")
	ProjectSettings.set_setting("prism/dev_force", true)
	check(Dev.enabled(), "dev tools on with the dev feature")
	var pm = root.get_node("ProfileManager")
	var plays_before := int(pm.active().get("play_count", 0))
	for folder in ["res://beatmaps/starter_track_hard", "res://beatmaps/starter_track_tech", "res://beatmaps/starter_track_insane"]:
		var game := _autoplay(folder, {})
		var counts: Dictionary = game.get("_counts")
		var notes: Array = game.get("_notes")
		check(int(game.get("_state")) == int(game.State.FINISHED), "%s: autoplay run finishes" % folder.get_file())
		check(int(counts["miss"]) == 0, "%s: autoplay never misses (%d misses)" % [folder.get_file(), int(counts["miss"])])
		check(int(counts["perfect"]) + int(counts["great"]) + int(counts["ok"]) == notes.size(), "%s: every note hit" % folder.get_file())
		check(int(counts["hold"]) == int(counts["hold_total"]), "%s: every hold completed" % folder.get_file())
		check(int(counts["perfect"]) >= notes.size() * 0.95, "%s: autoplay is (almost) all PERFECT" % folder.get_file())
		game.queue_free()
	check(int(pm.active().get("play_count", 0)) == plays_before, "autoplay runs are never saved to the profile")
	var full: Array = root.get_node("SongLibrary").read_song("res://beatmaps/starter_track_hard")["notes"]
	var half := _autoplay("res://beatmaps/starter_track_hard", {"start_at": 0.5})
	var hn: Array = half.get("_notes")
	check(hn.size() < full.size() and float(hn[0]["t"]) >= float(full[-1]["t"]) * 0.5, "start point skips the first half")
	check(int((half.get("_counts") as Dictionary)["miss"]) == 0, "part-song autoplay still hits everything")
	half.queue_free()
	var drawer = load("res://scenes/settings_drawer.tscn").instantiate()
	root.add_child(drawer)
	check((drawer.get("_headers") as Dictionary).has("dev"), "Developer section in settings")
	var dev_rows := 0
	for r in drawer.get("_rows"):
		if r["section"] == "dev":
			dev_rows += 1
	check(dev_rows >= 6, "Developer section has its tools (%d rows)" % dev_rows)
	drawer.queue_free()
	var sel = load("res://scenes/song_select.tscn").instantiate()
	root.add_child(sel)
	var chip_texts: Array = []
	for b in sel.find_children("*", "Button", true, false):
		chip_texts.append((b as Button).text)
	check("AUTO" in chip_texts and "CLEAN" in chip_texts and "FROM START" in chip_texts, "dev chips in Song Select")
	sel.queue_free()
	ProjectSettings.set_setting("prism/dev_force", false)
	var sel2 = load("res://scenes/song_select.tscn").instantiate()
	root.add_child(sel2)
	var plain: Array = []
	for b in sel2.find_children("*", "Button", true, false):
		plain.append((b as Button).text)
	check(not ("AUTO" in plain), "no dev chips in the normal build")
	sel2.queue_free()


func test_popular_hub() -> void:
	group("online hub: popular")
	var path := "user://test_catalog.json"
	var songs := [{"id": 11, "t": "Genre Song", "a": "A", "c": "m", "bpm": 175, "len": 120, "st": 5.1, "g": "DnB", "p": 50, "s": "ranked"}]
	var pop := []
	for i in 12:
		pop.append({"id": 100 + i, "t": "Hit %d" % (i + 1), "a": "Star", "c": "m", "bpm": 120 + i * 10, "len": 150,
			"st": 4.0 + i * 0.2, "g": "Popular", "p": 1000000 - i, "s": "ranked", "r": i + 1})
	pop.append({"id": 11, "t": "Genre Song", "a": "A", "c": "m", "bpm": 175, "len": 120, "st": 5.1, "g": "Popular", "p": 50, "s": "ranked", "r": 13})
	var f := FileAccess.open(path, FileAccess.WRITE)
	var ext := [{"id": 900, "t": "KOCMOC", "a": "X", "c": "m", "bpm": 220, "len": 140, "st": 8.4, "g": "Extreme", "p": 5000, "s": "ranked", "r": 1},
		{"id": 101, "t": "Hit 2", "a": "Star", "c": "m", "bpm": 130, "len": 150, "st": 6.2, "g": "Extreme", "p": 999999, "s": "ranked", "r": 2}]
	f.store_string(JSON.stringify({"version": 3, "songs": songs, "popular": pop, "extreme": ext}))
	f.close()
	var hub = load("res://scenes/online_hub.tscn").instantiate()
	hub.catalog_path = path
	root.add_child(hub)
	check(hub.get("_mode") == "popular", "hub opens on the Popular tab")
	var results: Array = hub.get("_results")
	check(results.size() == 13, "popular list shows every song, slow ones too (%d)" % results.size())
	check(int(results[0]["rank_popular"]) == 1 and String(results[0]["title"]) == "Hit 1", "ranked by plays, #1 first")
	check(int((hub.get("_known") as Dictionary)[11].get("rank_popular", 0)) == 13, "a song in both lists shares one entry")
	var labels: Array = []
	for l in hub.find_children("*", "Label", true, false):
		labels.append((l as Label).text)
	check("Download all" in labels, "bulk button reads Download all on Popular")
	check(labels.any(func(t: String) -> bool: return t.begins_with("#1  ")), "cards show the rank")
	hub.set("_mode", "extreme")
	hub._start_search("")
	var ex: Array = hub.get("_results")
	check(ex.size() == 2 and String(ex[0]["title"]) == "KOCMOC", "Extreme tab lists the extreme maps, #1 first")
	check(int(ex[1].get("rank_extreme", 0)) == 2 and int(ex[1].get("rank_popular", 0)) == 2, "a song can rank in both lists")
	hub.queue_free()
	DirAccess.remove_absolute(path)


func test_library_perf() -> void:
	group("library: lazy notes + index cache")
	var lib = root.get_node("SongLibrary")
	var dirs: Array = []
	for i in 60:
		var d := "user://beatmaps/zz_bench_%02d" % i
		DirAccess.make_dir_recursive_absolute(d)
		var notes := []
		for k in 2000:
			notes.append({"time_ms": 1000 + k * 90, "x": k % 3, "y": (k / 3) % 3})
		var f := FileAccess.open(d + "/map.json", FileAccess.WRITE)
		f.store_string(JSON.stringify({"title": "Bench %d" % i, "artist": "B", "version": "Hard", "bpm": 180, "difficulty": 5.0, "notes": notes}))
		f.close()
		FileAccess.open(d + "/audio.ogg", FileAccess.WRITE).store_buffer(PackedByteArray([0]))
		dirs.append(d)
	DirAccess.remove_absolute(lib.INDEX_CACHE)
	lib.set("_index", {})
	var t0 := Time.get_ticks_usec()
	lib.scan()
	var cold := (Time.get_ticks_usec() - t0) / 1000.0
	t0 = Time.get_ticks_usec()
	lib.scan()
	var warm := (Time.get_ticks_usec() - t0) / 1000.0
	print("    scan of %d maps: cold %.0f ms, cached %.0f ms" % [lib.songs.size(), cold, warm])
	check(warm < cold * 0.5, "cached scan is much faster (%.0f ms vs %.0f ms)" % [warm, cold])
	var bench: Dictionary = {}
	for sng in lib.songs:
		if String(sng["id"]) == "zz_bench_07":
			bench = sng
	check(not bench.is_empty() and not bench.has("notes"), "library keeps metadata only (no note arrays)")
	check(int(bench.get("note_count", 0)) == 2000 and typeof(bench["note_count"]) == TYPE_INT, "note count kept as an int from the cache")
	check(int(bench["duration_ms"]) == 1000 + 1999 * 90 + 2000, "duration from the last note")
	var notes: Array = lib.ensure_notes(bench)
	check(notes.size() == 2000 and float(notes[1]["t"]) > float(notes[0]["t"]), "notes load on demand when played")
	lib.drop_notes(bench)
	check(not bench.has("notes"), "notes freed after play")
	# Editing a map invalidates its cache entry.
	var f2 := FileAccess.open(dirs[3] + "/map.json", FileAccess.WRITE)
	f2.store_string(JSON.stringify({"title": "Bench Edited", "artist": "B", "version": "Hard", "notes": [{"time_ms": 500, "x": 1, "y": 1}]}))
	f2.close()
	lib.scan()
	var edited := ""
	for sng in lib.songs:
		if String(sng["id"]) == "zz_bench_03":
			edited = String(sng["title"])
	check(edited == "Bench Edited", "edited map re-read (%s)" % edited)
	for d in dirs:
		for fn in DirAccess.get_files_at(d):
			DirAccess.remove_absolute(d + "/" + fn)
		DirAccess.remove_absolute(d)
	lib.scan()
	check(not (lib.get("_index") as Dictionary).has(dirs[0]), "deleted maps leave the cache")


func test_overhaul() -> void:
	group("QoL + more of everything")
	# Settings rev 4: custom note / cursor skins keep pointing at "Custom Image".
	var path := "user://test_settings_rev4.cfg"
	var oc := ConfigFile.new()
	oc.set_value("meta", "settings_rev", 3)
	oc.set_value("skin", "note_style", 7)
	oc.set_value("skin", "cursor_style", 6)
	oc.save(path)
	var sm = SettingsScript.new()
	sm.path = path
	sm.load_settings()
	check(int(sm.get_value("skin/note_style")) == SettingsScript.NOTE_CUSTOM, "custom note skin kept after new styles")
	check(int(sm.get_value("skin/cursor_style")) == SettingsScript.CURSOR_CUSTOM, "custom cursor kept after new styles")
	check(SettingsScript.NOTE_STYLES[SettingsScript.NOTE_CUSTOM] == "Custom Image" and SettingsScript.CURSOR_STYLES[SettingsScript.CURSOR_CUSTOM] == "Custom Image", "custom index matches the list")
	for theme in SettingsScript.COLOR_THEMES:
		check(sm.apply_theme(theme), "theme %s applies" % theme)
	sm.apply_theme("Ocean")
	check(String(sm.get_value("skin/note_color")) == "#3DA5FF", "theme sets note colour")
	for pn in SettingsScript.BUILTIN_PRESETS:
		for k in SettingsScript.BUILTIN_PRESETS[pn]:
			check(SettingsScript.DEFAULTS.has(k), "preset %s key %s exists" % [pn, k])
	sm.free()
	DirAccess.remove_absolute(path)
	# Achievements: every check has a definition and the new ones fire.
	var ppath := "user://test_profiles_more.json"
	for f in [ppath, ppath + ".bak", ppath + ".tmp"]:
		DirAccess.remove_absolute(f)
	var pm = ProfileScript.new()
	pm.path = ppath
	pm.load_data()
	var run := _run("insane_map", 0.97, 0)
	run["version"] = "Insane"
	run["stars"] = 7.2
	run["mirror"] = true
	run["speed"] = 1.5
	var got: Array = pm.record_run(run)["unlocked"]
	for nm in ["Insanity", "Beyond Limits", "Hypergiant", "Looking Glass", "Overclocked"]:
		check(nm in got, "unlocked %s" % nm)
	check(ProfileScript.ACHIEVEMENTS.size() >= 34, "34+ achievements (%d)" % ProfileScript.ACHIEVEMENTS.size())
	pm.free()
	for f in [ppath, ppath + ".bak", ppath + ".tmp"]:
		DirAccess.remove_absolute(f)
	# Cover thumbnails are small squares.
	var img := Image.create(640, 360, false, Image.FORMAT_RGB8)
	img.fill(Color.ORANGE)
	img.save_jpg("user://thumb_test.jpg")
	var th: Texture2D = Skins.thumbnail("user://thumb_test.jpg", 128)
	check(th != null and th.get_width() == 128 and th.get_height() == 128, "cover thumbnail is a 128 px square")
	check(Skins.thumbnail("user://thumb_test.jpg", 128) == th, "thumbnail cached")
	DirAccess.remove_absolute("user://thumb_test.jpg")
	# Skip intro: a map whose first note is 9 s in.
	var lib = root.get_node("SongLibrary")
	var song: Dictionary = lib.read_song("res://beatmaps/starter_track_hard")
	song["audio_path"] = ""
	var shifted: Array = []
	for n in song["notes"]:
		var nn: Dictionary = n.duplicate()
		nn["t"] = float(nn["t"]) + 8.0
		shifted.append(nn)
	song["notes"] = shifted
	var game = load("res://scenes/game.tscn").instantiate()
	game.song = song
	game.mods = {"ranked": false, "speed": 1.0}
	root.add_child(game)
	for i in 300:
		game._process(1.0 / 60.0)
	var first_t: float = float(shifted[0]["t"])
	check(game._can_skip(game._song_time()), "SKIP INTRO offered before a long intro")
	game._skip_intro()
	var after: float = game._song_time()
	check(absf((first_t - after) - 2.0) < 0.1, "skip lands 2 s before the first note (%.2f s left)" % (first_t - after))
	check(not game._can_skip(game._song_time()), "skip hidden afterwards")
	game.queue_free()


func test_release_polish() -> void:
	group("release polish")
	var UIT = load("res://scripts/ui_theme.gd")
	# Tabular figures: every digit has the same advance, so counters never jitter.
	var f: Font = UIT.tabular_font()
	var w1 := f.get_string_size("1111111", HORIZONTAL_ALIGNMENT_LEFT, -1, 34).x
	var w8 := f.get_string_size("8888888", HORIZONTAL_ALIGNMENT_LEFT, -1, 34).x
	check(absf(w1 - w8) < 0.5, "tabular digits are equal width (%.1f vs %.1f)" % [w1, w8])
	check([UIT.radius_of(4), UIT.radius_of(12), UIT.radius_of(42)] == [UIT.R_SM, UIT.R_MD, UIT.R_LG], "radii snap to the 3-step scale")
	var sb: StyleBoxFlat = UIT.accent_box(Color.RED, 0.05)
	check(sb.bg_color.r < 0.2, "inactive accent surfaces stay charcoal")
	check(root.get_node("UiFx").safe_insets() == Vector4.ZERO, "no safe-area inset on a desktop window")
	# First launch vs existing players.
	var path := "user://test_onboard.cfg"
	DirAccess.remove_absolute(path)
	var fresh = SettingsScript.new()
	fresh.path = path
	fresh.load_settings()
	check(not bool(fresh.get_value("meta/onboarded")), "fresh install shows first-time setup")
	fresh.free()
	var old := ConfigFile.new()
	old.set_value("controls", "sensitivity", 1.4)
	old.save(path)
	var existing = SettingsScript.new()
	existing.path = path
	existing.load_settings()
	check(bool(existing.get_value("meta/onboarded")), "existing players skip setup")
	existing.free()
	DirAccess.remove_absolute(path)
	# Tap-to-sync: four taps 30 ms late -> +30 ms offset.
	var cfg = root.get_node("Settings")
	var before := int(cfg.get_value("audio/offset_ms"))
	var ob = load("res://scripts/onboarding.gd").new()
	root.add_child(ob)
	ob.start_taps()
	ob.get("_player").stop()
	for k in [4, 5, 6, 7]:
		ob.on_tap(ob.LEAD + k * ob.INTERVAL + 0.03)
	ob.on_tap(ob.LEAD + 1 * ob.INTERVAL)   # count-in taps are ignored
	check(ob.apply_taps() and int(ob.measured_offset_ms) == 30, "4 taps 30 ms late -> +30 ms offset (%d)" % int(ob.measured_offset_ms))
	ob.queue_free()
	cfg.set_value("audio/offset_ms", before)
	# Public bundle: only original, synthesised starter tracks.
	var lib = root.get_node("SongLibrary")
	var originals := 0
	for d in DirAccess.get_directories_at("res://beatmaps"):
		var m: Dictionary = lib.read_song("res://beatmaps/" + d, false)
		if m.is_empty():
			continue
		if String(d).begins_with("starter_"):
			originals += 1
			var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://beatmaps/%s/map.json" % d))
			check(String(raw.get("license", "")).begins_with("Original"), "%s is marked original" % d)
	check(originals >= 15, "3 original tracks x 5 difficulties bundled (%d)" % originals)
