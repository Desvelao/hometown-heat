extends "res://tests/test_case.gd"

const DT := 1.0 / 60.0


func _car(id: String = "sedan") -> CarModel:
	for d in VehicleDef.load_list("res://data/vehicles.json"):
		if d.id == id:
			return CarModel.new(d)
	return null


func _run(m: CarModel, inp: DriveInput, seconds: float) -> void:
	for i in int(seconds / DT):
		m.step(inp, DT)


func test_accelerates_forward_to_top_speed() -> void:
	var m := _car()
	_run(m, DriveInput.make(1.0), 2.0)
	check(m.forward_speed() > 10.0, "fast after 2 s (%.1f m/s)" % m.forward_speed())
	check(m.velocity.y < 0.0, "heading 0 moves toward -z (north)")
	_run(m, DriveInput.make(1.0), 30.0)
	near(m.forward_speed(), m.def.max_speed, 0.01, "capped at max_speed")


func test_brakes_then_reverses() -> void:
	var m := _car()
	_run(m, DriveInput.make(1.0), 3.0)
	_run(m, DriveInput.make(0.0, 0.0, 1.0), 1.5)
	check(m.forward_speed() < 0.0, "braking past a stop reverses")
	_run(m, DriveInput.make(0.0, 0.0, 1.0), 10.0)
	near(m.forward_speed(), -m.def.reverse_speed, 0.01, "reverse speed is capped")


func test_coasting_slows_down() -> void:
	var m := _car()
	_run(m, DriveInput.make(1.0), 2.0)
	var v := m.forward_speed()
	_run(m, DriveInput.new(), 1.0)
	check(m.forward_speed() < v, "rolls to a stop without throttle")


func test_no_turning_on_the_spot() -> void:
	var m := _car()
	_run(m, DriveInput.make(0.0, 1.0), 1.0)
	eq(m.heading, 0.0, "steering while stopped does nothing")


func test_steer_right_turns_right() -> void:
	var m := _car()
	_run(m, DriveInput.make(1.0), 2.0)
	_run(m, DriveInput.make(1.0, 1.0), 0.5)
	check(m.heading < 0.0, "steering right lowers rotation.y (clockwise from above)")
	check(m.velocity.x > 0.0, "and moves the car east")


func test_reversing_steers_the_other_way() -> void:
	var m := _car()
	_run(m, DriveInput.make(0.0, 0.0, 1.0), 2.0)
	_run(m, DriveInput.make(0.0, 1.0, 1.0), 0.5)
	check(m.heading > 0.0, "steering right in reverse swings the nose left")


func test_handbrake_drifts_and_grip_recovers() -> void:
	var grip := _car()
	var drift := _car()
	for m in [grip, drift]:
		_run(m, DriveInput.make(1.0), 3.0)
	_run(grip, DriveInput.make(1.0, 1.0), 0.6)
	_run(drift, DriveInput.make(1.0, 1.0, 0.0, true), 0.6)
	check(absf(drift.lateral_speed()) > absf(grip.lateral_speed()) * 2.0,
			"the handbrake keeps a sideways slide (%.1f vs %.1f m/s)" % [drift.lateral_speed(), grip.lateral_speed()])
	check(drift.is_drifting(), "counts as drifting")
	_run(drift, DriveInput.make(1.0), 1.5)
	check(not drift.is_drifting(), "grip returns when the handbrake is released")


func test_airborne_keeps_momentum() -> void:
	var m := _car()
	_run(m, DriveInput.make(1.0), 2.0)
	var v := m.velocity
	m.airborne = true
	_run(m, DriveInput.make(0.0, 1.0, 1.0, true), 0.5)
	eq(m.velocity, v, "no steering, braking or drag in the air")


func test_classes_differ() -> void:
	var sports := _car("sports")
	var bus := _car("bus")
	for m in [sports, bus]:
		_run(m, DriveInput.make(1.0), 4.0)
	check(sports.forward_speed() > bus.forward_speed() * 1.5, "a sports car outruns a bus")


func test_popped_tyres_slow_it_and_loosen_it() -> void:
	var whole := _car()
	var flat := _car()
	flat.tyres_popped = true
	var gas := DriveInput.make(1.0)
	_run(whole, gas, 20.0)
	_run(flat, gas, 20.0)
	check(flat.speed() <= whole.def.max_speed * 0.45 + 0.01, "45 % of the top speed at most (%.1f)" % flat.speed())
	check(whole.speed() > whole.def.max_speed * 0.8, "which a whole car passes")
	whole.velocity = whole.right() * 5.0
	flat.velocity = flat.right() * 5.0
	_run(whole, DriveInput.new(), 0.2)
	_run(flat, DriveInput.new(), 0.2)
	check(flat.velocity.length() > whole.velocity.length(), "and it keeps sliding sideways for longer")
