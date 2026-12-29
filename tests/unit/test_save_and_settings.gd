extends "res://tests/test_case.gd"

const SAVE := "user://test_save.json"
const SETTINGS := "user://test_settings.json"


func test_save_round_trip() -> void:
	SaveGame.delete(SAVE)
	check(SaveGame.write(SAVE, 0, {"money": 120}), "writes")
	var d := SaveGame.read(SAVE)
	eq(int(d.get("state", {}).get("money", 0)), 120, "reads the state back")
	SaveGame.write(SAVE, 0, {"money": 5})
	var f := FileAccess.open(SAVE, FileAccess.WRITE)
	f.store_string("{broken")
	f.close()
	eq(int(SaveGame.read(SAVE).get("state", {}).get("money", 0)), 120, "a corrupt save falls back to the backup")
	SaveGame.delete(SAVE)


func test_save_from_newer_build_is_refused() -> void:
	var f := FileAccess.open(SAVE, FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": SaveGame.VERSION + 1, "slot": 0, "state": {}}))
	f.close()
	check(SaveGame.read(SAVE).is_empty(), "newer save is not loaded")
	check(FileAccess.file_exists(SAVE), "and is not renamed away")
	SaveGame.delete(SAVE)


func test_settings_types() -> void:
	var s := GameSettings.new({"volume": 8, "tilt": false}, SETTINGS)
	s.set_value("volume", 3.0)
	eq(s.get_value("volume"), 3, "JSON floats become ints")
	s.set_value("tilt", "yes")
	eq(s.get_value("tilt"), false, "wrong type is ignored")
	s.save()
	var t := GameSettings.new({"volume": 8, "tilt": false}, SETTINGS)
	t.load_file()
	eq(t.get_value("volume"), 3, "saved and loaded")
	DirAccess.remove_absolute(SETTINGS)


func test_game_settings() -> void:
	var s := GameSettings.game(SETTINGS)
	for k in ["city", "vehicle", "mission_pack", "quality", "tilt_steering", "street_names", "touch_controls", "touch_size", "touch_side",
			"music_volume", "sfx_volume", "bindings", "night_lights"]:
		check(s.defaults.has(k), "a default for %s" % k)
	s.set_value("music_volume", 0.3)
	s.set_value("sfx_volume", 1)
	eq(s.get_value("sfx_volume"), 1.0, "an int volume becomes a float")
	s.set_value("bindings", {"radio": {"key": KEY_Y}})
	s.save()
	var t := GameSettings.game(SETTINGS)
	t.load_file()
	near(t.get_value("music_volume"), 0.3, 0.0001, "a volume survives saving")
	eq(int(t.get_value("bindings")["radio"]["key"]), KEY_Y, "and the bindings")
	check(GameSettings.DEFAULTS["bindings"].is_empty(), "the defaults are not changed by a game's settings")
	DirAccess.remove_absolute(SETTINGS)


func test_volume_db() -> void:
	eq(Sfx.volume_db(0.0), -80.0, "0 is silent")
	near(Sfx.volume_db(1.0), 0.0, 0.001, "1 is full")
	near(Sfx.volume_db(0.5), -6.02, 0.01, "half is -6 dB")


func test_settings_menu_changes() -> void:
	var s := GameSettings.game(SETTINGS)
	var m := SettingsMenu.new(s)
	m.step("music_volume", -0.1)
	near(s.get_value("music_volume"), 0.7, 0.0001, "MUSIC −")
	for i in 20:
		m.step("music_volume", 0.1)
	eq(s.get_value("music_volume"), 1.0, "capped at 100 %")
	m.cycle("quality", SettingsMenu.QUALITY)
	eq(s.get_value("quality"), "low", "QUALITY cycles")
	m.cycle("vehicle_amount", SettingsMenu.AMOUNTS)
	eq(s.get_value("vehicle_amount"), "many", "VEHICLES cycles")
	var again := GameSettings.game(SETTINGS)
	again.load_file()
	eq(again.get_value("vehicle_amount"), "many", "and is saved")
	m.toggle("tilt_steering")
	eq(s.get_value("tilt_steering"), true, "TILT STEERING toggles")
	m.free()
	DirAccess.remove_absolute(SETTINGS)


func test_a_broken_settings_file_falls_back_to_the_backup() -> void:
	var path := "user://settings_backup_test.json"
	for p in [path, path + ".bak", path + ".tmp"]:
		DirAccess.remove_absolute(p)
	var s := GameSettings.game(path)
	s.set_value("parent_code", "1234")
	check(s.save(), "saved")
	s.set_value("content_profile", "little")
	check(s.save(), "saved again")
	FileAccess.open(path, FileAccess.WRITE).store_string("{\"parent_co")
	var t := GameSettings.game(path)
	t.load_file()
	eq(t.get_value("parent_code"), "1234", "the PIN survives a half-written file")
	check(t.save(), "and the next save")
	var u := GameSettings.game(path)
	u.load_file()
	eq(u.get_value("parent_code"), "1234", "keeps it")
	for p in [path, path + ".bak", path + ".tmp"]:
		DirAccess.remove_absolute(p)
