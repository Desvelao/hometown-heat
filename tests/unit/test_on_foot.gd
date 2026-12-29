extends "res://tests/test_case.gd"


func test_walk_and_run_speeds() -> void:
	var v := Vector2.ZERO
	for i in 60:
		v = Pedestrian.step_velocity(v, Vector2(0, -1), false, 1.0 / 60.0)
	near(v.length(), Pedestrian.WALK, 0.001, "walks at WALK speed")
	check(v.y < 0.0, "up on the stick goes north (-z)")
	for i in 60:
		v = Pedestrian.step_velocity(v, Vector2(1, 0), true, 1.0 / 60.0)
	near(v.length(), Pedestrian.RUN, 0.001, "runs at RUN speed")
	for i in 60:
		v = Pedestrian.step_velocity(v, Vector2.ZERO, false, 1.0 / 60.0)
	eq(v, Vector2.ZERO, "stops when the stick is released")
	v = Pedestrian.step_velocity(Vector2.ZERO, Vector2(3, 4), false, 10.0)
	near(v.length(), Pedestrian.WALK, 0.001, "a stick pushed past 1 does not walk faster")


func test_parking_spots() -> void:
	var chunk := {"roads": [
		{"kind": "street", "width": 10, "points": [[0, 0], [200, 0]]},
		{"kind": "alley", "width": 5, "points": [[0, 20], [200, 20]]},
		{"kind": "street", "width": 10, "points": [[0, 50], [20, 50]]},
	]}
	var spots := Parking.spots(chunk, "3_4", 50)
	check(spots.size() >= 2, "cars along the long street (%d)" % spots.size())
	for s in spots:
		var p: Vector3 = s["position"]
		near(absf(p.z), 5.0 - Parking.CURB_OFFSET, 0.01, "by the curb")
		check(p.x >= Parking.JUNCTION_CLEARANCE - 0.01 and p.x <= 200.0 - Parking.JUNCTION_CLEARANCE + 0.01, "away from junctions")
		var d := Vector2(-sin(s["heading"]), -cos(s["heading"]))
		near(absf(d.x), 1.0, 0.001, "parked along the road")
	eq(Parking.spots(chunk, "3_4", 50), spots, "the same spots every time")
	check(Parking.spots(chunk, "3_4", 1).size() == 1, "capped")


func test_parking_amounts() -> void:
	var chunk := {"roads": [
		{"kind": "street", "width": 10, "points": [[0, 0], [300, 0]]},
		{"kind": "alley", "width": 4.5, "oneway": true, "points": [[0, 20], [300, 20]]},
		{"kind": "alley", "width": 4.5, "oneway": false, "points": [[0, 40], [300, 40]]},
		{"kind": "alley", "width": 3.0, "oneway": true, "points": [[0, 60], [300, 60]]},
	]}
	var few := Parking.spots(chunk, "3_4", -1, "few")
	var normal := Parking.spots(chunk, "3_4")
	var many := Parking.spots(chunk, "3_4", -1, "many")
	check(few.size() <= normal.size() and normal.size() < many.size(),
			"more spots with more vehicles (%d, %d, %d)" % [few.size(), normal.size(), many.size()])
	check((few + normal).all(func(s): return not s["narrow"]), "narrow streets only on MANY")
	var narrow := many.filter(func(s): return s["narrow"])
	check(not narrow.is_empty(), "two-wheeler spots in the narrow one-way alley")
	for s in narrow:
		near(absf(s["position"].z - 20.0), 2.25 - Parking.NARROW_CURB_OFFSET, 0.01, "one-way, wide enough, by the curb")
