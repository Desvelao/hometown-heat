class_name PursuitDriver
extends RefCounted
## Drives a police car after a target: along the road network when far (route replanned every few
## seconds), straight at it when close. It pulls up next to the target, or rams it when `ram` is set (the police
## rule, Police.rams: from 4 stars at a car, 5 at a person on foot).
## Backs off and tries again when it gets stuck against something.

const DIRECT := 45.0 ## metres: closer than this it leaves the roads and goes straight for the target
const REPLAN := 2.0
const STOP_AT := 8.0 ## metres from the target when not ramming
const STUCK_TIME := 1.2
const REVERSE_TIME := 1.0

var graph: RoadGraph
var ram := false
var _route: Array[int] = []
var _leg := 0
var _path: Array = []
var _s := 0.0
var _replan := 0.0
var _stuck := 0.0
var _reversing := 0.0
var _last_steer := 0.0


func _init(p_graph: RoadGraph) -> void:
	graph = p_graph


func update(car: Car, target: Vector3, target_velocity: Vector3, dt: float) -> DriveInput:
	return drive(Vector2(car.global_position.x, car.global_position.z), car.model.heading, car.model.speed(),
			car.def.max_speed, Vector2(target.x, target.z), Vector2(target_velocity.x, target_velocity.z), dt)


## As `update`, from the car's numbers alone (ground x/z), so tests need no car.
func drive(pos: Vector2, heading: float, speed: float, max_speed: float, goal: Vector2, goal_velocity: Vector2,
		dt: float) -> DriveInput:
	if _reversing > 0.0:
		_reversing -= dt
		return DriveInput.make(0.0, -_last_steer, 1.0)
	var dist := pos.distance_to(goal)
	var want := max_speed * 0.85
	var aim := goal
	if dist < DIRECT or graph == null or graph.is_empty():
		aim = goal + goal_velocity * clampf(dist / 25.0, 0.0, 0.8)
		if not ram:
			want = 0.0 if dist < STOP_AT else minf(want, (dist - STOP_AT) * 1.2 + 2.0)
		_route.clear()
	else:
		_replan -= dt
		if _replan <= 0.0 or _route.is_empty():
			_replan = REPLAN
			_route = graph.route(pos, goal)
			_leg = 0
			_s = 0.0
			if not _route.is_empty():
				_path = graph.path(_route[0], 0.0)
		if not _route.is_empty():
			_s = RoadGraph.project(_path, pos, _s)
			if _s > RoadGraph.length(_path) - 2.0 and _leg < _route.size() - 1:
				_leg += 1
				_path = graph.path(_route[_leg], 0.0)
				_s = RoadGraph.project(_path, pos, 0.0)
			var look := maxf(6.0, speed * 0.6)
			aim = RoadGraph.sample(_path, _s + look)[0]
			var now: Vector2 = RoadGraph.sample(_path, _s)[1]
			var later: Vector2 = RoadGraph.sample(_path, _s + 14.0)[1]
			if absf(now.angle_to(later)) > 0.7:
				want = minf(want, 9.0)
	var steer := AiDriver.steer_towards(pos, heading, aim)
	_last_steer = steer
	var tb := AiDriver.speed_input(speed, want)
	if want > 3.0 and speed < 0.6:
		_stuck += dt
		if _stuck > STUCK_TIME:
			_stuck = 0.0
			_reversing = REVERSE_TIME
	else:
		_stuck = 0.0
	return DriveInput.make(tb.x, steer, tb.y)
