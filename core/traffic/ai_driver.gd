class_name AiDriver
extends RefCounted
## Drives a Car along the road network: follows its lane on the right, picks a random turn at junctions,
## slows for corners and for anything in front of it. Gives the car a DriveInput every physics frame.

const LOOK_MIN := 5.0 ## metres ahead to steer at, more at speed
const CORNER_SPEED := 5.5 ## m/s through sharp turns
const SAFE_GAP := 5.0 ## metres it keeps to whatever is ahead
const SEE_AHEAD := 16.0
const STUCK_TIME := 6.0 ## seconds blocked before it asks to be removed
const STOP_BACK := 7.0 ## metres before the junction centre where it waits at a red light
const AMBER_GO := 10.0 ## closer than this to the stop line on amber it carries on
const SIREN_HEAR := 40.0 ## metres a siren is heard from
const SIREN_PASSED := 6.0 ## metres past before it sets off again
const SIREN_WIDTH := 2.4 ## the widest vehicle with a siren
const MAX_SHIFT := 2.5 ## metres it moves over at most, however wide the road
const PULL_SPEED := 3.0 ## m/s while moving over

var graph: RoadGraph
var lights: TrafficLights ## null: ignores lights (police, fleeing targets)
var lane := 0
var s := 0.0
var done := false ## at a dead end with no way on, or stuck: the traffic manager removes it
var stuck := 0.0
var boost := 1.0 ## speed over the road's own (runners)
var _path: Array
var _shift := 0.0 ## metres right of the lane it is steering, to let a siren past
var _next := -1
var _rng: RandomNumberGenerator


func _init(p_graph: RoadGraph, p_lane: int, p_s: float, rng: RandomNumberGenerator) -> void:
	graph = p_graph
	_rng = rng
	_set_lane(p_lane)
	s = p_s


func _set_lane(l: int) -> void:
	lane = l
	_path = graph.path(l, graph.drive_offset(l))
	var options := graph.next_lanes(l)
	_next = options[_rng.randi() % options.size()] if not options.is_empty() else -1


## Where a car on this lane should be, and which way it should face, `at` metres along.
func pose(at: float) -> Array:
	return RoadGraph.sample(_path, at)


## Steering input towards `target` for a car at `pos` facing `heading` (Godot rotation.y). Pure.
static func steer_towards(pos: Vector2, heading: float, target: Vector2) -> float:
	var to := target - pos
	if to.length() < 0.01:
		return 0.0
	var desired := atan2(-to.x, -to.y)
	var diff := wrapf(desired - heading, -PI, PI)
	return clampf(-diff * 2.0, -1.0, 1.0) # DriveInput: + is right, and turning right lowers the heading


## Throttle/brake towards a target speed. Pure.
static func speed_input(speed: float, target: float) -> Vector2:
	if speed < target - 0.3:
		return Vector2(clampf((target - speed) / 3.0, 0.3, 1.0), 0.0)
	if speed > target + 1.0:
		return Vector2(0.0, clampf((speed - target) / 4.0, 0.2, 1.0))
	return Vector2.ZERO


## What a driver at `pos` going `dir` does about `sirens` ({pos, fwd, speed}): "pull_over" for one coming from
## behind or head-on on its road, "hold" (wait before the junction) for one crossing, else "none". Pure.
static func give_way(pos: Vector2, dir: Vector2, sirens: Array) -> String:
	var out := "none"
	for siren in sirens:
		var rel: Vector2 = siren["pos"] - pos
		if rel.length() > SIREN_HEAR:
			continue
		var fwd: Vector2 = siren["fwd"]
		var aligned := fwd.dot(dir)
		var along := rel.dot(dir)
		if absf(aligned) > 0.7:
			if absf(dir.cross(rel)) < 8.0 and (along < SIREN_PASSED if aligned > 0.0 else along > -SIREN_PASSED):
				return "pull_over"
		elif float(siren["speed"]) > 2.0 and rel.dot(fwd) < 0.0:
			out = "hold"
	return out


## How far right of its lane a car `width` wide can move to let a siren by; -1 when the road is too narrow
## for one to get past. `strip_clear`: nothing is parked alongside.
static func pull_shift(road_width: float, lane_offset: float, width: float, strip_clear: bool) -> float:
	var half := road_width / 2.0
	var strip := RoadGraph.PARKING_STRIP if road_width >= RoadGraph.PARKING_TWO_WAY and not strip_clear else 0.0
	var offset := clampf(half - strip - width / 2.0 - 0.2, lane_offset, lane_offset + MAX_SHIFT)
	if half + offset - width / 2.0 < SIREN_WIDTH + 0.3:
		return -1.0
	return offset - lane_offset


## `obstacles`: world positions of cars and people this car must not hit (itself excluded).
func update(car: Car, obstacles: Array, dt: float, sirens: Array = []) -> DriveInput:
	var pos := Vector2(car.global_position.x, car.global_position.z)
	s = RoadGraph.project(_path, pos, s)
	var length := RoadGraph.length(_path)
	if s > length - 1.5:
		if _next < 0:
			done = true
			return DriveInput.make(0.0, 0.0, 1.0)
		_set_lane(_next)
		s = RoadGraph.project(_path, pos, 0.0)
		length = RoadGraph.length(_path)
	var speed := car.model.speed()
	var look := maxf(LOOK_MIN, speed * 0.6)
	var here: Array = pose(s)
	var dir_now: Vector2 = here[1]
	var side := Vector2(-dir_now.y, dir_now.x) # the right of the lane
	var siren := give_way(pos, dir_now, sirens)
	var shift := -1.0
	if siren == "pull_over":
		var strip_clear := not obstacles.any(func(o):
			var rel := Vector2(o.x, o.z) - pos
			return rel.dot(dir_now) > -4.0 and rel.dot(dir_now) < SEE_AHEAD and rel.dot(side) > 1.0 and rel.dot(side) < 4.5)
		shift = pull_shift(graph.edge_of(lane)["width"], graph.drive_offset(lane), car.def.size.x, strip_clear)
	_shift = move_toward(_shift, maxf(shift, 0.0), 2.0 * dt)
	var target: Vector2 = _ahead(s + look, length) + side * _shift
	var steer := steer_towards(pos, car.model.heading, target)

	var want := graph.speed(lane) * boost
	var dir_later: Vector2 = _ahead_dir(s + 12.0, length)
	if absf(dir_now.angle_to(dir_later)) > 0.6:
		want = minf(want, CORNER_SPEED)
	var to_stop := length - s - STOP_BACK
	if siren == "hold" and to_stop > -1.0 and to_stop < 35.0:
		want = minf(want, maxf(0.0, to_stop * 0.7))
	if shift >= 0.0:
		var moved_over: bool = (pos - here[0]).dot(side) > shift - 0.4
		want = 0.0 if moved_over else minf(want, PULL_SPEED)
	# With no room to be passed it drives on, red light or not, rather than block the way.
	if lights != null and not (siren == "pull_over" and shift < 0.0):
		var light := lights.light_for_lane(lane)
		if (light == "red" or (light == "amber" and to_stop > AMBER_GO)) and to_stop > -1.0 and to_stop < 35.0:
			want = minf(want, maxf(0.0, to_stop * 0.7))
			stuck = 0.0
	var fwd := car.model.forward()
	var right := car.model.right()
	for o in obstacles:
		var rel := Vector2(o.x, o.z) - pos
		var ahead := rel.dot(fwd)
		if ahead > 0.5 and ahead < SEE_AHEAD and absf(rel.dot(right)) < 2.2:
			want = minf(want, maxf(0.0, (ahead - SAFE_GAP) * 0.8))
	var tb := speed_input(speed, want)
	# Stuck: it wants to go but cannot. Waiting at a light or behind a car (want low) never counts.
	if want > 2.0 and speed < 0.5 and siren == "none":
		stuck += dt
		if stuck > STUCK_TIME:
			done = true
	else:
		stuck = 0.0
	return DriveInput.make(tb.x, steer, tb.y)


func _ahead(at: float, length: float) -> Vector2:
	if at <= length or _next < 0:
		return pose(at)[0]
	return RoadGraph.sample(graph.path(_next, graph.drive_offset(_next)), at - length)[0]


func _ahead_dir(at: float, length: float) -> Vector2:
	if at <= length or _next < 0:
		return pose(at)[1]
	return RoadGraph.sample(graph.path(_next, graph.drive_offset(_next)), at - length)[1]
