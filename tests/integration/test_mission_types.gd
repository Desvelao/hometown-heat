extends SceneTree
## Every new objective type, played through its side job in Testtown (empty streets), and the mission options:
## fail conditions, bonus, optional steps, checkpoints, groups, rewards and generated jobs.

var failures := 0
var scene: Node
var md: MissionDirector


func check(cond: bool, msg: String) -> void:
	if not cond:
		failures += 1
		printerr("FAIL: " + msg)


func _initialize() -> void:
	_run.call_deferred()
	create_timer(280.0).timeout.connect(func():
		printerr("FAIL: timed out")
		quit(2))


func _physics(n: int) -> void:
	for i in n:
		await physics_frame


## Puts the player (in the car or on foot, as they are) at `at`, standing still.
func _go(at: Vector3) -> void:
	if scene.on_foot():
		scene.ped.place(at + Vector3.UP * 0.4)
	else:
		scene.car.place(at + Vector3.UP * 0.6, scene.car.model.heading)


func _drive() -> void:
	if scene.on_foot():
		var car := Car.new()
		car.name = "PlayerCar"
		scene.add_child(car)
		car.configure(scene.vehicles_by_id("sedan"))
		car.place(scene.ped.global_position + Vector3(3, 0.6, 0), 0.0)
		scene.enter_car(car)
	scene.car.repair()


func _start(id: String) -> void:
	_drive()
	md.start_mission(id)
	await _physics(3)
	check(md.running(), "%s started" % id)


## The job ended and paid at least its reward.
func _passed(id: String, before: int) -> void:
	await _physics(3)
	check(not md.running() and md.progress.is_done(id), "%s passed (step %d, %s)" % [id, md.step, scene.hud.objective_text()])
	var reward := int(md.pack.missions[id]["reward"]["money"])
	check(scene.money >= before + reward, "%s paid (%d, then %d)" % [id, before, scene.money])


func _run() -> void:
	Progress.load_or_new("testtown", "streets").delete()
	scene = (load("res://scenes/test_drive.tscn") as PackedScene).instantiate()
	scene.city_id = "testtown"
	scene.mission_pack_id = "streets"
	scene.traffic_density = 0.0
	root.add_child(scene)
	await _physics(20)
	md = scene.missions
	scene.police.density_off = true
	for job in md.pack.side_jobs():
		check(MissionPack.playable(job, scene.city), "%s can be played in Testtown" % job["id"])
	await _small()
	await _medium()
	await _options()
	await _story()
	Progress.load_or_new("testtown", "streets").delete()
	print("integration: mission types %s" % ("passed" if failures == 0 else "FAILED"))
	quit(1 if failures > 0 else 0)


func _small() -> void:
	var before: int = scene.money
	await _start("side_survive")
	check(scene.wanted.stars == 2 and scene.wanted.hold, "two stars that stay")
	scene.wanted.tick(100.0, false)
	check(scene.wanted.stars == 2, "no cooling down")
	md.time_left = 0.01
	await _passed("side_survive", before)
	check(not scene.wanted.hold, "the level cools down again afterwards")
	scene.wanted.clear()

	before = scene.money
	await _start("side_collect")
	check(md.handler.spots.size() == 4, "four bags")
	while md.running() and not md.handler.spots.is_empty():
		_go(md.handler.spots[0])
		await _physics(3)
	await _passed("side_collect", before)

	before = scene.money
	await _start("side_drops")
	while md.running() and not md.handler.spots.is_empty():
		_go(md.handler.spots[0])
		await _physics(10)
	await _passed("side_drops", before)

	await _start("side_drops")
	scene.car.damage(scene.car.def.toughness * 0.7)
	await _physics(3)
	check(not md.running(), "battered parcels fail")

	before = scene.money
	await _start("side_wait")
	_go(md.handler.target)
	await _physics(30)
	check(md.handler.progress > 0.0, "the wait counts")
	_go(md.handler.target + Vector3(30, 0, 0))
	await _physics(3)
	check(md.handler.progress == 0.0, "leaving starts over")
	_go(md.handler.target)
	await _physics(3)
	md.handler.progress = 19.9
	await _physics(12)
	await _passed("side_wait", before)

	before = scene.money
	await _start("side_hit")
	check(md.thugs().size() == 1, "the mark can be aimed at")
	md.thugs()[0].hurt(500.0, Vector3.ZERO)
	await _passed("side_hit", before)

	before = scene.money
	await _start("side_rampage")
	for i in 3:
		md.event("knocked", null)
	var wrecks: Array[Car] = []
	for i in 2:
		var car := Car.new()
		scene.add_child(car)
		car.configure(scene.vehicles_by_id("sedan"))
		car.place(scene.car.global_position + Vector3(40 + 12 * i, 0, 40), 0.0)
		wrecks.append(car)
		md.event("car_hit", {"car": car, "impact": 200.0})
	await _physics(240) # they burn before they blow up
	await _passed("side_rampage", before)
	for c in wrecks:
		c.queue_free()
	scene.wanted.clear()

	before = scene.money
	await _start("side_stunt")
	md.handler.total = 149.0
	for i in 30:
		if md.running():
			scene.car.model.velocity = scene.car.model.right() * 9.0
		await physics_frame
	await _passed("side_stunt", before)

	before = scene.money
	await _start("side_service")
	_go(md.handler.target)
	await _passed("side_service", before - ResprayShops.PRICE)


func _medium() -> void:
	var before: int = scene.money
	await _start("side_taxi")
	var person: Pedestrian = md.handler.person
	_go(person.global_position + Vector3(3, 0, 0))
	await _physics(240)
	check(md.running() and md.handler.stage == "riding" and not person.visible, "Lola is in the car")
	_go(md.handler.target)
	await _passed("side_taxi", before)

	before = scene.money
	await _start("side_escort")
	var van := md.asset
	check(van != null, "a van to see across town")
	_go(van.global_position + Vector3(5, 0, 0))
	await _physics(60)
	check(van.model.speed() > 1.0, "the van drives off")
	_go(van.global_position + Vector3(120, 0, 120))
	await _physics(120)
	check(van.model.speed() < 1.0, "and waits for a player left behind (%.1f)" % van.model.speed())
	van.place(md.handler._to + Vector3.UP * 0.6, 0.0)
	await _passed("side_escort", before)

	await _start("side_escort")
	md.asset.damage(10000.0)
	await _physics(240)
	check(not md.running(), "a destroyed van fails the escort")

	before = scene.money
	await _start("side_chase")
	var runner := md.target_car
	await _physics(90)
	check(runner.model.speed() > 2.0, "the runner runs")
	md.handler._ran = true
	for i in 600:
		if not md.running():
			break
		if runner.model.speed() > 1.0 or runner.global_position.distance_to(scene.player_body().global_position) > 8.0:
			var fwd := runner.model.forward()
			_go(runner.global_position + Vector3(fwd.x, 0.0, fwd.y) * 7.0)
		await physics_frame
	await _passed("side_chase", before)

	before = scene.money
	await _start("side_rivals")
	check(md.handler.racers.size() == 2, "two rivals")
	while md.running() and not md.handler.checkpoints.is_empty():
		_go(md.handler.target)
		await _physics(3)
	await _passed("side_rivals", before)

	await _start("side_rivals")
	var racer: Dictionary = md.handler.racers[0]
	racer["next"] = md.handler._course.size() - 1
	md.handler._wait = 0.0
	var finish: Vector3 = md.handler._course.back()
	racer["car"].place(finish + Vector3.UP * 0.6, 0.0)
	await _physics(10)
	check(not md.running(), "a rival finishing first fails the race")

	before = scene.money
	await _start("side_shake")
	md.handler._found = true
	for i in 600:
		if not md.running():
			break
		md.handler.follower.place(scene.player_body().global_position + Vector3(200, 0.6, 200), 0.0)
		await physics_frame
	await _passed("side_shake", before)

	before = scene.money
	await _start("side_ambush")
	var cargo: Car = md.handler.cargo
	check(md.handler.convoy.size() == 3 and md.cars().is_empty(), "a convoy, not to be boarded yet")
	cargo.damage(cargo.def.toughness * 0.65)
	await _physics(5)
	check(md.handler.stopped and md.thugs().size() == 3 and md.cars().has(cargo), "stopped, guards out")
	scene.exit_car()
	scene.enter_car(cargo)
	await _physics(5)
	check(md.running() and md.step == 1 and md.mission_car == cargo, "the van is the mission car now")
	_go(md.handler.target)
	await _passed("side_ambush", before)


## A mission made for the test, started at once.
func _try(id: String, objectives: Array, extra: Dictionary = {}) -> void:
	var m := {"id": id, "title": id, "giver": "phone", "repeat": true, "objectives": objectives, "reward": {"money": 100}}
	m.merge(extra, true)
	md.pack.missions[id] = m
	scene.wanted.clear()
	await _start(id)


func _goto(min_d: float, more: Dictionary = {}) -> Dictionary:
	var o := {"type": "goto", "place": {"road": {"min": min_d, "max": min_d + 60.0}}, "text": "Go"}
	o.merge(more, true)
	return o


func _options() -> void:
	await _try("t_wanted", [_goto(100)], {"fail_if": ["wanted"]})
	scene.wanted.force(1)
	await _physics(3)
	check(not md.running(), "fail_if wanted")

	await _try("t_shot", [_goto(100)], {"fail_if": ["seen_shooting"]})
	scene._on_crime("fire_weapon")
	await _physics(3)
	check(not md.running(), "fail_if seen_shooting")

	await _try("t_left", [_goto(100), _goto(100)], {"fail_if": ["left_car"]})
	md.mission_car = scene.car
	await _physics(3)
	scene.exit_car()
	await _physics(3)
	check(not md.running(), "fail_if left_car")

	# A wrecked mission car ends the job instead of leaving it stuck.
	await _try("t_getcar", [{"type": "get_car", "place": {"road": {"min": 40, "max": 90}}, "text": "Get it"}])
	md.mission_car.wrecked = true
	await _physics(3)
	check(not md.running(), "get_car: a wrecked car fails it")
	await _try("t_drop", [{"type": "deliver", "place": {"road": {"min": 100, "max": 200}}, "text": "Bring it"}])
	md.mission_car = scene.car
	scene.exit_car()
	md.mission_car.wrecked = true
	await _physics(3)
	check(not md.running(), "deliver: a wrecked car fails it")

	# No new job from a payphone while one runs, and it says why.
	await _try("t_busy", [_goto(100)])
	md.talk({"kind": "payphone", "crew": ""})
	check(md.dialogue_box == null and scene.hud._toast.text == "FINISH YOUR JOB FIRST", "no talk about jobs during a job")
	md._fail("TEST")

	# A crack job that ends with the puzzle up takes it down, and nothing comes of it.
	var locked: bool = scene.settings.get_value("lockpicking")
	scene.settings.set_value("lockpicking", true)
	await _try("t_crack", [{"type": "crack", "place": {"road": {"min": 40, "max": 90}}, "text": "Crack"}])
	scene.exit_car()
	_go(md.handler.target)
	await _physics(5)
	check(scene.crack_open(), "the puzzle opens at the place")
	var old: ObjectiveHandler = md.handler # held, so the late answer has someone to reach
	scene.wanted.clear()
	md._fail("TEST")
	await _physics(3)
	check(not scene.crack_open(), "and closes with the mission")
	old.call("_result", false)
	check(scene.wanted.stars == 0, "a late answer is no crime")
	scene.settings.set_value("lockpicking", locked)

	# "auto" on a group is its longest part's time, scaled.
	var from: Vector3 = scene.player_body().global_position
	await _try("t_auto", [{"type": "all_of", "objectives": [_goto(100), _goto(300)], "time": "auto", "time_scale": 2.0, "text": "Both"}])
	var longest := 0.0
	for child in md.handler.live:
		longest = maxf(longest, Objectives.auto_time(md.graph, from, child.target))
	check(absf(md.handler.time_left - longest * 2.0) < 2.0, "group auto time (%.1f, %.1f)" % [md.handler.time_left, longest * 2.0])
	md._fail("TEST")

	# An optional part of a group that runs out of time is dropped, not failed.
	await _try("t_part", [{"type": "all_of", "objectives": [_goto(60, {"time": 0.5, "optional": true}), _goto(100)], "text": "Both"}])
	await _physics(60)
	check(md.running() and md.handler.live.size() == 1, "the slow optional part is skipped")
	_go(md.handler.live[0].target)
	await _physics(3)
	check(not md.running() and md.progress.is_done("t_part"), "and the rest passes the group")

	# Changing the graphics quality leaves the player, the save and the mission alone.
	await _try("t_quality", [_goto(100)])
	var saved: Variant = md.progress.position
	md.progress.position = scene.city.spawn_position() + Vector3(40, 0, 40)
	var here: Vector3 = scene.player_body().global_position
	scene.set_quality("low")
	await _physics(5)
	check(md.running() and str(md.active["id"]) == "t_quality", "the mission goes on")
	check(scene.player_body().global_position.distance_to(here) < 2.0, "and the player stays put")
	scene.set_quality("high")
	md.progress.position = saved
	md._fail("TEST")

	await _try("t_limit", [_goto(100)], {"time_limit": 1.0})
	await _physics(90)
	check(not md.running(), "time_limit")

	var before: int = scene.money
	await _try("t_bonus", [_goto(60)], {"bonus": {"money": 250, "time": 60}, "reward": {"money": 100, "weapon": "smg", "ammo": 30, "vehicle": "sports"}})
	var cars: int = md.progress.garage.size()
	_go(md.handler.target)
	await _physics(3)
	check(scene.money == before + 350, "bonus paid (%d)" % (scene.money - before))
	check(scene.ped.arsenal.ammo.get("smg", 0) >= 30, "weapon reward")
	check(md.progress.garage.size() == cars + 1 and md.progress.garage.back()["class"] == "sports", "vehicle reward")

	before = scene.money
	await _try("t_optional", [_goto(100, {"time": 0.5, "optional": true}), _goto(60, {"bonus_money": 40})])
	await _physics(60)
	check(md.running() and md.step == 1, "the optional step is skipped")
	_go(md.handler.target)
	await _physics(3)
	check(not md.running() and scene.money == before + 140, "bonus_money (%d)" % (scene.money - before))

	await _try("t_check", [_goto(60), _goto(120, {"checkpoint": true}), _goto(60, {"time": 30})])
	_go(md.handler.target)
	await _physics(3)
	check(md.step == 1, "at the checkpoint")
	md._fail("TEST")
	md.start_mission("t_check")
	await _physics(3)
	check(md.step == 1, "resumes at the checkpoint (%d)" % md.step)
	_go(md.handler.target)
	await _physics(3)
	_go(md.handler.target)
	await _physics(3)
	check(not md.running() and md.checkpoint.is_empty(), "passing forgets the checkpoint")

	await _try("t_mods", [_goto(60, {"traffic": 2.0, "hour": 23}), _goto(60)])
	check(scene.clock.hour >= 23.0, "hour set")
	_go(md.handler.target)
	await _physics(3)
	check(scene.traffic.density == scene.traffic_density, "traffic put back")
	md._fail("TEST")

	var wait := {"type": "wait", "place": {"road": {"min": 100, "max": 200}}, "seconds": 1}
	await _try("t_all", [{"type": "all_of", "objectives": [_goto(60), wait], "text": "Both"}])
	_go(md.handler.live[0].target)
	await _physics(3)
	check(md.running() and md.handler.live.size() == 1, "one of two done")
	_go(md.handler.live[0].target)
	await _physics(90)
	check(not md.running() and md.progress.is_done("t_all"), "all_of passed")

	await _try("t_any", [{"type": "any_of", "objectives": [_goto(60), wait], "text": "Either"}])
	_go(md.handler.live[0].target)
	await _physics(3)
	check(not md.running() and md.progress.is_done("t_any"), "any_of passed by one")

	scene.wanted.clear()
	_drive()
	md.start_job()
	await _physics(3)
	check(md.running() and str(md.active["id"]).begins_with("gen_"), "a generated job runs")
	var gen := str(md.active["id"])
	md._pass()
	check(not md.progress.is_done(gen), "and is not recorded as done")


## The story missions that use the new types, and the tail fix.
func _story() -> void:
	for id in ["neon_1", "neon_4"]:
		scene.wanted.clear()
		_drive()
		md.start_mission(id)
		await _physics(3)
		check(md.running() and md.handler.racers.size() == (1 if id == "neon_1" else 3), "%s: against rivals" % id)
		while md.running() and md.step == 0:
			_go(md.handler.target)
			await _physics(3)
		if id == "neon_4":
			check(md.step == 1 and int(md.checkpoint.get("step", -1)) == 1, "a checkpoint before the rematch")
			md.target_car.damage(10000.0)
			await _physics(240)
		check(not md.running() and md.progress.is_done(id), "%s passed" % id)

	_drive()
	md.pack.missions["t_tail"] = {"id": "t_tail", "giver": "phone", "repeat": true, "reward": {"money": 1}, "objectives": [
			{"type": "tail", "place": {"road": {"min": 60, "max": 90}}, "seconds": 60, "text": "Tail"}]}
	await _start("t_tail")
	md.target_car.damage(10000.0)
	await _physics(240)
	check(not md.running() and not md.progress.is_done("t_tail"), "a wrecked tail target fails")

	var from := Vector3(3, 0, 3)
	check(Places.road_point(md.graph, from, 0.0, 40.0, md.rng) == Places.snap(md.graph, from), "min 0 is right here")
