class_name ToyLoadout
extends RefCounted
## The toys of free roam (data/toys.json): what a toy shop sells, which parts fit which toy and what a set of
## parts adds up to. A loadout is the list of part ids fitted to one profile. Pure (unit-tested).

const PATH := "res://data/toys.json"
const PROFILES := 3 ## per kind

static var _data := {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	return _data


static func vehicles() -> Array:
	return data().get("vehicles", [])


static func parts() -> Array:
	return data().get("parts", [])


## The vehicle or part with this id, {} when unknown.
static func item(id: String) -> Dictionary:
	for d in vehicles() + parts():
		if d["id"] == id:
			return d
	return {}


static func price_of(id: String) -> int:
	return int(item(id).get("price", 0))


## Everything is bought once: known, not yet owned and affordable.
static func can_buy(id: String, owned: Array, money: int) -> bool:
	return not item(id).is_empty() and not owned.has(id) and money >= price_of(id)


static func fits(id: String, kind: String) -> bool:
	return kind in item(id).get("kinds", [])


## Parts of one slot replace each other; a part without a slot has its own.
static func _slot(id: String) -> String:
	return str(item(id).get("slot", id))


## `loadout` without what is not owned or does not fit `kind`, one part per slot.
static func sanitise(loadout: Array, kind: String, owned: Array) -> Array:
	var out: Array = []
	var taken := {}
	for id in loadout:
		var s := str(id)
		if owned.has(s) and fits(s, kind) and not taken.has(_slot(s)):
			taken[_slot(s)] = true
			out.append(s)
	return out


## Fits the part, or takes it off if it is on.
static func toggle(loadout: Array, id: String) -> Array:
	if loadout.has(id):
		return loadout.filter(func(x): return x != id)
	var out := loadout.filter(func(x): return _slot(str(x)) != _slot(id))
	out.append(id)
	return out


## What a toy of `kind` with these parts gets: multipliers (battery, range, speed, health), whether it carries a
## self-destruct charge, and its bombs and gun rounds.
static func stats(kind: String, loadout: Array) -> Dictionary:
	var out := {"battery": 1.0, "range": 1.0, "speed": 1.0, "health": 1.0, "charge": false, "bombs": 0, "rounds": 0}
	for id in loadout:
		var p := item(str(id))
		if not fits(str(id), kind):
			continue
		for key in ["battery", "range", "speed", "health"]:
			out[key] *= float(p.get(key, 1.0))
		out["bombs"] += int(p.get("bombs", 0))
		out["rounds"] += int(p.get("rounds", 0))
		if str(id) == "charge":
			out["charge"] = true
	return out


static func gun() -> WeaponDef:
	return WeaponDef.from_dict(data()["gun"])
