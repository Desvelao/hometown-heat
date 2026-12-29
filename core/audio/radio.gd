class_name Radio
extends Node
## The in-car radio: stations from data/radio.json, switched with T (gamepad D-pad down,
## touch RADIO). A station plays the files in audio/radio/<id>/ when there are any, else a placeholder loop
## generated from its seed (chiptune bass, arpeggio and drums). Plays only while the player drives.
## The last station, MY MUSIC, plays the player's own files found at runtime in `music_folders` (radio/ in the data folder and
## the device's Music folder); it is skipped while it has none. On Android it asks for audio access first.

signal tuned(station_name: String)
## A track starts: "STATION · TRACK" (the file name of a real track; the station alone for a generated loop).
signal track_started(caption: String)

const PATH := "res://data/radio.json"
const RATE := 11025
const BARS := 4
const SCALES := {"major": [0, 2, 4, 5, 7, 9, 11], "minor": [0, 2, 3, 5, 7, 8, 10], "dorian": [0, 2, 3, 5, 7, 9, 10]}
const PROGRESSIONS := [[0, 5, 3, 4], [0, 3, 4, 3], [5, 3, 0, 4], [0, 4, 5, 3]]
const AUDIO_EXT := ["ogg", "mp3", "wav"]
const MY_MUSIC := {"id": "my_music", "name": "MY MUSIC", "user": true}
const NO_ACCESS := "MY MUSIC: NO ACCESS"
## Either one grants reading the shared Music folder (Android 13+ / older).
const MUSIC_PERMISSIONS := ["android.permission.READ_MEDIA_AUDIO", "android.permission.READ_EXTERNAL_STORAGE"]

var stations: Array = []
var index := -1 ## -1: off
var player: AudioStreamPlayer
var _cache := {} ## station id -> Array[AudioStream]
var _warm := Warmup.new() ## synthesizes the placeholder loops off the main thread
var _track := 0
var _position := 0.0 ## seconds into the track when the player got out, to carry on from there
## Where MY MUSIC looks for files (tests replace it).
var music_folders: Array = []
var _user_tracks: Array = [] ## paths found by the last scan; loaded one at a time when they start


func _ready() -> void:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	stations = parsed if typeof(parsed) == TYPE_ARRAY else []
	stations.append(MY_MUSIC.duplicate())
	music_folders = default_music_folders()
	if is_inside_tree() and OS.get_name() == "Android":
		get_tree().on_request_permissions_result.connect(_on_permission)
	player = AudioStreamPlayer.new()
	player.volume_db = -8.0
	Sfx.ensure_buses()
	player.bus = "Music"
	player.finished.connect(_next_track)
	add_child(player)
	var jobs := {}
	for st in stations:
		if not _is_user(st) and _files(str(st["id"])).is_empty():
			jobs[str(st["id"])] = Radio.generate.bind(st)
	_warm.start(jobs)


func _exit_tree() -> void:
	_warm.stop()


func station_name() -> String:
	if index < 0:
		return "RADIO OFF"
	if _is_user(stations[index]) and _user_tracks.is_empty():
		return NO_ACCESS
	return str(stations[index]["name"])


## Next station; after the last one the radio goes off. MY MUSIC is skipped while it has no files (it stays,
## showing NO ACCESS, while Android has not granted audio access, and asks for it).
func next_station() -> String:
	index = index + 1 if index + 1 < stations.size() else -1
	while index >= 0 and _is_user(stations[index]) and not _open_user_station():
		index = index + 1 if index + 1 < stations.size() else -1
	_play()
	tuned.emit(station_name())
	return station_name()


func set_station(i: int) -> void:
	index = clampi(i, -1, stations.size() - 1)
	_play()


## The player got in (true) or out (false) of a car.
func set_driving(on: bool) -> void:
	if not on:
		if player.playing:
			_position = player.get_playback_position()
		player.stop()
	elif index >= 0 and not player.playing:
		_start_track(_position) # the station carries on where it was left


static func _is_user(st: Dictionary) -> bool:
	return bool(st.get("user", false))


## Rescans MY MUSIC; true when it has files or is waiting for Android's audio permission (asked here).
func _open_user_station() -> bool:
	_user_tracks = scan_all(music_folders)
	if not _user_tracks.is_empty():
		return true
	if OS.get_name() == "Android" and not has_music_permission():
		OS.request_permissions()
		return true
	return false


static func has_music_permission() -> bool:
	for p in OS.get_granted_permissions():
		if p in MUSIC_PERMISSIONS:
			return true
	return false


func _on_permission(_permission: String, granted: bool) -> void:
	if not granted or index < 0 or not _is_user(stations[index]) or not _user_tracks.is_empty():
		return
	_user_tracks = scan_all(music_folders)
	if not _user_tracks.is_empty():
		_play()
		tuned.emit(station_name())


func _track_count() -> int:
	return _user_tracks.size() if _is_user(stations[index]) else tracks_for(stations[index]).size()


func _play() -> void:
	player.stop()
	_position = 0.0
	if index < 0:
		return
	_track = 0
	_start_track()


func _next_track() -> void:
	if index < 0 or _track_count() == 0:
		return
	_track = (_track + 1) % _track_count()
	_start_track()


func _start_track(from := 0.0) -> void:
	var st: Dictionary = stations[index]
	var path := ""
	if _is_user(st):
		var n := _user_tracks.size()
		for i in n:
			var s := load_file(_user_tracks[(_track + i) % n])
			if s != null:
				_track = (_track + i) % n
				path = _user_tracks[_track]
				player.stream = s
				break
		if path == "":
			return
	else:
		player.stream = tracks_for(st)[_track]
		path = player.stream.resource_path
	player.play(from)
	track_started.emit(track_caption(st, path))


## What a track's subtitle says: the station, and the track's file name ("night_drive.ogg" -> "NIGHT DRIVE")
## when it is a real file (`path` is "" for a generated loop).
static func track_caption(st: Dictionary, path: String) -> String:
	var name := str(st.get("name", "")).to_upper()
	if path == "":
		return name
	return "%s · %s" % [name, path.get_file().get_basename().replace("_", " ").replace("-", " ").to_upper()]


## Where MY MUSIC looks: the data folder's radio/, and the device's Music folder (Android: shared Music/, PC: ~/Music).
static func default_music_folders() -> Array:
	var out: Array = [DataDirs.path("radio")]
	var music := OS.get_system_dir(OS.SYSTEM_DIR_MUSIC)
	if music != "" and not out.has(music):
		out.append(music)
	return out


## The audio files in `dir` (name order, case ignored), then those in its subfolders down to `depth` levels.
static func scan_folder(dir: String, depth: int = 1) -> Array[String]:
	var out: Array[String] = []
	if not DirAccess.dir_exists_absolute(dir):
		return out
	var by_name := func(a, b): return str(a).naturalnocasecmp_to(str(b)) < 0
	var files := Array(DirAccess.get_files_at(dir))
	files.sort_custom(by_name)
	for f in files:
		if str(f).get_extension().to_lower() in AUDIO_EXT:
			out.append(dir.path_join(f))
	if depth > 0:
		var dirs := Array(DirAccess.get_directories_at(dir))
		dirs.sort_custom(by_name)
		for d in dirs:
			if not str(d).begins_with("."):
				out.append_array(scan_folder(dir.path_join(d), depth - 1))
	return out


static func scan_all(folders: Array) -> Array:
	var out: Array = []
	for folder in folders:
		for p in scan_folder(str(folder)):
			if not out.has(p):
				out.append(p)
	return out


## A file outside the project, loaded at runtime; null when it cannot be read.
static func load_file(path: String) -> AudioStream:
	if not FileAccess.file_exists(path):
		return null
	match path.get_extension().to_lower():
		"mp3":
			return AudioStreamMP3.load_from_file(path)
		"ogg":
			return AudioStreamOggVorbis.load_from_file(path)
		"wav":
			return AudioStreamWAV.load_from_file(path)
	return null


## The station's real tracks if its folder has any, else its generated loop (cached).
func tracks_for(st: Dictionary) -> Array:
	var id := str(st["id"])
	if not _cache.has(id):
		var streams: Array = []
		for f in _files(id):
			var s = load(f)
			if s is AudioStream:
				streams.append(s)
		if streams.is_empty():
			var made: Variant = _warm.take(id)
			streams.append(made if made != null else generate(st))
		_cache[id] = streams
	return _cache[id]


## The station's recordings in audio/radio/<id>/.
static func _files(id: String) -> Array:
	var files: Array = []
	var folder := "res://audio/radio/%s" % id
	if DirAccess.dir_exists_absolute(folder):
		var names := Array(DirAccess.get_files_at(folder))
		names.sort()
		for f in names:
			var base := str(f).trim_suffix(".import").trim_suffix(".remap")
			if base.get_extension() in ["ogg", "mp3", "wav"] and not files.has(folder + "/" + base):
				files.append(folder + "/" + base)
	return files


static func _freq(midi: float) -> float:
	return 440.0 * pow(2.0, (midi - 69.0) / 12.0)


static func _osc(wave: String, phase: float) -> float:
	var p := fmod(phase, 1.0)
	match wave:
		"saw":
			return p * 2.0 - 1.0
		"triangle":
			return 1.0 - 4.0 * absf(p - 0.5)
		_:
			return 1.0 if p < 0.5 else -1.0


## A BARS-bar looping placeholder track for a station (pure: the same station always sounds the same).
static func generate(st: Dictionary, bars: int = BARS) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(st.get("seed", 1))
	var bpm := float(st.get("bpm", 120))
	var root := int(st.get("root", 45))
	var scale: Array = SCALES.get(str(st.get("scale", "minor")), SCALES["minor"])
	var wave := str(st.get("wave", "square"))
	var prog: Array = PROGRESSIONS[rng.randi() % PROGRESSIONS.size()]
	var beat := 60.0 / bpm
	var n := int(beat * 4.0 * bars * RATE)
	var arp := [0, 2, 4, 7, 4, 2, 0, 4].map(func(x): return x + (rng.randi() % 2) * 2)
	var data := PackedByteArray()
	data.resize(n * 2)
	var bass_phase := 0.0
	var lead_phase := 0.0
	var noise := 0.0
	for i in n:
		var t := float(i) / RATE
		var beat_i := int(t / beat)
		var in_beat := fmod(t, beat) / beat
		var chord: int = prog[(beat_i / 4) % prog.size()]
		var bass_note: float = root + scale[chord % scale.size()]
		bass_phase += _freq(bass_note) / RATE
		var step := int(t / (beat / 2.0))
		var deg: int = chord + int(arp[step % arp.size()])
		var lead_note: float = root + 12 + scale[deg % scale.size()] + 12 * (deg / scale.size())
		lead_phase += _freq(lead_note) / RATE
		var env_lead := 1.0 - fmod(t, beat / 2.0) / (beat / 2.0)
		var s := _osc(wave, bass_phase) * 0.22 + _osc("square" if wave != "square" else "triangle", lead_phase) * 0.12 * env_lead
		# Drums: kick on every beat, snare on 2 and 4, hats on the off-beats.
		if in_beat < 0.25:
			var k := in_beat / 0.25
			s += sin(TAU * (60.0 + 90.0 * (1.0 - k)) * fmod(t, beat)) * 0.45 * (1.0 - k)
		noise = rng.randf_range(-1.0, 1.0)
		if beat_i % 2 == 1 and in_beat < 0.18:
			s += noise * 0.22 * (1.0 - in_beat / 0.18)
		if in_beat > 0.5 and in_beat < 0.56:
			s += noise * 0.08
		data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = n
	return w
