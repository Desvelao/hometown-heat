extends "res://tests/test_case.gd"
## Free-roam toys: what can be bought and fitted, what the parts add up to, saving and the toy shops.

const ALL := ["rc", "drone", "battery", "antenna", "motor", "armour", "charge", "bombs", "gun"]


func test_everything_is_bought_once() -> void:
	check(ToyLoadout.can_buy("rc", [], 400), "affordable")
	check(not ToyLoadout.can_buy("rc", [], 399), "too dear")
	check(not ToyLoadout.can_buy("rc", ["rc"], 9000), "owned")
	check(not ToyLoadout.can_buy("jetpack", [], 9000), "unknown")
	for id in ALL:
		check(ToyLoadout.price_of(id) > 0, "%s has a price" % id)


func test_loadout_keeps_owned_parts_that_fit() -> void:
	eq(ToyLoadout.sanitise(["battery", "bombs", "motor", "nope"], "rc", ["battery", "bombs"]), ["battery"],
			"not owned, wrong kind and unknown parts are dropped")
	eq(ToyLoadout.sanitise(["charge", "bombs"], "drone", ALL), ["charge"], "one payload")
	eq(ToyLoadout.toggle(["charge", "gun"], "bombs"), ["gun", "bombs"], "bombs take the charge's place")
	eq(ToyLoadout.toggle(["gun"], "gun"), [], "off again")


func test_stats() -> void:
	var s := ToyLoadout.stats("drone", ["battery", "antenna", "motor", "armour", "bombs", "gun"])
	near(s["battery"], 1.5, 0.001, "battery")
	near(s["range"], 1.4, 0.001, "range")
	near(s["speed"], 1.35, 0.001, "speed")
	near(s["health"], 2.0, 0.001, "health")
	eq([s["bombs"], s["rounds"], s["charge"]], [2, 30, false], "carried")
	eq(ToyLoadout.stats("rc", ["bombs"])["bombs"], 0, "no bombs on a car")
	check(ToyLoadout.stats("rc", ["charge"])["charge"], "charge")


func test_session_with_parts() -> void:
	var s := RemoteSession.new("drone", 1.5, 1.4)
	near(s.capacity, RemoteSession.BATTERY["drone"] * 1.5, 0.001, "longer battery")
	near(s.battery_fraction(), 1.0, 0.001, "starts full")
	near(s.signal_range, RemoteSession.RANGE["drone"] * 1.4, 0.001, "longer range")
	check(s.signal_range < 200.0, "inside the mobile view distance")
	var v := Vector3.ZERO
	for i in 600:
		v = RemoteSession.drone_step(v, Vector2(1, 0), 0.0, 10.0, 1.0 / 60.0, 20.0)[0]
	near(v.x, 20.0, 0.5, "faster drone")


func test_profiles_are_saved() -> void:
	var p := Progress.new()
	p.city_id = "toys_test"
	p.pack_id = "x"
	p.toys = ["rc", "battery", "gun"]
	p.set_toy_loadout("rc", 2, ["battery", "gun", "motor"])
	p.set_toy_slot("rc", 2)
	check(p.save(), "saves")
	var q := Progress.load_or_new("toys_test", "x")
	eq(q.toys, ["rc", "battery", "gun"], "owned")
	eq(q.toy_slot("rc"), 2, "active profile")
	eq(q.toy_loadout("rc"), ["battery", "gun"], "its parts, without the one not owned")
	eq(q.toy_loadout("rc", 0), [], "the others are empty")
	q.delete()


func test_v4_save_gets_no_toys() -> void:
	var f := FileAccess.open(Progress.path_for("toys_test", "y"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": 4, "slot": 0, "state": {"money": 10, "safehouses": []}}))
	f.close()
	var p := Progress.load_or_new("toys_test", "y")
	eq(p.money, 10, "money kept")
	check(p.toys.is_empty() and p.toy_loadout("rc").is_empty() and p.toy_slot("drone") == 0, "no toys yet")
	p.delete()


func test_cities_have_a_toy_shop() -> void:
	for id in ["testtown", "bruma"]:
		var city := CityPackage.load_from("res://cities/%s" % id)
		var shops := Businesses.new()
		shops.setup(city, RoadGraph.from_dict(city.load_graph()))
		eq(shops.toy_shops.size(), 1, "%s has one" % id)
		if not shops.toy_shops.is_empty():
			var p: Vector3 = shops.toy_shops[0]
			eq(shops.at(p), "toy", "%s: standing at it" % id)
		shops.free()
