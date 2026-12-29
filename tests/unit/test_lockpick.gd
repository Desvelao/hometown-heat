extends "res://tests/test_case.gd"


func _rng() -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = 5
	return r


func _wait_zone(p: Lockpick, i: int) -> void:
	for n in 2000:
		if p.in_zone(i):
			return
		p.tick(0.01)


func test_harder_with_difficulty() -> void:
	var easy := Lockpick.new(0, _rng())
	var hard := Lockpick.new(4, _rng())
	check(hard.pins() > easy.pins(), "more pins")
	check(hard.time_limit() < easy.time_limit(), "less time")
	check(hard.sizes[0] < easy.sizes[0], "smaller zones")


func test_tap_in_zone_sets_pin() -> void:
	var p := Lockpick.new(0, _rng())
	_wait_zone(p, 0)
	check(p.tap(0), "a tap in the zone sets the pin")
	check(p.set_pins[0], "it stays set")


func test_wrong_tap_breaks_picks() -> void:
	var p := Lockpick.new(0, _rng())
	while p.in_zone(0):
		p.tick(0.01)
	check(not p.tap(0), "a tap outside the zone fails")
	eq(p.picks_left(), Lockpick.PICKS - 1, "and breaks a pick")
	for i in 5:
		while p.in_zone(0):
			p.tick(0.01)
		p.tap(0)
	check(p.failed(), "no picks left: failed")


func test_solving_and_timeout() -> void:
	var p := Lockpick.new(1, _rng())
	for i in p.pins():
		_wait_zone(p, i)
		check(p.tap(i), "pin %d" % i)
	check(p.solved() and not p.failed(), "all set: solved")
	var q := Lockpick.new(1, _rng())
	q.tick(q.time_limit() + 0.1)
	check(q.failed(), "time ran out")


func test_deterministic() -> void:
	eq(Lockpick.new(2, _rng()).zones, Lockpick.new(2, _rng()).zones, "same seed, same lock")


func test_off_by_default() -> void:
	eq(GameSettings.DEFAULTS["lockpicking"], false, "off by default")


func _press(action: String) -> InputEventAction:
	var e := InputEventAction.new()
	e.action = action
	e.pressed = true
	return e


func test_screen_plays_with_a_gamepad() -> void:
	var p := Lockpick.new(2, _rng())
	var screen := LockpickScreen.new(p)
	screen._ready()
	check(screen.handle_nav(_press("ui_right")), "RIGHT is used")
	eq(screen._sel, 1, "RIGHT picks the next pin")
	for i in 10:
		screen.handle_nav(_press("ui_right"))
	eq(screen._sel, p.pins() - 1, "and stops at the last pin")
	screen.handle_nav(_press("ui_left"))
	eq(screen._sel, p.pins() - 2, "LEFT goes back")
	_wait_zone(p, screen._sel)
	check(screen.handle_nav(_press("ui_accept")), "ACCEPT is used")
	check(p.set_pins[screen._sel], "ACCEPT picks the chosen pin")
	check(screen.handle_nav(_press("ui_down")) and screen._cancel.has_focus() == screen._cancel.is_inside_tree(), "DOWN reaches CANCEL")
	screen.free()


## A mouse click on PC comes as both a click and a touch: only one may count.
func test_a_mouse_click_is_one_tap() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var screen := LockpickScreen.new(Lockpick.new(1, rng))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	var before := screen.puzzle.picks_left()
	screen._pin_input(click, 0)
	eq(screen.puzzle.picks_left(), before, "the click itself does nothing: its touch does")
	screen.free()
