class_name VehicleJobs
extends RefCounted
## The vehicle side jobs (paramedic, firefighter, vigilante, trucker, tow operator): data/jobs.json says which vehicle starts
## each; the levels, the rounds and what they pay are rules here. A round is a generated mission (a Dictionary like
## a side job) that MissionDirector runs. Pure: pass the rng in.

const PATH := "res://data/jobs.json"
const BONUS_PERK := "haul" ## the trucker's perk: every job round pays this much more
const HAUL_PAY := 1.25
const ENEMY_CLASSES := ["sedan", "sports", "compact", "van"]

static var _all: Array[Dictionary] = []


## Every job, in file order.
static func all(path: String = PATH) -> Array[Dictionary]:
	if path == PATH and not _all.is_empty():
		return _all
	var out: Array[Dictionary] = []
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) == TYPE_ARRAY:
		for d in parsed:
			out.append(d)
	if path == PATH:
		_all = out
	return out


static func _t(text: String) -> String:
	return TranslationServer.translate(text)


static func get_job(id: String) -> Dictionary:
	for j in all():
		if str(j["id"]) == id:
			return j
	return {}


## The job a vehicle class starts, {} for none.
static func for_vehicle(class_id: String) -> Dictionary:
	for j in all():
		if str(j["vehicle"]) == class_id:
			return j
	return {}


static func perk_of(id: String) -> String:
	return str(get_job(id).get("reward", {}).get("perk", ""))


## The level reached after `rounds` rounds: 1 to max_level.
static func level(job: Dictionary, rounds: int) -> int:
	return mini(int(job["max_level"]), 1 + rounds / int(job["rounds_per_level"]))


## Rounds it takes to finish the last level (and earn the reward).
static func rounds_to_finish(job: Dictionary) -> int:
	return int(job["max_level"]) * int(job["rounds_per_level"])


static func finished(job: Dictionary, rounds: int) -> bool:
	return rounds >= rounds_to_finish(job)


## Rounds still to do before the next level (0 once the last level is finished).
static func rounds_to_next(job: Dictionary, rounds: int) -> int:
	if finished(job, rounds):
		return 0
	var per := int(job["rounds_per_level"])
	return per - rounds % per


## What a round pays at `lv`.
static func pay(job: Dictionary, lv: int) -> int:
	return int(job["pay"]["base"]) + int(job["pay"]["per_level"]) * (lv - 1)


## 1.0 at level 1 down to 0.6 at the last level: "auto" time limits shrink.
static func time_scale(job: Dictionary, lv: int) -> float:
	return lerpf(1.0, 0.6, float(lv - 1) / maxf(1.0, float(int(job["max_level"]) - 1)))


## A round of `job_def` at level `lv`, number `n`: a mission for MissionDirector. It fails when the player leaves the
## vehicle or wrecks it. The haul perk (`perks`) raises the pay.
## `patrol` (age profile: the police do not shoot): the vigilante only drives to marked streets, nobody is wrecked or shot.
## `rules` (the age profile) decides the same from its mission toggles: no wrecking, or no gang to shoot.
static func make_round(job: Dictionary, lv: int, rng: RandomNumberGenerator, n: int, perks: Array = [], patrol: bool = false,
		rules: ContentRules = null) -> Dictionary:
	var scale := time_scale(job, lv)
	var objectives: Array = []
	match str(job["id"]):
		"paramedic":
			var patients := 1 + (1 if lv >= 4 else 0) + (1 if lv >= 7 else 0)
			for i in patients:
				objectives.append({"type": "rescue", "place": {"road": {"min": 100, "max": 200 + 30 * lv}},
						"to": {"type": ["hospital"], "fallback": ["road"]}, "time": "auto", "time_scale": scale,
						"text": _t("Take the injured person to hospital")})
		"firefighter":
			objectives.append({"type": "fire", "place": {"road": {"min": 100, "max": 200 + 25 * lv}},
					"count": 1 + lv / 4, "seconds": maxi(30, 75 - 4 * lv), "text": _t("Put out the fires")})
		"vigilante":
			if patrol or (rules != null and not rules.objective_ok({"type": "wreck"})):
				for i in 1 + (1 if lv >= 4 else 0):
					objectives.append({"type": "goto", "place": {"road": {"min": 150, "max": 300}}, "radius": 14, "time": "auto",
							"time_scale": scale, "text": _t("Patrol to the marked street")})
			else:
				if lv >= 7 and (rules == null or rules.objective_ok({"type": "clear"})):
					objectives.append({"type": "clear", "place": {"road": {"min": 100, "max": 300}}, "hostiles": 2 + lv - 7,
							"text": _t("Take down the armed gang")})
				var cars: Array = []
				for i in 1 + (1 if lv >= 4 else 0):
					cars.append({"type": "wreck", "class": ENEMY_CLASSES[rng.randi() % ENEMY_CLASSES.size()],
							"place": {"road": {"min": 150, "max": 300}}, "text": _t("Wreck the criminal's car"), "time": "auto",
							"time_scale": scale})
				objectives.append(cars[0] if cars.size() == 1 else {"type": "all_of", "objectives": cars, "text": _t("Wreck both criminals' cars")})
		"trucker":
			var far := {"road": {"min": 150 + 40 * lv, "max": 300 + 60 * lv}}
			var cond := minf(0.9, 0.5 + 0.04 * lv)
			if lv >= 5:
				objectives.append({"type": "multi_drop", "place": far, "count": 2 + (1 if lv >= 8 else 0), "min_condition": cond,
						"time": "auto", "time_scale": scale, "text": _t("Deliver the cargo to every address")})
			else:
				objectives.append({"type": "deliver", "place": far, "min_condition": cond, "time": "auto", "time_scale": scale,
						"text": _t("Deliver the cargo")})
		"tow_operator":
			# Further away as the levels go up; from level 6 two cars a round.
			var cars := 1 + (1 if lv >= 6 else 0)
			for i in cars:
				objectives.append({"type": "tow", "place": {"road": {"min": 100, "max": 200 + 30 * lv}},
						"to": {"type": ["garage", "respray", "fuel"], "fallback": ["road"]}, "time": "auto", "time_scale": scale,
						"text": _t("Tow the broken-down car to the garage")})
	var money := pay(job, lv)
	if perks.has(BONUS_PERK):
		money = int(round(money * HAUL_PAY))
	return {"id": "job_%s_%d" % [job["id"], n], "title": str(job["title"]), "giver": "phone", "repeat": true,
			"generated": true, "vehicle_job": str(job["id"]), "level": lv, "objectives": objectives,
			"fail_if": ["left_car", "car_destroyed"], "reward": {"money": money}}
