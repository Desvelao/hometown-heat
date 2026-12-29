extends "res://tests/test_case.gd"


func test_generated_loop() -> void:
	var st := {"id": "x", "bpm": 120, "root": 45, "scale": "minor", "seed": 3, "wave": "square"}
	var a := Radio.generate(st, 1)
	var b := Radio.generate(st, 1)
	eq(a.data.size(), int(2.0 * Radio.RATE) * 2, "one bar at 120 bpm is two seconds of 16-bit mono")
	check(a.loop_mode == AudioStreamWAV.LOOP_FORWARD, "it loops")
	check(a.data == b.data, "the same station always sounds the same")
	var loud := 0
	for i in range(0, a.data.size(), 200):
		loud = maxi(loud, absi(a.data.decode_s16(i)))
	check(loud > 3000 and loud <= 32000, "audible, not clipped (%d)" % loud)


const TMP := "user://test_radio"


func _clear(dir: String) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		return
	for d in DirAccess.get_directories_at(dir):
		_clear(dir.path_join(d))
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)


func _touch(path: String) -> void:
	FileAccess.open(path, FileAccess.WRITE).store_string("x")


func test_stations() -> void:
	_clear(TMP)
	var r := Radio.new()
	r._ready()
	r.music_folders = [TMP]
	check(r.stations.size() >= 4, "a few stations and MY MUSIC")
	eq(r.stations[-1]["id"], "my_music", "MY MUSIC comes last")
	eq(r.station_name(), "RADIO OFF", "off by default")
	r.next_station()
	eq(r.station_name(), r.stations[0]["name"], "the first station")
	for i in r.stations.size() - 1:
		r.next_station()
	eq(r.station_name(), "RADIO OFF", "after the last one: off (MY MUSIC with no files is skipped)")
	r.free()


func test_scan_folder() -> void:
	_clear(TMP)
	DirAccess.make_dir_recursive_absolute(TMP + "/sub/deeper")
	for f in ["b.mp3", "a.OGG", "notes.txt", "sub/c.wav", "sub/deeper/d.mp3"]:
		_touch(TMP.path_join(f))
	eq(Radio.scan_folder(TMP), [TMP + "/a.OGG", TMP + "/b.mp3", TMP + "/sub/c.wav"],
			"audio files in name order, case ignored, then one level of subfolders")
	eq(Radio.scan_folder(TMP + "/none"), [], "a missing folder has none")
	_clear(TMP)


func test_my_music() -> void:
	_clear(TMP)
	DirAccess.make_dir_recursive_absolute(TMP)
	var st := {"id": "x", "bpm": 120, "root": 45, "scale": "minor", "seed": 3, "wave": "square"}
	Radio.generate(st, 1).save_to_wav(TMP + "/night_drive.wav")
	check(Radio.load_file(TMP + "/night_drive.wav") is AudioStream, "a WAV on disk loads at runtime")
	var r := Radio.new()
	r._ready()
	r.music_folders = [TMP]
	var captions: Array = []
	r.track_started.connect(func(c): captions.append(c))
	for i in r.stations.size():
		r.next_station()
	eq(r.station_name(), "MY MUSIC", "MY MUSIC is in the cycle once it has files")
	eq(captions[-1], "MY MUSIC · NIGHT DRIVE", "its caption names the file")
	check(r.player.stream is AudioStreamWAV, "the file is what plays")
	r.next_station()
	eq(r.station_name(), "RADIO OFF", "then off")
	r.free()
	_clear(TMP)


func test_the_station_carries_on_after_getting_out() -> void:
	_clear(TMP)
	DirAccess.make_dir_recursive_absolute(TMP)
	var st := {"id": "x", "bpm": 120, "root": 45, "scale": "minor", "seed": 3, "wave": "square"}
	for f in ["a.wav", "b.wav"]:
		Radio.generate(st, 1).save_to_wav(TMP + "/" + f)
	var r := Radio.new()
	r._ready()
	r.music_folders = [TMP]
	var captions: Array = []
	r.track_started.connect(func(c): captions.append(c))
	for i in r.stations.size():
		r.next_station()
	r._next_track()
	r.set_driving(false)
	r.set_driving(true)
	eq(captions[-1], "MY MUSIC · B", "the second track, not the first again")
	r.free()
	_clear(TMP)
