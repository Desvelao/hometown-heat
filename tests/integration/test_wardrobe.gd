extends SceneTree
## The safehouse wardrobe in the game: buying and wearing characters, and the look kept on a bike and after a
## respawn.

var failures := 0


func _init() -> void:
	_run.call_deferred()


func _check(cond: bool, msg: String) -> void:
	if not cond:
		failures += 1
		printerr("FAIL: %s" % msg)


func _run() -> void:
	var scene: Node = (load("res://scenes/test_drive.tscn") as PackedScene).instantiate()
	scene.city_id = "testtown"
	scene.traffic_density = 0.0
	root.add_child(scene)
	for i in 20:
		await physics_frame
	var progress: Progress = scene.progress
	progress.persist = false
	progress.character = CharacterDef.DEFAULT
	progress.characters = []
	progress.money = 500
	scene.exit_car()

	_check(not scene.choose_character("boss"), "too dear")
	_check(progress.money == 500 and progress.character == CharacterDef.DEFAULT, "nothing paid or changed")
	_check(not scene.choose_character("no_such"), "unknown")
	_check(scene.choose_character("skater") and progress.money == 500, "a free one costs nothing")
	_check(scene.choose_character("drifter") and progress.money == 100, "bought")
	_check(scene.choose_character("skater") and scene.choose_character("drifter") and progress.money == 100, "paid once")
	_check(scene.ped.look == CharacterDef.find("drifter"), "worn")

	scene.open_safehouse()
	scene.menu.pick(scene.menu.items.size() - 1)
	await process_frame
	await process_frame
	_check(scene.menu is WardrobeScreen, "the safehouse opens the wardrobe")
	if scene.menu is WardrobeScreen:
		scene.menu.step(1)
		scene.menu.close()
	_check(scene.menu == null, "closed")

	scene._respawn()
	_check(scene.ped.look == CharacterDef.find("drifter"), "the same after a respawn")

	var bike: Car = scene.car if scene.car != null else Car.new()
	for d in scene.vehicles:
		if d.id == "motorbike":
			bike = Car.new()
			bike.configure(d)
			scene.add_child(bike)
	scene.enter_car(bike)
	_check(bike.rider().get("look") == CharacterDef.find("drifter"), "on the bike")
	scene.choose_character("skater")
	_check(bike.rider().get("look") == CharacterDef.find("skater"), "changes there too")

	print("integration: wardrobe %s" % ("passed" if failures == 0 else "FAILED"))
	quit(1 if failures > 0 else 0)
