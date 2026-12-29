extends SceneTree
## The motorbike in Testtown: the rider shows while on it, a hard crash throws them off and they get up, and an
## AI rider can be knocked off or dragged off.

var failures := 0


func check(cond: bool, msg: String) -> void:
	if not cond:
		failures += 1
		printerr("FAIL: " + msg)


func _initialize() -> void:
	_run.call_deferred()
	create_timer(180.0).timeout.connect(func():
		printerr("FAIL: timed out")
		quit(2))


func _physics(n: int) -> void:
	for i in n:
		await physics_frame


func _bike(scene: Node, at: Vector3) -> Car:
	var bike := Car.new()
	scene.add_child(bike)
	for d in scene.vehicles:
		if d.id == "motorbike":
			bike.configure(d)
	bike.place(at, 0.0)
	return bike


func _run() -> void:
	Progress.load_or_new("testtown", "streets").delete()
	var scene: Node = (load("res://scenes/test_drive.tscn") as PackedScene).instantiate()
	scene.city_id = "testtown"
	scene.mission_pack_id = "streets"
	scene.traffic_density = 0.0
	root.add_child(scene)
	await _physics(20)
	scene.police.density_off = true
	scene.exit_car()
	var ped: Pedestrian = scene.ped
	var bike := _bike(scene, ped.global_position + Vector3(3, 0.3, 0))
	await _physics(20)

	scene.enter_car(bike)
	check(not ped.visible and bike.rider().get("key") == "Player", "the player is seen on the bike")
	scene.exit_car()
	check(ped.visible and bike.rider().is_empty(), "and off it")

	# A hard crash (the signal the car sends on hitting a wall).
	scene.enter_car(bike)
	var health := ped.health
	bike.crashed.emit(null, 15.0)
	check(scene.on_foot() and ped.stun > 0.0, "thrown off")
	check(ped.health < health and ped.health > 0.0, "hurt, not dead (%f)" % ped.health)
	scene.enter_or_exit()
	check(scene.on_foot(), "no getting back on while down")
	await _physics(int(Pedestrian.TUMBLE_TIME * 60) + 30)
	check(ped.stun <= 0.0 and not ped.knocked, "up again")

	# AI riders.
	for how in ["unseat", "eject"]:
		var ai := _bike(scene, ped.global_position + Vector3(8, 0.3, 0))
		scene.remove_child(ai)
		scene.traffic.add_child(ai)
		scene.traffic._seat_rider(ai)
		scene.traffic.cars.append({"car": ai, "driver": AiDriver.new(scene.road_graph, 0, 0.0, scene.traffic.rng)})
		var shirt: Color = ai.rider()["shirt"]
		var before: int = scene.traffic.peds.size()
		if how == "unseat":
			check(scene.traffic.unseat(ai, Vector3.FORWARD * 5.0), "knocked off")
		else:
			scene.traffic.eject_driver(ai, ped.global_position)
		check(scene.traffic.peds.size() == before + 1, "%s: the rider is on the street" % how)
		var who: Pedestrian = scene.traffic.peds.back()["ped"]
		check(who.shirt == shirt and who.knocked == (how == "unseat"), "%s: the same person" % how)
		check(ai.rider().is_empty() and not scene.traffic.occupied(ai), "%s: the bike is free" % how)
		ai.queue_free()
		scene.traffic.forget(ai)
	quit(1 if failures > 0 else 0)
