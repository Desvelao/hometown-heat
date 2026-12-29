extends SceneTree
## Age profiles in the real scene (ContentRules): with `little`, firing does nothing, a car going through a person
## knocks nobody down and adds no stars, an occupied car cannot be taken and a car at 0 health breaks down with no
## WASTED. With `junior`, the toy blaster splashes people (they tumble and get up, no crime) and a real weapon is
## not picked up.

var failures := 0


func check(cond: bool, msg: String) -> void:
	if not cond:
		failures += 1
		printerr("FAIL: " + msg)


func _initialize() -> void:
	_run.call_deferred()
	create_timer(150.0).timeout.connect(func():
		printerr("FAIL: timed out")
		quit(2))


func _physics(n: int) -> void:
	for i in n:
		await physics_frame


func _victim(scene: Node, at: Vector3) -> Pedestrian:
	var v := Pedestrian.new()
	scene.traffic.add_child(v)
	v.place(at)
	scene.traffic.peds.append({"ped": v, "walker": null, "lying": 0.0})
	return v


func _run() -> void:
	Progress.load_or_new("testtown", "streets").delete()
	var scene: Node = (load("res://scenes/test_drive.tscn") as PackedScene).instantiate()
	scene.city_id = "testtown"
	scene.mission_pack_id = "streets"
	scene.traffic_density = 0.0
	root.add_child(scene)
	await _physics(20)
	scene.police.density_off = false
	scene.settings.persist = false
	scene.settings.set_value("content_profile", "little")
	scene._apply_rules()
	check(scene.rules.profile == "little", "the scene takes the little profile")
	var player_car: Car = scene.car

	# Firing does nothing: no weapon, no crime.
	scene.exit_car()
	var ped: Pedestrian = scene.ped
	check(not scene.touch._gas.visible, "no FIRE button on foot")
	scene._on_pickup("pistol", 1)
	check(not ped.arsenal.ammo.has("pistol"), "a pistol is not picked up")
	var victim := _victim(scene, ped.global_position + Vector3(0, 0, -3))
	ped.rotation.y = 0.0
	scene.player_fire()
	await _physics(5)
	check(not victim.knocked and victim.stun <= 0.0, "firing does nothing to the person in front")
	check(scene.wanted.stars == 0, "and is no crime")

	# A car through a person: nobody is knocked down, no stars.
	scene.enter_car(player_car)
	player_car.place(Vector3(0, 0.6, 60), 0.0)
	await _physics(5)
	var walker := _victim(scene, player_car.global_position + Vector3(0, 0, -0.3))
	player_car.model.velocity = Vector2(0, -12)
	scene.traffic._check_hits(player_car)
	check(not walker.knocked, "the person is not knocked down")
	check(scene.wanted.stars == 0, "driving into a person adds no stars")

	# An occupied car cannot be taken.
	scene.exit_car()
	var other := Car.new()
	scene.add_child(other)
	other.configure(scene.vehicles[1])
	other.place(scene.ped.global_position + Vector3(3, 0.6, 0), 0.0)
	scene.traffic.cars.append({"car": other, "driver": null})
	scene.steal(other) # no frame in between: the fake entry has no driver to update
	check(scene.on_foot(), "the player stays on foot")
	check(scene.traffic.occupied(other), "the driver is still in")
	scene.traffic.cars.pop_back()
	check(scene.wanted.stars == 0, "and nothing was reported")

	# A car at 0 health breaks down: no explosion, no WASTED.
	scene.enter_car(player_car)
	player_car.damage(player_car.def.toughness * 5.0)
	await _physics(10)
	check(player_car.wrecked, "the car is out of action")
	check(scene.car == null, "the player stepped out")
	check(scene.hud.big_text() != "OOPS!" and scene.hud.big_text() != "WASTED!", "no game over text")
	check(scene._respawning <= 0.0, "no respawn")

	# Junior: the blaster splashes.
	scene.settings.set_value("content_profile", "junior")
	scene._apply_rules()
	ped = scene.ped
	ped.place(Vector3(20, 0.3, 60))
	scene._on_pickup("pistol", 1)
	check(not ped.arsenal.ammo.has("pistol"), "junior: no pistol")
	ped.arsenal.give("blaster")
	var target := _victim(scene, ped.global_position + Vector3(0, 0, -6))
	ped.rotation.y = 0.0
	var health := target.health
	scene.player_fire()
	await _physics(10)
	check(target.health == health and not target.knocked, "junior: the splash hurts nobody")
	check(scene.wanted.stars == 0, "junior: a toy is no crime")

	# An explosion knocks them off their feet, but not out.
	var bystander := _victim(scene, ped.global_position + Vector3(20, 0, -6))
	await _physics(10)
	var shaken := Blast.hurt(self, bystander.global_position, 4.0)
	check(shaken.has(bystander) and not bystander.knocked and bystander.stun > 0.0, "junior: a blast only tumbles people")

	# Boxes already in the street change with the profile, and back.
	var box := Node3D.new()
	scene.pickups.add_child(box)
	scene.pickups.items.append({"node": box, "kind": "pistol", "base": "pistol", "chunk": "test", "cooldown": 0.0})
	scene.pickups.refresh()
	check(scene.pickups.items.back()["kind"] == "blaster", "junior: a gun box already there becomes a toy")
	scene.pickups.items.pop_back()["node"].queue_free()

	# The gentlest shop still sells what it shows.
	scene.settings.set_value("content_profile", "little")
	scene._apply_rules()
	ped.armour = 0.0
	scene.progress.money = 1000
	for id in Businesses.shop_stock(scene.rules):
		check(scene.buy(id), "little: %s can be bought" % id)
	check(ped.armour == 100.0, "little: the armour is on")

	# Back to the full game.
	scene.settings.set_value("content_profile", "full")
	scene._apply_rules()
	check(scene.rules.shoots() and not Car.soft_wrecks, "full: everything is back")
	scene.queue_free()
	await _physics(2)
	if failures == 0:
		print("integration: content passed")
	quit(1 if failures > 0 else 0)
