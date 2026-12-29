class_name RouteDriver
extends AiDriver
## Drives a planned way along the lanes (an escorted van, a rival racer): AiDriver's lane keeping and cornering,
## but each junction takes the next lane of the route. Stuck against something, it backs off and tries again,
## and in the end moves itself along the route. The plan keeps to one-way streets, or it would meet the traffic
## head-on; only where no legal way exists does it go against them.

const JAM_TIME := 2.0 ## seconds wanting to move but still
const REVERSE_TIME := 1.0
const JAMS := 3 ## after this many in one spot it moves itself on
const SKIP := 10.0 ## metres it moves itself

var queue: Array[int] = [] ## lanes still to take after `lane`
var cap := 0.0 ## > 0: never faster than this (m/s)
var _jammed := 0.0
var _backing := 0.0
var _jams := 0
var jammed := false ## it has just stalled: whoever owns the car may clear the way
var _jam_at := Vector2.INF


## `route`: lanes from plan(), the first one being where the car is, `p_s` metres along it.
func _init(p_graph: RoadGraph, route: Array[int], p_s: float, rng: RandomNumberGenerator) -> void:
	queue = route.duplicate()
	super(p_graph, queue.pop_front(), p_s, rng)


func _set_lane(l: int) -> void:
	if not queue.is_empty() and queue[0] == l:
		queue.pop_front()
	super(l)
	_next = queue[0] if not queue.is_empty() else -1


func update(car: Car, obstacles: Array, dt: float, sirens: Array = []) -> DriveInput:
	if _backing > 0.0:
		_backing -= dt
		return DriveInput.make(0.0, 0.0, 1.0)
	var inp := super(car, obstacles, dt, sirens)
	if done: # AiDriver gives up for good; a route only ends at its last lane
		if _next < 0 and s > RoadGraph.length(_path) - 1.5:
			return DriveInput.make(0.0, 0.0, 0.0, true)
		done = false
	if cap > 0.0 and car.model.speed() > cap:
		inp.throttle = 0.0
	_jammed = _jammed + dt if inp.throttle > 0.0 and car.model.speed() < 0.5 else 0.0
	jammed = _jammed > JAM_TIME
	if jammed:
		_jammed = 0.0
		var here := Vector2(car.global_position.x, car.global_position.z)
		_jams = _jams + 1 if here.distance_to(_jam_at) < 8.0 else 1
		_jam_at = here
		if _jams >= JAMS:
			_jams = 0
			_move_on(car)
		else:
			_backing = REVERSE_TIME
	return inp


func _move_on(car: Car) -> void:
	s += SKIP
	while s > RoadGraph.length(_path) and _next >= 0:
		s -= RoadGraph.length(_path)
		_set_lane(_next)
	var p: Array = pose(s)
	car.place(Vector3(p[0].x, car.global_position.y + 0.3, p[0].y), atan2(-p[1].x, -p[1].y))


## The forward or backward lane of the road nearest `at` (the forward one).
static func nearest_lane(p_graph: RoadGraph, at: Vector2) -> int:
	var best := 0
	var best_d := INF
	for i in p_graph.edges.size():
		var pts: PackedVector2Array = p_graph.edges[i]["points"]
		for k in range(1, pts.size()):
			var d := Geometry2D.get_closest_point_to_segment(at, pts[k - 1], pts[k]).distance_squared_to(at)
			if d < best_d:
				best_d = d
				best = i * 2
	return best


static func _along(p_graph: RoadGraph, l: int, at: Vector2) -> float:
	return RoadGraph.project(p_graph.path(l, 0.0), at, 0.0)


static func _legal(p_graph: RoadGraph, l: int) -> bool:
	return p_graph.forward(l) or not p_graph.edge_of(l)["oneway"]


## The way on from `l`, `from_s` metres along it, to `to`: {lanes: those after `l`, cost, s: where `to` is on the
## last one}. {} when no road leads there.
static func _onward(p_graph: RoadGraph, l: int, from_s: float, to: Vector2, legal := true) -> Dictionary:
	var goal := nearest_lane(p_graph, to)
	if goal >> 1 == l >> 1 and _along(p_graph, l, to) >= from_s - 5.0:
		return {"lanes": [] as Array[int], "cost": _along(p_graph, l, to) - from_s, "s": _along(p_graph, l, to)}
	var best := {}
	for last in [goal, goal ^ 1]:
		if legal and not _legal(p_graph, last):
			continue
		var entry := p_graph.end_node(last ^ 1)
		var lanes: Array[int] = []
		if p_graph.end_node(l) != entry:
			lanes = p_graph.route(p_graph.nodes[p_graph.end_node(l)], p_graph.nodes[entry], legal)
			if lanes.is_empty():
				continue
		lanes.append(last)
		var cost := RoadGraph.length(p_graph.path(l, 0.0)) - from_s + _along(p_graph, last, to)
		for i in lanes.size() - 1:
			cost += RoadGraph.length(p_graph.path(lanes[i], 0.0))
		if best.is_empty() or cost < float(best["cost"]):
			best = {"lanes": lanes, "cost": cost, "s": _along(p_graph, last, to)}
	if best.is_empty() and legal:
		return _onward(p_graph, l, from_s, to, false)
	return best


## Lanes from `from` through each of `points` in turn, starting on the road nearest `from` in the direction
## that gets there sooner. {lanes, s: metres along the first lane}; lanes past an unreachable point are left out.
## `legal` false: straight there, one-way or not (racers, who run the same streets as the player).
static func plan(p_graph: RoadGraph, from: Vector2, points: Array, legal := true) -> Dictionary:
	var near := nearest_lane(p_graph, from)
	var lanes: Array[int] = [near]
	var start := _along(p_graph, near, from)
	var best := INF
	for l in [near, near ^ 1]:
		if legal and not _legal(p_graph, l):
			continue
		var way := _onward(p_graph, l, _along(p_graph, l, from), points[0], legal)
		if not way.is_empty() and float(way["cost"]) < best:
			best = way["cost"]
			lanes = [l]
			start = _along(p_graph, l, from)
	var at := start
	for p in points:
		var way := _onward(p_graph, lanes.back(), at, p, legal)
		if way.is_empty():
			break
		lanes.append_array(way["lanes"])
		at = way["s"]
	return {"lanes": lanes, "s": start}
