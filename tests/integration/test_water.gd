extends SceneTree
## Water (core/city/water.gd) in Testtown, with a pond added for the test: a bridge stays dry, a car that drives
## in sinks, a person on foot drowns and comes back, and gentle profiles stop bystanders at the edge.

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
	scene.traffic_density = 0.0
	root.add_child(scene)
	await _physics(20)
	scene.police.density_off = true
	scene.street_events.auto = false

	# A pond on the ground beside the player, far from every road, with a "bridge" across its middle.
	for f in get_nodes_in_group(Water.GROUP):
		(f as Water).roads.clear()
	var mid: Vector3 = scene.player_body().global_position
	var pond := Water.new()
	pond.add_polygon(PackedVector2Array([Vector2(mid.x - 30, mid.z - 30), Vector2(mid.x + 30, mid.z - 30),
			Vector2(mid.x + 30, mid.z + 30), Vector2(mid.x - 30, mid.z + 30)]))
	pond.roads.append({"points": PackedVector2Array([Vector2(mid.x - 40, mid.z), Vector2(mid.x + 40, mid.z)]), "half": 4.0})
	check(pond.covers(Vector2(mid.x, mid.z)) and pond.on_road(Vector2(mid.x, mid.z + 3)) and not pond.on_road(Vector2(mid.x, mid.z + 10)),
			"the pond, its bridge and the water beside it")
	root.add_child(pond)
	check(not Water.at(self, mid) and Water.at(self, mid + Vector3(0, 0, 12)), "dry on the bridge, wet beside it")

	# The car.
	var car: Car = scene.car
	car.place(mid + Vector3(0, 0.3, 0), PI / 2.0)
	await _physics(20)
	check(not car.wrecked, "parked on the bridge: fine")
	car.place(mid + Vector3(0, 0.3, 14), 0.0)
	car.input = DriveInput.make(0.5)
	scene.autopilot = DriveInput.make(0.5)
	for i in 120:
		await physics_frame
		if scene.hud.big_text() != "":
			break
	check(car.sunk and car.wrecked and car.burning <= 0.0, "a car in the water sinks, without fire")
	check(scene.hud.big_text() == "WASTED!", "and takes the driver with it")
	scene.autopilot = null
	for i in 60 * 8:
		await physics_frame
		if scene.hud.big_text() == "":
			break
	check(scene.on_foot() and not scene.ped.knocked and not Water.at(self, scene.ped.global_position), "back on dry land")

	# On foot.
	scene.ped.place(mid + Vector3(10, 0.3, 14))
	await _physics(30)
	check(scene.hud.big_text() == "WASTED!", "a person drowns")
	for i in 60 * 8:
		await physics_frame
		if scene.hud.big_text() == "":
			break
	check(not scene.ped.knocked, "and comes back")

	# Bystanders: they drown too, unless nobody is hurt, when the edge stops them.
	for soft in [false, true]:
		Water.soft = soft
		var p := Pedestrian.new()
		scene.add_child(p)
		p.place(mid + Vector3(-32, 0.3, 20))
		await _physics(20)
		p.move = Vector2(1, 0)
		await _physics(240)
		if soft:
			check(not p.knocked and p.global_position.x < mid.x - 29.0, "gentle: stopped at the edge")
		else:
			check(p.knocked, "a bystander who walks in drowns")
		p.queue_free()
	Water.soft = false

	print("integration: water %s" % ("passed" if failures == 0 else "FAILED"))
	quit(1 if failures > 0 else 0)
