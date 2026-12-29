extends "res://tests/test_case.gd"


func test_signal_fades_with_distance() -> void:
	var s := RemoteSession.new("rc")
	eq(s.signal_strength(10.0), 1.0, "full next to the player")
	check(s.signal_strength(70.0) < 1.0 and s.signal_strength(70.0) > 0.0, "weaker towards the edge")
	eq(s.signal_strength(500.0), 0.0, "none far away")
	check(not s.signal_lost(50.0), "still connected")
	check(s.signal_lost(s.signal_range), "lost at the range")


func test_battery_runs_out() -> void:
	var s := RemoteSession.new("drone")
	check(s.tick(10.0), "has charge")
	near(s.battery_fraction(), 1.0 - 10.0 / RemoteSession.BATTERY["drone"], 0.001, "fraction")
	check(not s.tick(1000.0), "empty")
	eq(s.battery, 0.0, "never negative")


func test_unknown_kind_is_rc() -> void:
	eq(RemoteSession.new("boat").kind, "rc", "falls back to rc")


func test_drone_flight_is_clamped() -> void:
	var v := Vector3.ZERO
	var h := 10.0
	for i in 600:
		var r := RemoteSession.drone_step(v, Vector2(1, 0), 1.0, h, 1.0 / 60.0)
		v = r[0]
		h = r[1]
	eq(h, RemoteSession.DRONE_MAX_HEIGHT, "ceiling")
	check(v.x > RemoteSession.DRONE_SPEED * 0.95 and v.x <= RemoteSession.DRONE_SPEED + 0.01, "reaches top speed")
	for i in 1200:
		h = RemoteSession.drone_step(v, Vector2.ZERO, -1.0, h, 1.0 / 60.0)[1]
	eq(h, RemoteSession.DRONE_MIN_HEIGHT, "floor")


func test_rc_course_stays_near_the_player() -> void:
	var city := CityPackage.load_from("res://cities/testtown")
	var graph := RoadGraph.from_dict(city.load_graph())
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var centre := city.spawn_position()
	var gates := Objectives.rc_course(graph, centre, 4, 40.0, rng)
	check(gates.size() >= 2, "gates found (%d)" % gates.size())
	for g in gates:
		check(Vector2(g.x - centre.x, g.z - centre.z).length() <= 40.0 * 1.8 + 0.1, "inside the radio range")
	eq(Objectives.rc_course(graph, centre, 0, 40.0, rng).size(), 0, "no gates asked, none made")


func test_reachable_points_stay_in_radio_range() -> void:
	# A long road through the player, and one 20 m away that only joins it 200 m to the east.
	var graph := RoadGraph.from_dict({"nodes": [[-300, 0], [200, 0], [200, 20], [0, 20]], "edges": [
			{"a": 0, "b": 1, "kind": "street", "width": 8, "points": [[-300, 0], [200, 0]]},
			{"a": 1, "b": 2, "kind": "street", "width": 8, "points": [[200, 0], [200, 20]]},
			{"a": 2, "b": 3, "kind": "street", "width": 8, "points": [[200, 20], [0, 20]]}]})
	var points := Places.reachable_points(graph, Vector3.ZERO, 76.0)
	check(points.size() > 30, "both ways along the road (%d)" % points.size())
	check(points.all(func(q): return q.z == 0.0 and absf(q.x) <= 76.0), "cut at the reach, no detour")
	check(points.any(func(q): return q.x < -70.0) and points.any(func(q): return q.x > 70.0), "up to the reach")
	check(Places.reachable_points(graph, Vector3(0, 0, 500), 76.0).is_empty(), "no road in range")


func test_road_point_finds_a_narrow_ring() -> void:
	var edges: Array = [{"a": 0, "b": 1, "kind": "street", "width": 8, "points": [[0, 0], [60, 0]]}]
	for i in 500:
		edges.append({"a": 2, "b": 3, "kind": "street", "width": 8, "points": [[900, i], [950, i]]})
	var graph := RoadGraph.from_dict({"nodes": [[0, 0], [60, 0], [900, 0], [950, 0]], "edges": edges})
	var rng := RandomNumberGenerator.new()
	for i in 10:
		rng.seed = i
		var at: Vector3 = Places.road_point(graph, Vector3.ZERO, 35.0, 60.0, rng)
		check(at.length() >= 35.0 and at.length() <= 60.0, "in the ring (%s)" % at)


func test_toy_targets_are_in_reach_in_every_city() -> void:
	var rng := RandomNumberGenerator.new()
	for dir in DirAccess.get_directories_at("res://cities"):
		var city := CityPackage.load_from("res://cities/" + dir)
		var graph := RoadGraph.from_dict(city.load_graph())
		for i in 5:
			rng.seed = i
			var from: Vector3 = city.spawn_position() if i == 0 \
					else Places.road_point(graph, city.spawn_position(), 50.0, 300.0, rng)
			var reach: float = RemoteSession.RANGE["rc"] * 0.85
			var points := Places.reachable_points(graph, from, reach)
			var spot = Places.pick_in_ring(points, from, 35.0, 65.0, rng)
			check(spot != null and Vector2(spot.x - from.x, spot.z - from.z).length() <= reach,
					"%s %d: a delivery spot" % [dir, i])
			var gates := Objectives.rc_course(graph, from, 4, 40.0, rng)
			check(not gates.is_empty(), "%s %d: a course" % [dir, i])
			for g in gates:
				check(Vector2(g.x - from.x, g.z - from.z).length() <= reach, "%s %d: gate in reach" % [dir, i])


func test_drone_scouting_needs_height_and_closeness() -> void:
	var spot := Vector3(10, 0, 10)
	check(DroneReconObjective.scouting(Vector3(12, 8, 10), spot), "close and high")
	check(not DroneReconObjective.scouting(Vector3(12, 2, 10), spot), "too low")
	check(not DroneReconObjective.scouting(Vector3(80, 8, 10), spot), "too far")


func test_toys_pack_is_valid() -> void:
	var pack := MissionPack.load_from("res://missions/toys")
	check(pack.is_valid(), "valid: %s" % ", ".join(pack.errors))
	eq(pack.missions.size(), 6, "six jobs")
	for path in ["res://cities/testtown", "res://cities/bruma"]:
		eq(pack.compatible_with(CityPackage.load_from(path)), [] as Array[String], "fits %s" % path)
	pack.missions["bad"] = {"id": "bad", "giver": "phone", "objectives": [{"type": "rc_bomb"}]}
	check(not pack.validate().is_empty(), "an rc_bomb needs a place")
	pack.missions["bad"] = {"id": "bad", "giver": "phone", "objectives": [
			{"type": "all_of", "objectives": [{"type": "rc_race"}]}]}
	check(not pack.validate().is_empty(), "a remote objective cannot be in a group")


func test_rc_car_spot_avoids_walls() -> void:
	var from := Vector3(10, 0, 10)
	eq(ToyFactory.car_spot(from, 2.5, func(_at): return true), Vector3(12.5, 0, 10), "beside the player")
	eq(ToyFactory.car_spot(from, 2.5, func(at): return at.x <= from.x), Vector3(7.5, 0, 10), "the other side")
	eq(ToyFactory.car_spot(from, 2.5, func(at): return at.distance_to(from) < 2.0), Vector3(11.5, 0, 10), "nearer")
	eq(ToyFactory.car_spot(from, 2.5, func(_at): return false), from, "no room: where the player is")
