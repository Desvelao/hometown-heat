extends "res://tests/test_case.gd"


func test_clear_when_disabled() -> void:
	var w := Weather.new()
	w.enabled = false
	w.kind = "storm"
	w.advance(1.0, RandomNumberGenerator.new())
	eq(w.kind, "clear", "weather off: the sky clears")


func test_changes_over_time() -> void:
	var w := Weather.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var seen := {}
	for i in 4000:
		w.advance(5.0, rng)
		seen[w.kind] = true
	check(seen.size() >= 3, "several kinds show up over a long play")


func test_blend_reaches_target() -> void:
	var w := Weather.new()
	w.kind = "rain"
	w.previous = "clear"
	w.blend = 0.0
	w.time_left = 1000.0
	near(w.rain_amount(), 0.0, 0.001, "starts dry")
	w.advance(Weather.BLEND_SECONDS, RandomNumberGenerator.new())
	near(w.rain_amount(), Weather.DATA["rain"]["rain"], 0.001, "fully raining after the blend")


func test_gameplay_switch() -> void:
	var w := Weather.new()
	w.from_dict({"kind": "storm", "time_left": 100.0})
	check(w.grip_mult() < 0.8, "storm: less grip")
	check(w.sight_mult() < 1.0 and w.traffic_mult() < 1.0, "storm: shorter sight, fewer cars")
	w.gameplay = false
	eq(w.grip_mult(), 1.0, "effects off: grip unchanged")
	eq(w.sight_mult(), 1.0, "effects off: sight unchanged")
	check(w.rain_amount() > 0.5, "effects off: still raining")


func test_pick_next_never_repeats() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for i in 200:
		check(Weather.pick_next("rain", rng) != "rain", "a change picks another kind")


func test_grip_scale_slows_slide_recovery() -> void:
	var def := VehicleDef.new()
	def.grip = 6.0
	def.drift_grip = 1.0
	def.max_speed = 30.0
	var dry := CarModel.new(def)
	var wet := CarModel.new(def)
	wet.grip_scale = 0.5
	for m in [dry, wet]:
		m.velocity = Vector2(m.right().x, m.right().y) * 5.0
		m.step(DriveInput.new(), 0.1)
	check(absf(wet.lateral_speed()) > absf(dry.lateral_speed()), "wet tyres keep more sideways speed")


func test_traffic_and_police() -> void:
	var dry := Traffic.targets_for({}, 0.0, 1.0)
	var rain := Traffic.targets_for({}, 0.0, 0.5)
	check(rain.x < dry.x and rain.y < dry.y, "rain: fewer cars and people")
	check(not Police.in_cone(Vector2.ZERO, Vector2.RIGHT, Vector2(50, 0), 0.5), "fog: 50 m is out of sight")
	check(Police.in_cone(Vector2.ZERO, Vector2.RIGHT, Vector2(50, 0)), "clear: 50 m is seen")


func test_settings_defaults() -> void:
	var s := GameSettings.game("user://_w_test.json")
	eq(s.get_value("weather"), true, "weather on by default")
	eq(s.get_value("weather_gameplay"), true, "weather effects on by default")


func test_force_changes_at_once() -> void:
	var w := Weather.new()
	w.force("storm")
	eq([w.kind, w.rain_amount()], ["storm", 1.0], "a storm now")
	check(w.time_left > 0.0, "and it lasts")
	w.force("snow")
	eq(w.kind, "storm", "unknown kinds are ignored")
