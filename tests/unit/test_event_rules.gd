extends "res://tests/test_case.gd"
## Random street events (EventRules, data/events.json): what each age profile gets instead of each event, the
## weighted pick and what blocks it, and the theft crime.

const QUIET := {"night": 0.0, "density": 1.0, "has_shop": true, "cooldowns": {}}


func _ctx(extra: Dictionary = {}) -> Dictionary:
	var c := QUIET.duplicate(true)
	c.merge(extra, true)
	return c


func test_data_is_sound() -> void:
	check(EventRules.ids().size() >= 11, "the events load")
	for id in EventRules.ids():
		var d := EventRules.def(id)
		check(StreetEvents.HANDLERS.has(str(d.get("handler", ""))), "%s has a known handler" % id)
		check(EventRules.text(id) != "", "%s has its HUD line" % id)
		var next = d.get("replace")
		if next != null:
			check(not EventRules.def(str(next)).is_empty(), "%s is replaced by a known event" % id)
		for t in d.get("needs", {}):
			check(ContentRules.options(str(t)).has(str(d["needs"][t])), "%s needs a known %s value" % [id, t])
	check(EventRules.next_delay("off", RandomNumberGenerator.new()) < 0.0, "off: no events")
	for a in ["few", "normal", "many"]:
		check(EventRules.next_delay(a, RandomNumberGenerator.new()) > 0.0, "%s: a delay" % a)


func test_full_keeps_every_event() -> void:
	var r := ContentRules.full()
	for id in EventRules.ids():
		eq(EventRules.resolve(id, r), id, "full: %s as it is" % id)
	eq(EventRules.resolve("mugging", null), "mugging", "no rules: the full game")


func test_kids_get_replacements() -> void:
	var junior := ContentRules.for_profile("junior")
	var little := ContentRules.for_profile("little")
	eq(EventRules.resolve("mugging", junior), "snatch", "junior: a hat snatch instead of a mugging")
	eq(EventRules.resolve("mugging", little), "snatch", "little: the same")
	eq(EventRules.resolve("police_chase", junior), "police_chase", "junior: the police play tag, the chase stays")
	eq(EventRules.resolve("police_chase", little), "race", "little: no police, a race instead")
	eq(EventRules.resolve("shop_robbery", junior), "shoplifter", "junior: a shoplifter")
	eq(EventRules.resolve("shop_robbery", little), "", "little: no robbery at all")
	eq(EventRules.resolve("crash", junior), "breakdown", "kids: a breakdown, not a crash")
	eq(EventRules.resolve("gang_fight", junior), "splash_fight", "junior: a water-balloon fight")
	eq(EventRules.resolve("gang_fight", little), "", "little: no fight")
	eq(EventRules.resolve("lost_pet", little), "lost_pet", "the lost pet is for everyone")
	eq(EventRules.resolve("race", little), "race", "and the race")
	eq(EventRules.resolve("nonsense", little), "", "an unknown event is none")
	var teen := ContentRules.for_profile("teen")
	eq(EventRules.resolve("police_chase", teen), "police_chase", "teen: the chase")
	eq(EventRules.resolve("gang_fight", teen), "gang_fight", "teen: the gang fight")


func test_kid_events_cannot_be_joined() -> void:
	for id in ["snatch", "shoplifter", "breakdown", "splash_fight", "lost_pet", "race"]:
		check(not EventRules.def(id).get("join", false), "%s has no crime side" % id)
	for id in ["mugging", "shop_robbery", "crash"]:
		check(EventRules.def(id).get("join", false), "%s can be joined" % id)


func test_event_ok() -> void:
	var junior := ContentRules.for_profile("junior")
	check(junior.event_ok({}), "nothing needed")
	check(junior.event_ok({"weapons": "toy"}), "toys are fine for junior")
	check(not junior.event_ok({"weapons": "real"}), "real weapons are not")
	check(not junior.event_ok({"weapons": "toy", "people_harm": "knock"}), "every need must hold")
	check(ContentRules.full().event_ok({"police": "full", "explosives": "on"}), "full has everything")


func test_pick_and_blocks() -> void:
	var r := ContentRules.full()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var seen := {}
	for i in 400:
		var id := EventRules.pick(r, _ctx(), rng)
		check(id != "", "something to pick")
		seen[id] = int(seen.get(id, 0)) + 1
	check(not seen.has("gang_fight"), "a night event does not come by day")
	for id in ["snatch", "shoplifter", "breakdown", "splash_fight"]:
		check(not seen.has(id), "full never gets the replacement %s" % id)
	check(seen.get("mugging", 0) > seen.get("lost_pet", 0), "weights count (mugging 3, pet 2)")
	check(EventRules.candidates(r, _ctx({"night": 1.0})).any(func(c): return c[0] == "gang_fight"), "gang fights at night")
	eq(EventRules.pick(r, _ctx({"mission_running": true}), rng), "", "not during a mission")
	eq(EventRules.pick(r, _ctx({"stars": 1}), rng), "", "not while wanted")
	eq(EventRules.pick(r, _ctx({"remote": true}), rng), "", "not with a toy out")
	var cool := EventRules.candidates(r, _ctx({"cooldowns": {"mugging": 30.0}}))
	check(not cool.any(func(c): return c[0] == "mugging"), "an event on cooldown waits")
	var empty := EventRules.candidates(r, _ctx({"has_shop": false}))
	check(not empty.any(func(c): return c[0] == "shop_robbery"), "no shop, no robbery")
	var quiet := EventRules.candidates(r, _ctx({"density": 0.0}))
	check(not quiet.any(func(c): return c[0] == "race"), "no races in empty areas")


func test_little_picks() -> void:
	var r := ContentRules.for_profile("little")
	var rng := RandomNumberGenerator.new()
	for i in 200:
		var id := EventRules.pick(r, _ctx({"night": 1.0}), rng)
		check(id in ["snatch", "race", "breakdown", "lost_pet"], "little gets only gentle events (%s)" % id)


func test_theft_heat() -> void:
	near(ContentRules.full().crime_heat("theft"), 1.0, 0.001, "full: theft counts")
	near(ContentRules.for_profile("little").crime_heat("theft"), 0.0, 0.001, "little: no police anyway")
	var custom := ContentRules.from_values(ContentRules.CUSTOM, {"crime_missions": "off"})
	near(custom.crime_heat("theft"), 0.0, 0.001, "no crime missions: no theft")
	check(Wanted.CRIMES.has("theft"), "a known crime")


const FIGHT := preload("res://core/events/handlers/fight_event.gd")


func test_fight_verdict() -> void:
	eq(FIGHT.verdict([0, 0], [true, true], true), {"how": "helped", "side": -1}, "everyone out: help, no crew")
	eq(FIGHT.verdict([0, 0], [false, false], false), {"how": "helped", "side": -1}, "no crews: everyone out")
	eq(FIGHT.verdict([0, 2], [true, false], true), {"how": "helped", "side": 1}, "took down only side 0: side 1 owes you")
	eq(FIGHT.verdict([3, 0], [false, true], true), {"how": "helped", "side": 0}, "and the other way round")
	eq(FIGHT.verdict([0, 2], [false, false], true), {"how": "missed", "side": -1}, "they settled it alone: missed")
	eq(FIGHT.verdict([0, 2], [true, true], true), {"how": "", "side": -1}, "hit both sides: it goes on")
	eq(FIGHT.verdict([0, 2], [true, false], false), {"how": "", "side": -1}, "no crews: clear them all")
	eq(FIGHT.verdict([1, 2], [true, false], true), {"how": "", "side": -1}, "both still standing")


func test_fight_crews() -> void:
	var rng := RandomNumberGenerator.new()
	eq(FIGHT.pick_crews([], rng), [{}, {}], "no crews: anonymous gangs")
	eq(FIGHT.pick_crews([{"id": "a"}], rng), [{}, {}], "one crew cannot fight itself")
	var three := [{"id": "a"}, {"id": "b"}, {"id": "c"}]
	for i in 50:
		var two := FIGHT.pick_crews(three, rng)
		check(two[0]["id"] != two[1]["id"], "two different crews")
	check(int(EventRules.def("gang_fight").get("respect", 0)) > 0, "the gang fight pays respect")


func test_rescue_vehicles() -> void:
	var crash := preload("res://core/events/handlers/crash_event.gd")
	eq(str(EventRules.def("crash").get("rescue")), "ambulance", "an ambulance comes to a crash")
	eq(str(EventRules.def("breakdown").get("rescue")), "tow", "a tow truck to a breakdown")
	var ids := VehicleDef.load_list("res://data/vehicles.json").map(func(v): return v.id)
	for kind in crash.RESCUE:
		check(ids.has(crash.RESCUE[kind][0]), "%s: its vehicle class exists" % kind)


func test_shooting_events_need_real_harm() -> void:
	for harm in ["dodge", "tumble"]:
		var rules := ContentRules.for_profile("full")
		rules.toggles["people_harm"] = harm
		for id in ["gang_fight", "shop_robbery"]:
			check(not rules.event_ok(EventRules.def(id)["needs"]), "%s not where people_harm is %s" % [id, harm])


func test_no_event_is_listed_twice() -> void:
	for profile in ["full", "teen", "junior", "little"]:
		var seen := {}
		for c in EventRules.candidates(ContentRules.for_profile(profile), _ctx({"night": 1.0})):
			check(not seen.has(c[0]), "%s: %s once" % [profile, c[0]])
			seen[c[0]] = true


func test_replacements_are_gentle() -> void:
	for id in EventRules.ids():
		var d := EventRules.def(id)
		if d.get("replacement", false):
			check(not d.get("join", false), "%s: a replacement cannot be joined" % id)
		var next = d.get("replace")
		if next != null:
			var target := EventRules.def(str(next))
			check(not target.get("join", false), "%s's replacement %s cannot be joined" % [id, next])
