extends "res://tests/test_case.gd"
## Accessibility: hold or toggle, aim assist, sound captions, text size.


func test_hold_mode() -> void:
	var h := HeldInput.new(false)
	check(h.held("fire", true), "hold: down is held")
	check(not h.held("fire", false), "hold: up is not")
	var t := HeldInput.new(true)
	check(t.held("fire", true), "toggle: a press switches on")
	check(t.held("fire", false), "and it stays on after letting go")
	check(t.held("fire", false), "still on")
	check(not t.held("fire", true), "the next press switches off")
	check(not t.held("fire", false), "and it stays off")
	check(t.held("run", true), "each button on its own")
	t.release()
	check(not t.held("run", true), "release turns everything off (the held press does not count again)")
	check(t.held("run", false) == false and t.held("run", true), "a new press switches on again")


func test_aim_assist_cone() -> void:
	var from := Vector3.ZERO
	# facing 0 looks along -z; a target 30 degrees to the side, 10 m away
	var side := Vector3(sin(deg_to_rad(30.0)) * 10.0, 0.0, -cos(deg_to_rad(30.0)) * 10.0)
	var cone := func(level: String) -> float: return deg_to_rad(GameSettings.AIM_CONE[level])
	eq(Combat.pick_target(from, 0.0, [side], 20.0), 0, "normal assist (the default) takes it")
	eq(Combat.pick_target(from, 0.0, [side], 20.0, cone.call("normal")), 0, "normal assist takes it")
	eq(Combat.pick_target(from, 0.0, [side], 20.0, cone.call("low")), -1, "low assist does not")
	eq(Combat.pick_target(from, 0.0, [side], 20.0, cone.call("off")), -1, "off: only straight ahead")
	eq(Combat.pick_target(from, 0.0, [Vector3(0.3, 0, -10)], 20.0, cone.call("off")), 0, "off still hits dead ahead")
	var wide := Vector3(sin(deg_to_rad(55.0)) * 10.0, 0.0, -cos(deg_to_rad(55.0)) * 10.0)
	eq(Combat.pick_target(from, 0.0, [wide], 20.0, cone.call("high")), 0, "high assist reaches wide")


func test_captions() -> void:
	var c := Captions.new()
	eq(c.heard("siren", 0.0), "[SIRENS]", "a siren is captioned")
	eq(c.heard("siren", 2.0), "", "not again right away")
	eq(c.heard("siren", 0.5 + Captions.AGAIN), "[SIRENS]", "again after a while")
	eq(c.heard("shot", 1.0), "[GUNSHOT]", "each sound on its own")
	eq(c.heard("shot_pistol", 2.0), "", "the same caption shares its wait")
	eq(c.heard("step", 3.0), "", "footsteps say nothing")
	eq(Captions.new(false).heard("explosion", 0.0), "", "off: no captions")
	for id in Captions.TEXT:
		check(id in ["shot_pistol"] or JSON.parse_string(FileAccess.get_file_as_string(Sfx.PATH)).has(id),
				"%s is a sound" % id)


func test_radio_track_caption() -> void:
	var st := {"id": "neon", "name": "Neon FM"}
	eq(Radio.track_caption(st, ""), "NEON FM", "a generated loop: the station only")
	eq(Radio.track_caption(st, "res://audio/radio/neon/night_drive.ogg"), "NEON FM · NIGHT DRIVE",
			"a real track: station and track")
	eq(Radio.track_caption(Radio.MY_MUSIC, "/x/Music/night_drive.mp3"), "MY MUSIC · NIGHT DRIVE",
			"a file from the device: station and file name")


func test_text_size() -> void:
	var s := GameSettings.game("user://test_access_settings.json")
	s.set_value("text_size", "large")
	Hud.apply_settings(s)
	eq(Hud.scaled(40), 50, "large text is a quarter bigger")
	var l := Hud.comic_label(40, Color.WHITE)
	eq(l.get_theme_font_size("font_size"), 50, "labels use it")
	l.free()
	s.set_value("text_size", "medium")
	Hud.apply_settings(s)
	eq(Hud.scaled(40), 40, "medium is as designed")


func test_settings_page() -> void:
	var path := "user://test_access_menu.json"
	var s := GameSettings.game(path)
	var m := SettingsMenu.new(s)
	m.cycle("hold_mode", SettingsMenu.HOLD_MODES)
	eq(s.get_value("hold_mode"), "toggle", "toggle mode")
	m.cycle("aim_assist", SettingsMenu.AIM)
	eq(s.get_value("aim_assist"), "high", "aim assist up from normal")
	m.toggle("subtitles")
	eq(s.get_value("subtitles"), false, "subtitles off")
	var r := GameSettings.game(path)
	r.load_file()
	eq([r.get_value("hold_mode"), r.get_value("aim_assist"), r.get_value("subtitles")], ["toggle", "high", false], "all saved")
	m.free()
	DirAccess.remove_absolute(path)
	var t := GameSettings.game("user://none.json")
	eq([t.get_value("text_size"), t.get_value("hold_mode"), t.get_value("aim_assist"), t.get_value("subtitles")],
			["medium", "hold", "normal", true], "defaults leave the game as it was")
