class_name Police
extends Node3D
## The police answer to the wanted level:
##   1 star   a patrol car follows the player; officers get out to arrest a player on foot
##   2 stars  more cars, roadblocks across the road ahead
##   3 stars  cars box the player in, officers shoot (no ramming)
##   4 stars  cars ram a player in a car; armoured vans join, roadblocks get spike strips
##   5 stars  cars also ram a player on foot; a helicopter keeps the player in sight
## Stars only cool down while the player is outside the search zone (a circle round where they were last seen,
## on the minimap) and no unit can see them (line of sight inside a unit's view cone, or the helicopter).
## BUSTED: an officer reaches a player on foot, or police cars box in a stopped car.

signal busted
signal crime(kind: String)

const CARS_FOR: Array[int] = [0, 1, 3, 4, 5, 6] ## police cars per star level
const SPAWN_MIN := 55.0
const SPAWN_MAX := 120.0
const DESPAWN := 230.0
const SIGHT := 70.0
var sight_mult := 1.0 ## weather: fog and storms shorten it (Weather.sight_mult)
const CONE_HALF := deg_to_rad(60.0) ## units see 120 degrees ahead (cars along their heading)...
const CLOSE := 12.0 ## ...and everything this close, from any side
const OFFICER_RANGE := 30.0 ## officers get out of cars this close to a player on foot
const BUST_REACH := 1.5
const BUST_FOOT := 1.0 ## seconds an officer must hold on
const BUST_CAR := 2.5 ## seconds boxed in
const OFFICER_AGAIN := 6.0 ## seconds before a car whose officer is down or gone sends another
const ROADBLOCK_EVERY := 20.0
const ROADBLOCK_PASSED := 60.0 ## a roadblock behind the player and this far is out of view: it makes way
const STRIP_SIZE := Vector3(7.0, 0.12, 1.2)
const TYRE_POP_TIME := 20.0
const SHOOT_RANGE := 22.0 ## officers open fire from 3 stars
const OFFICER_ACCURACY := 0.45
const SEARCHLIGHT := 14.0 ## metres across the helicopter's pool of light

var graph: RoadGraph
var vehicles := {}
var player: Callable ## () -> CharacterBody3D (car or on foot)
var wanted: Wanted
var units: Array[Dictionary] = [] ## {car: Car, driver: PursuitDriver, officer: Pedestrian or null}
var officers: Array[Pedestrian] = []
var wrecks: Array[Car] = [] ## burnt-out units: no longer police, left in the street until out of sight
var roadblocks: Array[Dictionary] = [] ## {cars: Array[Car], strip: Node3D or null, pos: Vector3}
var heli: Node3D
var seen := false
var rng := RandomNumberGenerator.new()
var rules: ContentRules ## the player's age profile: no units (off) or no shooting (anything but full); null: full
var density_off := false ## tests: no units spawn by themselves
var _bust := 0.0
var _timer := 0.0
var _roadblock_timer := 0.0


## Whether pursuit cars drive into the target: from 4 stars at a car, from 5 at a person on foot; never in "tag" mode.
static func rams(stars: int, on_foot: bool, rules: ContentRules = null) -> bool:
	if rules != null and rules.value("police") == "tag":
		return false
	return stars >= (5 if on_foot else 4)


static func cars_for(stars: int) -> int:
	return CARS_FOR[clampi(stars, 0, 5)]


func setup(p_graph: RoadGraph, defs: Array[VehicleDef], p_player: Callable, p_wanted: Wanted) -> void:
	graph = p_graph
	for d in defs:
		vehicles[d.id] = d
	player = p_player
	wanted = p_wanted


func clear() -> void:
	for u in units:
		u["car"].queue_free()
	for o in officers:
		o.queue_free()
	for rb in roadblocks:
		_free_roadblock(rb)
	for c in wrecks:
		c.queue_free()
	wrecks.clear()
	units.clear()
	officers.clear()
	roadblocks.clear()
	if heli != null:
		heli.queue_free()
		heli = null
	_bust = 0.0
	seen = false


## The player got into a police car: it is no longer a unit or part of a roadblock, so it is neither driven
## nor freed any more. Returns whether it was one of ours; the caller then keeps the car.
func release(car: Car) -> bool:
	var found := false
	for i in range(units.size() - 1, -1, -1):
		if units[i]["car"] == car:
			units.remove_at(i)
			found = true
	for rb in roadblocks:
		if rb["cars"].has(car):
			rb["cars"].erase(car)
			found = true
	wrecks.erase(car)
	return found


func all_cars() -> Array[Car]:
	var out: Array[Car] = []
	for u in units:
		out.append(u["car"])
	for rb in roadblocks:
		out.append_array(rb["cars"])
	out.append_array(wrecks)
	return out


func is_police(c: Object) -> bool:
	return c is Car and c.def != null and c.def.police


func _physics_process(dt: float) -> void:
	if wanted == null or not player.is_valid():
		return
	var me: CharacterBody3D = player.call()
	var stars := wanted.stars
	seen = stars > 0 and _can_see(me)
	var here := Vector2(me.global_position.x, me.global_position.z)
	if seen or (stars > 0 and not wanted.has_centre):
		wanted.spot(here)
	wanted.tick(dt, seen or wanted.in_search(here))
	var target := me.global_position if seen else Vector3(wanted.search_centre.x, me.global_position.y, wanted.search_centre.y)
	for u in units:
		var car: Car = u["car"]
		if not car.has_meta("taken"): # the player works the siren of a car they took
			car.siren_on = stars > 0
		if car.wrecked:
			continue
		if stars == 0:
			car.input = DriveInput.make(0.5) # off duty: drive away, removed once out of the way
		else:
			u["driver"].ram = rams(stars, me is Pedestrian, rules)
			car.input = u["driver"].update(car, target, me.velocity if seen else Vector3.ZERO, dt)
	for o in officers:
		if o.knocked:
			continue
		o.arsenal.tick(dt)
		var to := Vector2(me.global_position.x - o.global_position.x, me.global_position.z - o.global_position.z)
		var shooting := stars >= 3 and to.length() < SHOOT_RANGE and seen and (rules == null or rules.shoots())
		o.move = to.normalized() if stars > 0 and me is Pedestrian and (not shooting or to.length() > 8.0) else Vector2.ZERO
		o.running = true
		if shooting:
			o.heading = atan2(-to.x, -to.y)
			o.rotation.y = o.heading
			if o.arsenal.try_fire():
				var w := o.arsenal.weapon()
				var aimed := WeaponDef.from_dict({"id": w.id, "damage": w.damage * 0.5, "range": w.range_m, "rate": w.rate, "accuracy": OFFICER_ACCURACY})
				Combat.fire(o, aimed, me, rng)
	_check_hits(me)
	_check_bust(me, dt)
	_check_strips(me, dt)
	_update_heli(me, dt)
	_timer -= dt
	if _timer <= 0.0:
		_timer = 0.5
		_maintain(me)


## Whether a roadblock at `at` is one the player, moving along `heading`, has left behind (ground x/z).
static func passed(at: Vector2, player_at: Vector2, heading: Vector2) -> bool:
	var rel := at - player_at
	return heading.length() > 2.0 and rel.length() > ROADBLOCK_PASSED and rel.dot(heading) < 0.0


## Whether an eye at `eye` looking along `facing` (ground x/z) sees `target`: inside the view cone up to SIGHT
## metres, or anywhere round it up to CLOSE metres.
static func in_cone(eye: Vector2, facing: Vector2, target: Vector2, sight_mult: float = 1.0) -> bool:
	var rel := target - eye
	var d := rel.length()
	if d > SIGHT * sight_mult:
		return false
	if d <= CLOSE or facing == Vector2.ZERO:
		return true
	return absf(facing.angle_to(rel)) <= CONE_HALF


static func _facing(n: Node3D) -> Vector2:
	var f := -n.global_transform.basis.z
	return Vector2(f.x, f.z).normalized()


## Some unit that has the player in its view cone with nothing (buildings) in between, or the helicopter.
func _can_see(me: CharacterBody3D) -> bool:
	if heli != null:
		return true
	var space := get_world_3d().direct_space_state
	var eyes: Array[Node3D] = []
	for u in units:
		eyes.append(u["car"])
	for o in officers:
		if not o.knocked:
			eyes.append(o)
	for rb in roadblocks:
		for c in rb["cars"]:
			eyes.append(c)
	var at := me.global_position + Vector3.UP * 1.2
	var target := Vector2(at.x, at.z)
	for n in eyes:
		if n is Car and n.wrecked:
			continue
		var e := n.global_position
		if not in_cone(Vector2(e.x, e.z), _facing(n), target, sight_mult):
			continue
		var q := PhysicsRayQueryParameters3D.create(e + Vector3.UP * 1.5, at, 1)
		if space.intersect_ray(q).is_empty():
			return true
	return false


## The player's car hitting police: crimes; police cars ramming a player on foot knock them down.
func _check_hits(me: CharacterBody3D) -> void:
	if me is Car:
		for o in officers:
			if o.knocked or me.model.speed() < 3.0:
				continue
			var rel := o.global_position - me.global_position
			if Vector2(rel.x, rel.z).length() < me.def.size.z / 2.0 + 0.4:
				o.knock_down(me.velocity)
				crime.emit("hurt_police")


func _check_bust(me: CharacterBody3D, dt: float) -> void:
	var caught := false
	if wanted.stars > 0:
		if me is Pedestrian:
			for o in officers:
				if not o.knocked and o.global_position.distance_to(me.global_position) < BUST_REACH:
					caught = true
					_bust += dt
					if _bust >= BUST_FOOT:
						_do_bust()
					break
		elif me is Car and me.model.speed() < 1.5:
			for c in all_cars():
				if not c.wrecked and c.global_position.distance_to(me.global_position) < 5.5:
					caught = true
					_bust += dt
					if _bust >= BUST_CAR:
						_do_bust()
					break
	if not caught:
		_bust = maxf(0.0, _bust - dt)


func _do_bust() -> void:
	_bust = 0.0
	busted.emit()


func _check_strips(me: CharacterBody3D, _dt: float) -> void:
	if not me is Car:
		return
	for rb in roadblocks:
		var strip: Node3D = rb["strip"]
		if strip == null or me.model.tyres_popped:
			continue
		var local := strip.to_local(me.global_position)
		if absf(local.x) < STRIP_SIZE.x / 2.0 and absf(local.z) < STRIP_SIZE.z / 2.0 + 1.0:
			me.model.tyres_popped = true
			get_tree().create_timer(TYRE_POP_TIME).timeout.connect(func():
				if is_instance_valid(me):
					me.model.tyres_popped = false)


func _maintain(me: CharacterBody3D) -> void:
	var center := me.global_position
	var stars := wanted.stars
	for i in range(units.size() - 1, -1, -1):
		var car: Car = units[i]["car"]
		var gone := car.global_position.distance_to(center) > DESPAWN or car.global_position.y < -5.0
		if stars == 0 and car.global_position.distance_to(center) > 60.0:
			gone = true
		if gone:
			car.queue_free()
			units.remove_at(i)
		elif car.wrecked: # out of the pursuit: another unit can take its place
			car.siren_on = false
			wrecks.append(car)
			units.remove_at(i)
	for i in range(wrecks.size() - 1, -1, -1):
		if wrecks[i].global_position.distance_to(center) > DESPAWN:
			wrecks[i].queue_free()
			wrecks.remove_at(i)
	for i in range(officers.size() - 1, -1, -1):
		var o := officers[i]
		if o.knocked:
			o.set_meta("lying", float(o.get_meta("lying", 0.0)) + 0.5)
		if o.global_position.distance_to(center) > DESPAWN * 0.5 or (stars == 0 and o.global_position.distance_to(center) > 30.0) \
				or float(o.get_meta("lying", 0.0)) > Traffic.LYING_TIME:
			o.queue_free()
			officers.remove_at(i)
	for i in range(roadblocks.size() - 1, -1, -1):
		var at := Vector2(roadblocks[i]["pos"].x, roadblocks[i]["pos"].z)
		var heading := Vector2(me.velocity.x, me.velocity.z)
		if stars < 2 or passed(at, Vector2(center.x, center.z), heading) or roadblocks[i]["pos"].distance_to(center) > DESPAWN:
			_free_roadblock(roadblocks[i])
			roadblocks.remove_at(i)
	if stars == 0:
		if heli != null:
			heli.queue_free()
			heli = null
		return
	var want := 0 if density_off or (rules != null and not rules.police_on()) else cars_for(stars)
	var tries := 0
	while units.size() < want and tries < 4:
		tries += 1
		_spawn_unit(center, stars >= 4 and units.size() % 3 == 2)
	for u in units: # a car whose officer is down or gone gets another one after a while
		var officer: Variant = u["officer"]
		if officer != null and (not is_instance_valid(officer) or officer.is_queued_for_deletion() or officer.knocked):
			u["wait"] = float(u.get("wait", OFFICER_AGAIN)) - 0.5
			if u["wait"] <= 0.0:
				u["officer"] = null
				u.erase("wait")
	var standing := officers.filter(func(o: Pedestrian): return not o.knocked).size()
	if me is Pedestrian and standing < mini(stars + 1, 4):
		for u in units:
			if u["officer"] == null and u["car"].global_position.distance_to(center) < OFFICER_RANGE and u["car"].model.speed() < 4.0:
				u["officer"] = _spawn_officer(u["car"])
				break
	_roadblock_timer -= 0.5
	if stars >= 2 and _roadblock_timer <= 0.0 and roadblocks.is_empty() and me is Car:
		_roadblock_timer = ROADBLOCK_EVERY
		_spawn_roadblock(me, stars >= 4)
	if stars >= 5 and heli == null:
		heli = _make_heli()
		add_child(heli)
		var rotor := Sfx.attach(heli, "rotor", 2.0)
		if rotor != null:
			rotor.play()
		heli.global_position = center + Vector3(0, 30, 40)


func _spawn_unit(center: Vector3, armoured: bool) -> void:
	if graph == null or graph.is_empty():
		return
	for attempt in 6:
		var lane := rng.randi() % (graph.edges.size() * 2)
		var p := graph.path(lane, 0.0)
		var pose := RoadGraph.sample(p, rng.randf() * RoadGraph.length(p))
		var pos := Vector3(pose[0].x, 0.6, pose[0].y)
		var d := pos.distance_to(Vector3(center.x, 0.6, center.z))
		if d < SPAWN_MIN or d > SPAWN_MAX:
			continue
		var car := Car.new()
		car.name = "Police%d" % rng.randi()
		add_child(car)
		car.configure(vehicles["swat" if armoured else "police"])
		var dir: Vector2 = pose[1]
		car.place(pos, atan2(-dir.x, -dir.y))
		car.siren_on = true
		units.append({"car": car, "driver": PursuitDriver.new(graph), "officer": null})
		Sfx.ui(self, "police_radio") # dispatch chatter: another unit is on its way
		return


func _spawn_officer(car: Car) -> Pedestrian:
	var o := Pedestrian.new()
	o.name = "Officer%d" % rng.randi()
	o.shirt = Color("#1d2a4a")
	o.speed_scale = 0.9
	o.arsenal.give("pistol", -1)
	add_child(o)
	var left := -car.global_transform.basis.x
	o.place(car.global_position + left * (car.def.size.x / 2.0 + 0.8) + Vector3.UP * 0.2)
	officers.append(o)
	return o


## Two police cars across a road ahead of the player (and, from 4 stars, a spike strip before them).
func _spawn_roadblock(me: Car, spikes: bool) -> void:
	if graph == null or graph.is_empty():
		return
	var pos := Vector2(me.global_position.x, me.global_position.z)
	var dir := me.model.velocity.normalized() if me.model.speed() > 2.0 else me.model.forward()
	var best := -1
	var best_d := INF
	for i in graph.edges.size():
		var pts: PackedVector2Array = graph.edges[i]["points"]
		var mid := pts[pts.size() / 2] if pts.size() > 2 else (pts[0] + pts[pts.size() - 1]) / 2.0
		var rel := mid - pos
		var d := rel.length()
		if d > 70.0 and d < 140.0 and rel.normalized().dot(dir) > 0.8 and d < best_d:
			best = i
			best_d = d
	if best < 0:
		return
	var p := graph.path(best * 2, 0.0)
	var pose := RoadGraph.sample(p, RoadGraph.length(p) / 2.0)
	var center: Vector2 = pose[0]
	var along: Vector2 = pose[1]
	var across := Vector2(-along.y, along.x)
	var width: float = graph.edges[best]["width"]
	var rb := {"cars": [], "strip": null, "pos": Vector3(center.x, 0.0, center.y)}
	for side in [-1.0, 1.0]:
		var car := Car.new()
		car.name = "Roadblock%d" % rng.randi()
		add_child(car)
		car.configure(vehicles["police"])
		var at: Vector2 = center + across * side * width / 4.0
		car.place(Vector3(at.x, 0.6, at.y), atan2(-across.x, -across.y)) # side-on across the road
		car.siren_on = true
		rb["cars"].append(car)
	if spikes:
		var toward := (pos - center).normalized()
		var strip_at := center + toward * 8.0
		var strip := MeshInstance3D.new()
		strip.name = "SpikeStrip"
		var box := BoxMesh.new()
		box.size = STRIP_SIZE
		strip.mesh = box
		strip.material_override = PropBuilder._material(Color("#ffd400"), 0.06)
		add_child(strip)
		strip.global_position = Vector3(strip_at.x, 0.06, strip_at.y)
		strip.rotation.y = atan2(-along.x, -along.y)
		rb["strip"] = strip
	roadblocks.append(rb)


func _free_roadblock(rb: Dictionary) -> void:
	for c in rb["cars"]:
		if is_instance_valid(c):
			c.queue_free()
	if rb["strip"] != null and is_instance_valid(rb["strip"]):
		rb["strip"].queue_free()


func _make_heli() -> Node3D:
	var h := Node3D.new()
	h.name = "Helicopter"
	var body := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 1.2
	cap.height = 5.0
	body.mesh = cap
	body.rotation.x = PI / 2.0
	body.material_override = PropBuilder._material(Color("#1d2a4a"), 0.15, true)
	h.add_child(body)
	var tail := MeshInstance3D.new()
	var tb := BoxMesh.new()
	tb.size = Vector3(0.4, 0.4, 4.0)
	tail.mesh = tb
	tail.position = Vector3(0, 0.3, 4.0)
	tail.material_override = PropBuilder._material(Color("#1d2a4a"), 0.08)
	h.add_child(tail)
	var rotor := MeshInstance3D.new()
	rotor.name = "Rotor"
	var rb := BoxMesh.new()
	rb.size = Vector3(10.0, 0.08, 0.4)
	rotor.mesh = rb
	rotor.position = Vector3(0, 1.5, 0)
	rotor.material_override = PropBuilder._material(Color("#111111"))
	h.add_child(rotor)
	# The searchlight is paint on the ground, like every light here: it follows the player, not the helicopter.
	var pool := NightLights.patch(Vector2(SEARCHLIGHT, SEARCHLIGHT), Vector2.ZERO, NightLights.material(Color("#fff6c8"), 0.55))
	pool.name = "Searchlight"
	pool.top_level = true
	NightLights.register(pool)
	h.add_child(pool)
	return h


func _update_heli(me: CharacterBody3D, dt: float) -> void:
	if heli == null:
		return
	var want := me.global_position + Vector3(0, 30, 12)
	heli.global_position = heli.global_position.lerp(want, 1.0 - exp(-0.8 * dt))
	heli.get_node("Rotor").rotation.y += dt * 25.0
	var pool: MeshInstance3D = heli.get_node("Searchlight")
	pool.global_position = Vector3(me.global_position.x, NightLights.HEIGHT, me.global_position.z)
