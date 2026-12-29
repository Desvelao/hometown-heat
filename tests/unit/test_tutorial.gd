extends "res://tests/test_case.gd"


func test_each_hint_once() -> void:
	var t := Tutorial.new()
	check(t.show("walk", "keys") != "", "the first walk shows a hint")
	eq(t.show("walk", "keys"), "", "only once")
	check(t.seen.has("walk"), "remembered")
	eq(t.show("nonsense", "keys"), "", "unknown ids show nothing")
	var again := Tutorial.new(t.seen)
	eq(again.show("walk", "keys"), "", "seen hints stay seen in a new game")


func test_hints_off() -> void:
	var t := Tutorial.new([], false)
	eq(t.show("drive", "keys"), "", "nothing when hints are off")
	check(not t.wants("drive"), "and nothing wanted")
	check(t.seen.is_empty(), "nothing marked seen while off")


func test_text_names_the_real_controls() -> void:
	check(Tutorial.text("run", "keys").contains("SPACE"), "keys: SPACE runs")
	check(Tutorial.text("run", "pad").contains("B"), "gamepad: B runs")
	check(Tutorial.text("run", "touch").contains("RUN"), "touch: the RUN button")
	var b := InputSetup.rebind({}, "enter_exit", "key", KEY_E)
	check(Tutorial.text("enter_car", "keys", b).begins_with("E "), "a rebound key shows (%s)" % Tutorial.text("enter_car", "keys", b))
	for id in Tutorial.ORDER:
		for mode in ["keys", "pad", "touch"]:
			var s := Tutorial.text(id, mode)
			check(s != "" and not s.contains("{"), "%s/%s is filled in: %s" % [id, mode, s])


func test_settings_keep_hints() -> void:
	var path := "user://test_tutorial_settings.json"
	var s := GameSettings.game(path)
	eq(s.get_value("hints"), true, "hints on by default")
	s.set_value("hints_seen", ["walk", "run"])
	s.set_value("hints", false)
	s.save()
	var r := GameSettings.game(path)
	r.load_file()
	eq(r.get_value("hints_seen"), ["walk", "run"], "seen hints saved")
	eq(r.get_value("hints"), false, "the switch saved")
	DirAccess.remove_absolute(path)


func test_menu_resets_hints() -> void:
	var s := GameSettings.game("user://test_tutorial_menu.json")
	s.set_value("hints_seen", ["walk"])
	var m := SettingsMenu.new(s)
	m.reset_hints()
	eq(s.get_value("hints_seen"), [], "SHOW HINTS AGAIN clears them")
	m.toggle("hints")
	eq(s.get_value("hints"), false, "HINTS: OFF")
	m.free()
	DirAccess.remove_absolute("user://test_tutorial_menu.json")


func test_toggle_wording() -> void:
	check(Tutorial.text("run", "keys").begins_with("HOLD SPACE"), "hold mode: hold")
	eq(Tutorial.text("run", "keys", {}, true), "PRESS SPACE TO RUN, AGAIN TO WALK", "toggle mode: press, and again")
	check(Tutorial.text("drift", "pad", {}, true).begins_with("PRESS B"), "drift too, with the pad button")
	eq(Tutorial.text("walk", "keys", {}, true), Tutorial.text("walk", "keys"), "other hints are the same")
	var t := Tutorial.new([], true, true)
	check(t.show("run", "keys").begins_with("PRESS"), "a tutorial in toggle mode says press")
	for id in Tutorial.TOGGLE_TEXT:
		check(Tutorial.TEXT.has(id), "%s replaces a hint" % id)


func test_prompts_name_the_real_control() -> void:
	eq(Tutorial.prompt("%s: TALK", "TAP ENTER TO TALK", "keys"), "F: TALK", "the default key")
	var b := InputSetup.rebind({}, "enter_exit", "key", KEY_E)
	eq(Tutorial.prompt("%s: GET IN", "TAP ENTER TO GET IN", "keys", b), "E: GET IN", "a rebound key")
	eq(Tutorial.prompt("%s: GET IN", "TAP ENTER TO GET IN", "pad"), "Y: GET IN", "the gamepad button")
	eq(Tutorial.prompt("%s: SAFEHOUSE", "TAP ENTER: SAFEHOUSE", "touch"), "TAP ENTER: SAFEHOUSE", "touch: the ENTER button")
