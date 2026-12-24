class_name Sfx
extends RefCounted
## Процедурные звуковые эффекты «Заставы-85»: синтезируются в памяти (без внешних файлов).
## Звуки: click (щелчок), alert (радиосигнал тревоги), good/bad (итоги события), start (начало суток), stamp (штамп разбора).

const RATE := 22050
const PREFS_PATH := "user://settings.cfg"
static var enabled: bool = true
static var _streams: Dictionary = {}
static var _players: Array = []
static var _next: int = 0
static var _built: bool = false


static func load_prefs() -> void:
	var cf := ConfigFile.new()
	if cf.load(PREFS_PATH) == OK:
		enabled = bool(cf.get_value("audio", "sound", true))


static func save_prefs() -> void:
	var cf := ConfigFile.new()
	cf.set_value("audio", "sound", enabled)
	cf.save(PREFS_PATH)


static func setup(host: Node) -> void:
	_streams.clear()
	_players.clear()
	_next = 0
	for i in range(5):
		var p := AudioStreamPlayer.new()
		host.add_child(p)
		_players.append(p)
	_build_streams()
	_built = true


static func _to_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in range(samples.size()):
		var v: int = int(round(clampf(samples[i], -1.0, 1.0) * 31000.0))
		bytes.encode_s16(i * 2, v)
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	return w


static func _tone(buf: PackedFloat32Array, start_sec: float, dur_sec: float, f0: float, f1: float, amp: float, wave: String = "sine") -> void:
	var s0: int = int(start_sec * float(RATE))
	var n: int = int(dur_sec * float(RATE))
	if n <= 0:
		return
	var phase: float = 0.0
	for i in range(n):
		var idx: int = s0 + i
		if idx >= buf.size():
			break
		var t: float = float(i) / float(n)
		var f: float = lerpf(f0, f1, t)
		phase += TAU * f / float(RATE)
		var v: float = 0.0
		if wave == "square":
			v = (1.0 if sin(phase) >= 0.0 else -1.0) * 0.65
		elif wave == "saw":
			v = (2.0 * fposmod(phase / TAU, 1.0) - 1.0) * 0.75
		else:
			v = sin(phase)
		var env: float = minf(1.0, float(i) / (0.008 * float(RATE)))
		env *= minf(1.0, float(n - i) / (0.025 * float(RATE)))
		buf[idx] += v * amp * env


static func _noise(buf: PackedFloat32Array, start_sec: float, dur_sec: float, amp: float, rng: RandomNumberGenerator, decay: bool = true) -> void:
	var s0: int = int(start_sec * float(RATE))
	var n: int = int(dur_sec * float(RATE))
	for i in range(n):
		var idx: int = s0 + i
		if idx >= buf.size():
			break
		var k: float = 1.0 - float(i) / float(n) if decay else 1.0
		buf[idx] += rng.randf_range(-1.0, 1.0) * amp * k


static func _build_streams() -> void:
	if not _streams.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 1985

	# click — короткий щелчок
	var a := PackedFloat32Array()
	a.resize(int(0.035 * float(RATE)))
	_tone(a, 0.0, 0.03, 1500.0, 900.0, 0.28, "sine")
	_streams["click"] = _to_wav(a)

	# alert — радиопомеха и три сигнала (донесение о тревоге)
	var b := PackedFloat32Array()
	b.resize(int(0.90 * float(RATE)))
	_noise(b, 0.0, 0.09, 0.22, rng)
	_tone(b, 0.10, 0.12, 880.0, 880.0, 0.30, "square")
	_tone(b, 0.26, 0.12, 1046.0, 1046.0, 0.28, "square")
	_noise(b, 0.42, 0.13, 0.15, rng)
	_tone(b, 0.60, 0.14, 880.0, 880.0, 0.27, "square")
	_streams["alert"] = _to_wav(b)

	# good — восходящие тона (успех)
	var c := PackedFloat32Array()
	c.resize(int(0.36 * float(RATE)))
	_tone(c, 0.0, 0.12, 659.0, 659.0, 0.28, "sine")
	_tone(c, 0.10, 0.22, 988.0, 988.0, 0.26, "sine")
	_streams["good"] = _to_wav(c)

	# bad — низкий нисходящий сигнал (неудача)
	var d := PackedFloat32Array()
	d.resize(int(0.38 * float(RATE)))
	_tone(d, 0.0, 0.36, 240.0, 150.0, 0.30, "saw")
	_streams["bad"] = _to_wav(d)

	# start — короткий сигнал начала суток
	var e := PackedFloat32Array()
	e.resize(int(0.58 * float(RATE)))
	_tone(e, 0.0, 0.13, 523.0, 523.0, 0.25, "sine")
	_tone(e, 0.14, 0.13, 659.0, 659.0, 0.25, "sine")
	_tone(e, 0.28, 0.24, 784.0, 784.0, 0.27, "sine")
	_streams["start"] = _to_wav(e)

	# stamp — глухой удар штампа (разбор суток)
	var f := PackedFloat32Array()
	f.resize(int(0.30 * float(RATE)))
	_noise(f, 0.0, 0.05, 0.35, rng)
	_tone(f, 0.0, 0.24, 95.0, 58.0, 0.5, "sine")
	_streams["stamp"] = _to_wav(f)


static func play(name: String, volume_db: float = 0.0) -> void:
	if not enabled or not _built or _players.is_empty():
		return
	if not _streams.has(name):
		return
	var p: AudioStreamPlayer = _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = _streams[name]
	p.volume_db = volume_db
	p.play()
