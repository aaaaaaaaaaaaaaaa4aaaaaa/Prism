## Performance points (PP) and ranked tiers. Pure static functions: easy to test.
extends RefCounted

const TIERS := [
	{"name": "Unranked", "min": 0.0, "color": Color(0.541, 0.58, 0.69)},
	{"name": "Bronze", "min": 25.0, "color": Color(0.80, 0.50, 0.25)},
	{"name": "Silver", "min": 100.0, "color": Color(0.78, 0.81, 0.88)},
	{"name": "Gold", "min": 250.0, "color": Color(1.0, 0.902, 0.0)},
	{"name": "Platinum", "min": 500.0, "color": Color(0.55, 1.0, 0.86)},
	{"name": "Emerald", "min": 900.0, "color": Color(0.18, 0.9, 0.55)},
	{"name": "Diamond", "min": 1500.0, "color": Color(0.42, 0.78, 1.0)},
	{"name": "Master", "min": 2400.0, "color": Color(1.0, 0.165, 0.522)},
	{"name": "Prism", "min": 3600.0, "color": Color(0.0, 0.941, 1.0)},
]
const WEIGHT_DECAY := 0.95
const MAX_PLAYCOUNT_BONUS := 50.0


## Grade from accuracy (0..1) and misses.
static func grade_for(accuracy: float, misses: int, failed: bool = false) -> String:
	if failed:
		return "F"
	if misses == 0 and accuracy >= 0.999:
		return "SS"
	if accuracy >= 0.95:
		return "S"
	if accuracy >= 0.90:
		return "A"
	if accuracy >= 0.80:
		return "B"
	return "C"


## Star rating after mods (faster playback is harder).
static func effective_stars(stars: float, speed: float) -> float:
	return stars * (1.0 + (speed - 1.0) * 0.8)


## PP for one play.
## accuracy 0..1, combo_ratio = max_combo / total_notes.
static func play_pp(stars: float, accuracy: float, max_combo: int, total_notes: int,
		grade: String, speed: float = 1.0, no_fail: bool = false, failed: bool = false, hidden: bool = false) -> float:
	if failed or total_notes <= 0 or stars <= 0.0:
		return 0.0
	var s := maxf(effective_stars(stars, speed), 0.1)
	var base := 4.0 * pow(s, 2.1)
	var acc_factor := pow(clampf(accuracy, 0.0, 1.0), 10.0)
	var combo_ratio := clampf(float(max_combo) / float(total_notes), 0.0, 1.0)
	var combo_factor := 0.6 + 0.4 * pow(combo_ratio, 0.8)
	var length_factor := 0.9 + 0.1 * minf(1.0, total_notes / 400.0)
	var grade_bonus := 1.10 if grade == "SS" else (1.04 if grade == "S" else 1.0)
	var mod_factor := (0.9 if no_fail else 1.0) * (1.06 if hidden else 1.0)
	return snappedf(base * acc_factor * combo_factor * length_factor * grade_bonus * mod_factor, 0.01)


## Weighted total: best play counts 100%, next 95%, 90.25%... plus a small play-count bonus.
static func total_pp(best_pps: Array, play_count: int) -> float:
	var sorted_pp: Array = best_pps.duplicate()
	sorted_pp.sort()
	sorted_pp.reverse()
	var total := 0.0
	for i in sorted_pp.size():
		total += float(sorted_pp[i]) * pow(WEIGHT_DECAY, i)
	total += MAX_PLAYCOUNT_BONUS * (1.0 - pow(0.995, play_count))
	return snappedf(total, 0.01)


static func tier_index(pp: float) -> int:
	var idx := 0
	for i in TIERS.size():
		if pp >= float(TIERS[i]["min"]):
			idx = i
	return idx


## {index, name, color, min, next_name, next_min, progress (0..1), to_next}
static func tier_info(pp: float) -> Dictionary:
	var i := tier_index(pp)
	var t: Dictionary = TIERS[i]
	var info := {"index": i, "name": t["name"], "color": t["color"], "min": t["min"],
		"next_name": "", "next_min": -1.0, "progress": 1.0, "to_next": 0.0}
	if i + 1 < TIERS.size():
		var n: Dictionary = TIERS[i + 1]
		info["next_name"] = n["name"]
		info["next_min"] = n["min"]
		info["progress"] = clampf((pp - float(t["min"])) / (float(n["min"]) - float(t["min"])), 0.0, 1.0)
		info["to_next"] = float(n["min"]) - pp
	return info
