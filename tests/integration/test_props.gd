extends SceneTree
## Testtown: a car knocks a lamp over at speed and loses some of it, stops against it when slow, and drives
## through with the option off.

var failures := 0


func check(cond: bool, msg: String) -> void:
	if not cond:
		failures += 1
		printerr("FAIL: " + msg)


func _initialize() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


## Drives the player's car north at `speed` into a lone lamp 10 m ahead: [the field, the car].
func _drive_at_lamp(scene: Node, speed: float) -> PropField:
	for f in get_nodes_in_group("prop_fields"):
		f.free()
	var field := PropField.new()
	field.add("lamp", Vector2(0, 160), 1.0, null, 0)
	root.add_child(field)
	scene.car.place(Vector3(0, 0.6, 170), 0.0) # the central avenue, facing north
	scene.car.model.velocity = Vector2(0, -speed)
	scene.autopilot = DriveInput.make(0.2)
	await _frames(int(12.0 / speed * 60.0) + 30)
	return field


func _broken(field: PropField) -> bool:
	return field._cells.values()[0][0]["broken"]


func _run() -> void:
	var scene: Node = (load("res://scenes/test_drive.tscn") as PackedScene).instantiate()
	scene.city_id = "testtown"
	scene.traffic_density = 0.0
	root.add_child(scene)
	await _frames(20)
	PropField.enabled = true

	var field := await _drive_at_lamp(scene, 20.0)
	check(_broken(field), "a fast car knocks the lamp over")
	check(scene.car.global_position.z < 158.0, "and goes on")
	check(scene.car.model.speed() < 18.0, "slower than it came (%.1f)" % scene.car.model.speed())
	field.free()

	scene.autopilot = null
	field = await _drive_at_lamp(scene, 3.0)
	check(not _broken(field), "a slow car does not")
	check(scene.car.global_position.z > 162.0, "and stops against it (%.1f)" % scene.car.global_position.z)
	field.free()

	PropField.enabled = false
	field = await _drive_at_lamp(scene, 20.0)
	check(not _broken(field) and scene.car.global_position.z < 158.0, "option off: straight through")
	PropField.enabled = true

	print("integration: props %s" % ("passed" if failures == 0 else "FAILED"))
	quit(1 if failures > 0 else 0)
