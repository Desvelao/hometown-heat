extends "res://tests/test_case.gd"

const GRID := {
	"nodes": [[0, 0], [100, 0], [100, 100], [0, 100]],
	"edges": [
		{"a": 0, "b": 1, "kind": "street", "width": 8, "oneway": true, "points": [[0, 0], [100, 0]]},
		{"a": 1, "b": 2, "kind": "street", "width": 8, "oneway": true, "points": [[100, 0], [100, 100]]},
		{"a": 2, "b": 3, "kind": "street", "width": 8, "oneway": true, "points": [[100, 100], [0, 100]]},
	],
}


func test_route_ignores_one_way_for_police() -> void:
	var g := RoadGraph.from_dict(GRID)
	var r := g.route(Vector2(0, 100), Vector2(0, 0))
	eq(r, [5, 3, 1] as Array[int], "back along the one-way loop: 3 -> 2 -> 1 -> 0")
	eq(g.route(Vector2(1, 1), Vector2(2, 2)), [] as Array[int], "same node: no route")


func test_wanted_cools_only_unseen() -> void:
	var w := Wanted.new()
	w.report("hit_police_car")
	eq(w.stars, 2, "ramming the police: two stars")
	w.tick(Wanted.COOL_DOWN * 3.0, true)
	eq(w.stars, 2, "no cooling down while the police can see you")
	w.tick(Wanted.COOL_DOWN + 0.1, false)
	eq(w.stars, 1, "out of sight: a star drops")


func test_cars_ram_only_from_four_stars() -> void:
	eq(Police.rams(3, false), false, "3 stars: no ramming a car")
	eq(Police.rams(3, true), false, "3 stars: no running over a person")
	eq(Police.rams(4, false), true, "4 stars ram a car")
	eq(Police.rams(4, true), false, "4 stars do not run over a person on foot")
	eq(Police.rams(5, true), true, "5 stars do")


func test_damage_and_police_counts() -> void:
	eq(Car.damage_for(3.0), 0.0, "a nudge does no damage")
	near(Car.damage_for(14.0), 40.0, 0.001, "a 14 m/s crash")
	eq(Police.cars_for(0), 0, "no stars, no police")
	check(Police.cars_for(1) == 1 and Police.cars_for(5) > Police.cars_for(2), "more police for more stars")


func test_view_cone() -> void:
	var eye := Vector2.ZERO
	var ahead := Vector2(0, -1)
	check(Police.in_cone(eye, ahead, Vector2(0, -50)), "straight ahead is seen")
	check(not Police.in_cone(eye, ahead, Vector2(0, 50)), "behind is not seen")
	check(not Police.in_cone(eye, ahead, Vector2(50, -5)), "off to the side is not seen")
	check(Police.in_cone(eye, ahead, Vector2(0, Police.CLOSE - 1.0)), "right behind, but close: seen")
	check(not Police.in_cone(eye, ahead, Vector2(0, -Police.SIGHT - 1.0)), "too far")


func test_search_zone() -> void:
	var w := Wanted.new()
	w.report("hit_police_car")
	w.spot(Vector2(100, 100))
	near(w.search_radius(), Wanted.SEARCH_BASE + 2.0 * Wanted.SEARCH_PER_STAR, 0.001, "radius grows with stars")
	check(w.in_search(Vector2(110, 100)), "inside the circle")
	check(not w.in_search(Vector2(100 + w.search_radius() + 1.0, 100)), "outside the circle")
	w.tick(Wanted.COOL_DOWN + 0.1, w.in_search(Vector2(110, 100)))
	eq(w.stars, 2, "inside the zone the stars hold")
	w.tick(Wanted.COOL_DOWN + 0.1, w.in_search(Vector2(900, 100)))
	eq(w.stars, 1, "outside it and unseen: a star drops")
	w.clear()
	check(not w.in_search(Vector2(100, 100)), "no stars, no zone")


func test_wanted_set_stars_goes_both_ways() -> void:
	var w := Wanted.new()
	w.set_stars(4)
	eq([w.stars, w.heat], [4, Wanted.STAR_HEAT[3]], "up to four")
	w.set_stars(1)
	eq(w.stars, 1, "down to one")
	w.set_stars(0)
	eq([w.stars, w.heat], [0, 0.0], "cleared")
	w.set_stars(9)
	eq(w.stars, 5, "five at most")


func test_a_passed_roadblock_makes_way() -> void:
	var north := Vector2(0, -15)
	check(not Police.passed(Vector2(0, -100), Vector2.ZERO, north), "one ahead stays")
	check(not Police.passed(Vector2(0, 30), Vector2.ZERO, north), "one just behind stays: still in view")
	check(Police.passed(Vector2(0, 80), Vector2.ZERO, north), "one well behind goes")
	check(not Police.passed(Vector2(0, 80), Vector2.ZERO, Vector2.ZERO), "a player standing still leaves it")


func test_pursuit_pulls_up_or_rams() -> void:
	var g := RoadGraph.from_dict(GRID)
	var north := 0.0 # heading towards -z
	var near_target := Vector2(0, -PursuitDriver.STOP_AT + 1.0)
	var polite := PursuitDriver.new(g).drive(Vector2.ZERO, north, 5.0, 30.0, near_target, Vector2.ZERO, 0.1)
	check(polite.throttle == 0.0 and polite.brake > 0.0, "inside STOP_AT it brakes")
	var rammer := PursuitDriver.new(g)
	rammer.ram = true
	var hard := rammer.drive(Vector2.ZERO, north, 5.0, 30.0, near_target, Vector2.ZERO, 0.1)
	check(hard.throttle > 0.0 and hard.brake == 0.0, "ramming, it keeps its foot down")


func test_nearest_lane() -> void:
	var g := RoadGraph.from_dict(GRID)
	eq(RouteDriver.nearest_lane(g, Vector2(50, 3)), 0, "the road along the top")
	eq(RouteDriver.nearest_lane(g, Vector2(97, 50)), 2, "the one down the side")


func test_which_crime_hurting_someone_is() -> void:
	eq(CrimeRules.for_person(false, false, false), "hit_pedestrian", "a passer-by")
	eq(CrimeRules.for_person(true, false, false), "hurt_police", "an officer")
	eq(CrimeRules.for_person(false, true, false), "", "a thug or a hostile")
	eq(CrimeRules.for_person(true, false, true), "", "nobody hurt")


func test_pursuit_backs_off_when_stuck_then_tries_again() -> void:
	var d := PursuitDriver.new(RoadGraph.from_dict(GRID))
	var far := Vector2(0, -30)
	var reversed_at := -1
	var forward_again := false
	for i in 60:
		var inp := d.drive(Vector2.ZERO, 0.0, 0.0, 30.0, far, Vector2.ZERO, 0.1) # wants to go, does not move
		if reversed_at < 0 and inp.brake == 1.0 and inp.throttle == 0.0:
			reversed_at = i
		elif reversed_at >= 0 and inp.throttle > 0.0:
			forward_again = true
	check(reversed_at >= int(PursuitDriver.STUCK_TIME / 0.1), "it reverses once stuck long enough (%d)" % reversed_at)
	check(forward_again, "and drives on again")


func test_pursuit_goes_straight_when_close() -> void:
	var g := RoadGraph.from_dict(GRID)
	var near_one := PursuitDriver.new(g)
	near_one.drive(Vector2(0, 0), 0.0, 5.0, 30.0, Vector2(20, 0), Vector2.ZERO, 0.1)
	check(near_one._route.is_empty(), "under DIRECT metres: no route")
	var far_one := PursuitDriver.new(g)
	far_one.drive(Vector2(0, 0), 0.0, 5.0, 30.0, Vector2(100, 100), Vector2.ZERO, 0.1)
	check(not far_one._route.is_empty(), "far: along the roads")
