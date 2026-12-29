extends SceneTree
## The lost pet (street events) in the dense generated cities (Port Bruma, and those of packs/ when present): started at seeded road spots and chased so it bolts
## and changes lanes, neither the pet nor its owner is ever inside a building.

var failures := 0
const SPOTS := 8
const FRAMES := 400


func check(cond: bool, msg: String) -> void:
	if not cond:
		failures += 1
		printerr("FAIL: " + msg)


func _initialize() -> void:
	_run.call_deferred()
	create_timer(420.0).timeout.connect(func():
		printerr("FAIL: timed out")
		quit(2))


func _physics(n: int) -> void:
	for i in n:
		await physics_frame


func _run() -> void:
	Packs.rescan("res://packs")
	for id in Packs.city_ids().filter(func(c): return c != "testtown"):
		await _city(id)
	print("integration: pet paths %s" % ("passed" if failures == 0 else "FAILED"))
	quit(1 if failures > 0 else 0)


func _city(id: String) -> void:
	var scene: Node = (load("res://scenes/test_drive.tscn") as PackedScene).instantiate()
	scene.city_id = id
	scene.traffic_density = 0.0
	root.add_child(scene)
	await _physics(20)
	scene.settings.persist = false
	scene.police.density_off = true
	scene.exit_car()
	var se: StreetEvents = scene.street_events
	var buildings: Array = scene.city_map.buildings
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var checked := 0
	for n in SPOTS:
		var from: Vector3 = Places.road_point(scene.road_graph, scene.city.spawn_position(), 0.0, 1.0, rng) \
				if n == 0 else Places.road_point(scene.road_graph, scene.city.spawn_position(), 50.0, 400.0, rng)
		se.stop()
		se.cooldowns.clear()
		if not se.start("lost_pet", from):
			check(false, "%s: the pet event starts at %s" % [id, from])
			continue
		var h = se.handler
		check(not BuildingGuard.inside(buildings, h.owner.global_position), "%s spot %d: the owner is in the open" % [id, n])
		for f in FRAMES:
			if se.handler != h or h.caught:
				break
			if f % 30 == 0: # right behind it: it bolts, turns corners and changes lanes
				var back: Vector3 = h.pet.global_position - h.pet.global_transform.basis.z * -4.0
				scene.ped.place(scene.clear_of_buildings(back) + Vector3.UP * 0.3)
			if f % 10 == 0:
				checked += 1
				check(not BuildingGuard.inside(buildings, h.pet.global_position),
						"%s spot %d frame %d: the pet is in the open at %s" % [id, n, f, h.pet.global_position])
			await physics_frame
	check(checked > SPOTS * 5, "%s: the pet was followed (%d checks)" % [id, checked])
	se.stop()
	scene.queue_free()
	await _physics(5)
