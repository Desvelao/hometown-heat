extends "res://tests/test_case.gd"


func _city(id: String) -> CityPackage:
	return CityPackage.load_from("res://cities/%s" % id)


func test_map_reads_every_chunk() -> void:
	for id in ["testtown", "bruma"]:
		var city := _city(id)
		var m := CityMap.from_package(city)
		check(m.roads.size() > 10, "%s: roads (%d)" % [id, m.roads.size()])
		check(m.roads.all(func(r): return r["points"].size() >= 2), "%s: every road has a line" % id)
		eq(m.bounds, city.bounds(), "%s: bounds" % id)
	check(CityMap.from_package(_city("bruma")).buildings.size() > 100, "bruma: building footprints")


func test_fit_and_back() -> void:
	var m := CityMap.new()
	m.bounds = Rect2(-250, -250, 500, 500)
	var rect := Rect2(0, 0, 1000, 500)
	near(m.fit_scale(rect), 1.0, 0.001, "the short side decides the scale")
	eq(m.fit_rect(rect), Rect2(250, 0, 500, 500), "centred")
	eq(m.to_map(Vector3(-250, 7, -250), rect), Vector2(250, 0), "north-west corner")
	var w := m.to_world(Vector2(600, 300), rect)
	near(w.x, 100.0, 0.001, "back to the ground: x")
	near(w.z, 50.0, 0.001, "back to the ground: z")
	eq(w.y, 0.0, "on the ground")
	var outside := m.to_world(Vector2(0, 0), rect)
	near(outside.x, -250.0, 0.001, "taps beside the city stay inside the bounds")


func test_minimap_blips() -> void:
	var p := CityMap.minimap_point(Vector3(20, 0, -10), Vector3.ZERO, 100.0, 200.0)
	eq(p, Vector2(20, -10), "1 px per metre: east is right, north is up")
	var far := CityMap.minimap_point(Vector3(0, 0, 5000), Vector3.ZERO, 100.0, 200.0)
	near(far.length(), 100.0, 0.001, "far blips stay on the ring")
	check(far.y > 0.0, "south is down")
	check(CityMap.minimap_metres(30.0) > CityMap.minimap_metres(0.0), "zooms out with speed")


func test_minimap_places() -> void:
	var places := [
		{"position": Vector3(50, 0, 0), "letter": "T"},
		{"position": Vector3(0, 0, 300), "letter": "W"},
		{"position": Vector3(0, 0, -400), "letter": "W"},
		{"position": Vector3(900, 0, 0), "letter": "P"},
		{"position": Vector3(0, 0, -30), "letter": "S"},
		{"position": Vector3(-300, 0, 0), "letter": "S"},
	]
	var shown := CityMap.minimap_places(places, Vector3.ZERO, 100.0, 200.0)
	var by_index := {}
	for s in shown:
		by_index[s["index"]] = s
	eq(by_index.size(), 3, "the shop and safehouse in view, the nearest weapon shop on the ring")
	check(by_index.has(0) and not by_index[0]["edge"], "a place in view is drawn inside")
	eq(by_index[0]["offset"], Vector2(50, 0), "where it is (1 px per metre)")
	check(by_index.has(1) and by_index[1]["edge"], "the nearest weapon shop sits on the ring")
	near(by_index[1]["offset"].length(), 100.0, 0.001, "on the ring")
	check(by_index[1]["offset"].y > 0.0, "pointing south")
	check(not by_index.has(2), "only the nearest of a kind")
	check(not by_index.has(3), "too far for the ring")
	check(by_index.has(4) and not by_index.has(5), "a kind already in view is not repeated on the ring")


func test_gps_route_and_arriving() -> void:
	var city := _city("testtown")
	var g := RoadGraph.from_dict(city.load_graph())
	var from := Places.snap(g, Vector3(-150, 0, -150))
	var to := Places.snap(g, Vector3(150, 0, 150))
	var r := CityMap.route(g, from, to)
	check(r.size() > 2, "the route follows the roads (%d points)" % r.size())
	eq(r[0], Vector2(from.x, from.z), "starts at the player")
	eq(r[r.size() - 1], Vector2(to.x, to.z), "ends at the mark")
	near(CityMap.distance_to_route(r, from), 0.0, 0.01, "the player is on the route")
	check(CityMap.distance_to_route(r, from + Vector3(0, 0, 400)) > CityMap.OFF_ROUTE_M, "far away is off the route")
	eq(CityMap.route(null, from, to).size(), 2, "a straight line without roads")
	check(CityMap.arrived(to + Vector3(5, 3, 5), to), "close enough")
	check(not CityMap.arrived(to + Vector3(20, 0, 0), to), "not yet")


func test_street_names() -> void:
	var m := CityMap.new()
	m.bounds = Rect2(-100, -100, 200, 200)
	m.roads.append({"kind": "street", "width": 6.0, "name": "Carrer A", "points": PackedVector2Array([Vector2(-50, 0), Vector2(50, 0)])})
	m.roads.append({"kind": "street", "width": 6.0, "name": "", "points": PackedVector2Array([Vector2(0, -50), Vector2(0, 50)])})
	m.roads.append({"kind": "alley", "width": 4.0, "name": "Carrer A", "points": PackedVector2Array([Vector2(60, 10), Vector2(70, 10)])})
	eq(CityMap.street_at(m.roads, Vector2(20, 2)), "Carrer A", "on the named road")
	eq(CityMap.street_at(m.roads, Vector2(20, 30)), "", "far from any road")
	eq(CityMap.street_at(m.roads, Vector2(0, 30)), "", "unnamed roads give nothing")
	var labels := m.street_labels()
	eq(labels.size(), 1, "one label per name")
	eq(labels[0]["position"], Vector2(0, 0), "on the middle of the longest piece")
	for id in ["testtown", "bruma"]:
		var c := CityMap.from_package(_city(id))
		for l in c.street_labels():
			check(l["name"] != "", "%s: label has a name" % id)


func test_crowded_markers_are_spread_apart() -> void:
	var crowd := PackedVector2Array([Vector2(100, 100), Vector2(100, 100), Vector2(104, 101), Vector2(98, 107),
			Vector2(101, 96), Vector2(103, 99), Vector2(400, 300)])
	var out := CityMap.spread(crowd, 24.0)
	for i in out.size():
		for j in range(i + 1, out.size()):
			check(out[i].distance_to(out[j]) >= 22.0, "%d and %d are apart (%.1f)" % [i, j, out[i].distance_to(out[j])])
		check(out[i].distance_to(crowd[i]) < 60.0, "%d stays near its place" % i)
	eq(out[6], crowd[6], "a lone marker does not move")
	eq(CityMap.spread(crowd, 24.0), out, "the same every time")


func test_the_street_grid_agrees_with_a_full_search() -> void:
	var m := CityMap.from_package(CityPackage.load_from("res://cities/bruma"))
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var named := 0
	for i in 300:
		var p := m.bounds.position + Vector2(rng.randf(), rng.randf()) * m.bounds.size
		var slow := CityMap.street_at(m.roads, p)
		eq(m.name_at(p), slow, "at %s" % p)
		named += 1 if slow != "" else 0
	check(named > 20, "the points hit some streets (%d)" % named)


func test_the_legend_covers_every_place() -> void:
	var legend := CityMap.legend()
	for kind in CityMap.PLACES:
		var p: Dictionary = CityMap.PLACES[kind]
		check(("%s " % p["letter"]) in legend, "%s is explained" % kind)
	eq(CityMap.place("gun", Vector3.ZERO)["letter"], "W", "a place takes its kind's letter")
