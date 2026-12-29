extends EventHandler
## "fight": two crews fight on a corner: the gang fight with pistols, or the kids' water-balloon fight with the
## blaster (they tumble and get up, nobody is hurt). A fighter is out once knocked down or hit `hits` times by the
## player; everyone out: a reward. They fire at each other; gang fighters turn on a player who hit one of them.
## Gang fights between two of the pack's crews (`crews`, when it has two or more): help one side by taking down only
## the other and the crew you helped owes you `respect` (Progress.add_respect); hit both and they both turn on you.

const RANGE := 18.0
const ACCURACY := 0.25
const DAMAGE := 0.15 ## of the weapon's damage, between fighters: the fight lasts until the player steps in
const COLORS: Array[Color] = [Color("#ff2d55"), Color("#2ec4b6")]

var sides: Array = [[], []] ## two Arrays of Pedestrian
var crews: Array = [{}, {}] ## the pack's crew of each side ({} with no crews: anonymous gangs)
var angry: Array[bool] = [false, false] ## that side fires at the player
var struck: Array[bool] = [false, false] ## the player has hit someone on that side
var _soft := false


func start() -> String:
	var weapon := str(d.get("weapon", "pistol"))
	if not rules().weapon_ok(weapon):
		return "NOT IN THIS PROFILE"
	_soft = WeaponDef.get_def(weapon).effect == "splash"
	var spot := Places.roadside(se.graph, at)
	at = spot
	var dir := road_dir(spot)
	var along := Vector3(dir.x, 0.0, dir.y)
	var across := Vector3(-dir.y, 0.0, dir.x)
	if not _soft:
		crews = pick_crews(se.world.pack.crews if se.world.pack != null else [], se.rng)
	for s in 2:
		var color: Color = Color(str(crews[s]["color"])) if crews[s].has("color") else COLORS[s]
		for i in int(d.get("side", 3)):
			var pos := spot + along * (6.0 if s == 0 else -6.0) + along * float(i % 2) * (1.2 if s == 0 else -1.2) + across * (float(i) - 1.0) * 0.6
			var p := person("Fighter%d_%d" % [s, i], pos, color, str(crews[s].get("name", "")) if i == 0 else "")
			p.arsenal.give(weapon, -1)
			hostiles.append(p)
			sides[s].append(p)
	return ""


## Two different crews of the pack, at random; [{}, {}] when it has fewer than two. Pure.
static func pick_crews(pack_crews: Array, rng: RandomNumberGenerator) -> Array:
	if pack_crews.size() < 2:
		return [{}, {}]
	var a := rng.randi() % pack_crews.size()
	var b := (a + 1 + rng.randi() % (pack_crews.size() - 1)) % pack_crews.size()
	return [pack_crews[a], pack_crews[b]]


## How the fight stands: {how: "" (goes on), "helped" or "missed", side: the crew helped or -1}. Everyone out is
## help (no side). With crews, one side out and the other standing ends it: help for the standing crew if the
## player took down only the beaten side, missed if the player took no part; if they hit both, it goes on. Pure.
static func verdict(standing: Array, hit: Array, with_crews: bool) -> Dictionary:
	if standing[0] == 0 and standing[1] == 0:
		return {"how": "helped", "side": -1}
	if with_crews and (standing[0] == 0 or standing[1] == 0):
		var winner := 0 if standing[0] > 0 else 1
		if hit[1 - winner] and not hit[winner]:
			return {"how": "helped", "side": winner}
		if not hit[0] and not hit[1]:
			return {"how": "missed", "side": -1}
	return {"how": "", "side": -1}


func is_out(p: Pedestrian) -> bool:
	return not is_instance_valid(p) or p.knocked or int(hits.get(p, 0)) >= int(d.get("hits", 1))


func update(dt: float) -> void:
	var standing := [0, 0]
	for s in 2:
		for p: Pedestrian in sides[s]:
			if is_out(p):
				if is_instance_valid(p) and not p.knocked:
					p.move = Vector2.ZERO
				continue
			standing[s] += 1
			_fight(p, sides[1 - s], angry[s], dt)
	var v := verdict(standing, struck, not crews[0].is_empty())
	var money := EventRules.money(id, "reward")
	if v["how"] == "missed":
		finish("missed")
	elif v["how"] == "helped" and v["side"] < 0:
		finish("helped", money, "YOU WON THE WATER FIGHT!" if _soft else "THE CORNER IS QUIET AGAIN")
	elif v["how"] == "helped":
		var crew: Dictionary = crews[v["side"]]
		var respect := int(d.get("respect", 0))
		se.give_respect(str(crew.get("id", "")), respect)
		finish("helped", money, tr("+$%d  +%d RESPECT: %s") % [money, respect, str(crew.get("name", "")).to_upper()])


func _fight(p: Pedestrian, enemies: Array, at_player: bool, dt: float) -> void:
	p.arsenal.tick(dt)
	var target: Node3D = null
	if at_player and flat(p.global_position, me().global_position) < RANGE:
		target = me()
	else:
		var best := INF
		for e: Pedestrian in enemies:
			if not is_out(e) and flat(p.global_position, e.global_position) < best:
				best = flat(p.global_position, e.global_position)
				target = e
	if target == null:
		p.move = Vector2.ZERO
		return
	var to := Vector2(target.global_position.x - p.global_position.x, target.global_position.z - p.global_position.z)
	p.heading = atan2(-to.x, -to.y)
	p.rotation.y = p.heading
	p.move = to.normalized() * 0.4 if to.length() > RANGE * 0.7 else Vector2.ZERO
	if to.length() < RANGE and p.stun <= 0.0 and p.arsenal.try_fire():
		var w := p.arsenal.weapon()
		var dmg := w.damage * (0.4 if target == me() else DAMAGE)
		Combat.fire(p, WeaponDef.from_dict({"id": w.id, "damage": dmg, "range": w.range_m, "rate": w.rate, "accuracy": ACCURACY,
				"effect": w.effect}), target, se.rng, _soft)


func on_hit(p: Pedestrian) -> void:
	super(p)
	var s := 0 if sides[0].has(p) else 1
	struck[s] = true
	if _soft:
		return
	if crews[0].is_empty():
		angry = [true, true] # anonymous gangs: hit one, they all turn on you
	else:
		angry[s] = true # the other crew is glad of the help


func hud_text() -> String:
	var left := 0
	for s in 2:
		for p: Pedestrian in sides[s]:
			if not is_out(p):
				left += 1
	if _soft:
		return tr("SPLASH THEM ALL! (%d LEFT)") % left
	if not crews[0].is_empty():
		return tr("PICK A SIDE OR STOP THE FIGHT! (%d LEFT)") % left
	return tr("STOP THE FIGHT! (%d LEFT)") % left
