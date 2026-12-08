## Procedurally synthesised UI / gameplay sounds (no audio assets needed).
extends RefCounted

const RATE := 44100


static func _to_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		var v := int(clampf(samples[i], -1.0, 1.0) * 32767.0)
		bytes.encode_s16(i * 2, v)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = bytes
	return wav


## Hit sound by style index (see Settings.HIT_SOUNDS):
## 0 Prism, 1 Click, 2 Pop, 3 Kick, 4 Rim, 5 Tick, 6 Clap, 7 Soft, 8 Off.
static func hit_sound_style(style: int) -> AudioStreamWAV:
	match style:
		1:
			return click_sound()
		2:
			return pop_sound()
		3:
			return kick_sound()
		4:
			return rim_sound()
		5:
			return hit_sound()
		6:
			return clap_sound()
		7:
			return soft_sound()
		8:
			return null
	return prism_hit()


static func _noise(seed_v: int) -> int:
	return (seed_v * 1103515245 + 12345) & 0x7fffffff


## Default hit: a layered, punchy click. A 1 ms high-passed transient gives the
## "tick", a fast pitch-dropping body gives it weight, a tiny sub thump makes it
## feel physical, and a short airy shimmer keeps it bright. 50 ms, so even
## 16th-note streams stay crisp.
static func prism_hit() -> AudioStreamWAV:
	var n := int(RATE * 0.05)
	var s := PackedFloat32Array()
	s.resize(n)
	var seed_v := 777
	var lp := 0.0
	var lp2 := 0.0
	var ph_body := 0.0
	var ph_sub := 0.0
	for i in n:
		var t := float(i) / RATE
		seed_v = _noise(seed_v)
		var noise := (float(seed_v) / 1073741823.5) - 1.0
		lp = lp * 0.5 + noise * 0.5
		lp2 = lp2 * 0.85 + noise * 0.15
		var transient := (noise - lp) * exp(-t * 2200.0) * 1.1
		ph_body += TAU * (1250.0 + 1600.0 * exp(-t * 180.0)) / RATE
		var body := sin(ph_body) * exp(-t * 120.0) * 0.55
		ph_sub += TAU * (95.0 + 140.0 * exp(-t * 90.0)) / RATE
		var sub := sin(ph_sub) * exp(-t * 70.0) * 0.45
		var shimmer := (noise - lp2) * exp(-t * 160.0) * 0.18
		var attack := minf(1.0, t * RATE / 24.0)   # 0.5 ms fade-in: no DC pop
		s[i] = tanh((transient + body + sub + shimmer) * 1.3) * attack * 0.85
	return _to_wav(s)


## Bubbly pop: a fast upward sweep.
static func pop_sound() -> AudioStreamWAV:
	var n := int(RATE * 0.05)
	var s := PackedFloat32Array()
	s.resize(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / RATE
		ph += TAU * (500.0 + 1500.0 * (1.0 - exp(-t * 90.0))) / RATE
		s[i] = sin(ph) * exp(-t * 85.0) * minf(1.0, t * RATE / 30.0) * 0.6
	return _to_wav(s)


## Short punchy kick with a click on top.
static func kick_sound() -> AudioStreamWAV:
	var n := int(RATE * 0.09)
	var s := PackedFloat32Array()
	s.resize(n)
	var ph := 0.0
	var seed_v := 31337
	for i in n:
		var t := float(i) / RATE
		seed_v = _noise(seed_v)
		var noise := (float(seed_v) / 1073741823.5) - 1.0
		ph += TAU * (55.0 + 220.0 * exp(-t * 60.0)) / RATE
		var v := sin(ph) * exp(-t * 32.0) + noise * exp(-t * 1500.0) * 0.5
		s[i] = tanh(v * 1.6) * minf(1.0, t * RATE / 20.0) * 0.75
	return _to_wav(s)


## Rimshot: bright woody knock.
static func rim_sound() -> AudioStreamWAV:
	var n := int(RATE * 0.05)
	var s := PackedFloat32Array()
	s.resize(n)
	var seed_v := 2468
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		seed_v = _noise(seed_v)
		var noise := (float(seed_v) / 1073741823.5) - 1.0
		lp = lp * 0.6 + noise * 0.4
		var v := sin(TAU * 1720.0 * t) * exp(-t * 150.0) * 0.5 + sin(TAU * 540.0 * t) * exp(-t * 110.0) * 0.35
		v += (noise - lp) * exp(-t * 600.0) * 0.5
		s[i] = clampf(v, -1.0, 1.0) * minf(1.0, t * RATE / 20.0) * 0.75
	return _to_wav(s)


## Bright two-note chime for a completed hold.
static func hold_done_sound() -> AudioStreamWAV:
	var n := int(RATE * 0.16)
	var s := PackedFloat32Array()
	s.resize(n)
	for i in n:
		var t := float(i) / RATE
		var a := sin(TAU * 1318.5 * t) * exp(-t * 30.0)
		var b := sin(TAU * 1975.5 * maxf(t - 0.035, 0.0)) * exp(-maxf(t - 0.035, 0.0) * 28.0) * (1.0 if t > 0.035 else 0.0)
		s[i] = (a * 0.35 + b * 0.3) * minf(1.0, t * RATE / 40.0)
	return _to_wav(s)


## Crisp mechanical click: a ~1 ms bright transient, a short resonant "tock" and
## a tiny noise snap. Very short so rapid streams stay clean.
static func click_sound() -> AudioStreamWAV:
	var n := int(RATE * 0.045)
	var s := PackedFloat32Array()
	s.resize(n)
	var seed_v := 424242
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		seed_v = (seed_v * 1103515245 + 12345) & 0x7fffffff
		var noise := (float(seed_v) / 1073741823.5) - 1.0
		lp = lp * 0.55 + noise * 0.45
		var snap := (noise - lp) * exp(-t * 900.0) * 0.9          # high-passed noise burst
		var tock := sin(TAU * 3200.0 * t) * exp(-t * 260.0) * 0.55  # bright body
		var knock := sin(TAU * 1150.0 * t) * exp(-t * 140.0) * 0.35 # low "tock"
		var v := snap + tock + knock
		s[i] = clampf(v, -1.0, 1.0) * 0.8
	return _to_wav(s)


## Very short, quiet UI tap for menu buttons.
static func ui_tap() -> AudioStreamWAV:
	var n := int(RATE * 0.025)
	var s := PackedFloat32Array()
	s.resize(n)
	for i in n:
		var t := float(i) / RATE
		s[i] = (sin(TAU * 2600.0 * t) * 0.5 + sin(TAU * 5200.0 * t) * 0.2) * exp(-t * 320.0) * 0.45
	return _to_wav(s)


static func clap_sound() -> AudioStreamWAV:
	var n := int(RATE * 0.12)
	var s := PackedFloat32Array()
	s.resize(n)
	var seed_v := 987654
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		seed_v = (seed_v * 1103515245 + 12345) & 0x7fffffff
		var noise := (float(seed_v) / 1073741823.5) - 1.0
		lp = lp * 0.7 + noise * 0.3
		var hp := noise - lp
		var env := exp(-t * 35.0) + 0.6 * exp(-pow((t - 0.01) * 400.0, 2.0)) + 0.5 * exp(-pow((t - 0.022) * 400.0, 2.0))
		s[i] = hp * env * 0.5
	return _to_wav(s)


static func soft_sound() -> AudioStreamWAV:
	var n := int(RATE * 0.09)
	var s := PackedFloat32Array()
	s.resize(n)
	for i in n:
		var t := float(i) / RATE
		s[i] = (sin(TAU * 880.0 * t) * 0.6 + sin(TAU * 1320.0 * t) * 0.25) * exp(-t * 45.0) * 0.45
	return _to_wav(s)


## Short bright "tick" used for note hits.
static func hit_sound() -> AudioStreamWAV:
	var n := int(RATE * 0.07)
	var s := PackedFloat32Array()
	s.resize(n)
	var seed_v := 1234567
	for i in n:
		var t := float(i) / RATE
		seed_v = (seed_v * 1103515245 + 12345) & 0x7fffffff
		var noise := (float(seed_v) / 1073741823.5) - 1.0
		var env := exp(-t * 70.0)
		var tone := sin(TAU * 2400.0 * t) * 0.5 + sin(TAU * 1600.0 * t) * 0.3
		s[i] = (tone + noise * 0.35) * env * 0.55
	return _to_wav(s)


## Low glitchy thud for misses.
static func miss_sound() -> AudioStreamWAV:
	var n := int(RATE * 0.12)
	var s := PackedFloat32Array()
	s.resize(n)
	for i in n:
		var t := float(i) / RATE
		var f := 180.0 - 120.0 * t / 0.12
		var sq := 1.0 if sin(TAU * f * t) > 0.0 else -1.0
		s[i] = sq * exp(-t * 28.0) * 0.25
	return _to_wav(s)


## Metronome track for the calibrator: `count` clicks every `interval` sec after `lead` sec.
static func metronome(count: int, interval: float, lead: float) -> AudioStreamWAV:
	var total := lead + interval * count + 0.5
	var n := int(RATE * total)
	var s := PackedFloat32Array()
	s.resize(n)
	for k in count:
		var start := int((lead + k * interval) * RATE)
		var freq := 1760.0 if k % 4 == 0 else 1320.0
		for i in int(RATE * 0.05):
			if start + i >= n:
				break
			var t := float(i) / RATE
			s[start + i] = sin(TAU * freq * t) * exp(-t * 90.0) * 0.8
	return _to_wav(s)
