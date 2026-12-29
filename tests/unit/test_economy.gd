extends "res://tests/test_case.gd"

const SAVE := "user://progress_econ_test_x.json"


func test_v1_save_migrates() -> void:
	# A save from before position/garage existed (envelope version 1).
	var f := FileAccess.open(Progress.path_for("econ_test", "x"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": 1, "slot": 0, "state": {"money": 900, "respect": {"neon": 5}, "done": ["a"]}}))
	f.close()
	var p := Progress.load_or_new("econ_test", "x")
	eq(p.money, 900, "money kept")
	check(p.is_done("a") and p.respect_of("neon") == 5, "missions and respect kept")
	check(p.position == null and p.garage.is_empty() and p.health == 100.0, "new fields get defaults")
	p.delete()


func test_full_save_round_trip() -> void:
	var p := Progress.new()
	p.city_id = "econ_test"
	p.pack_id = "x"
	p.position = Vector3(12, 1, -30)
	p.hour = 21.5
	p.weapons = {"fist": -1, "pistol": 20}
	p.armour = 40.0
	p.garage = [{"class": "sports", "color": "ff2d55", "upgrades": ["engine"]}]
	check(p.save(), "saves")
	var q := Progress.load_or_new("econ_test", "x")
	eq(q.position, Vector3(12, 1, -30), "position")
	near(q.hour, 21.5, 0.001, "time of day")
	eq(int(q.weapons["pistol"]), 20, "weapons")
	near(q.armour, 40.0, 0.001, "armour")
	eq(q.garage[0]["class"], "sports", "garage")
	q.delete()


func test_v3_save_gets_no_bought_safehouses() -> void:
	var f := FileAccess.open(Progress.path_for("econ_test", "y"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": 3, "slot": 0, "state": {"money": 10, "jobs": {}}}))
	f.close()
	var p := Progress.load_or_new("econ_test", "y")
	check(p.safehouses.is_empty(), "no bought safehouses")
	p.safehouses = ["home2"]
	p.save()
	eq(Progress.load_or_new("econ_test", "y").safehouses, ["home2"], "bought safehouses round trip")
	p.delete()


func test_dealer_prices_are_data() -> void:
	var defs := VehicleDef.load_list("res://data/vehicles.json")
	var priced := defs.filter(func(d): return d.price > 0)
	check(priced.size() >= 4, "several classes are for sale")
	check(defs.filter(func(d): return d.police and d.price > 0).is_empty(), "police vehicles are not")


func test_bribe_drops_one_star() -> void:
	var w := Wanted.new()
	w.force(3)
	w.drop_star()
	eq(w.stars, 2, "one star less")
	w.drop_star()
	w.drop_star()
	w.drop_star()
	eq(w.stars, 0, "never below zero")


func test_upgrades_are_per_car() -> void:
	var defs := VehicleDef.load_list("res://data/vehicles.json")
	var a := Car.new()
	var b := Car.new()
	a.configure(defs[1])
	b.configure(defs[1])
	var speed := a.def.max_speed
	check(a.upgrade("engine"), "engine fitted")
	check(not a.upgrade("engine"), "only once")
	near(a.def.max_speed, speed * 1.15, 0.001, "faster")
	near(b.def.max_speed, speed, 0.001, "the other car of the class is unchanged")
	near(defs[1].max_speed, speed, 0.001, "and so is the class")
	a.upgrade("armour")
	check(a.def.toughness > b.def.toughness, "armour: tougher")
	eq(a.upgrades(), ["engine", "armour"], "listed for the garage")
	a.free()
	b.free()


func test_respawn_spot_is_beside_the_road() -> void:
	var g := RoadGraph.from_dict(Dictionary(JSON.parse_string('{"nodes":[],"edges":[]}')))
	eq(Places.roadside(g, Vector3(40, 0, 40)), Vector3(40, 0, 40), "no roads: the point stays")
	var city := CityPackage.load_from("res://cities/bruma")
	if city.is_valid():
		var graph := RoadGraph.from_dict(city.load_graph())
		for a in city.anchors_of("hospital"):
			var p: Vector3 = a["position"]
			var s := Places.roadside(graph, p)
			var on := Places.snap(graph, s)
			check(Vector2(s.x - on.x, s.z - on.z).length() < 20.0, "respawn spot is beside a road")
