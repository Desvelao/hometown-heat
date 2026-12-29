extends SceneTree
## Several mission packs switched on together in Testtown: one world with every crew, one shared save.

var failures := 0
var scene: Node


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
	var shared := Progress.path_for("testtown", MissionPack.SHARED_ID)
	SaveGame.delete(shared)
	scene = (load("res://scenes/test_drive.tscn") as PackedScene).instantiate()
	scene.city_id = "testtown"
	scene.traffic_density = 0.0
	root.add_child(scene)
	await _physics(20)
	scene.police.density_off = true
	scene.set_packs(["streets", "training"])
	await _physics(5)
	var md: MissionDirector = scene.missions
	check(scene.active_pack_ids() == ["streets", "training"], "both packs are in play")
	check(md.bosses.has("velvet") and md.bosses.has("academy"), "the bosses of both packs stand in the city")
	check(md.pack.missions.has("velvet_1") and md.pack.missions.has("lesson_1"), "missions of both")
	check(scene.progress.pack_id == "all", "they share one save")
	md.start_mission("lesson_1")
	await _physics(3)
	check(md.running(), "a lesson of the second pack starts")
	md._fail("TEST")
	await _physics(3)
	scene.progress.mark_done("wrong_number")
	scene.progress.save()
	scene.set_packs(["streets"])
	check(scene.pack.id == "streets" and scene.progress.is_done("wrong_number"), "switching one off keeps what was done")
	check(not scene.missions.bosses.has("academy"), "Coach Nina is gone")
	SaveGame.delete(shared)
	scene.settings.set_value("mission_packs", [])
	scene.settings.save()
	print("integration: packs %s" % ("passed" if failures == 0 else "FAILED"))
	quit(1 if failures > 0 else 0)
