extends SceneTree
## Missions in Testtown (empty streets, fresh progress): the payphone intro by conversation, a boss's job,
## a delivery that runs out of time, a side-job race, and progress surviving a reload.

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


func _scene() -> Node:
	var scene: Node = (load("res://scenes/test_drive.tscn") as PackedScene).instantiate()
	scene.city_id = "testtown"
	scene.mission_pack_id = "streets"
	scene.traffic_density = 0.0
	root.add_child(scene)
	return scene


func _teleport(scene: Node, at: Vector3) -> void:
	scene.player_body().global_position = at + Vector3.UP * 0.8
	if not scene.on_foot():
		scene.car.place(at + Vector3.UP * 0.6, scene.car.model.heading)


func _run() -> void:
	Progress.load_or_new("testtown", "streets").delete()
	var scene := _scene()
	await _physics(20)
	var md: MissionDirector = scene.missions
	check(md.pack != null and md.pack.id == "streets", "the streets pack is playing")
	check(md.bosses.size() == 3 and md.payphones.size() == 1, "three bosses and the town's payphone")

	# The payphone: answer, accept -> Wrong Number starts.
	scene.exit_car()
	scene.ped.place(md.payphones[0] + Vector3(1, 0.3, 0))
	await _physics(5)
	check(md.talk_target().get("kind", "") == "payphone", "standing at the payphone")
	scene.enter_or_exit()
	check(md.busy() and md.dialogue_box != null, "the call is on screen")
	md.dialogue_box.choose_visible(0) # Answer
	md.dialogue_box.advance()
	md.dialogue_box.advance()
	md.dialogue_box.choose_visible(0) # Where do I find them?
	await _physics(2)
	check(md.running() and md.active["id"] == "wrong_number", "Wrong Number started")
	for crew in ["velvet", "dockside", "neon"]:
		_teleport(scene, md.homes[crew])
		await _physics(3)
	await _physics(2)
	check(md.progress.is_done("wrong_number"), "Wrong Number passed")
	check(scene.money == Progress.START_MONEY + 250, "paid (%d)" % scene.money)

	# Mama Rosa's Shopping List: get the sports car, deliver it.
	scene.ped.place(md.bosses["velvet"].global_position + Vector3(1, 0, 0))
	await _physics(3)
	scene.enter_or_exit()
	md.dialogue_box.advance()
	md.dialogue_box.choose_visible(0) # Got work for me?
	md.dialogue_box.choose_visible(0) # I'm in.
	await _physics(2)
	check(md.running() and md.active["id"] == "velvet_1", "Shopping List started")
	var sports := md.mission_car
	check(sports != null and sports.def.id == "sports", "a sports car to steal")
	scene.ped.place(sports.global_position + sports.global_transform.basis.x * 2.0 + Vector3.UP * 0.3)
	scene.enter_or_exit()
	await _physics(3)
	check(scene.car == sports, "in the sports car")
	_teleport(scene, md.homes["velvet"])
	await _physics(20)
	check(md.progress.is_done("velvet_1"), "delivered: Shopping List passed")
	check(md.progress.respect_of("velvet") == 10, "Velvet respect up")

	# A side-job courier run that runs out of time.
	md.start_mission("side_delivery")
	_teleport(scene, md._target)
	await _physics(5)
	check(md.running() and md.step == 1, "parcel picked up")
	md.time_left = 0.05
	await _physics(5)
	check(not md.running() and scene.hud.big_text() == "MISSION FAILED", "out of time: failed")

	# A side-job race through its checkpoints.
	var money_before: int = scene.money
	md.start_mission("side_race")
	var cps := md._checkpoints.size()
	for i in cps:
		_teleport(scene, md._target)
		await _physics(3)
	check(not md.running() and scene.money == money_before + 400, "race won and paid")

	# The phone stops the car without sending it backwards.
	scene.car.place(scene.car.global_position + Vector3.UP * 0.2, scene.car.model.heading)
	md.open_phone()
	await _physics(90)
	check(scene.car.model.speed() < 0.5, "a car stays put while the phone is open (%.1f m/s)" % scene.car.model.speed())
	md.phone.close()
	await _physics(2)

	# Progress survives a reload.
	var money_now: int = scene.money
	scene.queue_free()
	await _physics(3)
	var again := _scene()
	await _physics(10)
	check(again.missions.progress.is_done("velvet_1") and again.money == money_now, "progress kept across a reload")
	Progress.load_or_new("testtown", "streets").delete()

	print("integration: missions %s" % ("passed" if failures == 0 else "FAILED"))
	quit(1 if failures > 0 else 0)
