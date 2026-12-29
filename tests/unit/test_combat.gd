extends "res://tests/test_case.gd"


func test_weapons_load() -> void:
	for id in ["fist", "pistol", "smg"]:
		check(WeaponDef.get_def(id).id == id, "%s is defined" % id)
	check(WeaponDef.get_def("fist").melee and WeaponDef.get_def("fist").ammo < 0, "fists: melee, never run out")
	check(WeaponDef.get_def("smg").rate < WeaponDef.get_def("pistol").rate, "the SMG fires faster")


func test_auto_aim() -> void:
	var targets := [Vector3(0, 0, -10), Vector3(8, 0, -2), Vector3(0, 0, -40), Vector3(0, 0, 5)]
	eq(Combat.pick_target(Vector3.ZERO, 0.0, targets, 30.0), 0, "the person in front, in range")
	eq(Combat.pick_target(Vector3.ZERO, 0.0, [Vector3(0, 0, 5)], 30.0), -1, "nobody behind")
	eq(Combat.pick_target(Vector3.ZERO, 0.0, [Vector3(0, 0, -40)], 30.0), -1, "nobody out of range")
	eq(Combat.pick_target(Vector3.ZERO, -PI / 2.0, targets, 30.0), 1, "facing east picks the one to the east")


func test_arsenal() -> void:
	var a := Arsenal.new()
	eq(a.current, "fist", "starts with fists")
	a.give("pistol", 2)
	eq(a.current, "pistol", "a new weapon is drawn")
	check(a.try_fire(), "first shot")
	check(not a.try_fire(), "then a cooldown")
	a.tick(1.0)
	check(a.try_fire(), "second shot")
	a.tick(1.0)
	check(not a.try_fire() and a.current == "fist", "out of ammo: back to fists")
	a.give("smg")
	eq(a.rounds(), WeaponDef.get_def("smg").ammo, "a pick-up's worth of rounds")
	eq(a.next_weapon(), "fist", "cycling skips empty weapons")
	a.clear()
	check(a.ammo.keys() == ["fist"], "busted or wasted: fists only")


func test_armour_and_health() -> void:
	var p := Pedestrian.new()
	p.armour = 30.0
	p.hurt(50.0, Vector3.ZERO)
	near(p.armour, 0.0, 0.001, "armour soaks first")
	near(p.health, 80.0, 0.001, "then health")
	p.hurt(200.0, Vector3.ZERO)
	check(p.knocked, "no health: down")
	p.free()


func test_pickup_spots() -> void:
	var chunk := {"roads": [{"kind": "street", "width": 8, "points": [[0, 0], [100, 0]]}]}
	var a := Pickups.spots(chunk, "2_3")
	eq(a.size(), Pickups.PER_CHUNK, "a few per chunk")
	eq(Pickups.spots(chunk, "2_3"), a, "the same every time")
	for s in a:
		near(absf(s["position"].z), 4.0 + 1.4, 0.01, "on the sidewalk")
		check(s["kind"] in Pickups.KINDS, "a known kind")
