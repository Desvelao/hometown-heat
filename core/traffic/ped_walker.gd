class_name PedWalker
extends RefCounted
## Walks a Pedestrian along the sidewalks of the road network, turning at random at corners; or makes it
## flee from a danger for a while (then the traffic manager removes it once it is out of the way).

const FLEE_TIME := 6.0

var graph: RoadGraph
var lane := 0
var s := 0.0
var fleeing := 0.0
var flee_from := Vector3.ZERO
var done := false
var pace := 0.55 ## share of the walking (or running) speed: strolling by default
var run := false ## street events: thieves run along the sidewalks
var _path: Array
var _rng: RandomNumberGenerator


func _init(p_graph: RoadGraph, p_lane: int, p_s: float, rng: RandomNumberGenerator) -> void:
	graph = p_graph
	_rng = rng
	_set_lane(p_lane)
	s = p_s


func _set_lane(l: int) -> void:
	lane = l
	_path = graph.path(l, graph.walk_offset(l))


func pose(at: float) -> Array:
	return RoadGraph.sample(_path, at)


func scare(from: Vector3) -> void:
	fleeing = FLEE_TIME
	flee_from = from


func update(ped: Pedestrian, dt: float) -> void:
	var out := step(Vector3(ped.global_position.x, ped.global_position.y, ped.global_position.z), dt)
	ped.move = out["move"]
	ped.running = out["running"]


## What someone at `pos` does: {move: Vector2 (x east, y south), running: bool}. No node, so tests need none.
func step(pos3: Vector3, dt: float) -> Dictionary:
	if fleeing > 0.0:
		fleeing -= dt
		var away := Vector2(pos3.x - flee_from.x, pos3.z - flee_from.z)
		if fleeing <= 0.0:
			done = true
		return {"move": away.normalized() if away.length() > 0.1 else Vector2.UP, "running": true}
	if done: # fled or at a dead end: waits to be removed once out of the way
		return {"move": Vector2.ZERO, "running": false}
	var pos := Vector2(pos3.x, pos3.z)
	s = RoadGraph.project(_path, pos, s)
	if s > RoadGraph.length(_path) - 0.8:
		var options := graph.next_walk_lanes(lane)
		if options.is_empty():
			done = true
			return {"move": Vector2.ZERO, "running": false}
		_set_lane(options[_rng.randi() % options.size()])
		s = RoadGraph.project(_path, pos, 0.0)
	var target: Vector2 = pose(s + 2.0)[0]
	return {"move": (target - pos).normalized() * pace, "running": run}
