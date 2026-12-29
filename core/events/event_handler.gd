class_name EventHandler
extends RefCounted
## One running street event (StreetEvents makes one at a time, data/events.json says which). It owns what it puts
## in the world (people, cars, dropped items) and frees it in cleanup(). Set `outcome` (finish()) to end it:
## "helped" (the player stopped it or brought something back), "kept" (the player kept the loot), "lost" (a race),
## "missed" (it went away or ran out of time). Rewards and crimes go through the director (`se.give`, `se.report`).

const REACH := 1.8 ## metres: walk or drive over a dropped item to take it
const RETURN_REACH := 3.5 ## metres from the owner to hand it back
const KEEP_AWAY := 80.0 ## metres from the owner with the item: kept (events that allow it)
const CATCH := 1.4 ## metres: a runner touched by the player on foot is caught (tag events)
const BAD := Color("#3a1a2a") ## criminals' shirts

var se: StreetEvents
var id := ""
var d: Dictionary
var at := Vector3.ZERO
var time_left := 120.0
var outcome := ""
var people: Array[Pedestrian] = [] ## everyone it spawned
var hostiles: Array[Pedestrian] = [] ## hurting these is no crime (thieves, robbers)
var cars: Array[Car] = []
var nodes: Array[Node] = [] ## markers, items, anything else to free
var items: Array[Dictionary] = [] ## dropped things: {node, owner (Node3D), value, foot (only taken on foot)}
var carrying := {} ## the item the player picked up, {} when none
var hits := {} ## Pedestrian -> times the player hit them (shots, punches, splashes, the car)


func setup(p_se: StreetEvents, p_id: String, p_at: Vector3) -> EventHandler:
	se = p_se
	id = p_id
	d = EventRules.def(p_id)
	at = p_at
	time_left = float(d.get("timeout", 120.0))
	return self


## Puts the event in the world: "" or why it cannot happen here.
func start() -> String:
	return ""


func tick(dt: float) -> void:
	time_left -= dt
	if time_left <= 0.0:
		finish("missed")
		return
	_check_run_over()
	_tick_items()
	if outcome == "":
		update(dt)


func update(_dt: float) -> void:
	pass


## The player hit `p` (shot, punched, splashed or drove into them).
func on_hit(p: Pedestrian) -> void:
	hits[p] = int(hits.get(p, 0)) + 1


## A car crashed into one of ours (the player's car, `impact` m/s).
func on_car_hit(_car: Car, _impact: float) -> void:
	pass


## The player shot one of our cars (the damage is already done).
func on_car_shot(_car: Car) -> void:
	pass


## Where the minimap and the "too far away" check look: the item's owner while one is carried.
func focus() -> Vector3:
	if not carrying.is_empty() and is_instance_valid(carrying["owner"]):
		return carrying["owner"].global_position
	return at


func hud_text() -> String:
	if not carrying.is_empty():
		return tr("BRING IT BACK OR KEEP IT") if d.get("join", false) else tr("BRING IT BACK")
	return ""


func finish(how: String, money: int = 0, text: String = "") -> void:
	if outcome != "":
		return
	outcome = how
	if money > 0:
		se.give(money, text)


func cleanup() -> void:
	for p in people:
		if is_instance_valid(p):
			p.queue_free()
	for c in cars:
		if is_instance_valid(c):
			c.queue_free()
	for n in nodes:
		if is_instance_valid(n):
			n.queue_free()
	people.clear()
	hostiles.clear()
	cars.clear()
	nodes.clear()
	items.clear()
	carrying = {}


# --- what the handlers share ---------------------------------------------------------------------------

func me() -> CharacterBody3D:
	return se.world.player_body()


func on_foot() -> bool:
	return se.world.on_foot()


static func flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func rules() -> ContentRules:
	return se.rules if se.rules != null else ContentRules.full()


## The person is out of it: knocked down, tumbling, or (tag events) hit or touched by the player once.
func down(p: Pedestrian) -> bool:
	if not is_instance_valid(p) or p.knocked:
		return true
	if d.get("tag", false):
		return hits.has(p) or p.stun > 0.0 or (on_foot() and flat(me().global_position, p.global_position) < CATCH)
	return false


func person(node_name: String, pos: Vector3, shirt: Color, tag: String = "") -> Pedestrian:
	var p := Pedestrian.new()
	p.name = node_name
	p.shirt = shirt
	se.add_child(p)
	p.place(_open(pos) + Vector3.UP * 0.2)
	people.append(p)
	if tag != "":
		label(p, tag, shirt)
	return p


## `pos`, or the nearest street spot when it is inside a building (the scene's clear_of_buildings).
func _open(pos: Vector3) -> Vector3:
	return se.world.clear_of_buildings(pos) if se.world.has_method("clear_of_buildings") else pos


func label(on: Node3D, text: String, color: Color, height: float = 2.6) -> Label3D:
	var l := PropBuilder._label(tr(text), 60, color)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.position.y = height
	on.add_child(l)
	return l


func car_at(class_id: String, pos: Vector3, dir: Vector2) -> Car:
	se.world.traffic.clear_spot(pos)
	var c := Car.new()
	c.name = "Event%s%d" % [class_id.capitalize(), se.rng.randi()]
	se.add_child(c)
	c.configure(se.world.vehicles_by_id(class_id))
	c.place(Vector3(pos.x, 0.6, pos.z), atan2(-dir.x, -dir.y))
	cars.append(c)
	return c


## Puts a car `ahead` metres along a planned route (RouteDriver.plan) and returns the driver that follows it from
## there (as ObjectiveHandler.on_route).
func on_route(c: Car, route: Dictionary, ahead: float) -> RouteDriver:
	var lanes: Array[int] = []
	lanes.assign(route["lanes"])
	var s := float(route["s"]) + ahead
	while lanes.size() > 1 and s > RoadGraph.length(se.graph.path(lanes[0], 0.0)):
		s -= RoadGraph.length(se.graph.path(lanes.pop_front(), 0.0))
	var driver := RouteDriver.new(se.graph, lanes, s, se.rng)
	var pose: Array = driver.pose(s)
	var pos := Vector3(pose[0].x, 0.6, pose[0].y)
	se.world.traffic.clear_spot(pos)
	c.place(pos, atan2(-pose[1].x, -pose[1].y))
	return driver


## The traffic lane nearest `pos` and how far along it `pos` lies.
func lane_at(pos: Vector3) -> Array:
	var lane := RouteDriver.nearest_lane(se.graph, Vector2(pos.x, pos.z))
	var p := se.graph.path(lane, se.graph.drive_offset(lane))
	return [lane, RoadGraph.project(p, Vector2(pos.x, pos.z), 0.0)]


func road_dir(pos: Vector3) -> Vector2:
	var la := lane_at(pos)
	return RoadGraph.sample(se.graph.path(la[0], 0.0), la[1])[1]


## A walker on the sidewalk nearest `p`: running away (thieves) or strolling.
func walker_for(p: Pedestrian, running: bool) -> PedWalker:
	var lane := RouteDriver.nearest_lane(se.graph, Vector2(p.global_position.x, p.global_position.z))
	var path := se.graph.path(lane, se.graph.walk_offset(lane))
	var w := PedWalker.new(se.graph, lane, RoadGraph.project(path, Vector2(p.global_position.x, p.global_position.z), 0.0), se.rng)
	w.run = running
	w.pace = 1.0 if running else 0.55
	return w


func mark(pos: Vector3, radius: float, text: String = "") -> MissionMarker:
	var m := MissionMarker.new()
	m.radius = radius
	m.label = text
	se.add_child(m)
	m.global_position = pos
	m.reset_physics_interpolation()
	nodes.append(m)
	return m


## Something a thief dropped (or lost): take it, then bring it back to `owner` or keep it (`join` events).
func drop(text: String, pos: Vector3, owner: Node3D, value: int, foot := false) -> Dictionary:
	var n := Node3D.new()
	n.name = "EventItem"
	var box := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.6, 0.4, 0.4)
	box.mesh = mesh
	box.material_override = PropBuilder._material(Color("#c8893a"), 0.05)
	box.position.y = 0.3
	n.add_child(box)
	label(n, text, Color("#ffd400"), 1.4)
	se.add_child(n)
	var spot := _open(pos)
	n.global_position = Vector3(spot.x, 0.0, spot.z)
	nodes.append(n)
	var it := {"node": n, "owner": owner, "value": value, "foot": foot}
	items.append(it)
	return it


func _tick_items() -> void:
	var pos := me().global_position
	if carrying.is_empty():
		for it in items:
			if flat(pos, it["node"].global_position) < REACH and (on_foot() or not it["foot"]):
				carrying = it
				it["node"].visible = false
				se.world.hud.toast(hud_text(), 3.0)
				break
		return
	var owner: Node3D = carrying["owner"]
	if is_instance_valid(owner) and flat(pos, owner.global_position) < RETURN_REACH:
		var it := carrying
		_take_away(it)
		on_returned(it)
	elif d.get("join", false) and (not is_instance_valid(owner) or flat(pos, owner.global_position) > KEEP_AWAY):
		var it := carrying
		_take_away(it)
		se.report("theft")
		on_kept(it)


func _take_away(it: Dictionary) -> void:
	items.erase(it)
	if is_instance_valid(it["node"]):
		it["node"].queue_free()
	carrying = {}


func on_returned(_it: Dictionary) -> void:
	finish("helped", EventRules.money(id, "reward"), "THANK YOU!")


func on_kept(it: Dictionary) -> void:
	finish("kept", int(it["value"]), "+$%d" % int(it["value"]))


## The player's car going through our people: like Traffic._check_hits, but criminals are fair game.
func _check_run_over() -> void:
	var c := me()
	if not c is Car or c.model.speed() < Traffic.KNOCK_SPEED:
		return
	for p in people:
		if not is_instance_valid(p) or p.knocked or p.stun > 0.0:
			continue
		var rel := p.global_position - c.global_position
		var local := Vector2(rel.dot(c.global_transform.basis.x), rel.dot(c.global_transform.basis.z))
		if absf(local.x) >= c.def.size.x / 2.0 + 0.4 or absf(local.y) >= c.def.size.z / 2.0 + 0.4:
			continue
		var harm := rules().value("people_harm")
		if harm == "dodge":
			var side := c.global_transform.basis.x * (1.0 if local.x >= 0.0 else -1.0)
			p.hop(Vector3(side.x, 0.0, side.z) * 4.0)
		elif harm == "tumble":
			p.tumble(c.velocity * 0.5)
		else:
			p.knock_down(c.velocity)
			if not hostiles.has(p):
				se.report("hit_pedestrian")
		on_hit(p)
