extends "res://tests/test_case.gd"


func _key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = true
	return e


func _pad(b: JoyButton) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.button_index = b
	e.pressed = true
	return e


func test_gamepad_a_presses_menu_buttons() -> void:
	InputSetup.ensure_actions({})
	InputSetup.ensure_actions()
	check(InputMap.action_has_event("ui_accept", _pad(JOY_BUTTON_A)), "A selects in menus")

func test_actions_rebuild_cleanly() -> void:
	InputSetup.ensure_actions({})
	var n := InputMap.action_get_events("accelerate").size()
	InputSetup.ensure_actions({})
	eq(InputMap.action_get_events("accelerate").size(), n, "applying twice adds nothing")
	check(InputMap.has_action("pause"), "a pause action")
	check(InputMap.action_has_event("pause", _pad(JOY_BUTTON_START)), "Start pauses")
	check(not InputMap.has_action("switch_city"), "no key switches the city")


func test_override_replaces_default() -> void:
	InputSetup.ensure_actions({"accelerate": {"key": KEY_I}, "brake": {"button": JOY_BUTTON_Y}})
	check(InputMap.action_has_event("accelerate", _key(KEY_I)), "the new key works")
	check(not InputMap.action_has_event("accelerate", _key(KEY_W)), "the old one does not")
	check(InputMap.action_has_event("accelerate", _pad(JOY_BUTTON_A)), "the gamepad button is kept")
	check(InputMap.action_has_event("brake", _pad(JOY_BUTTON_Y)), "a new gamepad button")
	check(InputMap.action_has_event("brake", _key(KEY_S)), "the brake keeps its keys")
	InputSetup.ensure_actions()
	check(InputMap.action_has_event("accelerate", _key(KEY_I)), "no argument keeps the bindings applied last")
	InputSetup.ensure_actions({})
	check(InputMap.action_has_event("accelerate", _key(KEY_W)), "reset: defaults again")


func test_rebind_swaps_on_conflict() -> void:
	var b := InputSetup.rebind({}, "accelerate", "key", KEY_D) # D steers right
	eq(InputSetup.bound("accelerate", b, "key"), KEY_D, "gas on D")
	eq(InputSetup.bound("steer_right", b, "key"), KEY_W, "right takes gas's old key")
	eq(InputSetup.bound("accelerate", b, "button"), JOY_BUTTON_A, "keys and buttons are separate")
	var c := InputSetup.rebind(b, "pause", "button", JOY_BUTTON_Y)
	eq(InputSetup.bound("enter_exit", c, "button"), JOY_BUTTON_START, "enter takes Start")
	eq(InputSetup.bound("accelerate", b, "key"), KEY_D, "the input bindings are not changed")


func test_events_and_names() -> void:
	eq(InputSetup.binding_from_event(_key(KEY_J)), {"key": KEY_J}, "a key")
	eq(InputSetup.binding_from_event(_pad(JOY_BUTTON_B)), {"button": JOY_BUTTON_B}, "a button")
	eq(InputSetup.binding_from_event(InputEventJoypadMotion.new()), {}, "a stick is not a binding")
	var up := _key(KEY_J)
	up.pressed = false
	eq(InputSetup.binding_from_event(up), {}, "a release is not")
	eq(InputSetup.describe("handbrake", {}, "key"), "SPACE", "key names")
	eq(InputSetup.describe("pause", {}, "button"), "START", "button names")
	eq(InputSetup.describe("move_up", {}, "key"), "—", "unbound")
	var siren: Dictionary = InputSetup.ACTIONS["siren"]
	check(not siren["keys"].is_empty() and not siren["buttons"].is_empty(), "the siren has a key and a button")
	for row in InputSetup.REBINDABLE:
		check(InputSetup.ACTIONS.has(row[0]), "%s is an action" % row[0])


func test_settings_menu_rebinds() -> void:
	var s := GameSettings.game("user://test_controls_settings.json")
	var m := SettingsMenu.new(s)
	var keys: Array = []
	m.changed.connect(func(k): keys.append(k))
	m.start_rebind("radio", "key")
	check(not m.capture(_pad(JOY_BUTTON_A)), "waiting for a key: a button is ignored")
	check(m.capture(_key(KEY_Y)), "the key is taken")
	eq(InputSetup.bound("radio", s.get_value("bindings"), "key"), KEY_Y, "radio on Y")
	check(InputMap.action_has_event("radio", _key(KEY_Y)), "applied at once")
	check(m.waiting.is_empty(), "no longer waiting")
	m.start_rebind("radio", "button")
	check(m.capture(_key(KEY_ESCAPE)), "Esc cancels")
	eq(InputSetup.bound("radio", s.get_value("bindings"), "button"), JOY_BUTTON_DPAD_DOWN, "nothing changed")
	m.reset_controls()
	eq(s.get_value("bindings"), {}, "RESET DEFAULTS")
	eq(keys, ["bindings", "bindings"], "changes announced")
	m.free()
	InputSetup.ensure_actions({})
	DirAccess.remove_absolute("user://test_controls_settings.json")


func test_tilt_has_a_neutral_and_a_dead_zone() -> void:
	eq(DriveInput.tilt_steer(1.0, 1.0), 0.0, "held as at the start is straight")
	eq(DriveInput.tilt_steer(1.2, 1.0), 0.0, "a shaky hand is ignored")
	near(DriveInput.tilt_steer(5.0, 1.0), 1.0, 0.001, "full lock from neutral")
	near(DriveInput.tilt_steer(-9.0, 0.0), -1.0, 0.001, "and no further")
	check(DriveInput.tilt_steer(2.0, 0.0) > 0.3, "a real tilt steers")


func test_tilt_reads_the_phone_turned_like_a_wheel() -> void:
	# screen coordinates: turned right, the reaction to gravity points to the screen's left
	check(DriveInput.tilt_steer(DriveInput.tilt_reading(Vector3(-3.0, 9.3, 0.0)), 0.0) > 0.0, "turned right steers right")
	check(DriveInput.tilt_steer(DriveInput.tilt_reading(Vector3(3.0, 9.3, 0.0)), 0.0) < 0.0, "turned left steers left")
	eq(ProjectSettings.get_setting("input_devices/sensors/enable_accelerometer"), true, "phones read the sensor")


func test_walking_has_no_input_at_rest() -> void:
	InputSetup.ensure_actions()
	eq(DriveInput.walk_from_player(), Vector2.ZERO, "nothing pressed")
	var d := DriveInput.from_player()
	eq([d.throttle, d.brake, d.steer, d.handbrake], [0.0, 0.0, 0.0, false], "an idle car")
