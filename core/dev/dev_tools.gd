class_name DevTools
extends RefCounted
## What the phone's developer app does to the running game (`world` is scenes/test_drive.gd). Debug builds only;
## changes to money and missions are saved like normal play.

const SPAWN_AHEAD: Array[float] = [7.0, -7.0, 14.0, -14.0, 21.0, -21.0, 28.0, -28.0] ## metres along the road


## The pack's missions this city can host, as storylines: `[{id, title, color, missions}]`, one per crew in the
## pack's order, then "OTHER" for the rest. Inside a storyline the missions come in unlock order.
static func storylines(world: Node) -> Array:
	if world.pack == null:
		return []
	var playable: Array = world.pack.missions.values().filter(func(m): return MissionPack.playable(m, world.city))
	return group_by_story(playable, world.pack.crews)


## All of them in one list (storyline by storyline, in unlock order).
static func missions(world: Node) -> Array:
	var out: Array = []
	for s in storylines(world):
		out.append_array(s["missions"])
	return out


## Pure part of `storylines`.
static func group_by_story(missions: Array, crews: Array) -> Array:
	var by_id := {}
	for m in missions:
		by_id[str(m["id"])] = m
	var out: Array = []
	var used := {}
	for c in crews:
		var cid := str(c.get("id", ""))
		var list := missions.filter(func(m): return str(m.get("crew", "")) == cid)
		if list.is_empty():
			continue
		used[cid] = true
		out.append({"id": cid, "title": str(c.get("name", cid)), "color": Color(str(c.get("color", "#8f5cff"))), "missions": _unlock_order(list, by_id)})
	var rest := missions.filter(func(m): return not used.has(str(m.get("crew", ""))))
	if not rest.is_empty():
		out.append({"id": "", "title": "Other", "color": Color("#9aa3b5"), "missions": _unlock_order(rest, by_id)})
	return out


static func _unlock_order(list: Array, by_id: Dictionary) -> Array:
	var depth := {}
	for m in list:
		depth[str(m["id"])] = _depth(m, by_id, 0)
	var out := list.duplicate()
	out.sort_custom(func(a, b):
		var da: int = depth[str(a["id"])]
		var db: int = depth[str(b["id"])]
		return da < db if da != db else str(a["id"]) < str(b["id"]))
	return out


## Longest chain of `requires.done` missions before `m` (capped, so a cycle cannot hang).
static func _depth(m: Dictionary, by_id: Dictionary, level: int) -> int:
	if level > 20:
		return level
	var best := 0
	for need in m.get("requires", {}).get("done", []):
		if by_id.has(str(need)):
			best = maxi(best, 1 + _depth(by_id[str(need)], by_id, level + 1))
	return best


## Starts a mission at once: the running one is given up and its requirements count as met.
static func start_mission(world: Node, id: String) -> void:
	if world.pack == null or not world.pack.missions.has(id):
		return
	world.missions.cancel_mission()
	world.mark_required(world.pack.missions[id])
	world.progress.save()
	world.missions.start_mission(id)


## A new car of `class_id` on the road near the player, the player's to take. Null for an unknown class.
static func spawn_car(world: Node, class_id: String) -> Car:
	var def: VehicleDef = world.vehicles_by_id(class_id)
	if def.id != class_id:
		return null
	var from: Vector3 = world.player_body().global_position
	var base := Places.snap(world.road_graph, from)
	var dir: Vector2 = world.missions.road_dir(base) if world.missions.graph != null else Vector2(0, -1)
	var at := base
	for d in SPAWN_AHEAD:
		at = base + Vector3(dir.x, 0.0, dir.y) * d
		if not world.car_within(at, maxf(6.0, def.size.z)) and Vector2(at.x - from.x, at.z - from.z).length() > 4.0:
			break
	var c := Car.new()
	c.name = "DevCar"
	world.parked.add_child(c, true)
	world.parked.claim_new(c)
	c.configure(def)
	c.place(at + Vector3.UP * 0.6, atan2(-dir.x, -dir.y))
	return c


## Starts a round of vehicle job `id` at once: the running mission is given up and the player gets into the job's
## vehicle (a new one beside them unless they already drive one). "" or why it could not start.
static func start_job(world: Node, id: String) -> String:
	var job := VehicleJobs.get_job(id)
	if job.is_empty():
		return "NO SUCH JOB"
	world.missions.cancel_mission()
	var vehicle := str(job["vehicle"])
	if world.car == null or world.car.def.id != vehicle:
		var c := spawn_car(world, vehicle)
		if c == null:
			return "NO SUCH VEHICLE"
		if not world.on_foot():
			world.exit_car()
		world.enter_car(c)
	return world.missions.start_vehicle_job(id)


static func repair_car(world: Node) -> void:
	if world.car != null:
		world.car.repair()


static func set_health(world: Node, value: float) -> void:
	world.ped.health = clampf(value, 1.0, 100.0)


static func set_armour(world: Node, value: float) -> void:
	world.ped.armour = clampf(value, 0.0, 100.0)


static func set_stars(world: Node, stars: int) -> void:
	world.wanted.set_stars(stars)
	if stars <= 0:
		world.police.clear()
		return
	var at: Vector3 = world.player_body().global_position
	world.wanted.spot(Vector2(at.x, at.z))


static func add_money(world: Node, amount: int) -> void:
	world.progress.add_money(amount)
	world.progress.save()
	world.hud.set_money(world.money)


static func give_weapon(world: Node, id: String) -> void:
	world.ped.arsenal.give(id)


static func remove_weapons(world: Node) -> void:
	world.ped.arsenal.clear()


static func set_weather(world: Node, kind: String) -> void:
	world.weather.force(kind)


static func set_hour(world: Node, hour: float) -> void:
	world.clock.hour = fposmod(hour, 24.0)


## Starts a street event near the player (what the age profile has instead of it, if anything); false if it
## could not start here.
static func start_event(world: Node, id: String) -> bool:
	return world.street_events.start(id)
