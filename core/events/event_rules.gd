class_name EventRules
extends RefCounted
## Which random street event comes next (data/events.json; StreetEvents runs it). An event the player's age
## profile does not allow (`needs`, checked by ContentRules.event_ok) is swapped for its `replace` event, or skipped;
## replacements are never picked by themselves. Nothing starts during a mission, a remote session or a chase.
## Pure: rules, context and the random generator are passed in.

const PATH := "res://data/events.json"
const NIGHT := 0.5 ## DayNight.night() from which "night" events may start

static var _data := {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	return _data


static func ids() -> Array:
	return data().get("events", {}).keys()


static func def(id: String) -> Dictionary:
	return data().get("events", {}).get(id, {})


## The event the profile gets for `id`: itself, its replacement (followed down the chain) or "" for none.
static func resolve(id: String, rules: ContentRules) -> String:
	var at := id
	for guard in 8:
		var d := def(at)
		if d.is_empty():
			return ""
		if rules == null or rules.event_ok(d.get("needs", {})):
			return at
		var next = d.get("replace")
		if next == null or str(next) == "":
			return ""
		at = str(next)
	return ""


## No event may start now: a mission runs, the police want the player or a toy is out.
## ctx: {mission_running, stars, remote, ...}.
static func blocked(ctx: Dictionary) -> bool:
	return bool(ctx.get("mission_running", false)) or int(ctx.get("stars", 0)) > 0 or bool(ctx.get("remote", false))


## The event fits the moment and the place. ctx: {night (0..1), density (0..1), has_shop, cooldowns {id: s}}.
static func fits(id: String, ctx: Dictionary) -> bool:
	var d := def(id)
	if float(ctx.get("cooldowns", {}).get(id, 0.0)) > 0.0:
		return false
	var when: Dictionary = d.get("when", {})
	var night := float(ctx.get("night", 0.0))
	match str(when.get("time", "any")):
		"night":
			if night < NIGHT:
				return false
		"day":
			if night >= NIGHT:
				return false
	if float(ctx.get("density", 1.0)) < float(when.get("min_density", 0.0)):
		return false
	if str(d.get("at", "")) == "shop" and not bool(ctx.get("has_shop", true)):
		return false
	return true


## [[id, weight]] the profile may get now (each already resolved to what the profile allows). An event reached
## both as itself and as another's replacement is listed once, with the larger weight.
static func candidates(rules: ContentRules, ctx: Dictionary) -> Array:
	var out := []
	if blocked(ctx):
		return out
	var weights := {}
	for id in ids():
		var d := def(id)
		if d.get("replacement", false):
			continue
		var r := resolve(id, rules)
		if r == "" or not fits(r, ctx):
			continue
		weights[r] = maxf(float(weights.get(r, 0.0)), float(d.get("weight", 1.0)))
	for r in weights:
		out.append([r, weights[r]])
	return out


## A weighted random pick among the candidates, "" when there is none.
static func pick(rules: ContentRules, ctx: Dictionary, rng: RandomNumberGenerator) -> String:
	var list := candidates(rules, ctx)
	var total := 0.0
	for c in list:
		total += c[1]
	if total <= 0.0:
		return ""
	var roll := rng.randf() * total
	for c in list:
		roll -= c[1]
		if roll < 0.0:
			return c[0]
	return list[list.size() - 1][0]


## Seconds until the next event for the setting `street_events` (few, normal, many); -1 when off.
static func next_delay(amount: String, rng: RandomNumberGenerator) -> float:
	var range_s: Array = data().get("delay", {}).get(amount, [])
	if range_s.size() != 2:
		return -1.0
	return rng.randf_range(float(range_s[0]), float(range_s[1]))


## Money for helping (`reward`, per criminal for robberies), for an assist (`assist`) or the loot kept (`loot`).
static func money(id: String, key: String) -> int:
	return int(def(id).get(key, 0))


## The HUD line that announces it.
static func text(id: String) -> String:
	return str(def(id).get("text", ""))
