class_name Traffic
extends Node3D
## Cars and people around the player. Keeps up to `max_cars` AI cars on the road
## network and `max_peds` people on the sidewalks in a ring around the player: new ones appear out of the
## close view, far ones go (and stuck ones too: PLAN's "teleport-despawn when stuck").
## Reports the player's crimes on people and cars it owns through `crime`.

signal crime(kind: String)
signal knocked_by_player(ped: Pedestrian)

const NOTICE := AiDriver.SEE_AHEAD + 5.0 ## metres round a car within which obstacles matter to its driver
const SPAWN_MIN := 45.0 ## metres from the player
const SPAWN_MAX := 150.0
const DESPAWN := 210.0
const MAINTAIN_EVERY := 0.5
const KNOCK_SPEED := 2.5 ## m/s: slower than this a car only nudges people
const LYING_TIME := 10.0
const SHIRTS := ["#ff2d55", "#1e90ff", "#2ec4b6", "#ffd400", "#8f5cff", "#ff7a3d", "#ffffff", "#2b2f3a"]
const TRAFFIC_CLASSES := ["compact", "sedan", "sedan", "sports", "van", "taxi", "taxi", "bus", "motorbike", "motorbike"]
const JOB_CLASSES := ["ambulance", "firetruck", "truck", "tow"] ## the vehicle jobs' own: now and then in traffic
const JOB_SHARE := 0.07 ## of the AI cars

var graph: RoadGraph
var vehicles := {} ## id -> VehicleDef
var player: Callable ## () -> CharacterBody3D the player controls (car or on foot)
var still_cars: Callable ## () -> Array[Car] other cars to avoid (parked)
var siren_cars: Callable ## () -> Array[Car] every car that may have its siren on: AI drivers let them pass
var vehicle_jobs := false ## setting `vehicle_jobs`: job vehicles may drive by
var rules: ContentRules ## the player's age profile: people dodge or tumble instead of being knocked down (null: full)
var density := 1.0 ## 0 turns traffic and people off (scripted tests)
var amount := 1.0 ## multiplies the car limit (setting `vehicle_amount`)
var lights: TrafficLights ## AI drivers stop at red
var area := Callable() ## (pos) -> {density, industrial} of the area (CityPackage.density_near)
var weather_mult := 1.0 ## weather: rain and storms keep people and cars off the street (Weather.traffic_mult)
var night := 0.0 ## 0 day .. 1 night: fewer people out, fewer cars
var max_cars := 10 if OS.has_feature("mobile") else 18
var max_peds := 12 if OS.has_feature("mobile") else 24
var cars: Array[Dictionary] = [] ## {car: Car, driver: AiDriver}
var peds: Array[Dictionary] = [] ## {ped: Pedestrian, walker: PedWalker or null, lying: float}
var abandoned: Array[Car] = [] ## cars the player took from traffic and left somewhere
var rng := RandomNumberGenerator.new()
var _timer := 0.0


func setup(p_graph: RoadGraph, defs: Array[VehicleDef], p_player: Callable, seed: int = 1) -> void:
	graph = p_graph
	for d in defs:
		vehicles[d.id] = d
	player = p_player
	rng.seed = seed


func clear() -> void:
	for c in cars:
		c["car"].queue_free()
	for p in peds:
		p["ped"].queue_free()
	for a in abandoned:
		a.queue_free()
	cars.clear()
	peds.clear()
	abandoned.clear()


func occupied(car: Car) -> bool:
	return cars.any(func(c): return c["car"] == car)


## A car leaves the world (stored in a garage).
func forget(car: Car) -> void:
	abandoned.erase(car)


func all_cars() -> Array[Car]:
	var out: Array[Car] = []
	for a in abandoned:
		if is_instance_valid(a):
			out.append(a)
	for c in cars:
		out.append(c["car"])
	return out


## Someone (an AI driver or a person on foot) within `radius` of `pos`: a witness.
func witness_near(pos: Vector3, radius: float) -> bool:
	for c in cars:
		if c["car"].global_position.distance_to(pos) < radius:
			return true
	for p in peds:
		if not p["ped"].knocked and p["ped"].global_position.distance_to(pos) < radius:
			return true
	return false


## The player drags the driver out: the car leaves traffic (kept as abandoned once left), its driver runs.
func eject_driver(car: Car, thief_pos: Vector3) -> Pedestrian:
	var looks := car.rider()
	var lane := RouteDriver.nearest_lane(graph, Vector2(car.global_position.x, car.global_position.z))
	var along := 0.0
	for c in cars:
		if c["car"] == car:
			lane = c["driver"].lane
			along = c["driver"].s
	release(car)
	var left := -car.global_transform.basis.x
	var ped := _spawn_ped_at(car.global_position + left * (car.def.size.x / 2.0 + 0.8) + Vector3.UP * 0.2, null, looks)
	var walker := PedWalker.new(graph, lane, along, rng)
	walker.scare(thief_pos)
	peds[peds.size() - 1]["walker"] = walker
	return ped


## Removes the AI cars in the way just ahead of `car` (a mission car wedged against traffic).
func clear_way(car: Car, reach: float = 9.0) -> void:
	var fwd := car.model.forward()
	var right := car.model.right()
	for i in range(cars.size() - 1, -1, -1):
		var d: Vector3 = cars[i]["car"].global_position - car.global_position
		var rel := Vector2(d.x, d.z)
		if rel.dot(fwd) > 0.0 and rel.dot(fwd) < reach and absf(rel.dot(right)) < 3.0:
			cars[i]["car"].queue_free()
			cars.remove_at(i)


## Removes the AI cars around `pos`, so a mission car can be put there.
func clear_spot(pos: Vector3, radius: float = 7.0) -> void:
	for i in range(cars.size() - 1, -1, -1):
		if cars[i]["car"].global_position.distance_to(pos) < radius:
			cars[i]["car"].queue_free()
			cars.remove_at(i)


## Takes a car out of AI control (the player got in).
func release(car: Car) -> void:
	for i in cars.size():
		if cars[i]["car"] == car:
			cars.remove_at(i)
			break
	if not abandoned.has(car):
		abandoned.append(car)
	car.input = DriveInput.new()
	car.stop_engine()
	car.clear_rider()


func _physics_process(dt: float) -> void:
	if graph == null or graph.is_empty() or not player.is_valid():
		return
	var me: CharacterBody3D = player.call()
	var obstacles := []
	for c in cars:
		obstacles.append(c["car"].global_position)
	if me is Car and not occupied(me):
		obstacles.append(me.global_position)
	elif me is Pedestrian:
		obstacles.append(me.global_position)
	for p in peds:
		if not p["ped"].knocked:
			obstacles.append(p["ped"].global_position)
	if still_cars.is_valid():
		for c in still_cars.call():
			if c != me:
				obstacles.append(c.global_position)
	for a in abandoned:
		if a != me:
			obstacles.append(a.global_position)
	var sirens := _sirens()
	for i in cars.size(): # the first obstacles are these cars, in this order
		var car: Car = cars[i]["car"]
		var heard := sirens if sirens.is_empty() else sirens.filter(func(w): return w["car"] != car)
		car.input = cars[i]["driver"].update(car, near_of(obstacles, i, NOTICE), dt, heard)
	for p in peds:
		if p["ped"].knocked:
			p["lying"] += dt
		elif p["walker"] != null:
			p["walker"].update(p["ped"], dt)
	_check_hits(me)
	_timer -= dt
	if _timer <= 0.0:
		_timer = MAINTAIN_EVERY
		_maintain(me.global_position)


## The obstacles within `radius` of obstacle `own`, which is left out: all a driver can react to. Pure.
static func near_of(obstacles: Array, own: int, radius: float) -> Array:
	var out := []
	var at: Vector3 = obstacles[own]
	var reach := radius * radius
	for i in obstacles.size():
		if i != own and at.distance_squared_to(obstacles[i]) <= reach:
			out.append(obstacles[i])
	return out


func _sirens() -> Array:
	var out := []
	if siren_cars.is_valid():
		for c: Car in siren_cars.call():
			if c.def.siren and c.siren_on and not c.wrecked:
				var fwd := c.model.forward()
				out.append({"car": c, "pos": Vector2(c.global_position.x, c.global_position.z), "fwd": fwd,
						"speed": c.model.speed()})
	return out


## Cars knock people down; when the player's car does it, it is a crime. People nearby run away.
func _check_hits(me: CharacterBody3D) -> void:
	var movers: Array[Car] = []
	for c in cars:
		movers.append(c["car"])
	if me is Car:
		movers.append(me)
	for p in peds:
		var ped: Pedestrian = p["ped"]
		if ped.knocked:
			continue
		for car in movers:
			if car.model.speed() < KNOCK_SPEED:
				continue
			var rel := ped.global_position - car.global_position
			var local := Vector2(rel.dot(car.global_transform.basis.x), rel.dot(car.global_transform.basis.z))
			if absf(local.x) < car.def.size.x / 2.0 + 0.4 and absf(local.y) < car.def.size.z / 2.0 + 0.4:
				var harm := "knock" if rules == null else rules.value("people_harm")
				if harm == "dodge":
					# Jumps clear, sideways, and the street scatters; nobody is hurt.
					var side := car.global_transform.basis.x * (1.0 if local.x >= 0.0 else -1.0)
					ped.hop(Vector3(side.x, 0.0, side.z) * 4.0)
				elif harm == "tumble":
					if ped.stun <= 0.0:
						ped.tumble(car.velocity * 0.5)
				else:
					ped.knock_down(car.velocity)
				if car == me and harm == "knock":
					crime.emit("hit_pedestrian")
					knocked_by_player.emit(ped)
				scare_around(ped.global_position, 15.0)
				break


## People within `radius` of `pos` (a crash, a shot) run from it.
func scare_around(pos: Vector3, radius: float) -> void:
	for p in peds:
		if p["walker"] != null and not p["ped"].knocked and p["ped"].global_position.distance_to(pos) < radius:
			p["walker"].scare(pos)


## Share of the car and people limits (x, y) for an area and the time. Pure.
static func targets_for(area_info: Dictionary, p_night: float, p_weather := 1.0) -> Vector2:
	var d := float(area_info.get("density", 0.6))
	var ind := float(area_info.get("industrial", 0.0))
	var cars_share := clampf(0.35 + d * 0.75, 0.2, 1.0) * lerpf(1.0, 0.55, p_night)
	var people := clampf(0.2 + d, 0.15, 1.0) * lerpf(1.0, 0.3, p_night)
	if ind > 0.5:
		people *= lerpf(0.6, 0.05, p_night)
		cars_share *= lerpf(1.0, 0.3, p_night)
	return Vector2(cars_share * lerpf(1.0, p_weather, 0.6), people * p_weather)


func _maintain(center: Vector3) -> void:
	for i in range(cars.size() - 1, -1, -1):
		var car: Car = cars[i]["car"]
		var away := car.global_position.distance_to(center)
		# A stuck or dead-ended car only goes once it is too far to be seen vanishing.
		if (cars[i]["driver"].done and away > SPAWN_MIN) or away > DESPAWN or car.global_position.y < -5.0:
			car.queue_free()
			cars.remove_at(i)
	for i in range(peds.size() - 1, -1, -1):
		var p: Dictionary = peds[i]
		var far: bool = p["ped"].global_position.distance_to(center) > DESPAWN
		var finished: bool = p["walker"] != null and p["walker"].done and p["ped"].global_position.distance_to(center) > 25.0
		if far or finished or p["lying"] > LYING_TIME or p["ped"].global_position.y < -5.0:
			p["ped"].queue_free()
			peds.remove_at(i)
	for i in range(abandoned.size() - 1, -1, -1):
		if abandoned[i].global_position.distance_to(center) > DESPAWN * 1.5 and abandoned[i] != player.call():
			abandoned[i].queue_free()
			abandoned.remove_at(i)
	var want := targets_for(area.call(center) if area.is_valid() else {}, night, weather_mult)
	var tries := 0
	while cars.size() < int(max_cars * amount * density * want.x) and tries < 6:
		tries += 1
		_try_spawn_car(center)
	tries = 0
	while peds.size() < int(max_peds * density * want.y) and tries < 6:
		tries += 1
		_try_spawn_ped(center)


## A random lane point SPAWN_MIN..SPAWN_MAX from `center`, or [] if none was found.
func _random_spot(center: Vector3, walking: bool) -> Array:
	for attempt in 8:
		var lane := rng.randi() % (graph.edges.size() * 2)
		if not walking and graph.edge_of(lane)["oneway"] and not graph.forward(lane):
			continue
		var p := graph.path(lane, graph.walk_offset(lane) if walking else graph.drive_offset(lane))
		var s := rng.randf() * RoadGraph.length(p)
		var pose := RoadGraph.sample(p, s)
		var pos := Vector3(pose[0].x, 0.0, pose[0].y)
		var d := pos.distance_to(Vector3(center.x, 0.0, center.z))
		if d >= SPAWN_MIN and d <= SPAWN_MAX:
			return [lane, s, pos, pose[1]]
	return []


func _try_spawn_car(center: Vector3) -> void:
	var spot := _random_spot(center, false)
	if spot.is_empty():
		return
	for c in cars:
		if c["car"].global_position.distance_to(spot[2]) < 10.0:
			return
	var kind: String = TRAFFIC_CLASSES[rng.randi() % TRAFFIC_CLASSES.size()]
	if vehicle_jobs and rng.randf() < JOB_SHARE:
		kind = JOB_CLASSES[rng.randi() % JOB_CLASSES.size()]
	if not vehicles.has(kind) or (kind == "bus" and graph.edge_of(spot[0])["kind"] == "alley"):
		return
	var car := Car.new()
	car.name = "Traffic%d" % rng.randi()
	add_child(car)
	car.configure(vehicles[kind])
	if car.def.two_wheeler():
		_seat_rider(car)
	car.destroyed.connect(release.bind(car)) # the shell stays in the street
	var dir: Vector2 = spot[3]
	car.place(spot[2] + Vector3.UP * 0.6, atan2(-dir.x, -dir.y))
	car.model.velocity = dir * graph.speed(spot[0]) * 0.6
	var driver := AiDriver.new(graph, spot[0], spot[1], rng)
	driver.lights = lights
	cars.append({"car": car, "driver": driver})


## Gives an AI two-wheeler its visible rider, who is thrown off by a hard crash or when the bike blows up.
func _seat_rider(car: Car) -> void:
	car.set_rider(Color(SHIRTS[rng.randi() % SHIRTS.size()]), "Ped%d" % rng.randi())
	car.crashed.connect(func(_other: Object, impact: float):
		if car.def.throws_rider(impact):
			unseat(car, car.velocity * 0.5))
	car.destroyed.connect(func(): unseat(car, Vector3.ZERO))


## Knocks the AI rider off a two-wheeler: the person ends up on the ground, the bike is left to take.
func unseat(car: Car, push: Vector3) -> bool:
	if not car.def.two_wheeler() or not occupied(car):
		return false
	var rider := car.rider()
	release(car)
	var left := -car.global_transform.basis.x
	var at := car.global_position + left * (car.def.size.x / 2.0 + 0.8) + Vector3.UP * 0.2
	_spawn_ped_at(at, null, rider).knock_down(push)
	return true


func _try_spawn_ped(center: Vector3) -> void:
	var spot := _random_spot(center, true)
	if spot.is_empty():
		return
	_spawn_ped_at(spot[2] + Vector3.UP * 0.2, PedWalker.new(graph, spot[0], spot[1], rng))


## `looks` ({shirt, key}) makes the person who was riding; {} a random one.
func _spawn_ped_at(pos: Vector3, walker: PedWalker, looks: Dictionary = {}) -> Pedestrian:
	var ped := Pedestrian.new()
	ped.name = "Ped%d" % rng.randi()
	ped.shirt = Color(SHIRTS[rng.randi() % SHIRTS.size()])
	if not looks.is_empty():
		ped.name = looks["key"]
		ped.shirt = looks["shirt"]
	add_child(ped)
	ped.place(pos)
	peds.append({"ped": ped, "walker": walker, "lying": 0.0})
	return ped
