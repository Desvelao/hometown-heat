extends SceneTree
## Driving school lessons that read what the player does: reversing, the horn and the radio, in Testtown.

var failures := 0
var scene: Node
var md: MissionDirector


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
	Progress.load_or_new("testtown", "training").delete()
	scene = (load("res://scenes/test_drive.tscn") as PackedScene).instantiate()
	scene.city_id = "testtown"
	scene.mission_pack_id = "training"
	scene.traffic_density = 0.0
	root.add_child(scene)
	await _physics(20)
	md = scene.missions
	scene.police.density_off = true
	check(md.pack != null and md.pack.id == "training", "the training pack is playing")
	await _reverse()
	await _horn_and_radio()
	Progress.load_or_new("testtown", "training").delete()
	print("integration: training %s" % ("passed" if failures == 0 else "FAILED"))
	quit(1 if failures > 0 else 0)


func _in_car() -> void:
	if scene.on_foot():
		var car := Car.new()
		car.name = "PlayerCar"
		scene.add_child(car)
		car.configure(scene.vehicles_by_id("sedan"))
		car.place(scene.ped.global_position + Vector3(3, 0.6, 0), 0.0)
		scene.enter_car(car)
	scene.car.repair()


func _reverse() -> void:
	_in_car()
	md.start_mission("lesson_3")
	await _physics(3)
	check(md.running() and md.handler.o.get("skill") == "reverse", "lesson 3 starts with the reverse drill")
	for i in 20:
		scene.car.model.velocity = -scene.car.model.forward() * 3.0
		await physics_frame
	check(md.running() and md.handler.count > 0.5, "backing up counts (%.1f m)" % md.handler.count)
	for i in 600:
		if md.handler.o.get("skill") != "reverse":
			break
		scene.car.model.velocity = -scene.car.model.forward() * 6.0
		await physics_frame
	check(md.handler.o.get("skill") != "reverse", "30 m of reversing passes the drill")


func _horn_and_radio() -> void:
	_in_car()
	md.start_mission("lesson_5")
	await _physics(3)
	if scene.input_mode() == "touch":
		check(md.handler.o.get("skill") != "horn", "the touch screen has no horn: that step passes")
		return
	check(md.running() and md.handler.o.get("skill") == "horn", "lesson 5 asks for the horn")
	for i in 2:
		Input.action_press("horn")
		await _physics(2)
		Input.action_release("horn")
		await _physics(2)
	await _physics(2)
	check(md.running() and md.handler.o.get("skill") == "radio", "two blasts, then the radio")
	scene.radio.next_station()
	scene.radio.next_station()
	await _physics(3)
	check(md.running() and md.handler.o.get("type") == "goto", "two station changes, then the phone")
