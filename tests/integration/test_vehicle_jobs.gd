extends SceneTree
## The vehicle jobs played in Testtown (empty streets): start with the horn, rounds, levels, the level-10 reward,
## perks and the option that switches them off.

var failures := 0
var scene: Node
var md: MissionDirector
var _boarded := 0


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


func _go(at: Vector3) -> void:
	scene.car.place(at + Vector3.UP * 0.6, scene.car.model.heading)


## Gets into a fresh vehicle of `class_id` beside the player.
func _board(class_id: String) -> void:
	if not scene.on_foot():
		scene.exit_car()
	var car := Car.new()
	car.name = "Test_%s" % class_id
	scene.add_child(car)
	car.configure(scene.vehicles_by_id(class_id))
	_boarded += 1
	car.place(scene.player_body().global_position + Vector3(0, 0.6, 20 * _boarded), 0.0) # clear of the earlier ones
	scene.enter_car(car)
	scene.progress.persist = false
	scene.wanted.clear()
	await _physics(3)


func _horn() -> void:
	var e := InputEventAction.new()
	e.action = "horn"
	e.pressed = true
	Input.parse_input_event(e)
	await _physics(3)


func _run() -> void:
	scene = (load("res://scenes/test_drive.tscn") as PackedScene).instantiate()
	scene.city_id = "testtown"
	scene.mission_pack_id = "streets"
	scene.traffic_density = 0.0
	root.add_child(scene)
	await _physics(20)
	md = scene.missions
	scene.police.density_off = true
	check(scene.jobs.enabled and scene.jobs.cars.size() == VehicleJobs.all().size(), "one vehicle per job waits (%d)" % scene.jobs.cars.size())
	await _paramedic()
	await _firefighter()
	await _vigilante()
	await _trucker()
	await _tow_operator()
	await _levels_and_reward()
	await _option_off()
	print("integration: vehicle jobs %s" % ("passed" if failures == 0 else "FAILED"))
	quit(1 if failures > 0 else 0)


func _paramedic() -> void:
	await _board("sedan")
	check(scene.job_offer().is_empty(), "a sedan offers nothing")
	await _board("ambulance")
	check(scene.job_offer()["id"] == "paramedic", "an ambulance offers the paramedic job")
	var money: int = scene.money
	check(scene.start_vehicle_job() and md.running(), "started")
	check(md.active.has("vehicle_job") and md.mission_car == scene.car, "the job is about this vehicle")
	await _physics(3)
	check(scene.car.siren_on, "a job starts with the siren on")
	scene.toggle_siren()
	await _physics(3)
	check(not scene.car.siren_on, "and it can be switched off during the job")
	scene.toggle_siren()
	check(md.handler.person.knocked, "the patient lies there")
	_go(md.handler.target)
	await _physics(120)
	check(md.handler.stage == "riding", "loaded")
	_go(md.handler.target)
	await _physics(80)
	check(not md.running(), "delivered")
	check(scene.money > money, "paid")
	check(scene.progress.job_rounds("paramedic") == 1, "a round counted")
	await _physics(150)
	check(md.running() and md.active["vehicle_job"] == "paramedic", "the next round starts by itself")
	scene.exit_car()
	await _physics(5)
	check(not md.running(), "leaving the vehicle ends the run")
	check(is_instance_valid(scene.get_node_or_null("Test_ambulance")), "and the vehicle stays")


func _firefighter() -> void:
	await _board("firetruck")
	check(scene.start_vehicle_job(), "fire job starts")
	await _physics(3)
	var fires: Array = md.handler.fires.duplicate()
	check(fires.size() >= 1 and fires[0].burning > 0.0, "cars burn")
	for f in fires:
		_go(f.global_position + Vector3(5, 0, 0))
		await _physics(220)
	check(not md.running() and scene.progress.job_rounds("firefighter") == 1, "fires out: round done")


func _vigilante() -> void:
	await _board("police")
	check(scene.start_vehicle_job(), "vigilante starts")
	await _physics(3)
	check(md.handler.target_car != null, "a criminal to wreck")
	md.handler.target_car.damage(10000.0)
	await _physics(240)
	check(not md.running() and scene.progress.job_rounds("vigilante") == 1, "wrecked: round done")
	check(scene.wanted.stars == 0, "the job is no crime")


func _trucker() -> void:
	await _board("truck")
	check(scene.start_vehicle_job(), "trucker starts")
	await _physics(3)
	_go(md.handler.target)
	await _physics(60)
	check(not md.running() and scene.progress.job_rounds("trucker") == 1, "delivered: round done")


## The tow operator: stop beside the broken-down car, it is winched onto the hitch, drop it at the garage. The
## level-10 perk makes resprays free.
func _tow_operator() -> void:
	await _board("tow")
	check(scene.job_offer()["id"] == "tow_operator", "a tow truck offers the tow job")
	var money: int = scene.money
	check(scene.start_vehicle_job(), "tow job starts")
	await _physics(3)
	var h = md.handler
	check(h != null and is_instance_valid(h.towed) and h.stage == "reach", "a broken-down car waits")
	var dir: Vector2 = md.road_dir(h.target)
	_go(Places.snap(scene.road_graph, h.target) + Vector3(dir.x, 0.0, dir.y) * 7.0) # on the road just past it
	var hooked := false
	for i in 300:
		if h.stage == "towing":
			hooked = true
			break
		await physics_frame
	check(hooked, "winched onto the hitch")
	var gap := Vector2(h.towed.global_position.x - scene.car.global_position.x, h.towed.global_position.z - scene.car.global_position.z).length()
	check(gap < scene.car.def.size.z, "it hangs behind the truck (%.1f m)" % gap)
	_go(h.target)
	await _physics(60)
	check(not md.running() and scene.progress.job_rounds("tow_operator") == 1, "dropped at the garage: round done")
	check(scene.money > money, "paid")
	check(scene.resprays.price == ResprayShops.PRICE, "resprays cost money")
	scene.progress.claim_job("tow_operator")
	scene._respray_check(0.0)
	check(scene.resprays.price == 0, "the tow operator's perk: free resprays")
	scene.progress.jobs.erase("tow_operator")
	scene._respray_check(0.0)
	# The developer app's VEHICLE JOBS: from on foot, a round in a new tow truck.
	scene.exit_car()
	await _physics(3)
	eq_text(DevTools.start_job(scene, "tow_operator"), "", "the developer tool starts the tow job")
	check(scene.car != null and scene.car.def.id == "tow" and md.running() and md.active["vehicle_job"] == "tow_operator",
			"in a tow truck, on a round")
	eq_text(DevTools.start_job(scene, "no_such"), "NO SUCH JOB", "an unknown job")
	md.cancel_mission()
	await _physics(3)


## Drives the running round to its end: to each target in turn.
func _finish() -> void:
	for i in 40:
		if not md.running():
			return
		_go(md.handler.target)
		await _physics(70)


func _levels_and_reward() -> void:
	var p: Progress = scene.progress
	p.jobs["paramedic"] = {"rounds": 29, "claimed": false}
	await _board("ambulance")
	check(scene.start_vehicle_job(), "a level 10 round starts")
	await _physics(3)
	await _finish()
	check(p.job_rounds("paramedic") == 30, "the last round of level 10")
	check(p.job_claimed("paramedic") and p.has_perk("regen"), "level 10 done: the perk is claimed")
	var garage := p.garage.size()
	p.jobs["trucker"] = {"rounds": 29, "claimed": false}
	await _board("truck")
	check(scene.start_vehicle_job(), "the trucker's last round starts")
	await _physics(3)
	await _finish()
	check(p.garage.size() == garage + 1 and p.garage[-1]["class"] == "truck", "a truck in the garage")
	check(p.has_perk("haul"), "the haul perk")
	scene.exit_car()
	scene.ped.health = 40.0
	await _physics(60)
	check(scene.ped.health > 40.0, "regen heals")
	scene.ped.health = 100.0


func _option_off() -> void:
	scene.settings.set_value("vehicle_jobs", false)
	scene._on_setting_changed("vehicle_jobs")
	await _physics(130)
	check(not scene.jobs.enabled and scene.jobs.cars.is_empty(), "no vehicles when off")
	await _board("ambulance")
	check(scene.job_offer().is_empty() and not scene.start_vehicle_job(), "no offer when off")
	scene.settings.set_value("vehicle_jobs", true)
	scene._on_setting_changed("vehicle_jobs")
	await _physics(130)
	check(scene.jobs.cars.size() == VehicleJobs.all().size(), "and they are back when on")


func eq_text(got: String, want: String, msg: String) -> void:
	check(got == want, "%s (got %s)" % [msg, got])
