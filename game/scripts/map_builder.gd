## Rhythia-style 3x3 pattern engine + star rating + osu!-to-Prism conversion.
## GDScript port of tools/generate_maps.py so phones can convert downloads.
extends RefCounted

const OsuParser = preload("res://scripts/osu_parser.gd")

const RING := [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(2, 1),
	Vector2i(2, 2), Vector2i(1, 2), Vector2i(0, 2), Vector2i(0, 1)]

## Same recipes as tools/osu_format.py DIFFICULTIES:
## [name, min gap beats, min gap s, max notes/s, hold min beats (0 = none), approach ms,
##  style (0 normal, 1 tech: off-grid + slider rhythm, 2 insane: dense + jumps), hold min s]
const DIFFS := [
	["Easy", 1.0, 0.42, 3, 0.75, 950, 0, 0.35],
	["Medium", 0.5, 0.22, 4, 0.75, 820, 0, 0.35],
	["Hard", 0.25, 0.11, 8, 1.0, 700, 0, 0.4],
	["Tech", 0.25, 0.10, 10, 1.5, 650, 1, 0.5],
	["Insane", 0.125, 0.065, 14, 1.0, 520, 2, 0.4],
]
const TECH_PATTERNS := ["micro_spiral", "half_zigzag", "cross_jumps", "snake", "reversal"]


static func _cheb(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))


static func _step(prev: Vector2i, target: Vector2i, m: int) -> Vector2i:
	return Vector2i(prev.x + clampi(target.x - prev.x, -m, m), prev.y + clampi(target.y - prev.y, -m, m))


static func _weighted(rng: RandomNumberGenerator, choices: Array, weights: Array) -> String:
	var total := 0.0
	for w in weights:
		total += w
	var r := rng.randf() * total
	for i in choices.size():
		r -= weights[i]
		if r <= 0.0:
			return choices[i]
	return choices[-1]


## times: seconds (sorted), rows: 0..2 hints, energy: 0..1 -> Array[Vector2i]
static func assign_positions(times: Array, rows: Array, energy: Array, bpm: float, seed_v: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var beat := 60.0 / maxf(bpm, 1.0)
	var out: Array = []
	var prev := Vector2i(1, 1)
	var pattern := "sweep"
	var phase := 0
	var dir := 1
	var left := 0
	var ring_i := rng.randi() % RING.size()
	for i in times.size():
		var gap: float = (times[i] - times[i - 1]) if i > 0 else 10.0
		var e: float = energy[i]
		var hint: int = rows[i]
		if left <= 0 or gap > beat * 1.9:
			var ch: Array
			var w: Array
			if e > 0.72:
				ch = ["jumps", "zigzag", "ring", "corners"]
				w = [3, 3, 2, 2]
			elif e > 0.4:
				ch = ["sweep", "zigzag", "ring", "corners"]
				w = [3, 2, 2, 2]
			else:
				ch = ["sweep", "corners", "hold"]
				w = [4, 2, 1]
			var nw := _weighted(rng, ch, w)
			if nw == pattern and rng.randf() < 0.6:
				nw = _weighted(rng, ch, w)
			pattern = nw
			left = [4, 6, 8, 8][rng.randi() % 4]
			phase = 0
			dir = -1 if rng.randf() < 0.5 else 1
			var best_k := 0
			for k in RING.size():
				if _cheb(RING[k], prev) < _cheb(RING[best_k], prev):
					best_k = k
			ring_i = best_k
		var cand := prev
		match pattern:
			"sweep", "zigzag":
				var x := prev.x + dir
				if x < 0 or x > 2:
					dir = -dir
					x = prev.x + dir
				var y := hint
				if pattern == "zigzag":
					y = 2 if (prev.y <= 1 and phase % 2 == 0) else 0
					if hint == 1 and rng.randf() < 0.3:
						y = 1
				cand = Vector2i(x, y)
			"ring":
				ring_i = posmod(ring_i + dir, RING.size())
				cand = RING[ring_i]
			"corners":
				var row := 0 if hint == 0 else (2 if hint == 2 else (0 if rng.randf() < 0.5 else 2))
				var col := 2 if (prev.x <= 1 and phase % 2 == 0) else 0
				if prev.x == 1:
					col = 0 if rng.randf() < 0.5 else 2
				cand = Vector2i(col, row)
			"jumps":
				cand = Vector2i(0 if prev.x >= 1 else 2, hint)
			_:
				cand = Vector2i(1 if rng.randf() < 0.6 else prev.x, hint)
		# Anti-teleport limits between rapid notes.
		if gap < 0.2 and _cheb(prev, cand) > 1:
			cand = _step(prev, cand, 1)
		elif gap < 0.32 and _cheb(prev, cand) > 2:
			cand = _step(prev, cand, 2)
		if cand == prev and gap >= 0.2:
			cand = Vector2i(posmod(cand.x + (1 if rng.randf() < 0.5 else -1), 3), cand.y)
			if _cheb(prev, cand) > 1 and gap < 0.32:
				cand = Vector2i(1, cand.y)
		cand = Vector2i(clampi(cand.x, 0, 2), clampi(cand.y, 0, 2))
		out.append(cand)
		prev = cand
		phase += 1
		left -= 1
	return out


## Note events [[time_s, hold_s], ...] for one recipe (see tools/osu_format.py build_events).
static func build_events(objects: Array, bpm: float, spec: Array) -> Array:
	var beat := 60.0 / maxf(bpm, 1.0)
	var hold_beats: float = spec[4]
	var tech: bool = int(spec[6]) > 0   # tech + insane keep slider repeats/ends
	var raw: Array = []
	for o in objects:
		var t: float = float(o[0]) / 1000.0
		var typ: int = int(o[3])
		var dur := maxf(0.0, float(o[4]) / 1000.0 - t)
		var slides: int = int(o[5])
		if typ & 8:
			raw.append([t, minf(dur, 3.0) if hold_beats > 0.0 else 0.0])
			continue
		if typ & 2 and hold_beats > 0.0 and dur >= maxf(beat * hold_beats, float(spec[7])) and not (tech and slides > 1):
			raw.append([t, minf(dur, 4.0)])
			continue
		raw.append([t, 0.0])
		if tech and typ & 2 and dur > 0.0:
			var span := dur / maxi(slides, 1)
			for k in range(1, slides + 1):
				raw.append([t + span * k, 0.0])
	raw.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var out: Array = []
	var busy_until := 0.0
	var min_gap := maxf(beat * float(spec[1]), float(spec[2]))
	var nps: int = spec[3]
	for e in raw:
		var t: float = e[0]
		var h: float = e[1]
		if t < 0.6 or t < busy_until:
			continue
		if not out.is_empty() and t - float(out[-1][0]) < min_gap:
			continue
		var recent := 0
		for k in range(out.size() - 1, maxi(-1, out.size() - 1 - nps), -1):
			if t - float(out[k][0]) < 1.0:
				recent += 1
		if recent >= nps:
			continue
		out.append([t, snappedf(h, 0.001)])
		busy_until = t + h + (min_gap if h > 0.0 else 0.0)
	# A note before a long pause (1.5+ beats and 2.5x this recipe's spacing) becomes a hold.
	if not tech:
		for i in range(out.size() - 1):
			if float(out[i][1]) > 0.0:
				continue
			var gap := float(out[i + 1][0]) - float(out[i][0])
			if gap >= maxf(beat * 1.5, min_gap * 2.5):
				out[i][1] = snappedf(minf(gap - beat * 0.75, 2.5), 0.001)
	return out


## Technical placement: half-cell positions, micro spirals, reversals, snakes, cross jumps.
static func assign_positions_tech(times: Array, rows: Array, energy: Array, bpm: float, seed_v: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v * 31 + 5
	var beat := 60.0 / maxf(bpm, 1.0)
	var out: Array = []
	var p := Vector2(1, 1)
	var pattern := "snake"
	var left := 0
	var k := 0
	var c := Vector2(1, 1)
	var ang := 0.0
	var dir := 1
	for i in times.size():
		var gap: float = (times[i] - times[i - 1]) if i > 0 else 10.0
		if left <= 0 or gap > beat * 1.9:
			var choices: Array = TECH_PATTERNS if float(energy[i]) > 0.35 else ["snake", "half_zigzag", "micro_spiral"]
			pattern = choices[rng.randi() % choices.size()]
			left = [4, 6, 8][rng.randi() % 3]
			k = 0
			c = Vector2(clampf(p.x + [-0.5, 0.0, 0.5][rng.randi() % 3], 0.5, 1.5), clampf(p.y + [-0.5, 0.0, 0.5][rng.randi() % 3], 0.5, 1.5))
			ang = rng.randf() * TAU
			dir = -1 if rng.randf() < 0.5 else 1
		var n := p
		match pattern:
			"micro_spiral":
				ang += dir * TAU / 6.0
				var r := 0.5 + 0.15 * (k % 2)
				n = c + Vector2(cos(ang), sin(ang)) * r
			"half_zigzag":
				n.x = p.x + 0.5 * dir
				if n.x < 0.0 or n.x > 2.0:
					dir = -dir
					n.x = p.x + 0.5 * dir
				n.y = float(rows[i] if k % 2 == 0 else 1) + (0.5 * (1.0 if p.y < 1.0 else -1.0) if k % 2 else 0.0)
			"cross_jumps":
				var corners := [Vector2(0, 0), Vector2(2, 2), Vector2(2, 0), Vector2(0, 2)]
				n = corners[k % 4] if gap >= 0.24 else Vector2(p.x + (0.5 if p.x < 1.0 else -0.5), p.y)
			"reversal":
				var step := 0.5 if gap < 0.2 else 1.0
				var sgn := 1.0 if (k / 2) % 2 == 0 else -1.0
				n = Vector2(p.x + step * sgn * dir, p.y + (0.5 if k % 3 == 0 else 0.0) * sgn)
			_:
				n = Vector2(p.x + (0.5 if rng.randf() < 0.5 else -0.5), p.y + clampf(float(rows[i]) - p.y, -0.5, 0.5))
		n = (n.clamp(Vector2.ZERO, Vector2(2, 2)) * 2.0).round() / 2.0
		var d := n.distance_to(p)
		var limit := 0.75 if gap < 0.18 else (1.6 if gap < 0.3 else 3.0)
		if d > limit and d > 0.0:
			n = ((p + (n - p) * limit / d) * 2.0).round() / 2.0
			if n.distance_to(p) > limit:   # rounding can overshoot: take one half-cell step
				n = p + Vector2(signf(n.x - p.x), signf(n.y - p.y)) * 0.5
		if n == p and gap >= 0.15:
			n = Vector2(clampf(p.x + (0.5 if p.x < 1.5 else -0.5), 0.0, 2.0), p.y)
		out.append(n)
		p = n
		k += 1
		left -= 1
	return out


## Same formula as tools/generate_maps.py star_rating(). notes: [{time_ms,x,y}]
static func star_rating(notes: Array) -> float:
	if notes.size() < 2:
		return 1.0
	var ts: Array = []
	for n in notes:
		ts.append(float(n["time_ms"]) / 1000.0)
	var dur := maxf(ts[-1] - ts[0], 1.0)
	var nps := ts.size() / dur
	var peak := 0.0
	var j := 0
	for i in ts.size():
		while ts[i] - ts[j] > 5.0:
			j += 1
		peak = maxf(peak, (i - j + 1) / 5.0)
	var speeds := 0.0
	var cnt := 0
	for i in range(1, notes.size()):
		var gap: float = (float(notes[i]["time_ms"]) - float(notes[i - 1]["time_ms"])) / 1000.0
		if gap > 0.0 and gap < 1.0:
			var d := Vector2(notes[i]["x"] - notes[i - 1]["x"], notes[i]["y"] - notes[i - 1]["y"]).length()
			speeds += d / maxf(gap, 0.06)
			cnt += 1
	var speed := speeds / cnt if cnt > 0 else 0.0
	var hold_s := 0.0
	var off_grid := 0
	for n in notes:
		hold_s += float(n.get("hold_ms", 0)) / 1000.0
		if fmod(float(n["x"]), 1.0) != 0.0 or fmod(float(n["y"]), 1.0) != 0.0:
			off_grid += 1
	var raw := 0.55 * nps + 0.2 * peak + 0.25 * speed + 0.6 * hold_s / dur + 1.2 * float(off_grid) / notes.size()
	return snappedf(clampf(1.0 + 9.0 * (1.0 - exp(-raw / 8.0)), 1.0, 10.0), 0.1)


static func thin_times(times: Array, min_gap: float, max_nps: int, start: float = 0.6) -> Array:
	var out: Array = []
	for t in times:
		if t < start:
			continue
		if not out.is_empty() and t - out[-1] < min_gap:
			continue
		var recent := 0
		for k in range(out.size() - 1, -1, -1):
			if t - out[k] >= 1.0:
				break
			recent += 1
		if recent >= max_nps:
			continue
		out.append(t)
	return out


## Builds Prism map dictionaries (one per entry in DIFFS) from a parsed .osu.
static func maps_from_osu(osu: Dictionary, duration_s: float, source: String, set_key: String) -> Array:
	var bpm_off: Array = OsuParser.main_bpm(osu)
	var bpm: float = bpm_off[0]
	var ys := {}
	var last_t := 0.0
	for o in osu["objects"]:
		var t: float = float(o[0]) / 1000.0
		ys[snappedf(t, 0.001)] = 2 - clampi(int(float(o[2]) / 128.0), 0, 2)
		last_t = maxf(last_t, float(o[4]) / 1000.0)
	if duration_s <= 0.0:
		duration_s = last_t + 2.0
	var out: Array = []
	for d_i in DIFFS.size():
		var spec: Array = DIFFS[d_i]
		var events := build_events(osu["objects"], bpm, spec)
		if events.size() < 20:
			continue
		var times: Array = []
		for e in events:
			times.append(e[0])
		var rows: Array = []
		var energy: Array = []
		var j0 := 0
		var j1 := 0
		for i in times.size():
			rows.append(int(ys.get(snappedf(times[i], 0.001), 1)))
			while times[j0] < times[i] - 1.0:
				j0 += 1
			while j1 < times.size() and times[j1] <= times[i] + 1.0:
				j1 += 1
			energy.append(clampf((j1 - j0) / 2.0 / float(spec[3]), 0.0, 1.0))
		var seed_v := set_key.hash() + d_i
		var pos: Array
		match int(spec[6]):
			1:
				pos = assign_positions_tech(times, rows, energy, bpm, seed_v)
			2:   # insane: every phrase high-energy -> jumps, zigzags, corners
				var hot: Array = []
				for e in energy:
					hot.append(maxf(float(e), 0.9))
				pos = assign_positions(times, rows, hot, bpm, seed_v)
			_:
				pos = assign_positions(times, rows, energy, bpm, seed_v)
		var notes: Array = []
		for i in times.size():
			var pv: Vector2 = Vector2(pos[i])
			var n := {"time_ms": roundi(times[i] * 1000.0), "x": pv.x, "y": pv.y}
			if float(events[i][1]) > 0.0:
				n["hold_ms"] = roundi(float(events[i][1]) * 1000.0)
			notes.append(n)
		var preview := int(osu["preview_ms"])
		out.append({
			"title": osu["title"], "artist": osu["artist"], "version": spec[0],
			"creator": osu["creator"], "set_key": set_key, "bpm": bpm, "offset_ms": 0,
			"approach_time_ms": spec[5], "difficulty": star_rating(notes),
			"duration_ms": roundi(duration_s * 1000.0),
			"preview_ms": preview if preview > 0 else roundi(duration_s * 350.0),
			"note_count": notes.size(), "source": source, "notes": notes,
		})
	return out


static func slugify(text: String) -> String:
	var out := ""
	for ch in text.to_lower():
		var c := ch.unicode_at(0)
		if (c >= 97 and c <= 122) or (c >= 48 and c <= 57):
			out += ch
		elif not out.ends_with("_"):
			out += "_"
	out = out.strip_edges().trim_prefix("_").trim_suffix("_")
	return out.substr(0, 60) if out != "" else "song"
