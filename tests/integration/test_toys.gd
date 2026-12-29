extends SceneTree
## Free-roam toys in Testtown: buy them at the toy shop, fit them, send them out, spend the bombs and rounds,
## send a fresh one, lose it, and not during a mission.

var failures := 0
var scene: Node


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
	Progress.load_or_new("testtown", "toys").delete()
	scene = (load("res://scenes/test_drive.tscn") as PackedScene).instantiate()
	scene.city_id = "testtown"
	scene.mission_pack_id = "toys"
	scene.traffic_density = 0.0
	root.add_child(scene)
	await _physics(20)
	scene.police.density_off = true
	scene.progress.add_money(10000)

	# The shop.
	scene.exit_car()
	scene.autowalk = Vector2.ZERO
	var home: Vector3 = scene.ped.global_position
	scene.ped.place(scene.businesses.toy_shops[0] + Vector3.UP * 0.3)
	await _physics(3)
	check(scene.businesses.at(scene.ped.global_position) == "toy", "at the toy shop")
	scene.enter_or_exit()
	check(scene.menu != null, "the shop menu is open")
	scene.menu.pick(2) # weapons
	await _physics(3)
	check(scene.menu != null and scene.menu.items.size() == 4, "the weapons page opens")
	scene.menu.close()
	await _physics(3)
	check(not scene.launch_toy("drone"), "not owned yet")
	var money: int = scene.money
	for id in ["rc", "drone", "battery", "bombs", "charge", "gun"]:
		check(scene.buy_toy(id), "bought %s" % id)
	check(not scene.buy_toy("gun"), "only once")
	check(money - scene.money == 400 + 900 + 250 + 800 + 500 + 900, "paid")
	scene.ped.place(home + Vector3.UP * 0.3)
	await _physics(3)

	# A drone with bombs and a gun.
	scene.progress.set_toy_loadout("drone", 0, ["battery", "bombs", "gun"])
	scene.missions.open_phone()
	await _physics(2)
	scene.missions.phone.toy_launch_requested.emit("drone")
	scene.missions.phone.close()
	await _physics(5)
	check(scene.remote is Drone and scene.toy_free, "the drone is out")
	check(absf(scene.remote_session.capacity - 180.0) < 0.1, "bigger battery")
	# Clear of the player: the drone starts right over their head.
	(scene.remote as Drone).place(scene.ped.global_position + Vector3(20, 8, 0), 0.0)
	await _physics(2)
	check(scene.toy_shoot() and scene.toy_rounds == 29, "one round spent")
	check(scene.toy_trigger() and scene.toy_trigger() and scene.toy_bombs == 0, "two bombs dropped")
	check(not scene.toy_trigger(), "no third bomb")
	await _physics(90)
	check(not scene.ped.knocked, "the player is unhurt")
	var first: Node = scene.remote
	scene.enter_or_exit()
	await _physics(3)
	check(not scene.is_remote() and not is_instance_valid(first), "leaving packs it away")
	check(scene.cam.target == scene.player_body(), "the camera is back")
	check(scene.launch_toy("drone") and scene.toy_bombs == 2 and scene.toy_rounds == 30, "a new one is full")

	# Out of signal.
	(scene.remote as Drone).place(scene.ped.global_position + Vector3(300, 8, 0), 0.0)
	await _physics(5)
	check(not scene.is_remote() and scene.remote_lost == "SIGNAL LOST", "signal lost (%s)" % scene.remote_lost)

	# A stock RC car has nothing to set off; with the charge it blows up.
	scene.progress.set_toy_loadout("rc", 0, [])
	check(scene.launch_toy("rc"), "rc out")
	check(not scene.toy_trigger(), "no charge")
	scene.enter_or_exit()
	scene.progress.set_toy_loadout("rc", 0, ["charge"])
	check(scene.launch_toy("rc"), "rc with a charge")
	(scene.remote as Car).place(scene.ped.global_position + Vector3(20, 0.5, 0), 0.0)
	await _physics(5)
	check(scene.toy_trigger(), "set off")
	await _physics(5)
	check(scene.is_remote() and scene.remote_lost == "RC DESTROYED", "the camera stays on the wreck")
	await _physics(120)
	check(not scene.is_remote() and not scene.toy_free, "then comes back")

	# Missions keep their own toys.
	check(scene.launch_toy("rc"), "rc out again")
	scene.missions.start_mission("toy_1")
	await _physics(5)
	check(scene.missions.running() and scene.is_remote() and not scene.toy_free, "the mission's toy replaces it")
	check(scene.toys.get_children().filter(func(n): return n is Car).is_empty(), "the player's is packed away")
	check(not scene.launch_toy("rc"), "not during a mission")

	Progress.load_or_new("testtown", "toys").delete()
	print("integration: toys %s" % ("passed" if failures == 0 else "FAILED"))
	quit(1 if failures > 0 else 0)
