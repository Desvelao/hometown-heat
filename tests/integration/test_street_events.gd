extends SceneTree
## Random street events in Testtown (StreetEvents): each event, started by hand at a set spot, can be helped to its
## end for a reward; keeping a mugger's bag is theft on the full profile and impossible on junior; the kids'
## profiles get their replacements (a hat snatch, a race instead of a police chase, no robbery for the youngest).

var failures := 0
var scene: Node
var se: StreetEvents
var player_car: Car
var last_outcome := ""
var rng := RandomNumberGenerator.new()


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


func _until(cond: Callable, max_frames: int) -> bool:
	for i in max_frames:
		if cond.call():
			return true
		await physics_frame
	return false


func _on_foot_at(at: Vector3) -> void:
	if not scene.on_foot():
		scene.exit_car()
	scene.ped.place(at + Vector3.UP * 0.3)
	await _physics(3)


func _in_car_at(at: Vector3) -> void:
	if scene.on_foot():
		scene.enter_car(player_car)
	var c: Car = scene.car
	c.place(Vector3(at.x, 0.6, at.z), c.model.heading)
	c.model.velocity = Vector2.ZERO
	await _physics(3)


func _spot(min_d: float = 20.0, max_d: float = 40.0) -> Vector3:
	return Places.road_point(scene.road_graph, scene.player_body().global_position, min_d, max_d, rng)


## Takes the item the handler has lying around (unless one is already carried).
func _take_item(h) -> void:
	if h.carrying.is_empty() and not h.items.is_empty():
		await _on_foot_at(h.items[0]["node"].global_position)
	check(not h.carrying.is_empty(), "%s: something is carried" % h.id)


## Moves the thief well away from his victim, so the bag he drops is not handed back at once.
func _send_away(p: Pedestrian, from: Vector3) -> void:
	var at: Vector3 = Places.road_point(scene.road_graph, from, 25.0, 35.0, rng)
	p.place(Places.roadside(scene.road_graph, at) + Vector3.UP * 0.2)
	await _physics(2)


func _profile(id: String) -> void:
	scene.settings.set_value("content_profile", id)
	scene._apply_rules()


func _run() -> void:
	Progress.load_or_new("testtown", "streets").delete()
	scene = (load("res://scenes/test_drive.tscn") as PackedScene).instantiate()
	scene.city_id = "testtown"
	scene.mission_pack_id = "streets"
	scene.traffic_density = 0.0
	root.add_child(scene)
	await _physics(20)
	scene.settings.persist = false
	scene.police.density_off = true
	se = scene.street_events
	player_car = scene.car
	se.ended.connect(func(_id, how): last_outcome = how)
	check(se != null and not se.auto, "the director is there and waits for the test (empty streets)")
	rng.seed = 3

	await _mugging_returned()
	await _mugging_kept()
	await _chase()
	await _race()
	await _pet()
	await _crash()
	await _ambulance()
	await _fight()
	await _robbery()
	await _kids()

	# Left to itself, the director starts one when its timer runs out (not while wanted).
	se.auto = true
	scene.wanted.force(1)
	se.wait = 0.01
	await _physics(3)
	check(not se.running(), "nothing starts while wanted")
	scene.wanted.clear()
	se.cooldowns.clear() # every event already ran above
	se.wait = 0.01
	await _physics(3)
	check(se.running(), "an event starts on its own (%s)" % se.current())
	se.stop()
	check(se.wait > 0.0, "and the next one waits")

	if failures == 0:
		print("street events: OK")
	quit(1 if failures > 0 else 0)


func _mugging_returned() -> void:
	await _on_foot_at(scene.player_body().global_position)
	check(se.start("mugging", _spot()), "a mugging starts")
	var h = se.handler
	check(h != null and h.id == "mugging", "the mugging runs")
	check(scene.targets().has(h.thief), "the thief can be aimed at")
	await _physics(30)
	await _send_away(h.thief, h.victim.global_position)
	var before: int = scene.money
	se.on_hit(h.thief)
	await _physics(2)
	check(h.caught and h.items.size() == 1, "one hit and the thief drops the bag")
	check(scene.wanted.stars == 0, "stopping a thief is no crime")
	await _take_item(h)
	await _on_foot_at(h.victim.global_position + Vector3(1.0, 0.0, 0.0))
	check(se.handler == null, "the event ends once the bag is back")
	eq_money(before + EventRules.money("mugging", "reward"), "a reward for bringing it back")


func _mugging_kept() -> void:
	check(se.start("mugging", _spot()), "a second mugging")
	var h = se.handler
	await _send_away(h.thief, h.victim.global_position)
	se.on_hit(h.thief)
	await _physics(2)
	var before: int = scene.money
	await _take_item(h)
	await _on_foot_at(h.victim.global_position + Vector3(EventHandler.KEEP_AWAY + 10.0, 0.0, 0.0))
	check(se.handler == null, "keeping the bag ends it")
	eq_money(before + EventRules.money("mugging", "loot"), "the loot is the player's")
	check(scene.wanted.stars > 0, "and it is theft")
	scene.wanted.clear()


func _chase() -> void:
	await _in_car_at(_spot())
	check(se.start("police_chase", _spot(30.0, 50.0)), "a police chase starts")
	var h = se.handler
	check(h.cop.def.police and h.cop.siren_on, "a police car with its siren on")
	await _physics(20)
	var before: int = scene.money
	se.on_car_shot(h.suspect) # a shot counts as helping too
	check(h._assist, "shooting the suspect is an assist")
	se.on_car_hit(h.suspect, 10.0)
	h.suspect.damage(h.suspect.health * 0.8)
	check(await _until(func(): return h.runner != null, 10), "the suspect's car gives up and the driver runs")
	se.on_hit(h.runner)
	await _physics(2)
	check(se.handler == null, "the chase ends with the suspect caught")
	eq_money(before + EventRules.money("police_chase", "assist") + EventRules.money("police_chase", "reward"), "an assist and a reward")
	scene.wanted.clear()


func _race() -> void:
	await _in_car_at(_spot())
	check(se.start("race", _spot()), "a race starts")
	var h = se.handler
	check(h.racers.size() == 2 and h.checkpoints.size() > 0, "two racers and a course")
	await _in_car_at(h.start_pos)
	check(await _until(func(): return h.racing, 300), "the countdown ends and the race is on")
	var before: int = scene.money
	for cp: Vector3 in h.checkpoints.duplicate():
		await _in_car_at(cp)
	check(se.handler == null, "the race is over")
	eq_money(before + EventRules.money("race", "reward"), "a prize for winning")


func _pet() -> void:
	await _on_foot_at(scene.player_body().global_position)
	check(se.start("lost_pet", _spot()), "a pet runs off")
	var h = se.handler
	await _physics(10)
	var before: int = scene.money
	await _on_foot_at(h.pet.global_position)
	await _physics(2)
	check(h.caught, "caught on foot")
	await _on_foot_at(h.owner.global_position + Vector3(1.0, 0.0, 0.0))
	check(se.handler == null, "handed back")
	eq_money(before + EventRules.money("lost_pet", "reward"), "a tip")


func _crash() -> void:
	await _in_car_at(_spot())
	check(se.start("crash", _spot()), "a crash scene starts")
	var h = se.handler
	check(h.cars.size() == 2 and h.items.size() == 1, "two smoking cars and a wallet")
	await _in_car_at(h.hurt.global_position + Vector3(1.0, 0.0, 0.0))
	await _physics(2)
	check(h.aboard, "the hurt person gets in")
	var before: int = scene.money
	await _in_car_at(h.dest)
	await _physics(2)
	check(se.handler == null, "dropped at the hospital")
	eq_money(before + EventRules.money("crash", "reward"), "a reward")


func _ambulance() -> void:
	await _on_foot_at(scene.player_body().global_position) # on foot: the player cannot pick them up
	check(se.start("crash", _spot(40.0, 60.0)), "another crash")
	var h = se.handler
	h._rescue_in = 0.0
	check(await _until(func(): return h.rescue != null, 30), "an ambulance is sent")
	check(h.rescue.def.id == "ambulance" and h.rescue.siren_on, "an ambulance with its siren on")
	check(scene.hud.objective_text().contains("AMBULANCE"), "the HUD says to beat it")
	var before: int = scene.money
	var start_d := EventHandler.flat(h.rescue.global_position, h.at)
	check(await _until(func(): return h.arrived, 3000), "it drives to the crash (from %d m)" % int(start_d))
	check(await _until(func(): return se.handler == null, 400), "the paramedics take them")
	check(last_outcome == "missed", "the event is missed (%s)" % last_outcome)
	eq_money(before, "no reward")


func _fight() -> void:
	scene.clock.hour = 23.0
	check(se.start("gang_fight", _spot()), "a gang fight starts")
	var h = se.handler
	var fighters: Array = h.sides[0] + h.sides[1]
	check(fighters.size() == 6, "two crews of three")
	var before: int = scene.money
	for p in fighters:
		se.on_hit(p)
	await _physics(2)
	check(se.handler == null, "everyone down: it is over")
	eq_money(before + EventRules.money("gang_fight", "reward"), "a reward")

	# Siding with a crew: take down only the other one and the crew you helped owes you respect.
	se.cooldowns.clear()
	check(se.start("gang_fight", _spot()), "another gang fight")
	h = se.handler
	check(not h.crews[0].is_empty() and h.crews[0]["id"] != h.crews[1]["id"], "two of the pack's crews")
	var helped := str(h.crews[1]["id"])
	var respect: int = scene.progress.respect_of(helped)
	before = scene.money
	for p in h.sides[0]:
		se.on_hit(p)
	await _physics(2)
	check(se.handler == null and last_outcome == "helped", "one crew down: it is over")
	eq(scene.progress.respect_of(helped), respect + int(EventRules.def("gang_fight")["respect"]), "the other crew owes you")
	eq_money(before + EventRules.money("gang_fight", "reward"), "and pays")
	scene.clock.hour = 12.0


func _robbery() -> void:
	await _on_foot_at(scene.player_body().global_position)
	check(se.start("shop_robbery", _spot()), "a shop robbery starts")
	var h = se.handler
	check(h.robbers.size() == 2 and h.getaway != null, "two robbers and a getaway car")
	var before: int = scene.money
	for r in h.robbers.duplicate():
		se.on_hit(r)
	await _physics(2)
	eq_money(before + 2 * EventRules.money("shop_robbery", "reward"), "paid for each robber")
	check(h.items.size() == 2, "each drops a bag")
	for i in 3:
		if se.handler == null:
			break
		await _take_item(h)
		await _on_foot_at(h.keeper.global_position + Vector3(1.0, 0.0, 0.0))
	check(se.handler == null, "the loot is back and it is over")
	check(scene.wanted.stars == 0, "no crime")


func _kids() -> void:
	_profile("junior")
	await _on_foot_at(scene.player_body().global_position)
	check(se.start("mugging", _spot()), "junior: a mugging is asked for")
	check(se.current() == "snatch", "junior gets the hat snatch instead")
	var h = se.handler
	await _physics(5)
	await _send_away(h.thief, h.victim.global_position)
	await _on_foot_at(h.thief.global_position)
	await _physics(2)
	check(h.caught, "junior: touching the prankster catches him")
	await _take_item(h)
	await _on_foot_at(h.victim.global_position + Vector3(EventHandler.KEEP_AWAY + 10.0, 0.0, 0.0))
	check(se.handler != null and scene.wanted.stars == 0, "junior: the hat cannot be kept, no crime")
	se.stop()
	check(se.start("gang_fight", _spot()) and se.current() == "splash_fight", "junior: a water-balloon fight")
	check(se.handler.sides[0][0].arsenal.current == "blaster", "with water blasters")
	se.stop()
	await _tow()
	_profile("little")
	check(not se.start("shop_robbery", _spot()), "little: no robbery at all")
	check(se.start("police_chase", _spot()) and se.current() == "race", "little: a race instead of a chase")
	se.stop()
	_profile("full")


## Junior: the breakdown, left alone, gets a tow truck that winches the car up and tows it away.
func _tow() -> void:
	se.cooldowns.clear()
	check(se.start("crash", _spot(40.0, 60.0)) and se.current() == "breakdown", "junior: a breakdown, not a crash")
	var h = se.handler
	h._rescue_in = 0.0
	check(await _until(func(): return h.rescue != null, 30), "a tow truck is sent")
	check(h.rescue.def.id == "tow" and not h.rescue.siren_on, "a tow truck, no siren")
	check(scene.hud.objective_text().contains("TOW"), "the HUD says to beat it")
	var before: int = scene.money
	check(await _until(func(): return h.towing or se.handler == null, 3000), "it drives past the car and hooks it up")
	if se.handler != null:
		check(not h.hurt.visible, "the driver rides along")
		var gap := EventHandler.flat(h.broken.global_position, h.rescue.global_position)
		check(gap < h.rescue.def.size.z, "the car hangs on the hitch (%.1f m)" % gap)
		var start: Vector3 = h.rescue.global_position
		await _physics(120)
		if se.handler != null:
			check(EventHandler.flat(h.rescue.global_position, start) > 3.0, "and is towed away")
	check(await _until(func(): return se.handler == null, 2000), "the event ends")
	check(last_outcome == "missed", "missed (%s)" % last_outcome)
	eq_money(before, "no reward")


func eq_money(expected: int, msg: String) -> void:
	check(scene.money == expected, "%s (money %d, expected %d, outcome %s)" % [msg, scene.money, expected, last_outcome])


func eq(actual: Variant, expected: Variant, msg: String) -> void:
	check(actual == expected, "%s (got %s, expected %s)" % [msg, str(actual), str(expected)])
