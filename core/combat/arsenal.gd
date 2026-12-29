class_name Arsenal
extends RefCounted
## The weapons someone carries and their ammo; picks the current one and paces the shots. Pure (the shot
## itself is Combat.fire). Fists are always there.

var ammo := {"fist": -1} ## weapon id -> rounds (-1 unlimited)
var current := "fist"
var rules: ContentRules ## the player's: weapons it does not allow cannot be given, drawn or fired (null: anything goes)
var _cooldown := 0.0


func weapon() -> WeaponDef:
	return WeaponDef.get_def(current)


## Whether this profile lets the weapon be used (always, without `rules`).
func allowed(id: String) -> bool:
	return rules == null or rules.weapon_ok(id)


func give(id: String, rounds: int = -2) -> void:
	if not allowed(id):
		return
	var w := WeaponDef.get_def(id)
	var add := w.ammo if rounds == -2 else rounds
	ammo[id] = -1 if add < 0 else int(ammo.get(id, 0)) + add
	current = id


## Cycles to the next weapon with ammo.
func next_weapon() -> String:
	var ids := ammo.keys()
	var i := ids.find(current)
	for k in ids.size():
		var cand: String = ids[(i + 1 + k) % ids.size()]
		if int(ammo[cand]) != 0 and allowed(cand):
			current = cand
			break
	return current


func tick(dt: float) -> void:
	_cooldown = maxf(0.0, _cooldown - dt)


## True (and spends a round) when the current weapon may fire now.
func try_fire() -> bool:
	if _cooldown > 0.0:
		return false
	if not allowed(current):
		next_weapon()
		return false
	var left := int(ammo.get(current, 0))
	if left == 0:
		next_weapon()
		return false
	if left > 0:
		ammo[current] = left - 1
	_cooldown = weapon().rate
	return true


func rounds() -> int:
	return int(ammo.get(current, 0))


## Busted or wasted: only fists left.
func clear() -> void:
	ammo = {"fist": -1}
	current = "fist"
