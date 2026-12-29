extends "res://tests/test_case.gd"


func _rng() -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = 7
	return r


func test_harder_with_security() -> void:
	var easy := Hotwire.new(1, _rng())
	var hard := Hotwire.new(5, _rng())
	check(hard.wires() > easy.wires(), "sports cars have more wires")
	check(hard.time_limit() / hard.wires() < easy.time_limit() / easy.wires(), "and less time per wire")
	for s in range(1, 6):
		var h := Hotwire.new(s, _rng())
		check(h.time_limit() / h.wires() >= 4.0, "enough time for a gamepad at security %d" % s)


func test_order_is_a_permutation_and_stable() -> void:
	var a := Hotwire.new(4, _rng())
	var b := Hotwire.new(4, _rng())
	eq(a.order, b.order, "the same seed gives the same layout")
	var s := a.order.duplicate()
	s.sort()
	eq(s, [0, 1, 2, 3], "every wire has one terminal")


func test_linking() -> void:
	var h := Hotwire.new(2, _rng())
	var t := h.time_left()
	var wrong := (h.order[0] + 1) % h.wires()
	check(not h.link(wrong, 0), "a wrong link is refused")
	near(h.time_left(), t - Hotwire.PENALTY, 0.001, "and costs time")
	for slot in h.wires():
		check(h.link(h.order[slot], slot), "the right link works")
	check(h.solved() and not h.failed(), "all linked: solved")
	h.tick(100.0)
	check(not h.failed(), "solved beats the clock")


func test_timeout() -> void:
	var h := Hotwire.new(3, _rng())
	h.tick(h.time_limit() + 0.1)
	check(h.failed(), "time ran out")
	check(not h.link(h.order[0], 0), "nothing links after failing")


func test_vehicle_security() -> void:
	var by := {}
	for v in VehicleDef.load_list("res://data/vehicles.json"):
		by[v.id] = v
	check(by["compact"].security < by["sports"].security, "sports are harder than compacts")
	eq(by["scooter"].security, 0, "a scooter has no puzzle")
	eq(GameSettings.DEFAULTS["hotwiring"], false, "off by default")


func test_screen_navigation_for_a_gamepad() -> void:
	var puzzle := Hotwire.new(3, _rng()) # four wires
	var screen := HotwireScreen.new(puzzle)
	screen._ready()
	var left: Array[ComicButton] = screen._left
	var right: Array[ComicButton] = screen._right
	eq(left[0].get_node(left[0].focus_neighbor_left), left[0], "left of the wires stays on the wires")
	eq(left[0].get_node(left[0].focus_neighbor_top), left[0], "no wrap upwards")
	eq(left[1].get_node(left[1].focus_neighbor_top), left[0], "up moves one wire")
	eq(left[3].get_node(left[3].focus_neighbor_bottom), screen._cancel, "down from the last wire is CANCEL")
	eq(left[1].get_node(left[1].focus_neighbor_right), right[1], "right crosses to the terminals")
	eq(right[2].get_node(right[2].focus_neighbor_right), right[2], "right of the terminals stays")
	eq(right[2].get_node(right[2].focus_neighbor_left), left[2], "left goes back to the wires")
	# Link wire 0: it and its terminal are skipped from then on.
	var slot := puzzle.order.find(0)
	check(puzzle.link(0, slot), "linked")
	screen._nav()
	eq(left[0].focus_mode, Control.FOCUS_NONE, "a linked wire is skipped")
	eq(right[slot].focus_mode, Control.FOCUS_NONE, "and its terminal")
	eq(left[1].get_node(left[1].focus_neighbor_top), left[1], "the first free wire is the top now")
	var cancel_up: Node = screen._cancel.get_node(screen._cancel.focus_neighbor_top)
	check(cancel_up == left[3], "CANCEL goes back up to the last free wire")
	eq(screen._next_free_wire(0), 1, "after wire 0 comes wire 1")
	eq(screen._next_free_wire(3), 1, "wrapping to the first free one")
	screen.free()
