extends "res://tests/test_case.gd"

const TOWN := "res://cities/testtown"
const STREETS := "res://missions/streets"


func _ctx(city: CityPackage) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	return {"city": city, "graph": RoadGraph.from_dict(city.load_graph()), "from": city.spawn_position(), "homes": {"velvet": Vector3(1, 0, 2)}, "rng": rng}


func test_streets_pack_is_valid_and_fits_both_cities() -> void:
	var pack := MissionPack.load_from(STREETS)
	check(pack.is_valid(), "valid: %s" % ", ".join(pack.errors))
	eq(pack.crews.size(), 3, "three crews")
	eq(pack.missions.size(), 13 + 3 + 16, "the intro, 3 crews x 4 missions, nineteen side jobs")
	for path in ["res://cities/testtown", "res://cities/bruma"]:
		var city := CityPackage.load_from(path)
		eq(pack.compatible_with(city), [] as Array[String], "fits %s" % path)
		check(MissionPack.choose(city) != null, "a pack is chosen for %s" % path)


func test_compatibility_reasons() -> void:
	var town := CityPackage.load_from(TOWN)
	var pack := MissionPack.load_from(STREETS)
	pack.missions["needs_harbour"] = {"id": "needs_harbour", "objectives": [{"type": "goto", "place": {"type": ["harbour"]}}]}
	var reasons := pack.compatible_with(town)
	check(reasons.size() == 1 and reasons[0].contains("harbour"), "a missing place type is a reason (%s)" % str(reasons))
	pack.missions.erase("needs_harbour")
	pack.missions["own_spot"] = {"id": "own_spot", "objectives": [{"type": "goto", "place": {"anchor": "p77"}}]}
	check(not pack.compatible_with(town).is_empty(), "an anchor the map lacks is refused")
	pack.kind = "city:elsewhere"
	pack.missions.erase("own_spot")
	check(pack.compatible_with(town)[0].contains("elsewhere"), "a map-specific pack only plays on its map")


func test_places() -> void:
	var city := CityPackage.load_from(TOWN)
	var ctx := _ctx(city)
	var police: Vector3 = Places.resolve({"type": ["police"]}, ctx)
	var graph: RoadGraph = ctx["graph"]
	check(police.distance_to(Places.snap(graph, Vector3(150, 0, -60))) < 0.01, "a type resolves to its anchor, on the road")
	var fb: Vector3 = Places.resolve({"type": ["harbour"], "fallback": ["hospital"]}, ctx)
	check(fb.distance_to(Places.snap(graph, Vector3(-150, 0, -60))) < 0.01, "fallback types")
	check(Places.resolve({"type": ["harbour"]}, ctx) == null, "nothing when the city has none")
	eq(Places.resolve({"crew_home": "velvet"}, ctx), Vector3(1, 0, 2), "crew homes")
	var road: Vector3 = Places.resolve({"road": {"min": 100, "max": 200}}, ctx)
	var d := road.distance_to(city.spawn_position() * Vector3(1, 0, 1))
	check(d >= 99.0 and d <= 201.0, "a road point in range (%.0f m)" % d)
	eq(Places.needs({"type": ["market"], "fallback": ["shop"]}), ["market", "shop"], "needs a group of types")
	eq(Places.needs({"type": ["market"], "fallback": ["road"]}), [], "a road fallback always works")
	var homes := Places.crew_homes(MissionPack.load_from(STREETS).crews, city, graph)
	eq(homes.size(), 3, "every crew has a home")
	check(homes["velvet"] != homes["dockside"] and homes["dockside"] != homes["neon"], "different homes")


func test_dialogue() -> void:
	var p := Progress.new()
	var conv: Dictionary = MissionPack.load_from(STREETS).dialogue["payphone"]
	eq(Dialogue.choices(conv, "start", p).map(func(c): return c["text"]), ["Answer", "Let it ring"], "a new player gets the intro")
	check(Dialogue.has_offer(conv, p), "the phone rings")
	var r := Dialogue.pick(conv, "intro", 0, p)
	eq(r["start_mission"], "wrong_number", "accepting starts the intro mission")
	check(r["end"], "and ends the call")
	p.mark_done("wrong_number")
	check(not Dialogue.has_offer(conv, p), "nothing until some crew respects you")
	p.add_respect("neon", 40)
	check(Dialogue.has_offer(conv, p), "then the finale call")
	Dialogue.pick(conv, "finale", 2, p)
	eq(p.respect_of("neon"), 90, "siding with a crew")
	eq(p.respect_of("velvet"), -20, "angers the others")
	eq(p.money, Progress.START_MONEY + 5000, "and pays")
	check(p.is_done("finale"), "the finale is over")


func test_progress_save_and_availability() -> void:
	var p := Progress.new()
	p.city_id = "test_city"
	p.pack_id = "test_pack"
	p.delete()
	var m := {"id": "a", "requires": {"done": ["intro"], "respect": {"neon": 5}}}
	check(not p.available(m), "requirements not met")
	p.mark_done("intro")
	p.add_respect("neon", 5)
	check(p.available(m), "requirements met")
	p.mark_done("a")
	check(not p.available(m), "done missions are not offered again")
	check(p.available({"id": "a", "repeat": true}), "unless they repeat")
	p.add_money(250)
	check(p.save(), "saves")
	var q := Progress.load_or_new("test_city", "test_pack")
	eq(q.money, Progress.START_MONEY + 250, "money is kept")
	check(q.is_done("intro") and q.respect_of("neon") == 5, "missions and respect are kept")
	q.delete()


func test_objective_helpers() -> void:
	eq(Objectives.tail_state(5.0, 12.0, 70.0), "spotted", "too close")
	eq(Objectives.tail_state(40.0, 12.0, 70.0), "ok", "just right")
	eq(Objectives.tail_state(90.0, 12.0, 70.0), "lost", "too far")
	check(Objectives.deliver_ok(0.95, 0.9) and not Objectives.deliver_ok(0.85, 0.9), "fragile goods")
	var city := CityPackage.load_from(TOWN)
	var g := RoadGraph.from_dict(city.load_graph())
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var cps := Objectives.race_checkpoints(g, city.spawn_position(), 6, 120.0, rng)
	eq(cps.size(), 6, "six checkpoints")
	for i in range(1, cps.size()):
		var gap := cps[i - 1].distance_to(cps[i])
		check(gap > 30.0 and gap <= 120.5, "spaced along the roads (%.0f m)" % gap)
	var t := Objectives.auto_time(g, Vector3(0, 0, 0), Vector3(0, 0, -200))
	check(t > 30.0 and t < 90.0, "auto time for 200 m (%.0f s)" % t)


func test_map_pack_and_choice() -> void:
	var town := CityPackage.load_from(TOWN)
	var bruma := CityPackage.load_from("res://cities/bruma")
	var tour := MissionPack.load_from("res://cities/testtown/missions/tour")
	check(tour.is_valid(), "the Testtown tour pack is valid: %s" % ", ".join(tour.errors))
	eq(tour.compatible_with(town), [] as Array[String], "it fits Testtown")
	check(not tour.compatible_with(bruma).is_empty(), "and nowhere else")
	eq(MissionPack.choose(town).id, "streets", "a map pack that is not primary leaves the story as default")
	eq(MissionPack.choose(town, "tour").id, "tour", "but can be chosen")
	var cat := MissionPack.catalogue(town)
	eq(cat.map(func(p): return p["id"]), ["tour", "streets", "toys", "training"], "the map's own packs first")
	var bruma_cat := MissionPack.catalogue(bruma)
	eq(bruma_cat.map(func(p): return p["id"]), ["harbour_lights", "streets", "toys", "training"], "Port Bruma has its own story")
	eq(MissionPack.choose(bruma).id, "harbour_lights", "which is its default")
	var story := MissionPack.load_from("res://cities/bruma/missions/harbour_lights")
	check(story.is_valid(), "the story is valid: %s" % ", ".join(story.errors))
	eq(story.missions.size(), 8 + 2, "eight jobs and two side jobs")
	eq(story.compatible_with(bruma), [] as Array[String], "and fits its city")


func test_every_line_has_a_known_mood() -> void:
	var pack := MissionPack.load_from(STREETS)
	for d in pack.dialogue.values():
		for n in d["nodes"].values():
			for line in n.get("lines", []):
				check(str(line.get("mood", "neutral")) in ["neutral", "happy", "smug", "serious", "angry"], "%s: mood %s" % [d["id"], line.get("mood")])


func test_anchor_with_type_fallback() -> void:
	var city := CityPackage.load_from(TOWN)
	var ctx := _ctx(city)
	var graph: RoadGraph = ctx["graph"]
	var hospital: Vector3 = Places.snap(graph, city.anchor_by_id("clinic")["position"])
	var by_id: Vector3 = Places.resolve({"anchor": "clinic", "type": ["police"]}, ctx)
	check(by_id.distance_to(hospital) < 0.01, "the anchor wins where the city has it")
	var by_type: Vector3 = Places.resolve({"anchor": "paco_bar", "type": ["hospital"]}, ctx)
	check(by_type.distance_to(hospital) < 0.01, "else its type")
	check(Places.resolve({"anchor": "paco_bar"}, ctx) == null, "a bare anchor has no fallback")
	eq(Places.needs({"anchor": "x", "type": ["bar"]}), ["anchor:x", "bar"], "either will do")
	var near: Variant = Places.resolve({"anchor": "nowhere", "road": {"min": 100, "max": 200}}, ctx)
	check(near != null, "an anchor the city lacks falls back to a road point")
	eq(Places.needs({"anchor": "x", "road": {"min": 1, "max": 2}}), [], "which always works")
	eq(Places.needs({"anchor": "x", "type": ["bar"], "fallback": ["road"]}), [], "a road fallback always works")
	var homes := Places.crew_homes([{"id": "a", "home": ["hospital"]}, {"id": "b", "anchor": "clinic", "home": []}], city, graph)
	check(homes["b"].distance_to(hospital) < 0.01, "a crew's own anchor is its home")
	check(homes["a"].distance_to(hospital) > 1.0, "and no other crew takes it")


func test_people_stand_beside_the_road() -> void:
	var graph := RoadGraph.from_dict({"nodes": [[0, 0], [100, 0]], "edges": [
			{"a": 0, "b": 1, "kind": "street", "width": 8.0, "oneway": false, "points": [[0, 0], [100, 0]]}]})
	var on := Places.roadside(graph, Vector3(50, 0, 0))
	check(is_equal_approx(on.x, 50.0) and is_equal_approx(absf(on.z), 5.6), "across an east-west road, not along it (%s)" % str(on))
	check(Places.roadside(graph, Vector3(50, 0, 9)).z > 5.0, "on the side the point is")
	check(Places.roadside(graph, Vector3(50, 0, -9)).z < -5.0, "either side")


func test_small_talk_is_no_offer() -> void:
	var conv := {"nodes": {"start": {"choices": [{"text": "Hi", "next": "chat", "chat": true}]}, "chat": {}}}
	check(not Dialogue.has_offer(conv, Progress.new()), "a chat choice does not ring")


func test_new_objective_rules() -> void:
	eq(Objectives.wait_progress(2.0, true, 0.5), 2.5, "waiting builds")
	eq(Objectives.wait_progress(2.0, false, 0.5), 0.0, "leaving starts over")
	eq(Objectives.stunt_gain("metres", true, 10.0, 0.5), 5.0, "drifted metres")
	eq(Objectives.stunt_gain("seconds", true, 10.0, 0.5), 0.5, "drifted seconds")
	eq(Objectives.stunt_gain("metres", false, 10.0, 0.5), 0.0, "only drifting counts")
	check(Objectives.rampage_counts("any", "cars") and not Objectives.rampage_counts("people", "cars"), "rampage")
	check(Objectives.boxed_in(0.5, 6.0) and not Objectives.boxed_in(5.0, 6.0) and not Objectives.boxed_in(0.5, 20.0), "boxed in")
	check(Objectives.shaken(100.0, 90.0, true) and Objectives.shaken(10.0, 90.0, false) and not Objectives.shaken(10.0, 90.0, true), "shaken")
	var bonus := {"money": 1, "time": 30, "min_condition": 0.9, "no_wanted": true}
	check(Objectives.bonus_earned(bonus, 20.0, 1.0, false), "bonus")
	check(not Objectives.bonus_earned(bonus, 40.0, 1.0, false), "too slow")
	check(not Objectives.bonus_earned(bonus, 20.0, 0.5, false), "too battered")
	check(not Objectives.bonus_earned(bonus, 20.0, 1.0, true), "wanted")
	check(not Objectives.bonus_earned({}, 1.0, 1.0, false), "no bonus")


func test_wanted_hold() -> void:
	var w := Wanted.new()
	w.force(2)
	w.hold = true
	w.tick(1000.0, false)
	eq(w.stars, 2, "held")


func test_resolve_many() -> void:
	var ctx := _ctx(CityPackage.load_from(TOWN))
	var spots := Places.resolve_many({"road": {"min": 50, "max": 250}}, 4, ctx)
	eq(spots.size(), 4, "four spots")
	for i in spots.size():
		for j in range(i + 1, spots.size()):
			check(spots[i].distance_to(spots[j]) >= 25.0, "apart")
	eq(Places.resolve_many({"type": ["fuel"]}, 3, ctx).size(), 3, "one anchor, the rest on the road")
	eq(Places.resolve_many({"type": ["harbour"]}, 3, ctx).size(), 0, "no harbour here")


func test_new_type_validation() -> void:
	var pack := MissionPack.load_from(STREETS)
	var bad := {
		"collect": [{"type": "collect"}],
		"passenger": [{"type": "passenger", "place": {"road": {}}}],
		"stunt": [{"type": "stunt", "unit": "miles"}],
		"optional": [{"type": "goto", "optional": true}],
		"empty_group": [{"type": "all_of"}],
		"nested": [{"type": "any_of", "objectives": [{"type": "talk"}]}],
	}
	for id in bad:
		pack.missions = {id: {"id": id, "giver": "phone", "objectives": bad[id]}}
		check(not pack.validate().is_empty(), "%s is refused" % id)
	pack.missions = {"w": {"id": "w", "giver": "phone", "fail_if": ["wanted"], "objectives": [{"type": "survive"}]}}
	check(not pack.validate().is_empty(), "wanted with survive is refused")


func test_playable_side_jobs() -> void:
	var city := CityPackage.load_from(TOWN)
	var service := {"objectives": [{"type": "any_of", "objectives": [{"type": "service"}]}]}
	check(MissionPack.playable(service, city), "Testtown has a respray")
	check(not MissionPack.playable({"objectives": [{"type": "escort", "place": {"road": {}}, "to": {"type": ["harbour"]}}]}, city), "no harbour")


func test_job_generator() -> void:
	var template := {"id": "t", "title": "T", "objectives": [{"type": "collect", "count": [3, 6], "place": {"type": ["shop", "fuel"]}}],
			"reward": {"money": [300, 500]}}
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for n in 20:
		var job := JobGenerator.make(template, rng, n)
		var count: int = job["objectives"][0]["count"]
		var money: int = job["reward"]["money"]
		check(count >= 3 and count <= 6, "count %d" % count)
		check(money >= 300 and money <= 500 and money % 50 == 0, "money %d" % money)
		eq(job["objectives"][0]["place"]["type"], ["shop", "fuel"], "lists of names stay")
	eq(JobGenerator.make(template, rng, 4)["id"], "gen_t_4", "id")
	eq(template["reward"]["money"], [300, 500], "the template is untouched")


func test_flee_driver_turns_away() -> void:
	var graph := RoadGraph.from_dict(CityPackage.load_from(TOWN).load_graph())
	for lane in graph.edges.size() * 2:
		var options := graph.next_lanes(lane)
		if options.size() < 2:
			continue
		var p := graph.path(options[0], 0.0)
		var near: Vector2 = RoadGraph.sample(p, RoadGraph.length(p))[0]
		var chosen := FleeDriver.away_lane(graph, options, near)
		check(options.has(chosen) and chosen != options[0], "not the way that leads to the threat")
		return


func test_route_driver_plans_legal_ways() -> void:
	var city := CityPackage.load_from("res://cities/bruma")
	var graph := RoadGraph.from_dict(city.load_graph())
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var spawn := city.spawn_position()
	var planned := 0
	var legal := 0
	var tried := []
	for n in 20:
		var goal: Vector3 = Places.road_point(graph, spawn, 200.0, 350.0, rng)
		var lanes: Array = RouteDriver.plan(graph, Vector2(spawn.x, spawn.z), [Vector2(goal.x, goal.z)])["lanes"]
		if lanes.size() < 2:
			continue
		planned += 1
		for i in lanes.size() - 1:
			check(graph.next_walk_lanes(lanes[i]).has(lanes[i + 1]), "lane %d of plan %d follows" % [i, n])
		var wrong := lanes.filter(func(l): return graph.edge_of(l)["oneway"] and not graph.forward(l))
		legal += 1 if wrong.is_empty() else 0
		tried.append(wrong.size())
	check(planned >= 16, "ways across the city (%d of 20)" % planned)
	check(legal * 10 >= planned * 8, "almost all keep to one-way streets (%d of %d, wrong-way lanes %s)" % [legal, planned, tried])


func test_school_pack() -> void:
	var pack := MissionPack.load_from("res://missions/training")
	check(pack.is_valid(), "valid: %s" % ", ".join(pack.errors))
	eq(pack.missions.size(), 9, "nine lessons")
	for path in ["res://cities/testtown", "res://cities/bruma"]:
		eq(pack.compatible_with(CityPackage.load_from(path)), [] as Array[String], "fits %s" % path)
	eq(MissionPack.choose(CityPackage.load_from("res://cities/testtown")).id, "streets", "Streets stays the default")
	pack.missions["bad"] = {"id": "bad", "giver": "phone", "objectives": [{"type": "drill"}]}
	check(not pack.validate().is_empty(), "a drill needs a skill")


func test_drill_rules() -> void:
	eq(Objectives.reverse_gain(-4.0, 0.5), 2.0, "reversing counts")
	eq(Objectives.reverse_gain(0.5, 0.5), 0.0, "rolling forward does not")
	eq(Objectives.reverse_gain(-0.5, 0.5), 0.0, "nor creeping back")
	var st: Array = [false, 0.0]
	var r := Objectives.brake_stop_step(st, 10.0, 15.0, 0.1)
	check(not r[0] and not r[2], "too slow to arm")
	r = Objectives.brake_stop_step([false, 0.0], 16.0, 15.0, 0.1)
	check(r[0] and not r[2], "armed at speed")
	r = Objectives.brake_stop_step([true, 0.0], 0.2, 15.0, 0.1)
	check(r[2], "stopped: done")
	r = Objectives.brake_stop_step([true, 5.95], 8.0, 15.0, 0.1)
	check(not r[0], "coasting too long starts over")
	r = Objectives.turn_step([0.0, 0.0], 0.5, false, 0.1)
	eq(r[0], 0.0, "straight driving does not count")
	r = Objectives.turn_step([0.0, 0.0], 1.5, true, 0.1)
	r = Objectives.turn_step(r, 1.5, true, 0.1)
	check(r[2], "three radians of slide in a moment is a handbrake turn")
	r = Objectives.turn_step([1.0, 2.95], 0.1, true, 0.1)
	check(not r[2] and r[0] == 0.0, "too slow a turn starts over")


func test_packs_played_together() -> void:
	var streets := MissionPack.load_from(STREETS)
	var training := MissionPack.load_from("res://missions/training")
	check(streets.clashes_with(streets).size() > 0, "a pack clashes with itself")
	eq(streets.clashes_with(training), [] as Array[String], "Streets and Training do not clash")
	var both := MissionPack.merged([streets, training] as Array[MissionPack])
	eq(both.id, "all", "the shared id")
	eq(both.title, "Streets + Driving School", "the titles")
	eq(both.missions.size(), streets.missions.size() + training.missions.size(), "every mission")
	eq(both.crews.size(), streets.crews.size() + training.crews.size(), "every crew")
	eq(both.dialogue.size(), streets.dialogue.size() + training.dialogue.size(), "every conversation")
	eq(both.side_jobs().size(), streets.side_jobs().size(), "the side jobs of both")
	eq(both.payphone_dialogue_ids(), ["payphone"], "only Streets has a payphone call")
	eq(streets.payphone_dialogue_ids(), ["payphone"], "a single pack's call")
	eq(training.payphone_dialogue_ids(), [], "none for Training")
	check(MissionPack.merged([streets] as Array[MissionPack]) == streets, "one pack stays as it is")
	var city := CityPackage.load_from("res://cities/testtown")
	var many := MissionPack.choose_many(city, ["training", "streets", "streets", "nothing"])
	eq(many.map(func(p): return p.id), ["training", "streets"], "known, fitting, not repeated, in order")
	eq(MissionPack.choose_many(city, ["nothing"], "").map(func(p): return p.id), ["streets"], "else the default")
	var cat := MissionPack.catalogue(city, ["streets"])
	for p in cat:
		check(p["reasons"].is_empty() or p["id"] == "tour", "%s can be switched on" % p["id"])


func test_validator_catches_crew_typos_and_bad_places() -> void:
	var p := MissionPack.load_from("res://missions/streets", "en")
	check(p.is_valid(), "streets is sound")
	var m: Dictionary = p.missions.values()[0]
	m["reward"]["respect"] = {"velvte": 1}
	m["requires"] = {"respect": {"nobody": 1}}
	m["objectives"] = [{"type": "goto", "place": {"type": "police", "pick": "closest"}}]
	var errors := "\n".join(p.validate())
	for part in ["unknown crew velvte", "unknown crew nobody", "type is a list", "pick is one of"]:
		check(part in errors, "reports %s" % part)


func test_many_places_start_with_the_named_anchor() -> void:
	var city := CityPackage.load_from("res://cities/testtown")
	var ctx := _ctx(city)
	var hospital: Dictionary = city.anchors_of("hospital")[0]
	var spots := Places.resolve_many({"anchor": str(hospital["id"]), "type": ["police", "hospital"]}, 2, ctx)
	eq(spots.size(), 2, "two spots")
	check(spots[0].distance_to(Places.snap(ctx["graph"], hospital["position"])) < 0.01, "the named one first")
	check(spots[1].distance_to(spots[0]) >= 25.0, "and not twice")
