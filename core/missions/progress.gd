class_name Progress
extends RefCounted
## What the player has achieved in one city with one mission pack: money, respect per crew, finished
## missions. Saved with SaveGame (versioned, atomic) to progress_<city>_<pack>.json in DataDirs.

signal changed

const START_MONEY := 500

var persist := true ## false: save() writes nothing (test runs)
var city_id := ""
var pack_id := ""
var money := START_MONEY
var respect := {} ## crew id -> int
var done := {} ## mission id -> true
var position = null ## Vector3 where the player saved (a safehouse), or null: a fresh start
var hour := 10.0
var weapons := {} ## weapon id -> rounds
var health := 100.0
var armour := 0.0
var garage: Array = [] ## [{class, color, upgrades: [..]}]; over the safehouses' slots only with won cars
var safehouses: Array = [] ## ids of the bought safehouse anchors (free ones are always owned)
var jobs := {} ## vehicle job id -> {rounds: int, claimed: bool} (VehicleJobs)

var character := CharacterDef.DEFAULT ## the chosen character (CharacterDef id)
var characters: Array = [] ## ids of the bought characters
var toys: Array = [] ## ids of the bought toys and toy parts (ToyLoadout)
var toy_profiles := {} ## kind -> [loadout, ..] (ToyLoadout.PROFILES of them)
var toy_active := {} ## kind -> index of the profile in use

const GARAGE_SLOTS := 3


## Older saves gain the fields added since (SaveGame.VERSION history).
static func migrate(state: Dictionary, from_version: int) -> Dictionary:
	if from_version < 2:
		state["position"] = null
		state["hour"] = 10.0
		state["weapons"] = {}
		state["health"] = 100.0
		state["armour"] = 0.0
		state["garage"] = []
	if from_version < 3:
		state["jobs"] = {}
	if from_version < 4:
		state["safehouses"] = []
	if from_version < 5:
		state["toys"] = []
		state["toy_profiles"] = {}
		state["toy_active"] = {}
	if from_version < 6:
		state["character"] = CharacterDef.DEFAULT
		state["characters"] = []
	return state


static func path_for(p_city: String, p_pack: String) -> String:
	return DataDirs.path("progress_%s_%s.json" % [p_city, p_pack])


static func load_or_new(p_city: String, p_pack: String) -> Progress:
	var p := Progress.new()
	p.city_id = p_city
	p.pack_id = p_pack
	var saved := SaveGame.read(path_for(p_city, p_pack), migrate)
	if not saved.is_empty():
		var s: Dictionary = saved["state"]
		p.money = int(s.get("money", START_MONEY))
		p.respect = s.get("respect", {})
		for id in s.get("done", []):
			p.done[str(id)] = true
		var pos = s.get("position")
		p.position = Vector3(pos[0], pos[1], pos[2]) if typeof(pos) == TYPE_ARRAY and pos.size() == 3 else null
		p.hour = float(s.get("hour", 10.0))
		p.weapons = s.get("weapons", {})
		p.health = float(s.get("health", 100.0))
		p.armour = float(s.get("armour", 0.0))
		p.garage = s.get("garage", [])
		p.jobs = s.get("jobs", {})
		p.safehouses = s.get("safehouses", [])
		p.character = str(s.get("character", CharacterDef.DEFAULT))
		p.characters = s.get("characters", [])
		p.toys = s.get("toys", [])
		p.toy_profiles = s.get("toy_profiles", {})
		p.toy_active = s.get("toy_active", {})
	return p


## The save shared by several packs played together. The first time it does not exist, it starts from the save of
## `seed_pack` (what the player had before switching packs on), so nothing is lost.
static func load_shared(p_city: String, seed_pack: String) -> Progress:
	var shared := MissionPack.SHARED_ID
	if not FileAccess.file_exists(path_for(p_city, shared)) and seed_pack != "" and FileAccess.file_exists(path_for(p_city, seed_pack)):
		var old := load_or_new(p_city, seed_pack)
		old.pack_id = shared
		old.save()
	return load_or_new(p_city, shared)


func save() -> bool:
	if not persist:
		return true
	var pos = null if position == null else [position.x, position.y, position.z]
	return SaveGame.write(path_for(city_id, pack_id), 0, {"money": money, "respect": respect, "done": done.keys(),
			"position": pos, "hour": hour, "weapons": weapons, "health": health, "armour": armour, "garage": garage, "jobs": jobs, "safehouses": safehouses,
			"character": character, "characters": characters, "toys": toys, "toy_profiles": toy_profiles, "toy_active": toy_active})


func delete() -> void:
	SaveGame.delete(path_for(city_id, pack_id))


func add_money(n: int) -> void:
	money = maxi(0, money + n)
	changed.emit()


func add_respect(crew: String, n: int) -> void:
	respect[crew] = int(respect.get(crew, 0)) + n
	changed.emit()


func respect_of(crew: String) -> int:
	return int(respect.get(crew, 0))


func is_done(id: String) -> bool:
	return done.has(id)


func mark_done(id: String) -> void:
	done[id] = true
	changed.emit()


## A mission can be offered: not finished (unless it repeats) and its requirements met.
func available(m: Dictionary) -> bool:
	if is_done(str(m["id"])) and not m.get("repeat", false):
		return false
	var req: Dictionary = m.get("requires", {})
	for need in req.get("done", []):
		if not is_done(str(need)):
			return false
	for crew in req.get("respect", {}):
		if respect_of(crew) < int(req["respect"][crew]):
			return false
	return true


## Rounds done in a vehicle job (VehicleJobs.level turns them into a level).
func job_rounds(job: String) -> int:
	return int(jobs.get(job, {}).get("rounds", 0))


func add_job_round(job: String) -> void:
	var j: Dictionary = jobs.get(job, {"rounds": 0, "claimed": false})
	j["rounds"] = int(j.get("rounds", 0)) + 1
	jobs[job] = j
	changed.emit()


## The job's level-10 reward has been paid: its perk is on for good.
func job_claimed(job: String) -> bool:
	return bool(jobs.get(job, {}).get("claimed", false))


func claim_job(job: String) -> void:
	var j: Dictionary = jobs.get(job, {"rounds": 0})
	j["claimed"] = true
	jobs[job] = j
	changed.emit()


func has_perk(perk: String) -> bool:
	for job in jobs:
		if bool(jobs[job].get("claimed", false)) and VehicleJobs.perk_of(str(job)) == perk:
			return true
	return false


## The profile of `kind` in use.
func toy_slot(kind: String) -> int:
	return clampi(int(toy_active.get(kind, 0)), 0, ToyLoadout.PROFILES - 1)


func set_toy_slot(kind: String, i: int) -> void:
	toy_active[kind] = clampi(i, 0, ToyLoadout.PROFILES - 1)


## The parts of profile `i` of `kind` (the one in use by default): only owned ones that fit.
func toy_loadout(kind: String, i: int = -1) -> Array:
	var all: Array = toy_profiles.get(kind, [])
	var n := toy_slot(kind) if i < 0 else i
	return ToyLoadout.sanitise(all[n] if n < all.size() else [], kind, toys)


func set_toy_loadout(kind: String, i: int, loadout: Array) -> void:
	var all: Array = toy_profiles.get(kind, [])
	while all.size() < ToyLoadout.PROFILES:
		all.append([])
	all[i] = ToyLoadout.sanitise(loadout, kind, toys)
	toy_profiles[kind] = all
