extends SceneTree
## Combat in Testtown: a pick-up arms the player, shooting a passer-by is a crime, armed police fire from
## three stars, a "clear" mission ends when its hostiles are down, explosive cargo blows up when damaged, and
## the mission pack can be switched.

var failures := 0


func check(cond: bool, msg: String) -> void:
	if not cond:
		failures += 1
		printerr("FAIL: " + msg)


func _initialize() -> void:
	_run.call_deferred()
	create_timer(180.0).timeout.connect(func():
		printerr("FAIL: timed out")
		quit(2))


func _physics(n: int) -> void:
	for i in n:
		await physics_frame


func _until(cond: Callable, max_frames: int) -> bool:
	for i in max_frames:
		if cond.call():
			return true
		await physics_frame
	return false


func _run() -> void:
	Progress.load_or_new("testtown", "streets").delete()
	Progress.load_or_new("testtown", "tour").delete()
	var scene: Node = (load("res://scenes/test_drive.tscn") as PackedScene).instantiate()
	scene.city_id = "testtown"
	scene.mission_pack_id = "streets"
	scene.traffic_density = 0.0
	root.add_child(scene)
	await _physics(20)
	scene.police.density_off = true # only the officer placed below
	scene.exit_car()
	var ped: Pedestrian = scene.ped

	# A pick-up.
	var item: Dictionary = scene.pickups.items.filter(func(i): return i["kind"] == "pistol" or i["kind"] == "smg").front() if scene.pickups.items.any(func(i): return i["kind"] in ["pistol", "smg"]) else {}
	if item.is_empty():
		scene._on_pickup("pistol", 1)
	else:
		ped.place(item["node"].global_position + Vector3.UP * 0.3)
		await _physics(3)
	check(ped.arsenal.current in ["pistol", "smg"], "a pick-up arms the player (%s)" % ped.arsenal.current)

	# Shooting a passer-by in front.
	var victim := Pedestrian.new()
	scene.traffic.add_child(victim)
	victim.place(ped.global_position + Vector3(0, 0, -6))
	scene.traffic.peds.append({"ped": victim, "walker": null, "lying": 0.0})
	ped.rotation.y = 0.0
	scene.autofire = true
	check(await _until(func(): return victim.knocked, 120), "shots take the person down")
	scene.autofire = false
	check(scene.wanted.stars >= 2, "firing and hitting people are crimes (%d stars)" % scene.wanted.stars)

	# Armed police from three stars: an officer a few metres away opens fire.
	var officer := Pedestrian.new()
	officer.arsenal.give("pistol", -1)
	scene.police.add_child(officer)
	# Open ground: the central avenue, the officer straight down the road (the parked car is behind the player).
	ped.place(Vector3(0, 0.3, 60))
	officer.place(Vector3(0, 0.3, 70))
	scene.police.officers.append(officer)
	ped.armour = 100.0
	scene.wanted.force(3)
	var health := ped.health + ped.armour
	check(await _until(func(): return ped.health + ped.armour < health, 60 * 10), "officers open fire at three stars")
	scene.police.clear()
	scene.wanted.clear()
	ped.health = 100.0
	check(not ped.knocked and scene._respawning <= 0.0, "still standing")

	# A clear mission: Chop Shop needs Showroom done first; start it directly.
	var md: MissionDirector = scene.missions
	md.start_mission("velvet_4")
	await _physics(2)
	check(md.thugs().size() == 4, "four hostiles at the chop shop")
	for t in md.thugs():
		t.hurt(1000.0, t.global_position + Vector3.FORWARD)
	await _physics(3)
	check(md.running() and md.step == 1, "cleared: on to the next objective")
	md._fail("TEST")
	await _physics(2)

	# Explosive cargo.
	md.start_mission("dockside_3")
	await _physics(2)
	var van := md.mission_car
	ped.place(van.global_position + van.global_transform.basis.x * 2.2 + Vector3.UP * 0.3)
	scene.enter_or_exit()
	await _physics(3)
	check(scene.car == van, "in the explosive van")
	van.damage(van.def.toughness * 0.3)
	await _physics(3)
	check(not md.running() and van.burning > 0.0, "a bad bump: the cargo goes off and the mission fails")
	# The player is still inside: wait for the explosion and the respawn, or it goes off during the next job.
	check(await _until(func(): return van.wrecked, 60 * 8), "the van explodes")
	await _until(func(): return scene._respawning <= 0.0 and scene.hud.big_text() == "", 60 * 12)

	# (Away from the hospital you wake at: it is also that crew's home, where the job ends.)
	scene.player_body().global_position = Vector3(0, 0.3, 60)
	# Defend: attackers come in waves; survive the clock with the van in one piece.
	md.start_mission("dockside_4")
	await _physics(5)
	check(md.asset != null and md.thugs().size() == 3, "a van to defend and the first wave")
	md.time_left = 0.3
	await _physics(30)
	check(md.running() and md.step == 1, "survived: on to reporting back")
	md._fail("TEST")
	await _physics(2)
	md.start_mission("dockside_4")
	await _physics(3)
	md.asset.damage(100000.0)
	await _physics(60 * 4)
	check(not md.running(), "a destroyed van fails the job")
	await _until(func(): return scene.hud.big_text() == "", 60 * 5)

	# Switching the mission pack (the packs in play share one save).
	scene.set_packs(["tour"])
	check(scene.pack.id == "tour" and scene.missions.pack.id == "tour", "the map's own pack can be chosen")
	check(scene.missions.bosses.is_empty(), "the tour has no crews")
	scene.set_packs(["streets"])
	check(scene.pack.id == "streets", "and back to the story")

	Progress.load_or_new("testtown", "streets").delete()
	Progress.load_or_new("testtown", "tour").delete()
	Progress.load_or_new("testtown", MissionPack.SHARED_ID).delete()
	scene.settings.set_value("mission_packs", [])
	scene.settings.save()
	print("integration: combat %s" % ("passed" if failures == 0 else "FAILED"))
	quit(1 if failures > 0 else 0)
