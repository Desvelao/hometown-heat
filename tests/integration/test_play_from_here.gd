extends SceneTree
## A test run from the editor (--at / --mission): the player is put there, the mission starts with its
## requirements met, and neither progress nor settings are written.

var failures := 0


func check(cond: bool, msg: String) -> void:
	if not cond:
		failures += 1
		printerr("FAIL: " + msg)


func _initialize() -> void:
	_run.call_deferred()
	create_timer(60.0).timeout.connect(func():
		printerr("FAIL: timed out")
		quit(2))


func _physics(n: int) -> void:
	for i in n:
		await physics_frame


func _scene(at: Variant, mission: String) -> Node:
	var scene: Node = (load("res://scenes/test_drive.tscn") as PackedScene).instantiate()
	scene.city_id = "bruma"
	scene.mission_pack_id = "harbour_lights"
	scene.start_at = at
	scene.start_mission = mission
	scene.traffic_density = 0.0
	root.add_child(scene)
	return scene


func _run() -> void:
	var path := Progress.path_for("bruma", "harbour_lights")
	Progress.load_or_new("bruma", "harbour_lights").delete()

	var scene := _scene(Vector2(150, -60), "")
	await _physics(20)
	var graph := RoadGraph.from_dict(scene.city.load_graph())
	var want := Places.snap(graph, Vector3(150, 0, -60))
	var me: Vector3 = scene.player_body().global_position
	check(Vector2(me.x - want.x, me.z - want.z).length() < 3.0, "started at the spot (%s)" % str(me))
	check(scene.test_run and not scene.progress.persist and not scene.settings.persist, "a test run")
	scene.save_game()
	check(not FileAccess.file_exists(path), "no progress file")
	scene.queue_free()
	await _physics(3)

	scene = _scene(null, "faro_3")
	await _physics(20)
	var md: MissionDirector = scene.missions
	check(md.running() and md.active["id"] == "faro_3", "the mission runs")
	check(md.progress.is_done("faro_2") and md.progress.is_done("faro_1"), "what it needs counts as done")
	var boss: Vector3 = md.bosses["faro"].global_position
	me = scene.player_body().global_position
	check(Vector2(me.x - boss.x, me.z - boss.z).length() < 15.0, "by the giver")
	check(not FileAccess.file_exists(path), "still no progress file")
	if failures == 0:
		print("integration: play from here passed")
	quit(1 if failures > 0 else 0)
