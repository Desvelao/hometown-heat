extends SceneTree
## Testtown, empty streets: the police come for a wanted player on foot and bust them (fine, no stars, back
## at the police station); a roadblock appears ahead of a wanted driver; a respray clears the stars; a car
## that burns out with the player inside is WASTED (back at the hospital).

var failures := 0


func check(cond: bool, msg: String) -> void:
	if not cond:
		failures += 1
		printerr("FAIL: " + msg)


func _initialize() -> void:
	_run.call_deferred()
	create_timer(240.0).timeout.connect(func():
		printerr("FAIL: timed out")
		quit(2))


func _physics(n: int) -> void:
	for i in n:
		await physics_frame


## Notes for the bust step, printed only if it fails: each patrol car's spawn, then every second where every car
## and officer is, how far from the player, how fast, and its PursuitDriver's route (lanes, leg, stuck, reversing).
func _trace(scene: Node, police: Police, frame: int, out: Array[String]) -> void:
	var me: Vector3 = scene.ped.global_position
	for u in police.units:
		var car: Car = u["car"]
		if not car.has_meta("traced"):
			car.set_meta("traced", true)
			out.append("frame %d: %s spawned at %s, %.1f m from the player at %s" % [frame, car.name, _v(car.global_position),
					car.global_position.distance_to(me), _v(me)])
	if frame % 60 != 0:
		return
	out.append("frame %d: stars %d, seen %s, search centre %s, weather %s" % [frame, scene.wanted.stars, police.seen,
			scene.wanted.search_centre, scene.weather.kind])
	for u in police.units:
		var car: Car = u["car"]
		var d: PursuitDriver = u["driver"]
		out.append("  %s at %s, %.1f m, %.1f m/s, heading %.2f, route %d lanes %s, leg %d, stuck %.1f, reversing %.1f, officer %s" % [
				car.name, _v(car.global_position), car.global_position.distance_to(me), car.model.speed(), car.model.heading,
				d._route.size(), d._route, d._leg, d._stuck, d._reversing, u["officer"] != null])
	for o in police.officers:
		out.append("  %s at %s, %.1f m, move %s, knocked %s" % [o.name, _v(o.global_position), o.global_position.distance_to(me),
				o.move, o.knocked])


func _v(p: Vector3) -> String:
	return "(%.1f, %.1f)" % [p.x, p.z]


func _until(cond: Callable, max_frames: int) -> bool:
	for i in max_frames:
		if cond.call():
			return true
		await physics_frame
	return false


func _run() -> void:
	var scene: Node = (load("res://scenes/test_drive.tscn") as PackedScene).instantiate()
	scene.city_id = "testtown"
	scene.traffic_density = 0.0
	root.add_child(scene)
	await _physics(20)
	var police: Police = scene.police
	scene.weather.force("clear") # the weather is random: keep every run the same

	# 1. Busted on foot.
	scene.exit_car()
	scene.autowalk = Vector2.ZERO
	scene.wanted.report("steal_car_in_view")
	check(await _until(func(): return police.units.size() >= 1, 120), "a patrol car comes for one star")
	var money_before: int = scene.money
	var trace: Array[String] = []
	var busted := false
	for f in 60 * 40:
		if scene.hud.big_text() == "BUSTED!":
			busted = true
			break
		_trace(scene, police, f, trace)
		await physics_frame
	check(busted, "an officer busts the player")
	if not busted: # the run that failed now and then: where the patrol cars came from and how they drove
		for line in trace:
			print("police trace: " + line)
	check(scene.money < money_before, "busted costs money (%d -> %d)" % [money_before, scene.money])
	await _until(func(): return scene.hud.big_text() == "", 60 * 5)
	check(scene.wanted.stars == 0 and police.units.is_empty(), "no stars, no police after the bust")
	var station: Vector3 = scene.city.anchors_of("police")[0]["position"]
	station = Places.roadside(scene.road_graph, station)
	check(Vector2(scene.ped.global_position.x - station.x, scene.ped.global_position.z - station.z).length() < 3.0, "back at the police station")

	# 2. A roadblock ahead of a wanted driver.
	var c: Car = scene.parked.all_cars().filter(func(x): return not x.name.begins_with("Job_"))[0]
	scene.ped.place(c.global_position + c.global_transform.basis.x * 2.0 + Vector3.UP * 0.3)
	scene.steal(c)
	scene.car.place(Vector3(0, 0.6, 180), 0.0) # the central avenue, facing north
	scene.wanted.report("hit_police_car")
	scene.autopilot = DriveInput.make(0.5)
	check(await _until(func(): return not police.roadblocks.is_empty(), 60 * 6), "a roadblock for two stars")
	if not police.roadblocks.is_empty():
		var rb: Vector3 = police.roadblocks[0]["pos"]
		check(rb.z < scene.car.global_position.z, "the roadblock is ahead (north) of the car")

	# 3. Respray: out of sight at the shop.
	scene.autopilot = DriveInput.new()
	police.clear()
	var shop: Vector3 = scene.resprays.spots[0]
	scene.car.place(shop + Vector3(0, 0.6, 0), 0.0)
	money_before = scene.money
	check(await _until(func(): return scene.wanted.stars == 0, 60 * 3), "the respray clears the stars")
	check(scene.money == money_before - ResprayShops.PRICE, "and costs %d" % ResprayShops.PRICE)

	var sign_text := func() -> String: return (scene.resprays.get_child(0).get_node("Sign") as Label3D).text
	scene.resprays.price = 0
	check("$0" in sign_text.call(), "the sign shows a free respray")
	scene.resprays.price = ResprayShops.PRICE

	# 4. Wasted: the car burns out with the player inside.
	scene.car.damage(10000.0)
	check(scene.car.burning > 0.0, "a wrecked car catches fire")
	check(await _until(func(): return scene.hud.big_text() == "WASTED!", 60 * 5), "WASTED when it explodes")
	await _until(func(): return scene.hud.big_text() == "", 60 * 5)
	var hospital: Vector3 = Places.roadside(scene.road_graph, scene.city.anchors_of("hospital")[0]["position"])
	check(scene.on_foot() and Vector2(scene.ped.global_position.x - hospital.x, scene.ped.global_position.z - hospital.z).length() < 3.0, "back at the hospital, on foot")

	# 5. A stolen police car is the player's: nobody else drives it or takes it away.
	police.density_off = true
	police.clear()
	police._spawn_unit(scene.ped.global_position, false)
	for i in 20:
		if not police.units.is_empty():
			break
		police._spawn_unit(scene.ped.global_position, false)
	check(not police.units.is_empty(), "a patrol car to steal")
	if not police.units.is_empty():
		var stolen: Car = police.units[0]["car"]
		scene.enter_car(stolen)
		scene.autopilot = DriveInput.make(0.25)
		scene.wanted.report("steal_car_in_view")
		await _physics(10)
		check(police.units.is_empty() and not police.all_cars().has(stolen), "the stolen car leaves the police")
		check(is_equal_approx(stolen.input.throttle, 0.25) and stolen.input.steer == 0.0, "the player's input survives")
		scene.wanted.clear()
		police.clear()
		await _physics(40)
		check(is_instance_valid(stolen) and scene.car == stolen, "the stolen car stays")
		check(scene.nearest_car(stolen.global_position) == stolen, "and is still a car in the world")

	# 6. A burnt-out unit sees nothing and is replaced; a car whose officer is down sends another.
	scene.exit_car()
	police.clear()
	police.density_off = true
	for i in 20:
		if police.units.is_empty():
			police._spawn_unit(scene.ped.global_position, false)
	check(not police.units.is_empty(), "a patrol car to wreck")
	if not police.units.is_empty():
		var unit: Dictionary = police.units[0]
		var shell: Car = unit["car"]
		shell.place(scene.ped.global_position + Vector3(0, 0.3, 12), 0.0) # facing the player
		scene.wanted.report("steal_car_in_view")
		unit["officer"] = police._spawn_officer(shell)
		var first: Pedestrian = unit["officer"]
		first.knock_down(Vector3.ZERO)
		for i in 14:
			police._maintain(scene.ped)
		check(unit["officer"] != first, "the officer's slot is free again")
		shell.wrecked = true
		police.officers.map(func(o): o.knocked = true)
		police.roadblocks.clear()
		check(not police._can_see(scene.ped), "a wreck sees nothing")
		police._maintain(scene.ped)
		check(police.units.is_empty() and police.wrecks.has(shell), "a wreck is no longer a unit")

	print("integration: police %s" % ("passed" if failures == 0 else "FAILED"))
	quit(1 if failures > 0 else 0)
