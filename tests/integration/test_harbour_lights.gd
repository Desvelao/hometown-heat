extends SceneTree
## Harbour Lights, Port Bruma's own story: every job is offered by its boss's conversation, in order, and every
## objective of it can be set up in the city (test_mission_types plays each type; here each step is passed over).

const ORDER := ["faro_1", "faro_2", "faro_3", "faro_4", "molino_1", "molino_2", "molino_3", "molino_4"]

var failures := 0
var scene: Node
var md: MissionDirector


func check(cond: bool, msg: String) -> void:
	if not cond:
		failures += 1
		printerr("FAIL: " + msg)


func _initialize() -> void:
	_run.call_deferred()
	create_timer(300.0).timeout.connect(func():
		printerr("FAIL: timed out")
		quit(2))


func _physics(n: int) -> void:
	for i in n:
		await physics_frame


func _take(id: String) -> void:
	var crew := str(md.pack.missions[id]["crew"])
	if not scene.on_foot():
		scene.exit_car()
	scene.ped.place(md.bosses[crew].global_position + Vector3(1.0, 0.3, 0))
	await _physics(10)
	check(md.talk_target().get("kind", "") == "boss", "%s: at the boss" % id)
	scene.enter_or_exit()
	check(md.dialogue_box != null, "%s: the boss talks" % id)
	if md.dialogue_box == null:
		return
	var box := md.dialogue_box
	for guard in 40:
		if md.dialogue_box != box:
			break
		for i in 16:
			box.advance()
		box.choose_visible(0)
	await _physics(2)
	check(md.running() and md.active["id"] == id, "%s: offered and started" % id)


func _run() -> void:
	Progress.load_or_new("bruma", "harbour_lights").delete()
	scene = (load("res://scenes/test_drive.tscn") as PackedScene).instantiate()
	scene.city_id = "bruma"
	scene.mission_pack_id = "harbour_lights"
	scene.traffic_density = 0.0
	root.add_child(scene)
	await _physics(20)
	scene.police.density_off = true
	md = scene.missions
	check(md.pack != null and md.pack.id == "harbour_lights", "the city's own story is playing")
	check(md.bosses.size() == 2, "Nora and Teo are on the map")
	for id in ORDER:
		await _take(id)
		# A way back to the boss is done at once: the test still stands there.
		for guard in 10:
			if not md.running() or md.dialogue_box != null:
				break
			check(md.handler != null and md.handler.failure == "", "%s step %d is set up" % [id, md.step])
			md._next_step()
			await _physics(2)
		check(md.progress.is_done(id), "%s passed" % id)
		scene.wanted.clear()
	md.progress.delete()
	if failures == 0:
		print("integration: harbour lights passed")
	quit(1 if failures > 0 else 0)
