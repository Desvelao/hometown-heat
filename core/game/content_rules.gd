class_name ContentRules
extends RefCounted
## What the game may show and let the player do, by the player's age (data/content.json): fine toggles, and
## presets (little, junior, teen, full) that fill them all in. Every violent or mature feature asks this object
## and nothing else, so a kids build only has to force a profile (`forced_profile`). The `full` profile is the
## game as it always was. Pure (no nodes): the scene builds one from the settings and hands it to what needs it.

const PATH := "res://data/content.json"
const LEVELS := {"ok": 0, "mild": 1, "all": 2}
const CUSTOM := "custom"
const KEY_PROFILE := "content_profile"
const KEY_PREFIX := "content_"

static var _data := {}

var profile := "full"
var toggles := {} ## toggle -> its value


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	return _data


## Toggle ids in menu order.
static func toggle_ids() -> Array:
	return data().get("order", [])


## Menu text (translation keys) of a toggle, of one of its values and of a profile.
static func toggle_label(toggle: String) -> String:
	return str(data().get("labels", {}).get(toggle, toggle.to_upper()))


static func value_label(v: String) -> String:
	return v.to_upper().replace("_", " ")


static func profile_label(id: String) -> String:
	return str(data().get("profile_labels", {}).get(id, id.to_upper()))


## The values a toggle takes, least mature first.
static func options(toggle: String) -> Array:
	return data().get("toggles", {}).get(toggle, [])


## Preset ids from the youngest to the oldest.
static func profile_ids() -> Array:
	return data().get("age_order", [])


static func preset(id: String) -> Dictionary:
	return data().get("presets", {}).get(id, data().get("presets", {}).get("full", {}))


static func settings_key(toggle: String) -> String:
	return KEY_PREFIX + toggle


## The settings defaults of the profile and of every toggle (GameSettings.DEFAULTS has the same keys).
static func default_settings() -> Dictionary:
	var out := {KEY_PROFILE: "full"}
	for t in toggle_ids():
		out[settings_key(t)] = str(preset("full")[t])
	return out


## The game as it always was.
static func full() -> ContentRules:
	return for_profile("full")


static func for_profile(id: String) -> ContentRules:
	var r := ContentRules.new()
	r.profile = id if data().get("presets", {}).has(id) else "full"
	r.toggles = preset(r.profile).duplicate()
	return r


## From toggle values (`custom`: toggle -> value); unknown toggles or values fall back to the full game's.
static func from_values(p_profile: String, custom: Dictionary) -> ContentRules:
	if p_profile != CUSTOM:
		return for_profile(p_profile)
	var r := for_profile("full")
	r.profile = CUSTOM
	for t in toggle_ids():
		if custom.has(t) and options(t).has(str(custom[t])):
			r.toggles[t] = str(custom[t])
	return r


## From the settings: the chosen profile, or the toggles of `custom`. A kids build forces its profile.
static func from_settings(s: GameSettings) -> ContentRules:
	var forced := forced_profile()
	if forced != "":
		return for_profile(forced)
	var custom := {}
	for t in toggle_ids():
		custom[t] = s.get_value(settings_key(t))
	return from_values(str(s.get_value(KEY_PROFILE)), custom)


## The profile a build locks in (an export with the feature tag `kids`), "" in the normal game. With it, the
## age switch is hidden (`locked`).
static func forced_profile() -> String:
	return "junior" if OS.has_feature("kids") else ""


static func locked() -> bool:
	return forced_profile() != ""


## The toggle values the settings currently give (the profile's, or the custom ones).
static func values_of(s: GameSettings) -> Dictionary:
	return from_settings(s).toggles.duplicate()


## Picks a profile in the settings: its preset fills in every toggle (so CUSTOM starts from it).
static func apply_profile(s: GameSettings, id: String) -> void:
	var p := values_of(s) if id == CUSTOM else preset(id)
	for t in toggle_ids():
		s.set_value(settings_key(t), str(p[t]))
	s.set_value(KEY_PROFILE, id)


## Changes one toggle in the settings: the profile becomes CUSTOM, keeping the other toggles as they were.
static func apply_toggle(s: GameSettings, toggle: String, v: String) -> void:
	var now := values_of(s)
	for t in toggle_ids():
		s.set_value(settings_key(t), str(now[t]))
	s.set_value(settings_key(toggle), v)
	s.set_value(KEY_PROFILE, CUSTOM)


func value(toggle: String) -> String:
	return str(toggles.get(toggle, preset("full").get(toggle, "")))


## True when moving from toggle values `a` to `b` makes anything more mature (the parental gate asks then).
static func more_mature(a: Dictionary, b: Dictionary) -> bool:
	for t in toggle_ids():
		var opts := options(t)
		if opts.find(str(b.get(t, ""))) > opts.find(str(a.get(t, ""))):
			return true
	return false


# --- weapons, fights, people ---------------------------------------------------------------------------

## A weapon may be carried and fired: real ones need `weapons=real`, toys `toy` or more, fists `melee`.
func weapon_ok(id: String) -> bool:
	match WeaponDef.get_def(id).rating:
		"melee":
			return value("melee") != "off"
		"toy":
			return value("weapons") != "none"
		_:
			return value("weapons") == "real"


## Hits do not hurt: people tumble and get up, cars are left alone.
func soft_hits() -> bool:
	return value("people_harm") != "knock"


## Punches and other melee hits only push: melee "push", or nothing hurts anyway.
func soft_melee() -> bool:
	return soft_hits() or value("melee") == "push"


func shoots() -> bool:
	return value("police") == "full"


func police_on() -> bool:
	return value("police") != "off"


func explosives_ok() -> bool:
	return value("explosives") == "on"


## A toy part (data/toys.json) this profile allows: armed ones need explosives, and those with a weapon
## `rating` ("toy": the gun) weapons of at least that kind as well.
func toy_part_ok(part: Dictionary) -> bool:
	if not bool(part.get("weapon", false)):
		return true
	return explosives_ok() and (str(part.get("rating", "")) != "toy" or value("weapons") != "none")


## The toy gun hurts nobody: hits are soft in general, or only toy weapons are allowed.
func soft_toy_hits() -> bool:
	return soft_hits() or value("weapons") != "real"


func kid_wording() -> bool:
	return value("wording") == "kid"


func soft_wrecks() -> bool:
	return value("car_wrecks") == "breakdown"


## A pick-up kind as this profile shows it: weapons become toys or cash, the bribe (nothing to bribe) cash.
func pickup_kind(kind: String) -> String:
	if kind == "bribe":
		return kind if police_on() else "cash"
	if WeaponDef.ids().has(kind):
		if weapon_ok(kind):
			return kind
		return "blaster" if value("weapons") == "toy" else "cash"
	return kind


## An event's (or anything's) `needs`, toggle -> the least mature value it needs: every toggle is at least that.
func event_ok(needs: Dictionary) -> bool:
	for t in needs:
		var opts := options(str(t))
		if opts.find(value(str(t))) < opts.find(str(needs[t])):
			return false
	return true


# --- the police ----------------------------------------------------------------------------------------

## Multiplier of the heat a crime adds: 0 means the police never hear of it.
func crime_heat(kind: String) -> float:
	if not police_on():
		return 0.0
	if kind == "hit_pedestrian" and value("people_harm") != "knock":
		return 0.0
	if kind in ["fire_weapon", "hurt_police"] and value("weapons") != "real":
		return 0.0
	if kind == "steal_car_in_view" and value("car_taking") == "borrow":
		return 0.0
	if kind == "theft" and value("crime_missions") == "off":
		return 0.0
	return 1.0


## The fine for being busted or wasted (`base`): nothing when the police only play tag.
func fine(base: int) -> int:
	return base if value("police") in ["chase", "full"] else 0


## `text` in this profile's wording (WASTED! -> OOPS!). The result is a translation key.
func say(text: String) -> String:
	if kid_wording():
		return str(data().get("kid_text", {}).get(text, text))
	return text


# --- missions ------------------------------------------------------------------------------------------

## The maturity of an objective: "ok", "mild" or "all".
static func objective_level(o: Dictionary) -> String:
	var type := str(o.get("type", ""))
	var ratings: Dictionary = data().get("objective_rating", {})
	if type in ratings.get("all", []):
		return "all"
	if type == "deliver" and o.get("explosive", false):
		return "all"
	if type in ratings.get("mild", []):
		return "mild"
	return "ok"


## How mature the missions may be: 0 none ("off"), 1 "mild", 2 "all".
func mission_level() -> int:
	return LEVELS.get(value("crime_missions"), 0)


func objective_ok(o: Dictionary) -> bool:
	var type := str(o.get("type", ""))
	if LEVELS[objective_level(o)] > mission_level():
		return false
	if type in data().get("needs_police", []) and not police_on():
		return false
	if type == "rc_bomb" and not explosives_ok():
		return false
	for child in o.get("objectives", []):
		if not objective_ok(child):
			return false
	return true


## A mission or side job is offered only if every objective is allowed (and its own optional `rating`).
func mission_ok(m: Dictionary) -> bool:
	if LEVELS.get(str(m.get("rating", "ok")), 0) > mission_level():
		return false
	for o in m.get("objectives", []):
		if not objective_ok(o):
			return false
	return true


## A pack with its own `rating` ("mild", "all") is hidden from players younger than that.
func pack_ok(pack_data: Dictionary) -> bool:
	return LEVELS.get(str(pack_data.get("rating", "ok")), 0) <= mission_level()
