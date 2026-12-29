extends "res://tests/test_case.gd"


func _rng() -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = 11
	return r


func test_harder_with_difficulty() -> void:
	var easy := SafeCrack.new(0, _rng())
	var hard := SafeCrack.new(5, _rng())
	check(hard.numbers() > easy.numbers(), "longer combination")
	check(hard.time_limit() < easy.time_limit(), "less time")


func test_warmth_peaks_at_number() -> void:
	var s := SafeCrack.new(1, _rng())
	s.turn(s.combo[0])
	near(s.warmth(), 1.0, 0.001, "on the number")
	s.turn(s.combo[0] + 40)
	near(s.warmth(), 0.0, 0.001, "far away")
	s.turn(s.combo[0] + 100)
	near(s.warmth(), 1.0, 0.001, "the dial wraps")


func test_wrong_set_costs_a_try() -> void:
	var s := SafeCrack.new(1, _rng())
	s.turn(s.combo[0] + 30)
	var t := s.time_left()
	check(not s.set_number(), "a wrong number is refused")
	eq(s.tries_left(), SafeCrack.TRIES - 1, "and costs a try")
	near(s.time_left(), t - SafeCrack.PENALTY, 0.001, "and time")
	s.set_number()
	s.set_number()
	check(s.failed(), "out of tries")


func test_solving() -> void:
	var s := SafeCrack.new(2, _rng())
	var dir := s.direction()
	for n in s.combo:
		s.turn(n)
		check(s.set_number(), "right number")
	check(s.solved() and not s.failed(), "solved")
	eq(dir, 1, "starts clockwise")


func test_timeout() -> void:
	var s := SafeCrack.new(1, _rng())
	s.tick(s.time_limit() + 0.1)
	check(s.failed(), "time ran out")


func test_screen_dial_turns_with_the_stick() -> void:
	var p := SafeCrack.new(1, RandomNumberGenerator.new())
	var screen := SafeScreen.new(p)
	screen._ready()
	var e := InputEventAction.new()
	e.action = "ui_right"
	e.pressed = true
	var before := p.value
	check(screen.handle_nav(e), "RIGHT is used")
	eq(p.value, posmod(before + 1, SafeCrack.SIZE), "RIGHT turns the dial up")
	e.action = "ui_left"
	screen.handle_nav(e)
	screen.handle_nav(e)
	eq(p.value, posmod(before - 1, SafeCrack.SIZE), "LEFT turns it back")
	e.action = "ui_up"
	check(not screen.handle_nav(e), "other buttons are left to the focus")
	screen.free()
