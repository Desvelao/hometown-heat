extends "res://tests/test_case.gd"

const GRID := {
	"nodes": [[0, 0], [100, 0], [100, 100], [0, 100]],
	"edges": [
		{"a": 0, "b": 1, "kind": "street", "width": 8, "oneway": false, "points": [[0, 0], [100, 0]]},
		{"a": 1, "b": 2, "kind": "street", "width": 8, "oneway": true, "points": [[100, 0], [100, 100]]},
		{"a": 2, "b": 3, "kind": "avenue", "width": 12, "oneway": false, "points": [[100, 100], [0, 100]]},
	],
}


func test_lanes() -> void:
	var g := RoadGraph.from_dict(GRID)
	eq(g.out_lanes[0], [0], "node 0: the forward lane of edge 0")
	eq(g.out_lanes[1].size(), 2, "node 1: back along edge 0 and down the one-way edge 1")
	check(not g.out_lanes.get(2, []).has(3), "nobody drives the one-way edge backwards")
	eq(g.next_lanes(0), [2], "east along edge 0, then the one-way edge (no U-turn)")
	eq(g.next_lanes(2), [4], "then on to the avenue")
	eq(g.next_lanes(4), [5], "a dead end allows the U-turn")


func test_drive_on_the_right() -> void:
	var g := RoadGraph.from_dict(GRID)
	var east: Vector2 = RoadGraph.sample(g.path(0, g.drive_offset(0)), 50.0)[0]
	var west: Vector2 = RoadGraph.sample(g.path(1, g.drive_offset(1)), 50.0)[0]
	near(east.y, 2.0, 0.001, "eastbound keeps to the south side (its right)")
	near(west.y, -2.0, 0.001, "westbound keeps to the north side")
	near(g.drive_offset(2), 0.0, 0.001, "one-way roads use the middle")
	var walk: Vector2 = RoadGraph.sample(g.path(0, g.walk_offset(0)), 50.0)[0]
	near(walk.y, 4.0 + RoadGraph.SIDEWALK, 0.001, "people walk on the sidewalk")


func test_offset_polyline_corner() -> void:
	var pts := RoadGraph.offset_polyline(PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10)]), 1.0)
	check(pts[1].distance_to(Vector2(9, 1)) < 0.01, "inside corner of a right turn (%s)" % pts[1])


func test_ai_steering_and_speed() -> void:
	check(AiDriver.steer_towards(Vector2.ZERO, 0.0, Vector2(5, -10)) > 0.0, "target ahead-right: steer right (+)")
	check(AiDriver.steer_towards(Vector2.ZERO, 0.0, Vector2(-5, -10)) < 0.0, "ahead-left: steer left (-)")
	near(AiDriver.steer_towards(Vector2.ZERO, 0.0, Vector2(0, -10)), 0.0, 0.001, "straight ahead")
	check(AiDriver.speed_input(0.0, 10.0).x > 0.0, "below the target: throttle")
	check(AiDriver.speed_input(15.0, 5.0).y > 0.0, "above: brake")


func _siren(pos: Vector2, fwd: Vector2, speed := 10.0) -> Array:
	return [{"pos": pos, "fwd": fwd, "speed": speed}]


func test_give_way() -> void:
	var at := Vector2.ZERO
	var east := Vector2.RIGHT
	eq(AiDriver.give_way(at, east, []), "none", "no siren")
	eq(AiDriver.give_way(at, east, _siren(Vector2(-20, 0), east)), "pull_over", "from behind")
	eq(AiDriver.give_way(at, east, _siren(Vector2(20, -4), -east)), "pull_over", "head-on")
	eq(AiDriver.give_way(at, east, _siren(Vector2(10, 0), east)), "none", "already past")
	eq(AiDriver.give_way(at, east, _siren(Vector2(-10, -4), -east)), "none", "gone by the other way")
	eq(AiDriver.give_way(at, east, _siren(Vector2(-60, 0), east)), "none", "too far to hear")
	eq(AiDriver.give_way(at, east, _siren(Vector2(20, -20), Vector2.DOWN)), "hold", "crossing ahead")
	eq(AiDriver.give_way(at, east, _siren(Vector2(20, 20), Vector2.DOWN)), "none", "crossing, going away")
	eq(AiDriver.give_way(at, east, _siren(Vector2(20, -20), Vector2.DOWN, 0.0)), "none", "standing still elsewhere")


func test_pull_shift() -> void:
	near(AiDriver.pull_shift(8.0, 2.0, 1.8, true), 0.9, 0.001, "to the kerb")
	eq(AiDriver.pull_shift(4.0, 0.0, 1.8, true), -1.0, "an alley has no room to be passed")
	var free := AiDriver.pull_shift(12.0, 1.9, 1.8, true)
	check(free > AiDriver.pull_shift(12.0, 1.9, 1.8, false), "further when nothing is parked")


func test_wanted_levels() -> void:
	var w := Wanted.new()
	w.report("steal_car_in_view")
	eq(w.stars, 1, "one crime, one star")
	w.report("hit_pedestrian")
	w.report("hit_pedestrian")
	eq(w.stars, 2, "heat 3: two stars")
	w.report("nonsense")
	eq(w.stars, 2, "unknown crimes add nothing")
	w.tick(Wanted.COOL_DOWN + 0.1)
	eq(w.stars, 1, "a quiet spell drops a star")
	w.tick(Wanted.COOL_DOWN + 0.1)
	eq(w.stars, 0, "and another")
	eq(Wanted.stars_for(15.0), 5, "five stars at most")


func test_drivers_only_see_what_is_near() -> void:
	var all := [Vector3.ZERO, Vector3(10, 0, 0), Vector3(100, 0, 0), Vector3(0, 0, -20)]
	eq(Traffic.near_of(all, 0, Traffic.NOTICE), [Vector3(10, 0, 0), Vector3(0, 0, -20)], "itself and the far one left out")
	eq(Traffic.near_of(all, 2, Traffic.NOTICE), [], "nothing near")


func test_walker_flees_for_a_while_then_stops() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var w := PedWalker.new(RoadGraph.from_dict(GRID), 0, 10.0, rng)
	w.scare(Vector3(0, 0, 0))
	var out := w.step(Vector3(10, 0, 0), 0.1)
	check(out["running"] and out["move"].x > 0.9, "runs away from the danger")
	w.step(Vector3(10, 0, 0), PedWalker.FLEE_TIME)
	check(w.done, "the flight ends")
	eq(w.step(Vector3(20, 0, 0), 0.1)["move"], Vector2.ZERO, "and they stand")


func test_walker_turns_at_the_corner() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2
	var g := RoadGraph.from_dict(GRID)
	var w := PedWalker.new(g, 0, 0.0, rng)
	var end: Vector2 = w.pose(RoadGraph.length(g.path(0, g.walk_offset(0))))[0]
	var out := w.step(Vector3(end.x, 0, end.y), 0.1)
	check(w.lane != 0 and g.next_walk_lanes(0).has(w.lane), "takes one of the ways on (%d)" % w.lane)
	near(out["move"].length(), w.pace, 0.001, "at a stroll")
