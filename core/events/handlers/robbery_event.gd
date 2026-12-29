extends EventHandler
## "robbery": robbers come out of a shop and run to a getaway car. Each one stopped pays and drops a bag of loot:
## take it back to the shopkeeper for thanks, or keep it (theft). Once they are in, the car flees and a police car
## joins after a while (if the profile has police); a car that gives up lets them out running. Armed robbers shoot
## at a player who comes close.

const BOARD := 2.5 ## metres from the car's side: in
const ESCAPE := 170.0
const POLICE_AFTER := 8.0 ## seconds of fleeing before the police car turns up
const SHOOT_RANGE := 14.0
const ACCURACY := 0.3
const STOP_CONDITION := 0.35
const BOXED := 3.0
const PACE := 0.85
const INSIDE := 8.0 ## seconds the robbers stay at the shop door before they make for the car

var keeper: Pedestrian
var robbers: Array[Pedestrian] = [] ## on foot
var inside: Array[Pedestrian] = [] ## in the getaway car
var getaway: Car
var cop: Car
var stopped := 0
var _total := 0
var _walkers := {} ## robber -> PedWalker, once they run from the car
var _flee: FleeDriver
var _pursuit: PursuitDriver
var _police_in := POLICE_AFTER
var _still := 0.0
var _bailed := false
var _door := INSIDE


func start() -> String:
	var shop := Places.roadside(se.graph, at)
	at = shop
	keeper = person("Shopkeeper", shop, Color("#ffffff"))
	label(keeper, "HELP!", Color("#ffd400"))
	var la := lane_at(shop)
	var pose := RoadGraph.sample(se.graph.path(la[0], se.graph.drive_offset(la[0])), la[1] + 8.0)
	var dir: Vector2 = pose[1]
	getaway = car_at("sedan", Vector3(pose[0].x, 0.0, pose[0].y), dir)
	getaway.running = true
	getaway.crash_proof = true # only the player's ramming wears it down (on_car_hit)
	_total = int(d.get("robbers", 2))
	var armed: bool = d.get("armed", false) and rules().weapon_ok("pistol")
	for i in _total:
		var r := person("Robber%d" % i, shop + Vector3(dir.x, 0.0, dir.y) * (float(i) * 1.6 - 0.8), BAD)
		if armed:
			r.arsenal.give("pistol", -1)
		hostiles.append(r)
		robbers.append(r)
	return ""


func update(dt: float) -> void:
	_check_stopped()
	if getaway.wrecked and not _bailed and not inside.is_empty():
		_bail()
	if _door > 0.0:
		_door -= dt
		for r in robbers:
			r.move = Vector2.ZERO
	elif _flee == null:
		_walk_out()
	elif not _bailed:
		_drive(dt)
	else:
		_run(dt)
	_shoot(dt)
	if robbers.is_empty() and inside.is_empty() and items.is_empty() and carrying.is_empty():
		finish("helped" if stopped > 0 else "missed")


func _check_stopped() -> void:
	for r in robbers.duplicate():
		if down(r) or hits.has(r):
			robbers.erase(r)
			_walkers.erase(r)
			stopped += 1
			if not r.knocked:
				r.move = Vector2.ZERO
			var money := EventRules.money(id, "reward")
			se.give(money, "+$%d" % money)
			drop(str(d.get("item", "LOOT")), r.global_position + Vector3(0.8, 0.0, 0.0), keeper, EventRules.money(id, "loot"))


func _walk_out() -> void:
	var door := getaway.global_position - getaway.global_transform.basis.x * (getaway.def.size.x / 2.0 + 0.6)
	for r in robbers.duplicate():
		var to := Vector2(door.x - r.global_position.x, door.z - r.global_position.z)
		if to.length() < BOARD:
			robbers.erase(r)
			inside.append(r)
			r.visible = false
			r.process_mode = Node.PROCESS_MODE_DISABLED
			continue
		r.move = to.normalized() * 0.9
		r.running = true
	if robbers.is_empty() and not inside.is_empty():
		var la := lane_at(getaway.global_position)
		_flee = FleeDriver.new(se.graph, la[0], la[1], se.rng)
		_flee.boost = 1.15
		se.world.hud.toast(tr("THE ROBBERS ARE GETTING AWAY!"), 3.0)


func _drive(dt: float) -> void:
	if getaway.condition() < STOP_CONDITION or _still > BOXED or _flee.done:
		_bail()
		return
	_flee.look_back(Vector2(me().global_position.x, me().global_position.z))
	getaway.input = _flee.update(getaway, [], dt)
	var pinned := flat(me().global_position, getaway.global_position) < 7.0 or (cop != null and flat(cop.global_position, getaway.global_position) < 7.0)
	_still = _still + dt if getaway.model.speed() < 1.0 and pinned else 0.0
	_police_in -= dt
	if cop == null and _police_in <= 0.0 and rules().police_on():
		var back := getaway.global_transform.basis.z # behind the car
		cop = car_at("police", getaway.global_position + back * 30.0, Vector2(-back.x, -back.z))
		cop.siren_on = true
		cop.running = true
		cop.crash_proof = true
		_pursuit = PursuitDriver.new(se.graph)
	if cop != null and not cop.wrecked:
		cop.input = _pursuit.update(cop, getaway.global_position, getaway.velocity, dt)
	if flat(me().global_position, getaway.global_position) > ESCAPE:
		finish("missed" if stopped == 0 else "helped")


## The car gives up (or burns): whoever is inside gets out and runs.
func _bail() -> void:
	_bailed = true
	getaway.input = DriveInput.make(0.0, 0.0, 0.0, true)
	getaway.stop_engine()
	if cop != null and not cop.wrecked:
		cop.input = DriveInput.make(0.0, 0.0, 0.0, true)
	var left := -getaway.global_transform.basis.x
	for i in inside.size():
		var r := inside[i]
		r.process_mode = Node.PROCESS_MODE_INHERIT
		r.visible = true
		r.place(getaway.global_position + left * (getaway.def.size.x / 2.0 + 0.8) + getaway.global_transform.basis.z * float(i) * 1.5)
		if getaway.wrecked and rules().value("people_harm") == "knock":
			r.knock_down(Vector3.ZERO)
		robbers.append(r)
		var w := walker_for(r, true)
		w.pace = PACE
		_walkers[r] = w
	inside.clear()


func _run(dt: float) -> void:
	if cop != null and not cop.wrecked:
		cop.input = DriveInput.make(0.0, 0.0, 0.0, true)
	for r in robbers.duplicate():
		var w: PedWalker = _walkers.get(r)
		if w == null:
			continue
		w.update(r, dt)
		if w.done:
			w = walker_for(r, true)
			w.pace = PACE
			_walkers[r] = w
		if flat(me().global_position, r.global_position) > ESCAPE * 0.7:
			robbers.erase(r) # this one got away
			r.visible = false


func _shoot(dt: float) -> void:
	for r in robbers:
		if r.knocked or r.arsenal.current == "fist":
			continue
		r.arsenal.tick(dt)
		var to := Vector2(me().global_position.x - r.global_position.x, me().global_position.z - r.global_position.z)
		if to.length() > SHOOT_RANGE:
			continue
		r.heading = atan2(-to.x, -to.y)
		r.rotation.y = r.heading
		if r.arsenal.try_fire():
			var w := r.arsenal.weapon()
			Combat.fire(r, WeaponDef.from_dict({"id": w.id, "damage": w.damage * 0.4, "range": w.range_m, "rate": w.rate, "accuracy": ACCURACY}), me(), se.rng)


func on_car_hit(c: Car, impact: float) -> void:
	if c == getaway and impact > 3.0:
		getaway.damage(Car.damage_for(impact))


func on_returned(_it: Dictionary) -> void:
	var money := EventRules.money(id, "reward")
	se.give(money, tr("THANK YOU!") + "  +$%d" % money)


func on_kept(it: Dictionary) -> void:
	se.give(int(it["value"]), "+$%d" % int(it["value"]))


func focus() -> Vector3:
	if not carrying.is_empty():
		return super()
	if _flee != null and not _bailed and is_instance_valid(getaway):
		return getaway.global_position
	if not robbers.is_empty():
		return robbers[0].global_position
	if not items.is_empty():
		return items[0]["node"].global_position
	return at


func hud_text() -> String:
	if not carrying.is_empty():
		return super()
	if not robbers.is_empty() or not inside.is_empty():
		return tr("STOP THE ROBBERS! (%d LEFT)") % (robbers.size() + inside.size())
	return tr("PICK UP THE %s") % tr(str(d.get("item", "LOOT")))
