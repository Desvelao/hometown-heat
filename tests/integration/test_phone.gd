extends SceneTree
## The phone's MISSIONS, JOBS (vehicle jobs) and DEVELOPER apps in Testtown: a mission is followed and given up (no cost, no
## checkpoint), and every developer action changes the running game. With `--shots=<dir>` and a real renderer,
## saves screenshots of the pages.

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


func _texts(n: Node) -> Array:
	var out := []
	for c in n.get_children():
		if c.is_queued_for_deletion():
			continue
		if c is Label or c is ComicButton:
			out.append(c.text)
		out.append_array(_texts(c))
	return out


func _shot(name: String) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			for i in 4:
				await process_frame
			root.get_texture().get_image().save_png("%s/%s.png" % [a.substr(8), name])


func _run() -> void:
	Progress.load_or_new("testtown", "streets").delete()
	var scene: Node = (load("res://scenes/test_drive.tscn") as PackedScene).instantiate()
	scene.city_id = "testtown"
	scene.mission_pack_id = "streets"
	scene.traffic_density = 0.0
	root.add_child(scene)
	await _physics(20)
	var md: MissionDirector = scene.missions

	md.open_phone()
	await _shot("home")
	md.phone.open_app("missions")
	check(_texts(md.phone).has("NO MISSION RUNNING"), "nothing to follow")
	md.phone.close()
	await _physics(2)

	var money: int = scene.money
	md.start_mission("side_delivery")
	await _physics(3)
	md.checkpoint = {"id": "side_delivery", "step": 1, "car": {}}
	check(md.status()["id"] == "side_delivery" and not md.status()["steps"].is_empty(), "its status")
	md.open_phone()
	md.phone.open_app("missions")
	await _physics(2)
	check(_texts(md.phone).has("GIVE UP MISSION"), "it can be given up")
	await _shot("missions")
	md.phone.cancel_requested.emit()
	await _physics(2)
	for i in 2:
		await process_frame # the page redraws per rendered frame, which physics frames need not include
	check(not md.running() and md.checkpoint.is_empty(), "given up, checkpoint dropped")
	check(scene.money == money, "at no cost")
	check(_texts(md.phone).has("NO MISSION RUNNING"), "the page follows")
	md.phone.close()
	await _physics(2)
	md.start_mission("side_delivery")
	check(md.step == 0, "it starts over")

	# The developer app: a short menu of groups, each a page of its own; BACK goes up a page, then home.
	md.open_phone()
	md.phone.open_app("dev")
	await _physics(2)
	var menu := _texts(md.phone)
	for g in ["PLAYER", "VEHICLES", "WORLD", "VEHICLE JOBS", "STREET EVENTS", "MISSIONS"]:
		check(menu.any(func(t): return str(t).begins_with(g + "  ·  ")), "the developer menu has %s" % g)
	check(menu.size() < 12, "only the groups on the first page (%d texts)" % menu.size())
	await _shot("developer")
	md.phone._app.open_group(md.phone, "vehicles")
	await _physics(2)
	check(_texts(md.phone).has("BUS") and _texts(md.phone).has("REPAIR MINE"), "VEHICLES: every class and the repair")
	await _shot("developer_vehicles")
	md.phone.go_back()
	await _physics(2)
	check(md.phone.page == "dev" and _texts(md.phone).any(func(t): return str(t).begins_with("PLAYER  ·  ")), "BACK: the menu again")
	md.phone.go_back()
	await _physics(2)
	check(md.phone.page == "", "BACK on the menu: the home screen")
	md.phone.open_app("dev")
	await _physics(2)
	md.phone._app.open_group(md.phone, "missions")
	await _physics(2)
	md.phone._app.open_group(md.phone, "0")
	await _physics(2)
	check(_texts(md.phone).any(func(t): return str(t).begins_with("1 · ")), "MISSIONS: a storyline's missions")
	md.phone.close()
	await _physics(2)

	DevTools.set_health(scene, 10.0)
	DevTools.set_armour(scene, 50.0)
	check(scene.ped.health == 10.0 and scene.ped.armour == 50.0, "health and shield")
	DevTools.set_stars(scene, 3)
	check(scene.wanted.stars == 3, "three stars")
	DevTools.set_stars(scene, 0)
	check(scene.wanted.stars == 0, "and none")
	DevTools.add_money(scene, 1000)
	check(scene.money == money + 1000, "money added")
	DevTools.give_weapon(scene, "smg")
	check(scene.ped.arsenal.current == "smg", "an SMG")
	DevTools.remove_weapons(scene)
	check(scene.ped.arsenal.current == "fist", "and none")
	DevTools.set_weather(scene, "fog")
	DevTools.set_hour(scene, 25.0)
	check(scene.weather.kind == "fog" and absf(scene.clock.hour - 1.0) < 0.01, "weather and time")
	var car := DevTools.spawn_car(scene, "bus")
	await _physics(10)
	check(car != null and car.def.id == "bus" and scene.parked.all_cars().has(car), "a bus to take")
	check(car.global_position.distance_to(scene.player_body().global_position) < 40.0, "near the player")
	var second := DevTools.spawn_car(scene, "sedan")
	check(second.global_position.distance_to(car.global_position) > 5.0, "not inside the first")
	check(DevTools.spawn_car(scene, "rocket") == null, "no such class")

	# The JOBS app lists every vehicle job with what level 10 pays; the developer app can start each.
	md.open_phone()
	await _physics(2)
	md.phone.open_app("jobs")
	await _physics(2)
	var jobs := _texts(md.phone)
	check(jobs.has("TOW OPERATOR  ·  LEVEL 1  ·  3 TO NEXT"), "the tow operator is in the JOBS app")
	check(jobs.has("LEVEL 10: $5000  ·  RESPRAYS ARE FREE"), "with its reward")
	md.phone.close()
	md.open_phone()
	await _physics(2)
	md.phone.open_app("dev")
	await _physics(2)
	md.phone._app.open_group(md.phone, "jobs")
	await _physics(2)
	check(_texts(md.phone).has("TOW OPERATOR · LV 1"), "and in the developer app's VEHICLE JOBS")
	md.phone.close()
	await _physics(2)

	var last: Dictionary = DevTools.missions(scene).filter(func(m): return not m.get("requires", {}).get("done", []).is_empty())[0]
	DevTools.start_mission(scene, str(last["id"]))
	await _physics(3)
	check(md.running() and md.active["id"] == last["id"], "a later mission starts at once (%s)" % last["id"])

	Progress.load_or_new("testtown", "streets").delete()
	print("integration: phone %s" % ("passed" if failures == 0 else "FAILED"))
	quit(1 if failures > 0 else 0)
