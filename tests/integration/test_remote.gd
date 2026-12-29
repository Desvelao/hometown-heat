extends SceneTree
## The remote-control jobs of the `toys` pack in Testtown (empty streets): the player stays put and can be hurt while
## an RC car or a drone does the job; losing the signal, the battery or the toy fails it.

var failures := 0
var scene: Node
var md: MissionDirector
var failed := 0


func check(cond: bool, msg: String) -> void:
	if not cond:
		failures += 1
		printerr("FAIL: " + msg)


func _initialize() -> void:
	_run.call_deferred()
	create_timer(200.0).timeout.connect(func():
		printerr("FAIL: timed out")
		quit(2))


func _physics(n: int) -> void:
	for i in n:
		await physics_frame


func _start(id: String) -> void:
	md.start_mission(id)
	await _physics(5)
	check(md.running(), "%s started" % id)


## Drives the toy to `at` with scripted input (a straight line: Testtown is flat), or teleports it.
func _toy_to(at: Vector3) -> void:
	var toy: CharacterBody3D = scene.remote
	if toy is Car:
		(toy as Car).place(at + Vector3.UP * 0.4, 0.0)
	else:
		(toy as Drone).place(at + Vector3.UP * 8.0, 0.0)
	await _physics(4)


func _run() -> void:
	Progress.load_or_new("testtown", "toys").delete()
	scene = (load("res://scenes/test_drive.tscn") as PackedScene).instantiate()
	scene.city_id = "testtown"
	scene.mission_pack_id = "toys"
	scene.traffic_density = 0.0
	root.add_child(scene)
	await _physics(20)
	md = scene.missions
	md.mission_failed.connect(func(_id, _why): failed += 1)
	scene.police.density_off = true
	scene.exit_car()
	scene.autowalk = Vector2.ZERO
	for job in md.pack.side_jobs() + md.pack.missions.values():
		check(MissionPack.playable(job, scene.city), "%s can be played in Testtown" % job["id"])

	# The race: the camera goes to the toy, the player's body does not move.
	var home: Vector3 = scene.ped.global_position
	await _start("toy_1")
	check(scene.is_remote() and scene.remote is Car, "the RC car is out")
	check(scene.cam.target == scene.remote, "the camera follows the toy")
	await _physics(30)
	check(scene.ped.global_position.distance_to(home) < 0.5, "the player stands still")
	while md.running() and md.handler != null and md.handler.gates.size() > 0:
		await _toy_to(md.handler.target)
	await _physics(5)
	check(not md.running() and md.progress.is_done("toy_1"), "toy_1 passed")
	check(not scene.is_remote() and scene.cam.target == scene.player_body(), "the camera is back on the player")

	# Letting go fails the job.
	await _start("toy_1")
	var before := failed
	scene.enter_or_exit()
	await _physics(5)
	check(not md.running() and failed == before + 1, "letting go fails it")

	# Out of signal.
	await _start("toy_1")
	(scene.remote as Car).place(scene.ped.global_position + Vector3(200, 0.5, 0), 0.0)
	await _physics(5)
	check(not md.running() and scene.remote_lost == "SIGNAL LOST", "far away the signal is lost (%s)" % scene.remote_lost)

	# Battery.
	await _start("toy_1")
	scene.remote_session.battery = 0.01
	await _physics(5)
	check(not md.running() and scene.remote_lost == "BATTERY EMPTY", "an empty battery fails it")

	# The parcel goes there and back.
	md.progress.mark_done("toy_1")
	await _start("toy_2")
	await _toy_to(md.handler.target)
	check(md.running() and md.handler._going_back, "the parcel is delivered, now it comes back")
	await _toy_to(home)
	await _physics(5)
	check(md.progress.is_done("toy_2"), "toy_2 passed")

	# The bomb run: HORN blows the RC car up beside the target.
	await _start("toy_3")
	check(scene.remote_armed, "the RC car is armed")
	var target: Car = md.handler.target_car
	await _toy_to(target.global_position + Vector3(2, 0, 0))
	(scene.remote as Car).detonate()
	await _physics(10)
	check(md.progress.is_done("toy_3"), "toy_3 passed")

	# A bomb far from the target misses.
	md.progress.mark_done("toy_3")
	await _start("toy_3")
	await _toy_to(scene.ped.global_position + Vector3(25, 0, 25)) # clear of the player and the target
	(scene.remote as Car).detonate()
	await _physics(10)
	check(not md.running() and failed == before + 4, "a miss fails the job (%d)" % failed)

	# The drone scouts every spot.
	await _start("toy_4")
	check(scene.remote is Drone, "the drone is up")
	while md.running() and md.handler != null and md.handler.spots.size() > 0:
		for i in 8: # it sinks when nobody holds UP: put it back up now and then
			if md.handler == null or md.handler.spots.is_empty():
				break
			await _toy_to(md.handler.spots[0])
			await _physics(30)
	await _physics(5)
	check(md.progress.is_done("toy_4"), "toy_4 passed (lost %s)" % scene.remote_lost)

	# The player's body stays vulnerable: wasted while flying ends the session.
	md.progress.mark_done("toy_4")
	await _start("toy_5")
	check(scene.is_remote(), "flying again")
	scene.ped.knock_down(Vector3.ZERO)
	await _physics(10)
	check(not scene.is_remote(), "the session ends when the player is wasted")

	Progress.load_or_new("testtown", "toys").delete()
	# Leaving a toy gives the buttons back as they were, on foot or driving.
	for on_foot in [true, false]:
		var t: TouchControls = scene.touch
		t.set_on_foot(on_foot)
		t.set_remote("rc", false)
		t.set_remote("rc", true)
		t.set_remote("", false)
		check(t._on_foot == on_foot and t._gas.text == ("FIRE" if on_foot else "GAS"), "buttons back (on foot: %s)" % on_foot)

	print("integration: remote %s" % ("passed" if failures == 0 else "FAILED"))
	quit(1 if failures > 0 else 0)
