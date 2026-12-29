extends SceneTree
## Plays scenes/test_drive.tscn on foot: get out of the car, walk, get back in, then walk to a parked car,
## take it and drive it away, and check the first car is still there.

var failures := 0


func check(cond: bool, msg: String) -> void:
	if not cond:
		failures += 1
		printerr("FAIL: " + msg)


func _initialize() -> void:
	_run.call_deferred()
	create_timer(120.0).timeout.connect(func():
		printerr("FAIL: timed out")
		quit(2))


func _physics(n: int) -> void:
	for i in n:
		await physics_frame


func _run() -> void:
	var scene: Node = (load("res://scenes/test_drive.tscn") as PackedScene).instantiate()
	scene.city_id = "testtown"
	scene.traffic_density = 0.0 # scripted route: empty streets
	root.add_child(scene)
	await _physics(30)
	var first: Car = scene.car
	check(scene.parked.count() > 0, "parked cars along the streets (%d)" % scene.parked.count())

	scene.exit_car()
	await _physics(20)
	var ped: Pedestrian = scene.ped
	check(scene.on_foot() and ped.visible, "out of the car")
	check(ped.global_position.distance_to(first.global_position) < 3.0, "beside the car")
	check(scene.cam.target == ped, "the camera follows the player")
	check(ped.is_on_floor(), "standing on the ground")

	scene.autowalk = Vector2(-1, 0) # west, away from the car
	await _physics(60)
	scene.autowalk = Vector2.ZERO
	await _physics(10)
	var walked := ped.global_position.distance_to(first.global_position)
	check(walked > 4.0, "walked away (%.1f m)" % walked)

	scene.autowalk = Vector2(1, 0)
	await _physics(45)
	scene.autowalk = Vector2.ZERO
	scene.enter_or_exit()
	check(scene.car == first, "back in the first car")
	check(not ped.visible and ped.collision_layer == 0, "the player is hidden while driving")

	# Walk up to a parked car and take it.
	scene.exit_car()
	var target: Car = scene.parked.all_cars().filter(func(c): return not c.name.begins_with("Job_"))[0]
	ped.place(target.global_position + Vector3(target.def.size.x / 2.0 + 0.8, 0.2, 0.0))
	await _physics(10)
	check(scene.nearest_car(ped.global_position) == target, "the parked car is the nearest one")
	scene.enter_or_exit()
	check(scene.car == target, "took the parked car")
	var start := target.global_position
	scene.autopilot = DriveInput.make(1.0)
	await _physics(120)
	check(target.global_position.distance_to(start) > 10.0, "and drove it away (%.1f m)" % target.global_position.distance_to(start))
	check(is_instance_valid(first) and first.is_inside_tree(), "the first car is still in the world")

	print("integration: on foot %s" % ("passed" if failures == 0 else "FAILED"))
	quit(1 if failures > 0 else 0)
