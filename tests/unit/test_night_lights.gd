extends "res://tests/test_case.gd"
## Painted night light: when it shows, which cars are lit, and lamps that lose theirs.


func _car(id: String) -> Car:
	var car := Car.new()
	for d in VehicleDef.load_list("res://data/vehicles.json"):
		if d.id == id:
			car.configure(d)
	return car


func test_strength() -> void:
	eq(NightLights.strength(0.0, true), 0.0, "none by day")
	eq(NightLights.strength(1.0, true), 1.0, "full at night")
	eq(NightLights.strength(1.0, false), 0.0, "none when switched off")


func test_only_driven_cars_are_lit() -> void:
	NightLights.apply(null, 1.0, true)
	var car := _car("sedan")
	car._feel_input()
	check(car._lights == null, "a parked car has no lights")
	car.input = DriveInput.make(0.0, 0.0, 0.0, true)
	car._feel_input()
	check(not car.running, "the handbrake alone does not start it")
	car.input = DriveInput.make(1.0)
	car._feel_input()
	check(car.running and car._lights.visible, "driving it lights it")
	car.input = DriveInput.new()
	car._feel_input()
	check((car._lights.get_node("Head") as Node3D).visible, "and they stay on when it stops")
	car.stop_engine()
	check(not (car._lights.get_node("Head") as Node3D).visible, "off once the driver leaves")
	car.free()
	NightLights.apply(null, 0.0, true)


func test_siren_and_day() -> void:
	NightLights.apply(null, 0.0, true)
	var car := _car("police")
	car.siren_on = true
	car._feel_input()
	check(not car._lights.visible, "nothing shows by day")
	NightLights.apply(null, 1.0, true)
	car._feel_input()
	check(car._lights.visible, "it shows at night")
	check((car._lights.get_node("SirenLight") as Node3D).visible, "with the siren's pool")
	check(not (car._lights.get_node("Head") as Node3D).visible, "no headlights without a driver")
	car.free()
	NightLights.apply(null, 0.0, true)


func test_props_have_pools() -> void:
	var root := PropBuilder.build([{"type": "lamp", "position": [1, 2]}, {"type": "tree", "position": [20, 2]},
			{"type": "lantern", "position": [40, 2], "color": "#ffd400"}], [])
	check(root.has_node("LampLights") and root.has_node("LanternLights"), "lamps and lanterns light the ground")
	check(not root.has_node("TreeLights"), "trees do not")
	var field := root.get_node("Breakables") as PropField
	for cell in field._cells.values():
		for prop in cell:
			eq(prop["pool"] != null, prop["type"] != "tree", "a %s knows its light" % prop["type"])
	root.free()
