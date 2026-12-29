extends "res://tests/test_case.gd"


func test_all_classes_load() -> void:
	var defs := VehicleDef.load_list("res://data/vehicles.json")
	var ids := defs.map(func(d): return d.id)
	eq(ids, ["compact", "sedan", "sports", "van", "taxi", "police", "swat", "bus", "ambulance", "firetruck", "truck", "tow", "scooter", "motorbike"], "the classes plus the armoured van and the tow truck, in order")
	for d in defs:
		check(d.max_speed > d.reverse_speed and d.reverse_speed > 0.0, "%s: speeds" % d.id)
		check(d.accel > 0.0 and d.brake > d.accel, "%s: brakes harder than it accelerates" % d.id)
		check(d.grip > d.drift_grip and d.drift_grip > 0.0, "%s: handbrake lowers grip" % d.id)
		check(d.size.x > 0.5 and d.size.z > d.size.x, "%s: longer than wide" % d.id)
		check(d.toughness > 0.0 and d.mass > 0.0, "%s: toughness and mass" % d.id)


func test_defaults_for_optional_keys() -> void:
	var d := VehicleDef.from_dict({"id": "x", "max_speed": 20, "accel": 5, "steer": 2, "grip": 6})
	eq(d.display_name, "x", "name falls back to id")
	near(d.reverse_speed, 5.0, 0.001, "reverse speed defaults to a quarter")
	check(d.drift_grip < d.grip, "drift grip defaults below grip")


func test_engine_sound() -> void:
	eq(VehicleDef.from_dict({"id": "x", "max_speed": 30, "accel": 8, "steer": 2, "grip": 6}).engine, "engine", "default engine loop")
	var sfx: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Sfx.PATH))
	var kinds := {}
	for d in VehicleDef.load_list("res://data/vehicles.json"):
		check(sfx.has(d.engine) and bool(sfx[d.engine].get("loop", false)), "%s: engine loop %s exists" % [d.id, d.engine])
		eq(d.copy().engine, d.engine, "%s: copy keeps the engine" % d.id)
		kinds[d.engine] = true
	check(kinds.size() >= 5, "classes sound different from each other")
