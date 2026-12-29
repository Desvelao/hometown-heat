class_name JobVehicles
extends Node3D
## The vehicles that start the vehicle jobs (VehicleJobs): one of each parked at its job's place (a hospital, a
## police station, a depot, else a road), put back when it is wrecked. Off with the `vehicle_jobs` setting.

const CHECK_EVERY := 2.0
const APART := 14.0 ## metres along the road from the anchor: its trigger spot stays free
const RESPAWN_FAR := 60.0 ## metres: a lost vehicle comes back only out of the player's sight

var enabled := true
var world: Node ## the game scene
var spots := {} ## job id -> Vector3 where its vehicle waits
var cars := {} ## job id -> Car
var _timer := 0.0


func setup(p_world: Node) -> void:
	clear()
	world = p_world
	var ctx := {"city": world.city, "graph": world.road_graph, "from": world.city.spawn_position(), "homes": {},
			"rng": RandomNumberGenerator.new()}
	ctx["rng"].seed = hash(world.city.city_id() + "jobs")
	var taken: Array[Vector3] = []
	for job in VehicleJobs.all():
		var at = Places.resolve(job["spawn"], ctx)
		if at == null:
			continue
		var spot: Vector3 = at
		while taken.any(func(t): return t.distance_to(spot) < 9.0):
			spot += Vector3(9.0, 0.0, 0.0) # two jobs on the same anchor: side by side
		taken.append(spot)
		spots[str(job["id"])] = spot
	_timer = 0.0
	tick(CHECK_EVERY)


func clear() -> void:
	for c in cars.values():
		if is_instance_valid(c):
			world.parked.forget(c)
			c.queue_free()
	cars.clear()
	spots.clear()


## Every frame: keeps each job's vehicle where it should be (or takes them all away when the option is off).
func tick(dt: float) -> void:
	if world == null:
		return
	_timer += dt
	if _timer < CHECK_EVERY:
		return
	_timer = 0.0
	if not enabled:
		for id in cars.keys():
			var c: Car = cars[id]
			if is_instance_valid(c) and c != world.car:
				world.parked.forget(c)
				c.queue_free()
			cars.erase(id)
		return
	var from: Vector3 = world.player_body().global_position
	for id in spots:
		var c: Car = cars.get(id)
		if is_instance_valid(c) and not c.wrecked:
			continue
		var spot: Vector3 = spots[id]
		if Vector2(spot.x - from.x, spot.z - from.z).length() < RESPAWN_FAR and cars.has(id):
			continue # it burnt out in front of the player: it is back once they leave
		if is_instance_valid(c):
			c.queue_free()
		cars[id] = _spawn(id, spot)


## Where the job's vehicle is now (its place when it has none).
func where(job_id: String) -> Variant:
	var c: Car = cars.get(job_id)
	if is_instance_valid(c) and not c.wrecked:
		return c.global_position
	return spots.get(job_id)


func _spawn(job_id: String, spot: Vector3) -> Car:
	var car := Car.new()
	car.name = "Job_%s" % job_id
	add_child(car)
	car.configure(world.vehicles_by_id(str(VehicleJobs.get_job(job_id)["vehicle"])))
	var dir := Vector2(0.0, -1.0)
	if world.missions.graph != null and not world.missions.graph.is_empty():
		dir = world.missions.road_dir(spot)
		spot = world.missions.free_spot(spot + Vector3(dir.x, 0.0, dir.y) * APART, dir) # not on the shop's or garage's own spot
		spot = spot.lerp(Places.roadside(world.road_graph, spot), 0.7) # at the kerb, not across the lane
	car.place(spot + Vector3.UP * 0.6, atan2(-dir.x, -dir.y))
	world.parked.claim_new(car)
	return car
