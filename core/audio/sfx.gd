class_name Sfx
extends Node
## Sound effects. Every sound is a recipe in data/sfx.json, synthesized once
## (`generate`, pure) unless a real file audio/sfx/<id>.ogg|wav replaces it. World sounds are positional and
## heard by a listener on the player (turned like the camera, so left is left on screen); a small pool of
## players caps the voices. Loops (engine, sirens, rotor, a ringing payphone) hang off their owner node.
## Buses: Music (the radio, ducked under stings and conversations), SFX, UI.
## Anything can play a sound without a reference: `Sfx.at(node, id, pos)`, `Sfx.ui(node, id)`; with no Sfx
## node in the tree (tests, tools) they do nothing.

## A sound the listener can hear started (one-shots near enough, UI sounds): for captions (Captions).
signal heard(id: String)

const PATH := "res://data/sfx.json"
const FOLDER := "res://audio/sfx"
const RATE := 22050
const BUSES := ["Music", "SFX", "UI"]
const LOOP_PAD := 16 ## extra samples after a loop's end (see generate)
const HEAR := 90.0 ## metres: one-shots farther than this from the listener are not played
const VOICES := {"mobile": 12, "pc": 24}
const DUCK_DB := -14.0
const STRIDE := {"walk": 1.6, "run": 2.4} ## metres between footsteps

static var music_db := 0.0 ## the Music bus level from the settings; ducking dips below it

var defs: Dictionary = {}
var listener: AudioListener3D
var camera: Camera3D ## the listener turns like it
var body: Node3D ## the listener sits on it (the player)
var _pool: Array[AudioStreamPlayer3D] = []
var _ui: Array[AudioStreamPlayer] = []
var _next := 0
var _cache := {}
var _car: Car
var _engine: AudioStreamPlayer3D
var _skid: AudioStreamPlayer3D
var _horn: AudioStreamPlayer3D
var horn_on := false ## the scene holds it while the horn button is down
var _walker: Pedestrian
var _walked := 0.0
var _last_step_pos := Vector3.ZERO
var _duck := 0.0
var _rng := RandomNumberGenerator.new()
var _warm := Warmup.new() ## synthesizes the recipes off the main thread, so a first play does not stutter
## Ambience (Ambience.gd): `area` is CityPackage.density_near (or empty: no ambience), `night` comes from the
## scene's clock. The loops follow the listener, not a place.
var area: Callable
var night := 0.0
var _amb := {} ## loop id -> AudioStreamPlayer
var _amb_level := {} ## loop id -> current 0..1
var _amb_target := {}
var _amb_wait := 0.0


func _ready() -> void:
	add_to_group("sfx")
	ensure_buses()
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	defs = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	var jobs := {}
	for id in defs:
		if _file(id) == "":
			jobs[id] = Sfx.generate.bind(defs[id])
	_warm.start(jobs)
	var voices: int = VOICES["mobile" if OS.has_feature("mobile") else "pc"]
	for i in voices:
		var p := AudioStreamPlayer3D.new()
		p.bus = "SFX"
		p.unit_size = 12.0
		p.max_distance = HEAR
		p.panning_strength = 0.6
		add_child(p)
		_pool.append(p)
	for i in 3:
		var u := AudioStreamPlayer.new()
		u.bus = "UI"
		u.process_mode = Node.PROCESS_MODE_ALWAYS # menu clicks while the game is paused
		add_child(u)
		_ui.append(u)
	listener = AudioListener3D.new()
	add_child(listener)
	listener.make_current()
	for id in Ambience.LOOPS:
		var a := AudioStreamPlayer.new()
		a.bus = "SFX"
		a.volume_db = -80.0
		add_child(a)
		_amb[id] = a
		_amb_level[id] = 0.0
		_amb_target[id] = 0.0


## The Music, SFX and UI buses, added once (they all send to Master).
static func ensure_buses() -> void:
	for n in BUSES:
		if AudioServer.get_bus_index(n) < 0:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, n)
			AudioServer.set_bus_send(i, "Master")


## Bus level for a 0..1 volume setting (pure): 0 is silent, 1 is full.
static func volume_db(linear: float) -> float:
	return -80.0 if linear <= 0.001 else linear_to_db(clampf(linear, 0.0, 1.0))


## Applies the volume settings to the buses.
static func apply_settings(s: GameSettings) -> void:
	ensure_buses()
	music_db = volume_db(float(s.get_value("music_volume")))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Music"), music_db)
	var fx := volume_db(float(s.get_value("sfx_volume")))
	for n in ["SFX", "UI"]:
		AudioServer.set_bus_volume_db(AudioServer.get_bus_index(n), fx)


## The Sfx node in `n`'s tree, or null.
static func find(n: Node) -> Sfx:
	if n == null or not n.is_inside_tree():
		return null
	return n.get_tree().get_first_node_in_group("sfx") as Sfx


static func at(n: Node, id: String, pos: Vector3, volume_db := 0.0, pitch := 1.0) -> void:
	var s := find(n)
	if s != null:
		s.play_at(id, pos, volume_db, pitch)


static func ui(n: Node, id: String) -> void:
	var s := find(n)
	if s != null:
		s.play_ui(id)


## A looping sound on `owner` (it moves and goes away with it), not playing yet. Null without an Sfx node.
static func attach(owner: Node3D, id: String, volume_db := 0.0) -> AudioStreamPlayer3D:
	var s := find(owner)
	if s == null:
		return null
	var p := AudioStreamPlayer3D.new()
	p.stream = s.stream(id)
	p.bus = "SFX"
	p.unit_size = 12.0
	p.max_distance = HEAR
	p.panning_strength = 0.6
	p.volume_db = volume_db
	owner.add_child(p)
	return p


# --- pure rules (unit-tested) -------------------------------------------------------------------------

## Engine pitch from speed: idle low, rising with a small dip at each "gear".
static func engine_pitch(speed: float, top: float) -> float:
	var x := clampf(absf(speed) / maxf(top, 1.0), 0.0, 1.0)
	var gear := minf(floorf(x * 4.0), 3.0)
	var in_gear := x * 4.0 - gear
	return 0.7 + gear * 0.25 + in_gear * 0.45


## Tyre squeal loudness 0..1 from sideways speed (m/s); silent in the air and below a small slide.
static func skid_amount(lateral: float, airborne: bool) -> float:
	if airborne:
		return 0.0
	return clampf((absf(lateral) - 2.0) / 6.0, 0.0, 1.0)


## The sound and its volume (dB) for an impact of `impact` m/s, or "" when too soft to hear.
static func impact_sound(impact: float) -> Array:
	if impact < 3.0:
		return ["", 0.0]
	if impact < 9.0:
		return ["bump", lerpf(-12.0, -2.0, (impact - 3.0) / 6.0)]
	return ["crash", minf(0.0, -6.0 + (impact - 9.0) * 0.5)]


# --- playing ------------------------------------------------------------------------------------------

func play_at(id: String, pos: Vector3, volume_db := 0.0, pitch := 1.0) -> void:
	if listener != null and listener.is_inside_tree() and listener.global_position.distance_to(pos) > HEAR:
		return
	var st := stream(id)
	if st == null:
		return
	var p := _free_voice()
	p.stream = st
	p.global_position = pos
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.play()
	heard.emit(id)


func play_ui(id: String) -> void:
	var st := stream(id)
	if st == null:
		return
	var u: AudioStreamPlayer = _ui[0]
	for x in _ui:
		if not x.playing:
			u = x
			break
	u.stream = st
	u.play()
	heard.emit(id)


## A short jingle over the music (MISSION PASSED, BUSTED, ...): the radio dips while it plays.
func sting(id: String) -> void:
	play_ui(id)
	duck(float(defs.get(id, {}).get("dur", 1.0)) + 0.4)


## Keeps the music down for `seconds` (conversations call this every frame).
func duck(seconds: float) -> void:
	_duck = maxf(_duck, seconds)


func _free_voice() -> AudioStreamPlayer3D:
	for i in _pool.size():
		var p := _pool[(_next + i) % _pool.size()]
		if not p.playing:
			_next = (_next + i + 1) % _pool.size()
			return p
	var oldest := _pool[_next] # all busy: steal in turn
	_next = (_next + 1) % _pool.size()
	return oldest


## The stream for `id`: a real file in audio/sfx/ if there is one, else the generated recipe (cached).
func stream(id: String) -> AudioStream:
	if not _cache.has(id):
		var s: AudioStream = null
		var f := _file(id)
		if f != "":
			s = load(f) as AudioStream
		if s == null and defs.has(id):
			s = _warm.take(id)
			if s == null:
				s = generate(defs[id]) # asked for before the worker got to it
		_cache[id] = s
	return _cache[id]


## The real recording that replaces a recipe, "" when there is none.
static func _file(id: String) -> String:
	for ext in ["ogg", "wav"]:
		var f := "%s/%s.%s" % [FOLDER, id, ext]
		if ResourceLoader.exists(f):
			return f
	return ""


func _exit_tree() -> void:
	_warm.stop()


## The car the player drives (engine and tyres), or null on foot.
func set_car(c: Car) -> void:
	if _car == c:
		return
	for p in [_engine, _skid, _horn]:
		if is_instance_valid(p):
			p.queue_free()
	_engine = null
	_skid = null
	_horn = null
	_car = c
	if c != null:
		_engine = attach(c, c.def.engine, -6.0)
		_skid = attach(c, "skid", -80.0)
		_horn = attach(c, "horn", -4.0)
		if _engine != null:
			_engine.play()
			_skid.play()


## The player on foot (footsteps), or null in a car.
func set_walker(p: Pedestrian) -> void:
	_walker = p
	_walked = 0.0
	if p != null:
		_last_step_pos = p.global_position


func _process(dt: float) -> void:
	if is_instance_valid(body) and body.is_inside_tree():
		var basis := camera.global_basis if is_instance_valid(camera) and camera.is_inside_tree() else Basis.IDENTITY
		listener.global_transform = Transform3D(basis, body.global_position + Vector3.UP * 1.5)
	var music := AudioServer.get_bus_index("Music")
	_duck = maxf(0.0, _duck - dt)
	var want := music_db + (DUCK_DB if _duck > 0.0 else 0.0)
	AudioServer.set_bus_volume_db(music, lerpf(AudioServer.get_bus_volume_db(music), want, 1.0 - exp(-8.0 * dt)))
	_tick_ambience(dt)
	if is_instance_valid(_car) and _engine != null:
		var m := _car.model
		var running := not _car.wrecked
		_engine.pitch_scale = engine_pitch(m.speed(), _car.def.max_speed)
		_engine.volume_db = -6.0 if running else -80.0
		var sk := skid_amount(m.lateral_speed(), m.airborne) if running else 0.0
		_skid.volume_db = linear_to_db(sk) - 4.0 if sk > 0.0 else -80.0
		if _horn != null and _horn.playing != (horn_on and running):
			_horn.playing = horn_on and running
	if is_instance_valid(_walker) and _walker.visible and not _walker.knocked:
		var pos := _walker.global_position
		_walked += Vector2(pos.x - _last_step_pos.x, pos.z - _last_step_pos.z).length()
		_last_step_pos = pos
		if _walked >= STRIDE["run" if _walker.running else "walk"]:
			_walked = 0.0
			play_at("step", pos, -10.0, _rng.randf_range(0.85, 1.15))


## Fades the ambience loops towards the area around the listener (asked twice a second: it scans chunks).
## Under a duck (talking, menus) they drop too.
func _tick_ambience(dt: float) -> void:
	if not area.is_valid() or not is_instance_valid(body):
		return
	_amb_wait -= dt
	if _amb_wait <= 0.0:
		_amb_wait = 0.5
		var d: Dictionary = area.call(body.global_position, 120.0)
		_amb_target = Ambience.amounts(float(d.get("density", 0.6)), float(d.get("industrial", 0.0)), night)
	for id in _amb:
		var p: AudioStreamPlayer = _amb[id]
		_amb_level[id] = Ambience.approach(_amb_level[id], _amb_target.get(id, 0.0), dt)
		var db := Ambience.to_db(_amb_level[id]) + (DUCK_DB if _duck > 0.0 else 0.0)
		p.volume_db = db
		var want: bool = db > -60.0
		if want and p.stream == null and not _warm.pending(id): # a second or two of silence, not a stall
			p.stream = stream(id)
		if p.playing != want and p.stream != null:
			p.playing = want


# --- synthesis ----------------------------------------------------------------------------------------

static func _osc(wave: String, phase: float) -> float:
	var p := fmod(phase, 1.0)
	match wave:
		"sine":
			return sin(TAU * p)
		"saw":
			return p * 2.0 - 1.0
		"triangle":
			return 1.0 - 4.0 * absf(p - 0.5)
		_:
			return 1.0 if p < 0.5 else -1.0


## Frequency of `tone` at time `t` of a sound lasting `dur`: a sweep from->to, the note of `steps`, the lfo.
static func _freq(d: Dictionary, tone: Dictionary, t: float, dur: float) -> float:
	var f0 := float(tone.get("from", 440.0))
	var f := f0
	if tone.has("to"):
		f = f0 * pow(float(tone["to"]) / f0, t / dur)
	var steps: Array = d.get("steps", [])
	if not steps.is_empty():
		f *= pow(2.0, float(steps[mini(int(t / dur * steps.size()), steps.size() - 1)]) / 12.0)
	if d.has("lfo"):
		f *= pow(2.0, sin(TAU * float(d["lfo"]["rate"]) * t) * float(d["lfo"]["semitones"]) / 12.0)
	return f


## One sound from its recipe (pure: the same recipe always gives the same samples). Loops are tuned so
## every tone ends on a whole cycle, so they wrap without a click.
static func generate(d: Dictionary) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var dur := float(d.get("dur", 0.3))
	var n := maxi(1, int(dur * RATE))
	var loop := bool(d.get("loop", false))
	var tones: Array = d.get("tones", [])
	var steps: Array = d.get("steps", [])
	var decay := float(d.get("decay", 0.0))
	var attack := float(d.get("attack", 0.0))
	var noise_gain := float(d.get("noise", 0.0))
	var lp := float(d.get("lp", 1.0))
	var trem: Dictionary = d.get("trem", {})
	var gate: Array = d.get("gate", [])
	var tune: Array = []
	for tone in tones:
		var k := 1.0
		if loop:
			var total := 0.0
			for i in n:
				total += _freq(d, tone, float(i) / RATE, dur) / RATE
			k = maxf(1.0, roundf(total)) / total if total > 0.0 else 1.0
		tune.append(k)
	var phases: Array = []
	phases.resize(tones.size())
	phases.fill(0.0)
	var noise := 0.0
	var gate_v := 0.0 if not gate.is_empty() else 1.0
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t := float(i) / RATE
		var s := 0.0
		for j in tones.size():
			var tone: Dictionary = tones[j]
			phases[j] += _freq(d, tone, t, dur) * tune[j] / RATE
			s += _osc(str(tone.get("wave", "square")), phases[j]) * float(tone.get("gain", 0.3))
		if noise_gain > 0.0:
			noise += lp * (rng.randf_range(-1.0, 1.0) - noise)
			s += noise * noise_gain * (1.0 / sqrt(maxf(lp, 0.02)) if lp < 1.0 else 1.0) * 0.5
		var env := 1.0
		if decay > 0.0:
			var local := fmod(t, dur / steps.size()) if not steps.is_empty() else t
			env = exp(-decay * local)
		if attack > 0.0:
			env *= minf(1.0, t / attack)
		if not trem.is_empty():
			env *= 1.0 - float(trem["depth"]) * (0.5 - 0.5 * cos(TAU * float(trem["rate"]) * t))
		if not gate.is_empty():
			var on := 0.0
			for w in gate:
				if t / dur >= float(w[0]) and t / dur < float(w[1]):
					on = 1.0
			gate_v += (on - gate_v) * 0.01
			env *= gate_v
		if not loop:
			env *= minf(1.0, float(n - i) / (RATE * 0.005)) # fade the last 5 ms: no click at the end
		data.encode_s16(i * 2, int(clampf(s * env, -1.0, 1.0) * 32000.0))
	if loop:
		# The mixer interpolates one sample past a loop's end: pad with the loop's first samples (what it
		# wraps to) so it never reads beyond the buffer (SIGSEGV on the audio thread on Android).
		data.append_array(data.slice(0, LOOP_PAD * 2))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = n
	return w
