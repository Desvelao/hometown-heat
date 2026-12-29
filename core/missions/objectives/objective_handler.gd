class_name ObjectiveHandler
extends RefCounted
## One running objective: MissionDirector makes one per step (and one per child of a group). It owns what it
## puts in the world (markers, people, cars); the director keeps the mission car and the mission's rules.
## Set `done` to pass it, call fail() to fail it; the director reads both after tick().

var md: MissionDirector
var o: Dictionary
var target := Vector3.ZERO
var raw := Vector3.INF ## the anchor behind `target` (INF: none)
var time_left := -1.0
var done := false
var failure := "" ## why it failed, "" while it has not
var timed_out := false ## it failed by the clock: an optional objective is skipped, not failed
var markers: Array[Node3D] = []
var owned: Array[Node] = [] ## freed when the mission ends
var hostiles: Array[Pedestrian] = []


func setup(p_md: MissionDirector, p_o: Dictionary) -> ObjectiveHandler:
	md = p_md
	o = p_o
	return self


## Resolves the place, starts the objective and its clock. "" or why it cannot be done here.
func begin() -> String:
	var from: Vector3 = md.world.player_body().global_position
	if o.has("place"):
		var ctx := md.context(from)
		var spot = Places.resolve(o["place"], ctx)
		if spot == null:
			return "NO PLACE FOR THIS JOB HERE"
		target = spot
		raw = ctx.get("raw", Vector3.INF)
	start()
	if failure != "":
		return failure
	if str(o.get("time", "")) == "auto":
		time_left = auto_time(from) * float(o.get("time_scale", 1.0))
	elif o.has("time"):
		time_left = float(o["time"])
	return ""


func start() -> void:
	pass


func tick(dt: float) -> void:
	if time_left >= 0.0:
		time_left -= dt
		if time_left <= 0.0:
			on_timeout()
			if failure != "":
				return
	update(dt)


func update(_dt: float) -> void:
	pass


func on_timeout() -> void:
	timed_out = true
	fail("OUT OF TIME")


## Something the game reports: "car_hit" {car, impact}, "knocked" ped, "service" kind, "crime" kind.
func on_event(_kind: String, _value: Variant) -> void:
	pass


## A "service" objective asking for this: the respray shop takes a car it would otherwise leave alone.
func wants_service(_kind: String) -> bool:
	return false


func fail(reason: String) -> void:
	if failure == "":
		failure = reason


func auto_time(from: Vector3) -> float:
	return Objectives.auto_time(md.graph, from, target)


func hud_text() -> String:
	var t := str(o.get("text", ""))
	# "{brake}"-style tokens name the control the player really uses (lessons of the driving school).
	if t.contains("{") and md.world.has_method("fill_controls"):
		return md.world.fill_controls(t)
	return t


func hud_time() -> float:
	return time_left


## Vector3 the arrow points at, or null.
func hud_target() -> Variant:
	return target


func thugs() -> Array[Pedestrian]:
	return hostiles


## Cars of this objective the player may get into.
func cars() -> Array[Car]:
	return []


## The objective is over (passed): take down what only mattered while it ran.
func leave() -> void:
	clear_markers()


## The mission is over: take down everything.
func cleanup(_failed: bool) -> void:
	leave()
	free_hostiles()
	for n in owned:
		if is_instance_valid(n):
			n.queue_free()
	owned.clear()


# --- helpers ------------------------------------------------------------------------------------------

func me() -> CharacterBody3D:
	return md.world.player_body()


func flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func mark(at: Vector3, radius: float, label: String = "") -> MissionMarker:
	var m := MissionMarker.new()
	m.radius = radius
	m.label = label
	md.add_child(m)
	m.global_position = at
	m.reset_physics_interpolation()
	markers.append(m)
	return m


## A small marker that rides on a car or a person.
func mark_on(node: Node3D) -> MissionMarker:
	var m := MissionMarker.new()
	m.radius = 3.0
	node.add_child(m)
	markers.append(m)
	return m


func clear_markers() -> void:
	for m in markers:
		if is_instance_valid(m):
			m.queue_free()
	markers.clear()


func spawn_car(node_name: String, default_class: String) -> Car:
	var c := Car.new()
	c.name = node_name
	md.add_child(c)
	c.configure(md.world.vehicles_by_id(str(o.get("class", default_class))))
	return c


## A car parked along the road at `target` (moved along it off other cars).
func park_car(node_name: String, default_class: String) -> Car:
	var c := spawn_car(node_name, default_class)
	var dir := md.road_dir(target)
	target = md.free_spot(target, dir)
	c.place(target + Vector3.UP * 0.6, atan2(-dir.x, -dir.y))
	return c


func spawn_person(node_name: String, at: Vector3, shirt: Color, tag: String = "") -> Pedestrian:
	var p := Pedestrian.new()
	p.name = node_name
	p.shirt = shirt
	md.add_child(p)
	p.place(at)
	if tag != "":
		var label := PropBuilder._label(tag.to_upper(), 60, shirt)
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.position.y = 2.6
		p.add_child(label)
	return p


func spawn_thug(node_name: String, at: Vector3, weapon: String = "pistol") -> Pedestrian:
	var t := spawn_person(node_name, at, Color("#3a1a2a"))
	t.arsenal.give(weapon, -1)
	hostiles.append(t)
	return t


## Puts a car `ahead` metres along a planned route (RouteDriver.plan) and returns the driver that follows the
## rest of it from there.
func on_route(car: Car, route: Dictionary, ahead: float) -> RouteDriver:
	var lanes: Array[int] = route["lanes"].duplicate()
	var s := float(route["s"]) + ahead
	while lanes.size() > 1 and s > RoadGraph.length(md.graph.path(lanes[0], 0.0)):
		s -= RoadGraph.length(md.graph.path(lanes.pop_front(), 0.0))
	var driver := RouteDriver.new(md.graph, lanes, s, md.rng)
	var pose: Array = driver.pose(s)
	var at := Vector3(pose[0].x, 0.6, pose[0].y)
	md.world.traffic.clear_spot(at)
	car.place(at, atan2(-pose[1].x, -pose[1].y))
	return driver


## The input for a car on a route this frame; traffic it is wedged against goes.
func steer(car: Car, driver: RouteDriver, dt: float) -> DriveInput:
	var inp := driver.update(car, [], dt)
	if driver.jammed:
		md.world.traffic.clear_way(car)
	return inp


## The cars this objective drives: traffic brakes for them.
func driven() -> Array[Car]:
	return []


## Stops a car the objective was driving: without a new input it would keep the last one.
func halt(car: Variant) -> void:
	if is_instance_valid(car) and not car.wrecked:
		car.input = DriveInput.make(0.0, 0.0, 0.0, true)


func standing() -> int:
	var n := 0
	for t in hostiles:
		if not t.knocked:
			n += 1
	return n


func free_hostiles() -> void:
	for t in hostiles:
		if is_instance_valid(t):
			t.queue_free()
	hostiles.clear()
