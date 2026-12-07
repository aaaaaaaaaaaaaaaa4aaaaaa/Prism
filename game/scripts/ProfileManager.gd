## Autoload "ProfileManager": local player profiles, best scores, PP and run
## history, persisted to user://profiles.json (atomic write + .bak copy).
extends Node

signal profiles_changed
signal active_changed

const Rank = preload("res://scripts/RankCalculator.gd")
const PATH := "user://profiles.json"
const HISTORY_LEN := 25
const TOP_RUNS_PER_MAP := 5
const BADGE_COLORS := ["#00F0FF", "#FF2A85", "#FFE600", "#2EE59D", "#A54BFF", "#FF8A3D", "#F4F7FF"]

var path := PATH
var data := {"version": 1, "active_id": "", "profiles": []}


func _ready() -> void:
	load_data()


# ------------------------------------------------------------------ persistence

func load_data() -> void:
	data = {"version": 1, "active_id": "", "profiles": []}
	var parsed: Variant = _read_json(path)
	if typeof(parsed) != TYPE_DICTIONARY:
		parsed = _read_json(path + ".bak")
	if typeof(parsed) == TYPE_DICTIONARY and parsed.has("profiles"):
		data = parsed
	for p in data["profiles"]:
		_fill_defaults(p)
	if data["profiles"].is_empty():
		create_profile("Player", BADGE_COLORS[0])
	if find(String(data.get("active_id", ""))).is_empty():
		data["active_id"] = data["profiles"][0]["id"]
	save()


func _read_json(p: String) -> Variant:
	if not FileAccess.file_exists(p):
		return null
	return JSON.parse_string(FileAccess.get_file_as_string(p))


func save() -> bool:
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_warning("Prism: cannot write " + tmp)
		return false
	f.store_string(JSON.stringify(data, "\t"))
	f.close()
	if FileAccess.file_exists(path):
		DirAccess.copy_absolute(path, path + ".bak")
		DirAccess.remove_absolute(path)
	var err := DirAccess.rename_absolute(tmp, path)
	return err == OK


func _fill_defaults(p: Dictionary) -> void:
	var defaults := {
		"id": _new_id(), "name": "Player", "badge_color": BADGE_COLORS[0],
		"created_at": int(Time.get_unix_time_from_system()),
		"total_pp": 0.0, "rank_tier": "Unranked", "play_count": 0, "ranked_play_count": 0,
		"total_hits": 0, "total_misses": 0, "best_accuracy": 0.0, "max_combo_ever": 0,
		"scores": {}, "history": [], "favorites": [],
	}
	for k in defaults:
		if not p.has(k):
			p[k] = defaults[k]


func _new_id() -> String:
	return "p%d%04d" % [int(Time.get_unix_time_from_system()), randi() % 10000]


# ------------------------------------------------------------------ profiles

func profiles() -> Array:
	return data["profiles"]


func find(id: String) -> Dictionary:
	for p in data["profiles"]:
		if p["id"] == id:
			return p
	return {}


func active() -> Dictionary:
	return find(String(data["active_id"]))


func create_profile(profile_name: String, color: String = "") -> Dictionary:
	var p := {}
	_fill_defaults(p)
	p["name"] = _clean_name(profile_name)
	p["badge_color"] = color if color != "" else BADGE_COLORS[data["profiles"].size() % BADGE_COLORS.size()]
	while not find(p["id"]).is_empty():
		p["id"] = _new_id()
	data["profiles"].append(p)
	save()
	profiles_changed.emit()
	return p


func switch_to(id: String) -> bool:
	if find(id).is_empty():
		return false
	data["active_id"] = id
	save()
	active_changed.emit()
	profiles_changed.emit()
	return true


func rename(id: String, new_name: String) -> bool:
	var p := find(id)
	if p.is_empty():
		return false
	p["name"] = _clean_name(new_name)
	save()
	profiles_changed.emit()
	return true


func set_badge(id: String, color: String) -> void:
	var p := find(id)
	if not p.is_empty():
		p["badge_color"] = color
		save()
		profiles_changed.emit()


## The active profile cannot be deleted.
func delete_profile(id: String) -> bool:
	if id == data["active_id"]:
		return false
	for i in data["profiles"].size():
		if data["profiles"][i]["id"] == id:
			data["profiles"].remove_at(i)
			save()
			profiles_changed.emit()
			return true
	return false


func reset_scores(id: String) -> void:
	var p := find(id)
	if p.is_empty():
		return
	for k in ["scores", "history"]:
		p[k] = {} if k == "scores" else []
	for k in ["total_pp", "best_accuracy"]:
		p[k] = 0.0
	for k in ["play_count", "ranked_play_count", "total_hits", "total_misses", "max_combo_ever"]:
		p[k] = 0
	p["rank_tier"] = "Unranked"
	save()
	profiles_changed.emit()


func _clean_name(n: String) -> String:
	n = n.strip_edges()
	if n.length() > 20:
		n = n.substr(0, 20)
	return n if n != "" else "Player"


# ------------------------------------------------------------------ favourites

func is_favorite(map_id: String) -> bool:
	return map_id in active().get("favorites", [])


func toggle_favorite(map_id: String) -> bool:
	var favs: Array = active()["favorites"]
	if map_id in favs:
		favs.erase(map_id)
	else:
		favs.append(map_id)
	save()
	return map_id in favs


# ------------------------------------------------------------------ runs + PP

## run: {map_id, title, artist, version, stars, accuracy, score, max_combo, total_notes,
##       hits, misses, failed, ranked, no_fail, speed}
## Returns a summary for the results screen.
func record_run(run: Dictionary) -> Dictionary:
	var p := active()
	var grade := Rank.grade_for(float(run["accuracy"]), int(run["misses"]), bool(run.get("failed", false)))
	var pp := Rank.play_pp(float(run["stars"]), float(run["accuracy"]), int(run["max_combo"]),
		int(run["total_notes"]), grade, float(run.get("speed", 1.0)), bool(run.get("no_fail", false)),
		bool(run.get("failed", false)))
	var ranked := bool(run.get("ranked", true))
	var old_total := float(p["total_pp"])
	var old_tier := Rank.tier_info(old_total)
	var map_id := String(run["map_id"])
	var now := int(Time.get_unix_time_from_system())

	p["play_count"] = int(p["play_count"]) + 1
	p["total_hits"] = int(p["total_hits"]) + int(run.get("hits", 0))
	p["total_misses"] = int(p["total_misses"]) + int(run["misses"])
	p["max_combo_ever"] = maxi(int(p["max_combo_ever"]), int(run["max_combo"]))
	if not bool(run.get("failed", false)):
		p["best_accuracy"] = maxf(float(p["best_accuracy"]), float(run["accuracy"]))

	var entry := {
		"map_id": map_id, "title": run.get("title", ""), "version": run.get("version", ""),
		"accuracy": float(run["accuracy"]), "score": int(run["score"]), "max_combo": int(run["max_combo"]),
		"grade": grade, "pp": pp, "ranked": ranked, "speed": float(run.get("speed", 1.0)),
		"no_fail": bool(run.get("no_fail", false)), "time": now,
	}
	var scores: Dictionary = p["scores"]
	if not scores.has(map_id):
		scores[map_id] = {"best_score": 0, "best_accuracy": 0.0, "best_max_combo": 0, "best_grade": "",
			"best_pp": 0.0, "plays": 0, "title": run.get("title", ""), "version": run.get("version", ""),
			"top_runs": []}
	var s: Dictionary = scores[map_id]
	s["plays"] = int(s["plays"]) + 1
	var new_best := false
	if not bool(run.get("failed", false)):
		if int(run["score"]) > int(s["best_score"]):
			s["best_score"] = int(run["score"])
			new_best = true
		s["best_accuracy"] = maxf(float(s["best_accuracy"]), float(run["accuracy"]))
		s["best_max_combo"] = maxi(int(s["best_max_combo"]), int(run["max_combo"]))
		if _grade_rank(grade) > _grade_rank(String(s["best_grade"])):
			s["best_grade"] = grade
		var runs: Array = s["top_runs"]
		runs.append(entry)
		runs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["score"]) > int(b["score"]))
		while runs.size() > TOP_RUNS_PER_MAP:
			runs.pop_back()
	var pp_improved := false
	if ranked:
		p["ranked_play_count"] = int(p.get("ranked_play_count", 0)) + 1
		if pp > float(s["best_pp"]):
			s["best_pp"] = pp
			pp_improved = true

	var hist: Array = p["history"]
	hist.push_front(entry)
	while hist.size() > HISTORY_LEN:
		hist.pop_back()

	recompute(p)
	save()
	profiles_changed.emit()
	var new_tier := Rank.tier_info(float(p["total_pp"]))
	return {
		"pp": pp, "grade": grade, "ranked": ranked, "new_best": new_best, "pp_improved": pp_improved,
		"old_total": old_total, "new_total": float(p["total_pp"]),
		"old_tier": old_tier, "new_tier": new_tier, "tier_up": int(new_tier["index"]) > int(old_tier["index"]),
	}


func recompute(p: Dictionary) -> void:
	var bests: Array = []
	for map_id in p["scores"]:
		var bp := float(p["scores"][map_id].get("best_pp", 0.0))
		if bp > 0.0:
			bests.append(bp)
	p["total_pp"] = Rank.total_pp(bests, int(p.get("ranked_play_count", p["play_count"])))
	p["rank_tier"] = Rank.tier_info(float(p["total_pp"]))["name"]


func top_plays(p: Dictionary, count: int = 10) -> Array:
	var out: Array = []
	for map_id in p["scores"]:
		var s: Dictionary = p["scores"][map_id]
		if float(s.get("best_pp", 0.0)) > 0.0:
			out.append({"map_id": map_id, "title": s.get("title", map_id), "version": s.get("version", ""),
				"pp": float(s["best_pp"]), "accuracy": float(s["best_accuracy"]), "grade": s["best_grade"]})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["pp"] > b["pp"])
	return out.slice(0, count)


## Local leaderboard for one map across every profile on this device.
func leaderboard(map_id: String, count: int = 10) -> Array:
	var rows: Array = []
	for p in data["profiles"]:
		var s: Dictionary = p["scores"].get(map_id, {})
		for r in s.get("top_runs", []):
			var row: Dictionary = r.duplicate()
			row["profile"] = p["name"]
			row["badge_color"] = p["badge_color"]
			row["is_active"] = p["id"] == data["active_id"]
			rows.append(row)
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["score"]) > int(b["score"]))
	return rows.slice(0, count)


func best_for(map_id: String) -> Dictionary:
	return active()["scores"].get(map_id, {})


static func _grade_rank(g: String) -> int:
	return ["", "F", "C", "B", "A", "S", "SS"].find(g)
