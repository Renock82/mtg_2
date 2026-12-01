# Sound effects, synthesized when the app starts (no sound files needed):
# whoosh, tear, deal, flip, chime (uncommon), drumroll (any length), crash (rare reveal).
extends Node

const RATE := 22050
var enabled = true
var volume = 0.8
var _sounds = {}
var _players = []
var _rng = RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 7
	for i in 6:
		var p = AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)
	_sounds["whoosh"] = _make(_whoosh(0.55))
	_sounds["tear"] = _make(_tear(0.5))
	_sounds["deal"] = _make(_tick(0.035))
	_sounds["flip"] = _make(_flip(0.12))
	_sounds["chime"] = _make(_chime(1.1))
	_sounds["crash"] = _make(_crash(2.6))
	_sounds["zap"] = _make(_zap(0.18))
	_sounds["thunder"] = _make(_thunder(2.8))


func play(name: String, vol: float = 1.0) -> AudioStreamPlayer:
	if not enabled or not _sounds.has(name):
		return null
	return _play_stream(_sounds[name], vol)


func drumroll(seconds: float) -> AudioStreamPlayer:
	if not enabled:
		return null
	var key = "roll%.2f" % seconds
	if not _sounds.has(key):
		_sounds[key] = _make(_roll(seconds))
	return _play_stream(_sounds[key], 1.0)


# Electric charge-up: a buzzing hum that rises in pitch and loudness, full of crackles.
func charge(seconds: float) -> AudioStreamPlayer:
	if not enabled:
		return null
	var key = "charge%.2f" % seconds
	if not _sounds.has(key):
		_sounds[key] = _make(_charge(seconds))
	return _play_stream(_sounds[key], 1.0)


func stop_all() -> void:
	for p in _players:
		p.stop()


func _play_stream(s: AudioStreamWAV, vol: float) -> AudioStreamPlayer:
	var best = _players[0]
	for p in _players:
		if not p.playing:
			best = p
			break
	best.stream = s
	best.volume_db = linear_to_db(max(0.001, vol * volume))
	best.play()
	return best


func _make(samples: PackedFloat32Array) -> AudioStreamWAV:
	var bytes = PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		var v = int(clampf(samples[i], -1.0, 1.0) * 32000.0)
		bytes.encode_s16(i * 2, v)
	var w = AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	return w


func _noise() -> float:
	return _rng.randf_range(-1.0, 1.0)


func _whoosh(d: float) -> PackedFloat32Array:
	var n = int(d * RATE)
	var out = PackedFloat32Array()
	out.resize(n)
	var lp = 0.0
	for i in n:
		var t = float(i) / n
		var cut = 0.02 + 0.25 * sin(PI * t)
		lp += cut * (_noise() - lp)
		out[i] = lp * sin(PI * t) * 0.9
	return out


func _tear(d: float) -> PackedFloat32Array:
	var n = int(d * RATE)
	var out = PackedFloat32Array()
	out.resize(n)
	var gate = 0.0
	var hp = 0.0
	var prev = 0.0
	for i in n:
		var t = float(i) / n
		if i % 90 == 0:
			gate = _rng.randf_range(0.2, 1.0) if _rng.randf() < 0.75 else 0.05
		var x = _noise()
		hp = 0.8 * (hp + x - prev)
		prev = x
		out[i] = hp * gate * (1.0 - t) * 0.8
	return out


func _tick(d: float) -> PackedFloat32Array:
	var n = int(d * RATE)
	var out = PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t = float(i) / RATE
		out[i] = (_noise() * 0.5 + sin(TAU * 1800 * t) * 0.3) * exp(-t * 140.0) * 0.5
	return out


func _flip(d: float) -> PackedFloat32Array:
	var n = int(d * RATE)
	var out = PackedFloat32Array()
	out.resize(n)
	var lp = 0.0
	for i in n:
		var t = float(i) / n
		lp += 0.35 * (_noise() - lp)
		out[i] = lp * sin(PI * t) * 0.7
	return out


func _chime(d: float) -> PackedFloat32Array:
	var n = int(d * RATE)
	var out = PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t = float(i) / RATE
		var a = sin(TAU * 880.0 * t) * exp(-t * 3.0) + 0.6 * sin(TAU * 1318.5 * t) * exp(-t * 4.0)
		if t > 0.09:
			a += 0.7 * sin(TAU * 1760.0 * (t - 0.09)) * exp(-(t - 0.09) * 3.5)
		out[i] = a * 0.22
	return out


# Snare roll that speeds up and swells, over a low rumble.
func _roll(d: float) -> PackedFloat32Array:
	var n = int(d * RATE)
	var out = PackedFloat32Array()
	out.resize(n)
	var next_hit = 0.0
	var hit_t = -1.0
	var brown = 0.0
	for i in n:
		var t = float(i) / RATE
		var p = t / d
		if t >= next_hit:
			hit_t = t
			next_hit = t + lerpf(0.11, 0.032, pow(p, 0.7))
		var since = t - hit_t
		var amp = lerpf(0.25, 0.95, p)
		var snare = (_noise() * 0.8 + sin(TAU * 190.0 * since) * 0.4) * exp(-since * 55.0) * amp
		brown = clampf(brown + _noise() * 0.02, -1.0, 1.0) * 0.995
		out[i] = snare * 0.55 + brown * 0.5 * p
	return out


# Cymbal crash with a low boom.
func _crash(d: float) -> PackedFloat32Array:
	var n = int(d * RATE)
	var out = PackedFloat32Array()
	out.resize(n)
	var hp = 0.0
	var prev = 0.0
	for i in n:
		var t = float(i) / RATE
		var x = _noise()
		hp = 0.92 * (hp + x - prev)
		prev = x
		var cym = hp * exp(-t * 1.6) * 0.55
		var boom = sin(TAU * (60.0 - 20.0 * t) * t) * exp(-t * 3.5) * 0.7
		out[i] = cym + boom
	return out


func _charge(d: float) -> PackedFloat32Array:
	var n = int(d * RATE)
	var out = PackedFloat32Array()
	out.resize(n)
	var phase = 0.0
	var crack = 0.0
	var lp = 0.0
	for i in n:
		var t = float(i) / RATE
		var p = t / d
		var f = lerpf(55.0, 220.0, p * p)
		phase = fmod(phase + f / RATE, 1.0)
		var saw = phase * 2.0 - 1.0
		lp += 0.15 * (saw - lp)
		if _rng.randf() < lerpf(0.0006, 0.006, p):
			crack = 1.0
		crack *= 0.993
		var hiss = _noise() * crack
		out[i] = (lp * 0.35 * (0.3 + 0.7 * p) + hiss * 0.5 * (0.3 + 0.7 * p)) * min(1.0, t * 4.0)
	return out


func _zap(d: float) -> PackedFloat32Array:
	var n = int(d * RATE)
	var out = PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t = float(i) / RATE
		var gate = 1.0 if _rng.randf() < 0.6 else 0.2
		out[i] = (_noise() * gate * 0.8 + sin(TAU * 2400.0 * t) * 0.2) * exp(-t * 22.0)
	return out


func _thunder(d: float) -> PackedFloat32Array:
	var n = int(d * RATE)
	var out = PackedFloat32Array()
	out.resize(n)
	var lp = 0.0
	var brown = 0.0
	for i in n:
		var t = float(i) / RATE
		var x = _noise()
		lp += 0.5 * (x - lp)
		brown = clampf(brown + x * 0.04, -1.0, 1.0) * 0.997
		var crack = x * exp(-t * 18.0) * 0.9
		var roll = brown * exp(-t * 1.1) * (0.6 + 0.4 * sin(t * 9.0))
		var boom = sin(TAU * (48.0 - 12.0 * t) * t) * exp(-t * 2.5) * 0.6
		out[i] = crack + roll * 0.9 + boom
	return out
