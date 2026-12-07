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
