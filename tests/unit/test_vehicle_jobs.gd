extends "res://tests/test_case.gd"

const TOWN := "res://cities/testtown"


func test_jobs_data() -> void:
	var ids := VehicleJobs.all().map(func(j): return j["id"])
	eq(ids, ["paramedic", "firefighter", "vigilante", "trucker", "tow_operator"], "the five jobs")
	var defs := VehicleDef.load_list("res://data/vehicles.json").map(func(d): return d.id)
	for j in VehicleJobs.all():
		check(defs.has(str(j["vehicle"])), "%s: its vehicle exists" % j["id"])
		check(j["reward"].has("perk") and j["reward"].has("money"), "%s: a reward" % j["id"])
		eq(VehicleJobs.for_vehicle(str(j["vehicle"]))["id"], j["id"], "the vehicle finds its job")
	eq(VehicleJobs.for_vehicle("sedan"), {}, "a sedan starts no job")


func test_levels() -> void:
	var job := VehicleJobs.get_job("paramedic")
	eq(VehicleJobs.level(job, 0), 1, "level 1 at the start")
	eq(VehicleJobs.level(job, 2), 1, "two rounds is still level 1")
	eq(VehicleJobs.level(job, 3), 2, "three rounds make level 2")
	eq(VehicleJobs.level(job, 27), 10, "level 10")
	eq(VehicleJobs.level(job, 500), 10, "it stops at 10")
	check(not VehicleJobs.finished(job, 29), "not finished at 29 rounds")
	check(VehicleJobs.finished(job, 30), "finished after level 10's rounds")
	eq(VehicleJobs.rounds_to_next(job, 4), 2, "two rounds to level 3")
	eq(VehicleJobs.rounds_to_next(job, 30), 0, "nothing left when finished")
	check(VehicleJobs.pay(job, 10) > VehicleJobs.pay(job, 1), "higher levels pay more")
	check(VehicleJobs.time_scale(job, 10) < VehicleJobs.time_scale(job, 1), "and are tighter")


func test_rounds_are_valid_missions_on_both_cities() -> void:
	var pack := MissionPack.load_from("res://missions/streets")
	for path in [TOWN, "res://cities/bruma"]:
		var city := CityPackage.load_from(path)
		var rng := RandomNumberGenerator.new()
		rng.seed = 11
		for job in VehicleJobs.all():
			for lv in [1, 4, 5, 7, 10]:
				var round := VehicleJobs.make_round(job, lv, rng, lv)
				pack.missions = {"r": round}
				var errors := pack.validate().filter(func(e): return e.begins_with("r:"))
				eq(errors, [], "%s level %d validates" % [job["id"], lv])
				check(MissionPack.playable(round, city), "%s level %d plays on %s" % [job["id"], lv, path])
				check(round["fail_if"].has("left_car") and round["vehicle_job"] == job["id"], "tagged")


func test_rounds_get_harder_and_haul_pays_more() -> void:
	var rng := RandomNumberGenerator.new()
	var med := VehicleJobs.get_job("paramedic")
	eq(VehicleJobs.make_round(med, 1, rng, 1)["objectives"].size(), 1, "one patient at first")
	eq(VehicleJobs.make_round(med, 10, rng, 1)["objectives"].size(), 3, "three at the top")
	var fire := VehicleJobs.get_job("firefighter")
	check(VehicleJobs.make_round(fire, 10, rng, 1)["objectives"][0]["count"] > 1, "more fires")
	var truck := VehicleJobs.get_job("trucker")
	eq(VehicleJobs.make_round(truck, 1, rng, 1)["objectives"][0]["type"], "deliver", "one drop")
	eq(VehicleJobs.make_round(truck, 6, rng, 1)["objectives"][0]["type"], "multi_drop", "several drops later")
	var vig := VehicleJobs.get_job("vigilante")
	eq(VehicleJobs.make_round(vig, 10, rng, 1)["objectives"][0]["type"], "clear", "a gang first")
	var plain := int(VehicleJobs.make_round(truck, 3, rng, 1)["reward"]["money"])
	var haul := int(VehicleJobs.make_round(truck, 3, rng, 1, ["haul"])["reward"]["money"])
	eq(haul, int(round(plain * 1.25)), "the haul perk pays 25% more")


func test_same_seed_same_round() -> void:
	var a := RandomNumberGenerator.new()
	var b := RandomNumberGenerator.new()
	a.seed = 5
	b.seed = 5
	var vig := VehicleJobs.get_job("vigilante")
	eq(VehicleJobs.make_round(vig, 5, a, 1), VehicleJobs.make_round(vig, 5, b, 1), "deterministic")


func test_progress_jobs_perks_and_migration() -> void:
	var p := Progress.new()
	p.persist = false
	eq(p.job_rounds("paramedic"), 0, "none yet")
	check(not p.has_perk("regen"), "no perk yet")
	p.add_job_round("paramedic")
	eq(p.job_rounds("paramedic"), 1, "a round")
	p.claim_job("paramedic")
	check(p.job_claimed("paramedic") and p.has_perk("regen"), "claimed: the perk is on")
	check(not p.has_perk("haul"), "another job's perk is not")
	var old := Progress.migrate({"money": 5}, 2)
	eq(old["jobs"], {}, "a v2 save gains jobs")
	eq(Progress.migrate({"jobs": {"x": 1}}, 3)["jobs"], {"x": 1}, "a v3 save keeps them")


func test_objective_extinguish_progress() -> void:
	near(Objectives.extinguish_progress(0.0, true, 1.0), 1.0, 0.001, "builds in range")
	near(Objectives.extinguish_progress(2.8, true, 1.0), Objectives.EXTINGUISH_TIME, 0.001, "capped")
	near(Objectives.extinguish_progress(1.0, false, 1.0), 0.5, 0.001, "falls back out of range")
	near(Objectives.extinguish_progress(0.2, false, 1.0), 0.0, 0.001, "not below zero")


func test_only_police_cars_are_police() -> void:
	var police := Police.new()
	var defs := VehicleDef.load_list("res://data/vehicles.json")
	for d in defs:
		var c := Car.new()
		c.def = d
		eq(police.is_police(c), d.id in ["police", "swat"], "%s" % d.id)
		c.free()
	police.free()


func test_setting_is_on_by_default() -> void:
	check(bool(GameSettings.DEFAULTS["vehicle_jobs"]), "VEHICLE JOBS is on by default")


func test_tow_rounds() -> void:
	var job := VehicleJobs.get_job("tow_operator")
	eq(str(job["vehicle"]), "tow", "the tow truck starts it")
	eq(VehicleJobs.perk_of("tow_operator"), "respray", "its perk: free resprays")
	var rng := RandomNumberGenerator.new()
	var early := VehicleJobs.make_round(job, 1, rng, 1)
	eq(early["objectives"].size(), 1, "one car a round at first")
	eq(str(early["objectives"][0]["type"]), "tow", "a tow objective")
	check(early["objectives"][0].has("place") and early["objectives"][0].has("to"), "from a road to a garage")
	eq(VehicleJobs.make_round(job, 6, rng, 2)["objectives"].size(), 2, "two cars from level 6")
	check(MissionPack.OBJECTIVES.has("tow") and MissionDirector.HANDLERS.has("tow"), "a known objective type")
	eq(ContentRules.objective_level({"type": "tow"}), "ok", "fine for every age")


func test_rounds_follow_the_age_profile() -> void:
	var vig := VehicleJobs.get_job("vigilante")
	var rng := RandomNumberGenerator.new()
	for crime in ["off", "mild", "all"]:
		var rules := ContentRules.for_profile("full")
		rules.toggles["crime_missions"] = crime
		for lv in [1, 7, 10]:
			var round := VehicleJobs.make_round(vig, lv, rng, 1, [], false, rules)
			check(rules.mission_ok(round), "crime_missions %s, level %d: only what the profile allows" % [crime, lv])
