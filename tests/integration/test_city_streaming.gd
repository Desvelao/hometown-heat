extends SceneTree
## Loads Port Bruma and checks chunk streaming: chunks near the car are built,
## far ones are freed after a teleport, and the car rests on the ground at the spawn.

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
	scene.city_id = "bruma"
	scene.traffic_density = 0.0 # scripted route: empty streets
	root.add_child(scene)
	await _physics(40)
	var car: Car = scene.car
	var streamer: CityStreamer = scene.streamer
	var pkg: CityPackage = scene.city
	check(pkg.city_name() != "" and scene.city_id == "bruma", "Port Bruma is loaded")
	check(car.is_on_floor(), "the car rests on the ground at the spawn (y=%.2f)" % car.global_position.y)
	var all_ids := pkg.chunk_ids()
	var near: Array = streamer.loaded_ids()
	check(near.size() > 0 and near.size() < all_ids.size(), "only nearby chunks are loaded (%d of %d)" % [near.size(), all_ids.size()])

	# Teleport onto a street in the far corner chunk, facing along it: new chunks load, the old ones go.
	var b := pkg.bounds()
	var corner := "%d_%d" % [int((b.size.x - 1.0) / 256.0), int((b.size.y - 1.0) / 256.0)]
	var road := _longest_street(pkg.load_chunk(corner))
	check(not road.is_empty(), "the corner chunk %s has a street" % corner)
	var a := Vector2(road["points"][0][0], road["points"][0][1])
	var c := Vector2(road["points"][1][0], road["points"][1][1])
	var d := (c - a).normalized()
	car.place(Vector3(a.x, 1.0, a.y), atan2(-d.x, -d.y))
	await _physics(80)
	var far: Array = streamer.loaded_ids()
	check(far != near, "chunks follow the car (%s -> %s)" % [str(near), str(far)])
	check(far.has(corner), "the corner chunk %s is loaded" % corner)
	for id in near:
		if not far.has(id):
			check(streamer.get_node_or_null("Chunk_%s" % id) == null, "chunk %s was freed" % id)
	check(car.global_position.y > -0.5, "never fell through the ground")

	scene.autopilot = DriveInput.make(0.5)
	await _physics(90)
	check(car.global_position.y > -0.5 and car.global_position.y < 10.0, "drives on the ground (y=%.2f)" % car.global_position.y)

	await _next_city(scene)

	print("integration: city streaming %s" % ("passed" if failures == 0 else "FAILED"))
	quit(1 if failures > 0 else 0)


## Switching city lands on the new city's spawn, or where its save left the player.
func _next_city(scene: Node) -> void:
	scene.autopilot = null
	scene.police.density_off = true
	scene.mission_pack_id = "streets"
	var ids := Packs.city_ids()
	var next_id: String = ids[(ids.find(scene.city_id) + 1) % ids.size()]
	var after: String = ids[(ids.find(next_id) + 1) % ids.size()]
	for id in [next_id, after]:
		Progress.load_or_new(id, "streets").delete()
	scene.next_city()
	await _physics(20)
	var spawn: Vector3 = scene.city.spawn_position()
	check(scene.city_id == next_id and scene.player_body().global_position.distance_to(spawn) < 3.0, "at the new city's spawn")
	var saved := Progress.load_or_new(after, "streets")
	var pkg := Packs.load_city(after)
	var spot := pkg.spawn_position() + Vector3(30, 0, 0)
	saved.position = spot
	saved.save()
	scene.next_city()
	await _physics(20)
	var at: Vector3 = scene.player_body().global_position
	check(scene.on_foot() and Vector2(at.x - spot.x, at.z - spot.z).length() < 25.0, "back where the save left them")
	saved.delete()


func _longest_street(chunk: Dictionary) -> Dictionary:
	var best := {}
	var best_len := 0.0
	for r in chunk.get("roads", []):
		if not r["kind"] in ["street", "avenue"]:
			continue
		var p0 := Vector2(r["points"][0][0], r["points"][0][1])
		var p1 := Vector2(r["points"][1][0], r["points"][1][1])
		if p0.distance_to(p1) > best_len:
			best_len = p0.distance_to(p1)
			best = r
	return best
