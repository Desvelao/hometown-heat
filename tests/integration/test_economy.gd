extends SceneTree
## Spending and saving in Testtown: the weapon shop, a bribe, the upgrade garage, storing and taking out a car
## at the safehouse, and a saved game that puts the player back at the safehouse with their weapons.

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


func _scene() -> Node:
	var scene: Node = (load("res://scenes/test_drive.tscn") as PackedScene).instantiate()
	scene.city_id = "testtown"
	scene.mission_pack_id = "streets"
	scene.traffic_density = 0.0
	root.add_child(scene)
	return scene


func _run() -> void:
	Progress.load_or_new("testtown", "streets").delete()
	var scene := _scene()
	await _physics(20)
	scene.police.density_off = true
	scene.progress.add_money(5000)

	# The weapon shop.
	scene.exit_car()
	var shop: Vector3 = scene.businesses.gun_shops[0]
	scene.ped.place(shop + Vector3.UP * 0.3)
	await _physics(3)
	check(scene.businesses.at(scene.ped.global_position) == "gun", "at the weapon shop")
	scene.enter_or_exit()
	check(scene.menu != null, "the shop menu is open")
	var money: int = scene.money
	scene.menu.pick(1) # SMG
	check(scene.ped.arsenal.current == "smg" and scene.money == money - Businesses.item_price("smg"), "bought an SMG")
	scene.menu.close()
	await _physics(2)

	# A bribe.
	scene.wanted.force(2)
	scene._on_pickup("bribe", 1)
	check(scene.wanted.stars == 1, "a bribe takes a star off")
	scene.wanted.clear()

	# Upgrades at the respray shop.
	var c: Car = scene.parked.all_cars().filter(func(x): return not x.name.begins_with("Job_"))[0]
	scene.ped.place(c.global_position + c.global_transform.basis.x * 2.2 + Vector3.UP * 0.3)
	scene.steal(c)
	var top := c.def.max_speed
	check(scene.fit_upgrade("engine"), "engine fitted")
	check(c.def.max_speed > top, "the car is faster")

	# Store it at the safehouse, take it out again.
	var garage: Vector3 = scene.businesses.garage_spot()
	c.place(garage + Vector3.UP * 0.6, 0.0)
	await _physics(15)
	check(scene.menu != null and scene.progress.garage.is_empty() and not scene.on_foot(), "stopping in the garage opens a menu")
	scene.menu.queue_free()
	scene.menu = null
	check(scene.store_car(c), "STORE CAR stores it")
	check(scene.on_foot() and scene.progress.garage.size() == 1, "the car is stored")
	check(scene.progress.garage[0]["upgrades"] == ["engine"], "with its upgrade")
	var back: Car = scene.take_out(0)
	check(back != null and scene.car == back and back.upgrades() == ["engine"], "taken out, upgrade kept")
	await _physics(10)
	check(scene.progress.garage.is_empty(), "not stored again while leaving")
	scene.exit_car()

	# Buy a car and a safehouse (the testtown package sells the Penthouse and has a dealer).
	check(scene.businesses.car_dealers.size() == 1, "the city defines a dealer")
	scene.progress.garage.clear()
	var before: int = scene.money
	check(scene.buy_car("sedan") and scene.progress.garage.size() == 1 and scene.money == before - 1500, "bought a sedan")
	check(not scene.buy_car("police"), "police cars are not for sale")
	check(scene.garage_slots() == 3, "the free home holds 3 cars")
	var sale := -1
	for i in scene.businesses.safehouses.size():
		if not scene.businesses.is_owned(i):
			sale = i
	check(sale >= 0 and not scene.businesses.in_garage(scene.businesses.safehouses[sale]), "a safehouse is for sale")
	scene.ped.place(scene.businesses.safehouses[sale] + Vector3.UP * 0.3)
	check(scene.businesses.at(scene.ped.global_position) == "forsale", "FOR SALE there")
	scene.progress.add_money(-scene.money)
	check(not scene.buy_safehouse(sale), "too poor")
	scene.progress.add_money(4000)
	before = scene.money
	check(scene.buy_safehouse(sale) and scene.money == before - 3000, "bought")
	check(scene.businesses.at(scene.ped.global_position) == "safehouse" and scene.garage_slots() == 5, "owned: +2 slots")
	check(scene.progress.safehouses == ["home2"], "remembered")
	scene.progress.safehouses.clear()
	scene.businesses.refresh_signs()
	scene.ped.place(garage + Vector3(1, 0.3, 0))
	scene.progress.garage.clear()

	# Save at the safehouse; a new session starts there with the SMG.
	scene.ped.place(garage + Vector3(1, 0.3, 0))
	await _physics(3)
	scene.clock.hour = 22.0
	scene.save_game()
	var saved_at: Vector3 = scene.ped.global_position
	# A won car is kept even with the garage full.
	while scene.progress.garage.size() < scene.garage_slots():
		scene.reward_vehicle("sedan")
	var held: int = scene.progress.garage.size()
	scene.reward_vehicle("sports")
	check(scene.progress.garage.size() == held + 1 and scene.progress.garage.back()["class"] == "sports", "the reward is not lost")
	check(not scene.buy_car("sedan"), "but there is no room to buy one")

	scene.queue_free()
	await _physics(3)
	var again := _scene()
	await _physics(10)
	check(again.on_foot(), "a saved game starts on foot")
	check(again.ped.global_position.distance_to(saved_at) < 2.0, "at the safehouse")
	check(again.ped.arsenal.ammo.has("smg"), "with the SMG")
	check(absf(again.clock.hour - 22.0) < 0.2, "at the saved time")
	Progress.load_or_new("testtown", "streets").delete()
	print("integration: economy %s" % ("passed" if failures == 0 else "FAILED"))
	quit(1 if failures > 0 else 0)
