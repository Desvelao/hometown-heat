class_name Objectives
extends RefCounted
## Pure checks and builders behind the mission objective types (unit-tested); MissionDirector wires them
## to the world.

const DRIVE_SPEED := 8.0 ## m/s assumed for "auto" time limits, plus slack


static func reached(pos: Vector3, target: Vector3, radius: float) -> bool:
	return Vector2(pos.x - target.x, pos.z - target.z).length() <= radius


## "ok", "spotted" (closer than min) or "lost" (farther than max) while tailing a target.
static func tail_state(distance: float, min_d: float, max_d: float) -> String:
	if distance < min_d:
		return "spotted"
	if distance > max_d:
		return "lost"
	return "ok"


static func deliver_ok(condition: float, min_condition: float) -> bool:
	return condition >= min_condition


## Progress of a "wait": it builds while inside and starts over on leaving.
static func wait_progress(progress: float, inside: bool, dt: float) -> float:
	return progress + dt if inside else 0.0


## What one frame adds to a "stunt": metres or seconds of drifting.
static func stunt_gain(unit: String, drifting: bool, speed: float, dt: float) -> float:
	if not drifting:
		return 0.0
	return dt if unit == "seconds" else speed * dt


## Whether a "rampage" for `what` (cars, people, any) counts a `kind` (cars, people).
static func rampage_counts(what: String, kind: String) -> bool:
	return what == "any" or what == kind


## Metres a frame adds to a "drill" reverse: only real reversing counts (forward speed below -1 m/s).
static func reverse_gain(forward_speed: float, dt: float) -> float:
	return -forward_speed * dt if forward_speed < -1.0 else 0.0


## One frame of the "brake_stop" drill: `st` is [armed, seconds since it slowed]. It arms at `amount` m/s, then
## the car must stop (under 0.5 m/s) within `window` seconds of dropping below that; too slow and it starts over.
## Returns [armed, seconds, done].
static func brake_stop_step(st: Array, speed: float, amount: float, dt: float, window: float = 6.0) -> Array:
	var armed: bool = st[0]
	var t: float = st[1]
	if not armed:
		return [speed >= amount, 0.0, false]
	if speed < 0.5:
		return [true, t, true]
	if speed < amount - 1.0:
		t += dt
		if t > window:
			return [false, 0.0, false]
	return [true, t, false]


## One frame of the "handbrake_turn" drill: `st` is [turned radians, seconds]. The heading change while the car
## slides adds up; 150 degrees within 3 s is a turn. Returns [turned, seconds, done].
static func turn_step(st: Array, heading_change: float, drifting: bool, dt: float) -> Array:
	var turned: float = st[0]
	var t: float = st[1]
	if turned == 0.0 and not drifting:
		return [0.0, 0.0, false]
	t += dt
	if drifting:
		turned += heading_change
	if absf(turned) >= deg_to_rad(150.0):
		return [0.0, 0.0, true]
	if t > 3.0:
		return [0.0, 0.0, false]
	return [turned, t, false]


## A runner is boxed in: all but stopped with the player right there.
static func boxed_in(speed: float, distance: float) -> bool:
	return speed < 1.5 and distance < 9.0


## A follower has lost sight of the player: too far, or something in the way.
static func shaken(distance: float, max_d: float, visible: bool) -> bool:
	return distance > max_d or not visible


## Whether a mission's "bonus" conditions held. `condition` is the mission car's (1.0 without one).
static func bonus_earned(bonus: Dictionary, elapsed: float, condition: float, got_wanted: bool) -> bool:
	if bonus.is_empty():
		return false
	if bonus.has("time") and elapsed > float(bonus["time"]):
		return false
	if condition < float(bonus.get("min_condition", 0.0)):
		return false
	return not (bonus.get("no_wanted", false) and got_wanted)


## Seconds for an "auto" time limit from `from` to `to`: the road route at DRIVE_SPEED, with slack.
static func auto_time(graph: RoadGraph, from: Vector3, to: Vector3) -> float:
	var length := Vector2(from.x - to.x, from.z - to.z).length() * 1.3
	if graph != null and not graph.is_empty():
		var route := graph.route(Vector2(from.x, from.z), Vector2(to.x, to.z))
		if not route.is_empty():
			length = 0.0
			for lane in route:
				length += RoadGraph.length(graph.path(lane, 0.0))
	return ceilf(length / DRIVE_SPEED * 1.4 + 20.0)


## Race checkpoints: a random drive along the road network from the node nearest `from`, one every
## `spacing` metres, no U-turns unless at a dead end.
static func race_checkpoints(graph: RoadGraph, from: Vector3, count: int, spacing: float, rng: RandomNumberGenerator) -> Array[Vector3]:
	var out: Array[Vector3] = []
	if graph == null or graph.is_empty():
		return out
	var node := graph.nearest_node(Vector2(from.x, from.z))
	var lanes: Array = graph.walk_out.get(node, [])
	if lanes.is_empty():
		return out
	var lane: int = lanes[rng.randi() % lanes.size()]
	var carry := 0.0
	var guard := 0
	while out.size() < count and guard < 200:
		guard += 1
		var p := graph.path(lane, 0.0)
		var length := RoadGraph.length(p)
		var s := spacing - carry
		while s <= length and out.size() < count:
			var at: Vector2 = RoadGraph.sample(p, s)[0]
			out.append(Vector3(at.x, 0.0, at.y))
			s += spacing
		carry = length - (s - spacing)
		var nxt := graph.next_walk_lanes(lane)
		if nxt.is_empty():
			break
		lane = nxt[rng.randi() % nxt.size()]
	return out


## Gates of an RC course: `count` points on a ring of `radius` metres around `centre`, each snapped to the nearest
## road point the toy can drive to within `reach` metres of `centre` (its radio range). Gates too close to the one
## before are left out.
static func rc_course(graph: RoadGraph, centre: Vector3, count: int, radius: float, rng: RandomNumberGenerator,
		reach: float = RemoteSession.RANGE["rc"] * 0.85) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var points := Places.reachable_points(graph, centre, reach)
	if points.is_empty() or count <= 0:
		return out
	var start := rng.randf() * TAU
	for i in count:
		var a := start + TAU * float(i) / float(count)
		var wish := centre + Vector3(cos(a), 0.0, sin(a)) * radius
		var at := points[0]
		for q in points:
			if Vector2(q.x - wish.x, q.z - wish.z).length_squared() < Vector2(at.x - wish.x, at.z - wish.z).length_squared():
				at = q
		if not out.is_empty() and Vector2(at.x - out[-1].x, at.z - out[-1].z).length() < 12.0:
			continue
		out.append(at)
	return out


const EXTINGUISH_TIME := 3.0 ## seconds in range of a fire to put it out
const EXTINGUISH_RANGE := 14.0 ## metres from the fire truck


## What one frame adds to the progress of putting a fire out: it builds in range and falls back out of it.
static func extinguish_progress(progress: float, in_range: bool, dt: float) -> float:
	return minf(EXTINGUISH_TIME, progress + dt) if in_range else maxf(0.0, progress - dt * 0.5)
