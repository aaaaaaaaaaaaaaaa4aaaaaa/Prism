## Rhythia-style 3x3 pattern engine + star rating + osu!-to-Prism conversion.
## GDScript port of tools/generate_maps.py so phones can convert downloads.
extends RefCounted

const OsuParser = preload("res://scripts/osu_parser.gd")

const RING := [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(2, 1),
	Vector2i(2, 2), Vector2i(1, 2), Vector2i(0, 2), Vector2i(0, 1)]

## Difficulties made from one osu! map: [name, min gap in beats, min gap s, max nps, approach ms]
const DIFFS := [["Normal", 0.5, 0.22, 4, 800], ["Hard", 0.25, 0.11, 8, 700]]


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
	var raw := 0.55 * nps + 0.2 * peak + 0.25 * speed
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
	var beat := 60.0 / maxf(bpm, 1.0)
	var raw: Array = []
	var ys := {}
	for o in osu["objects"]:
		var t: float = float(o[0]) / 1000.0
		raw.append(t)
		ys[snappedf(t, 0.001)] = 2 - clampi(int(float(o[2]) / 128.0), 0, 2)
	raw.sort()
	if duration_s <= 0.0 and not raw.is_empty():
		duration_s = raw[-1] + 2.0
	var out: Array = []
	for d_i in DIFFS.size():
		var spec: Array = DIFFS[d_i]
		var times := thin_times(raw, maxf(beat * float(spec[1]), float(spec[2])), int(spec[3]))
		if times.size() < 20:
			continue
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
		var pos := assign_positions(times, rows, energy, bpm, set_key.hash() + d_i)
		var notes: Array = []
		for i in times.size():
			notes.append({"time_ms": roundi(times[i] * 1000.0), "x": pos[i].x, "y": pos[i].y})
		var preview := int(osu["preview_ms"])
		out.append({
			"title": osu["title"], "artist": osu["artist"], "version": spec[0],
			"creator": osu["creator"], "set_key": set_key, "bpm": bpm, "offset_ms": 0,
			"approach_time_ms": spec[4], "difficulty": star_rating(notes),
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
