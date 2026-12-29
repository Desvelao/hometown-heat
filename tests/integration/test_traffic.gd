extends SceneTree
## Testtown with traffic: cars drive their lanes, people walk, and the player drags a driver out of a car
## (one star) and runs someone over (more heat).

var failures := 0


func check(cond: bool, msg: String) -> void:
	if not cond:
		failures += 1
		printerr("FAIL: " + msg)


func _initialize() -> void:
	_run.call_deferred()
	create_timer(150.0).timeout.connect(func():
		printerr("FAIL: timed out")
		quit(2))


func _physics(n: int) -> void:
	for i in n:
		await physics_frame


func _run() -> void:
	var scene: Node = (load("res://scenes/test_drive.tscn") as PackedScene).instantiate()
	scene.city_id = "testtown"
	root.add_child(scene)
	await _physics(30)
	var traffic: Traffic = scene.traffic
	check(traffic.cars.size() > 5, "cars on the roads (%d)" % traffic.cars.size())
	check(traffic.peds.size() > 5, "people on the sidewalks (%d)" % traffic.peds.size())

	var starts := {}
	for c in traffic.cars:
		starts[c["car"]] = c["car"].global_position
	await _physics(300)
	var moved := 0
	var survivors := 0
	var on_lane := 0
	for c in traffic.cars:
		var car: Car = c["car"]
		if starts.has(car):
			survivors += 1
			if car.global_position.distance_to(starts[car]) > 15.0:
				moved += 1
		var lane_point: Vector2 = c["driver"].pose(c["driver"].s)[0]
		if Vector2(car.global_position.x, car.global_position.z).distance_to(lane_point) < 3.0:
			on_lane += 1
		check(car.global_position.y > -1.0, "%s stays on the ground" % car.name)
	check(survivors > 3 and moved >= survivors * 0.75, "most cars drove on (%d of %d still around)" % [moved, survivors])
	check(on_lane >= traffic.cars.size() * 0.8, "and keep to their lanes (%d of %d)" % [on_lane, traffic.cars.size()])

	# Car-jacking: walk up to a traffic car and take it.
	scene.exit_car()
	var victim: Car = traffic.cars[0]["car"]
	var peds_before := traffic.peds.size()
	scene.ped.place(victim.global_position + victim.global_transform.basis.x * 2.0 + Vector3.UP * 0.3)
	scene.steal(victim)
	check(scene.car == victim, "the player drives the stolen car")
	check(not traffic.occupied(victim), "it left traffic")
	check(traffic.peds.size() == peds_before + 1 and traffic.peds[-1]["walker"].fleeing > 0.0, "its driver is out and running")
	check(scene.wanted.stars == 1 and scene.hud.stars() == 1, "one star (HUD too)")

	# Run someone over.
	var walker: Pedestrian = traffic.peds[0]["ped"]
	var fwd: Vector3 = -victim.global_transform.basis.z
	victim.place(walker.global_position - fwd * 12.0 + Vector3.UP * 0.6, victim.model.heading)
	traffic.peds[0]["walker"] = null # stand still for the test
	walker.move = Vector2.ZERO
	scene.autopilot = DriveInput.make(1.0)
	for i in 120:
		await physics_frame
		if walker.knocked:
			break
	check(walker.knocked, "the person was knocked down")
	check(scene.wanted.heat >= 2.0, "hitting someone adds heat (%.1f)" % scene.wanted.heat)

	await _siren(scene)
	await _leftovers(scene)

	print("integration: traffic %s" % ("passed" if failures == 0 else "FAILED"))
	quit(1 if failures > 0 else 0)


## The siren is the player's to switch, and a car ahead moves over for it, then carries on.
func _siren(scene: Node) -> void:
	var traffic: Traffic = scene.traffic
	scene.police.density_off = true
	scene.wanted.clear()
	scene.police.clear()
	scene.autopilot = DriveInput.make(0.0, 0.0, 0.0, true)
	traffic.density = 0.0
	traffic.lights = null
	traffic.abandoned.erase(scene.car) # the player drives it: keep it
	traffic.clear()
	traffic.abandoned.append(scene.car) # still on the road, so its siren is heard

	var g := traffic.graph
	var lane := -1
	for l in g.edges.size() * 2:
		if not g.edge_of(l)["oneway"] and RoadGraph.length(g.path(l, g.drive_offset(l))) > 70.0:
			lane = l
			break
	check(lane >= 0, "a long two-way road to test on")
	var path := g.path(lane, g.drive_offset(lane))
	var at: Array = RoadGraph.sample(path, 30.0)
	var dir: Vector2 = at[1]
	var heading := atan2(-dir.x, -dir.y)

	var ahead := Car.new()
	ahead.name = "Ahead"
	traffic.add_child(ahead)
	ahead.configure(scene.vehicles_by_id("sedan"))
	ahead.place(Vector3(at[0].x, 0.6, at[0].y), heading)
	var driver := AiDriver.new(g, lane, 30.0, traffic.rng)
	traffic.cars.append({"car": ahead, "driver": driver})

	var van: Car = scene.car
	van.configure(scene.vehicles_by_id("ambulance"))
	var behind: Array = RoadGraph.sample(path, 12.0)
	van.place(Vector3(behind[0].x, 0.6, behind[0].y), heading)
	scene.toggle_siren()
	await _physics(360)
	check(van.siren_on, "the siren stays on")
	var side := Vector2(-dir.y, dir.x)
	var lateral := (Vector2(ahead.global_position.x, ahead.global_position.z) - at[0] as Vector2).dot(side)
	check(lateral > 0.3, "the car ahead moved right (%.2f)" % lateral)
	check(ahead.model.speed() < 0.5, "and waits (%.1f m/s)" % ahead.model.speed())

	scene.toggle_siren()
	var stopped := ahead.global_position
	await _physics(180)
	check(not van.siren_on, "switched off")
	check(ahead.global_position.distance_to(stopped) > 5.0, "it drives on")

	van.configure(scene.vehicles_by_id("sedan"))
	scene.toggle_siren()
	check(not van.siren_on, "a sedan has no siren")


## A wrecked AI car stays where it is, and a driver who has fled stops instead of crossing town.
func _leftovers(scene: Node) -> void:
	var traffic: Traffic = scene.traffic
	traffic.abandoned.erase(scene.car) # clear() must not free the player's car
	traffic.clear()
	traffic.density = 1.0
	var at: Vector3 = scene.player_body().global_position
	for i in 40:
		if not traffic.cars.is_empty():
			break
		traffic._maintain(at)
	var shell: Car = traffic.cars[0]["car"]
	shell.damage(10000.0)
	for i in 60 * 6:
		await physics_frame
		if not is_instance_valid(shell) or shell.wrecked:
			break
	check(is_instance_valid(shell) and shell.wrecked and not traffic.occupied(shell) and traffic.abandoned.has(shell), "the wreck leaves traffic but not the street")

	var person: Pedestrian = traffic._spawn_ped_at(at + Vector3(3, 0.3, 0), null)
	var walker := PedWalker.new(traffic.graph, 0, 0.0, traffic.rng)
	walker.scare(at)
	walker.update(person, PedWalker.FLEE_TIME + 1.0)
	walker.update(person, 0.1)
	check(walker.done and person.move == Vector2.ZERO, "after fleeing they stand still")
