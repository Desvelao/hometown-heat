extends "res://tests/test_case.gd"
## Age profiles (ContentRules, data/content.json), the parental gate, and what the profiles do to weapons, the wanted
## level, pick-ups, shops and mission packs. The full profile is the game as it always was.

const TABLE := {
	"little": ["none", "off", "dodge", "borrow", "off", "breakdown", "off", "off", "kid"],
	"junior": ["toy", "push", "tumble", "parked_only", "tag", "breakdown", "mild", "off", "kid"],
	"teen": ["real", "full", "knock", "full", "chase", "full", "all", "on", "full"],
	"full": ["real", "full", "knock", "full", "full", "full", "all", "on", "full"],
}


func _types(pack: MissionPack) -> Array:
	var out := []
	for m in pack.missions.values():
		for o in MissionPack.all_objectives(m):
			out.append(str(o.get("type", "")))
	return out


func test_presets_match_the_plan() -> void:
	var ids := ContentRules.toggle_ids()
	eq(ids.size(), 9, "nine toggles")
	for profile in TABLE:
		var r := ContentRules.for_profile(profile)
		for i in ids.size():
			eq(r.value(ids[i]), TABLE[profile][i], "%s: %s" % [profile, ids[i]])
	eq(ContentRules.profile_ids(), ["little", "junior", "teen", "full"], "youngest first")
	for t in ids:
		for profile in TABLE:
			check(ContentRules.options(t).has(ContentRules.for_profile(profile).value(t)), "%s is a known %s" % [profile, t])


func test_full_changes_nothing() -> void:
	var r := ContentRules.full()
	for id in WeaponDef.ids():
		check(r.weapon_ok(id), "%s is allowed" % id)
	for kind in Wanted.CRIMES:
		near(r.crime_heat(kind), 1.0, 0.0001, "%s counts fully" % kind)
	eq(r.say("WASTED!"), "WASTED!", "the usual words")
	eq(r.fine(500), 500, "the usual fine")
	for kind in Pickups.KINDS:
		eq(r.pickup_kind(kind), kind, "%s lies there as before" % kind)
	check(r.shoots() and r.police_on() and r.explosives_ok() and not r.soft_hits() and not r.soft_wrecks(), "no softening")


func test_defaults_are_the_full_game() -> void:
	var s := GameSettings.game()
	eq(s.get_value("content_profile"), "full", "the full game by default")
	var d := ContentRules.default_settings()
	for k in d:
		check(GameSettings.DEFAULTS.has(k) and GameSettings.DEFAULTS[k] == d[k], "%s default matches content.json" % k)
	eq(ContentRules.from_settings(s).profile, "full", "settings give the full profile")


func test_settings_round_trip() -> void:
	var s := GameSettings.game()
	ContentRules.apply_profile(s, "little")
	eq(ContentRules.from_settings(s).value("weapons"), "none", "little: no weapons")
	ContentRules.apply_toggle(s, "weapons", "toy")
	var r := ContentRules.from_settings(s)
	eq(r.profile, "custom", "one toggle makes it custom")
	eq(r.value("weapons"), "toy", "the new value")
	eq(r.value("police"), "off", "the rest stays as the age had it")
	var junk := ContentRules.from_values("custom", {"weapons": "nonsense", "police": "tag"})
	eq(junk.value("weapons"), "real", "an unknown value falls back to full")
	eq(junk.value("police"), "tag", "a known one is kept")
	eq(ContentRules.for_profile("nope").profile, "full", "an unknown profile is full")


func test_weapons_by_profile() -> void:
	check(not ContentRules.for_profile("little").weapon_ok("fist"), "little: no fighting")
	check(not ContentRules.for_profile("little").weapon_ok("blaster"), "little: no toys either")
	check(ContentRules.for_profile("junior").weapon_ok("blaster"), "junior: toy blaster")
	check(ContentRules.for_profile("junior").weapon_ok("fist"), "junior: pushing")
	check(not ContentRules.for_profile("junior").weapon_ok("pistol"), "junior: no pistol")
	check(not ContentRules.for_profile("junior").weapon_ok("smg"), "junior: no SMG")
	check(ContentRules.for_profile("teen").weapon_ok("smg"), "teen: real weapons")
	eq(WeaponDef.get_def("blaster").effect, "splash", "the blaster only splashes")
	eq(WeaponDef.get_def("pistol").rating, "real", "a pistol is a real weapon")
	eq(WeaponDef.get_def("fist").rating, "melee", "fists are melee")


func test_arsenal_will_not_give_real_weapons() -> void:
	var a := Arsenal.new()
	a.rules = ContentRules.for_profile("junior")
	a.give("pistol")
	check(not a.ammo.has("pistol"), "no pistol for a junior")
	a.give("blaster")
	eq(a.current, "blaster", "the toy is drawn")
	check(a.try_fire(), "and fires")
	a.ammo["pistol"] = 10 # an old save
	a.tick(1.0)
	eq(a.next_weapon(), "fist", "an old pistol is skipped when cycling")
	a.rules = ContentRules.for_profile("little")
	a.current = "blaster"
	check(not a.try_fire(), "little: nothing fires")
	a.rules = null
	check(a.allowed("pistol"), "no rules: anything goes")


func test_wanted_ignores_crimes_the_profile_removes() -> void:
	var w := Wanted.new()
	w.rules = ContentRules.for_profile("little")
	for kind in Wanted.CRIMES:
		w.report(kind)
	near(w.heat, 0.0, 0.0001, "little: the police never hear of anything")
	eq(w.stars, 0, "no stars")
	var j := Wanted.new()
	j.rules = ContentRules.for_profile("junior")
	j.report("fire_weapon")
	j.report("hit_pedestrian")
	eq(j.stars, 0, "junior: toys and tumbles are no crime")
	j.report("steal_car_in_view")
	eq(j.stars, 1, "junior: taking a parked car in view still is")
	var f := Wanted.new()
	f.report("hit_police_car")
	eq(f.stars, 2, "no rules: as before")
	f.rules = ContentRules.full()
	f.report("hit_police_car")
	eq(f.stars, 3, "full rules: as before")


func test_words_and_fines() -> void:
	var j := ContentRules.for_profile("junior")
	eq(j.say("WASTED!"), "OOPS!", "kid wording")
	eq(j.say("BUSTED!"), "CAUGHT!", "kid wording")
	eq(j.say("MISSION PASSED!"), "MISSION PASSED!", "other words stay")
	eq(j.fine(300), 0, "tag has no fine")
	eq(ContentRules.for_profile("teen").fine(300), 300, "a teen still pays")
	check(not ContentRules.for_profile("teen").shoots(), "teen: police do not shoot")


func test_pickups_by_profile() -> void:
	var little := ContentRules.for_profile("little")
	eq(little.pickup_kind("pistol"), "cash", "little: cash instead of a gun")
	eq(little.pickup_kind("bribe"), "cash", "little: nobody to bribe")
	eq(little.pickup_kind("health"), "health", "health stays")
	eq(ContentRules.for_profile("junior").pickup_kind("smg"), "blaster", "junior: a toy instead")
	eq(ContentRules.for_profile("teen").pickup_kind("bribe"), "bribe", "teen: bribes work")
	for kind in Pickups.KINDS:
		check(Pickups.LOOK.has(little.pickup_kind(kind)) and Pickups.LOOK.has(ContentRules.for_profile("junior").pickup_kind(kind)),
				"%s has a look in every profile" % kind)


func test_shops() -> void:
	eq(Businesses.shop_stock(null), ["pistol", "smg", "armour", "health"], "guns as before")
	eq(Businesses.shop_stock(ContentRules.for_profile("junior")), ["blaster", "foam", "armour", "health"], "toys")
	eq(Businesses.shop_stock(ContentRules.for_profile("little")), ["armour", "health"], "no weapons at all")
	for id in Businesses.shop_stock(ContentRules.for_profile("junior")):
		check(Businesses.item_price(id) > 0, "%s has a price" % id)


func test_objective_levels() -> void:
	var little := ContentRules.for_profile("little")
	var junior := ContentRules.for_profile("junior")
	var teen := ContentRules.for_profile("teen")
	check(little.objective_ok({"type": "deliver"}), "deliveries suit everyone")
	check(not little.objective_ok({"type": "deliver", "explosive": true}), "explosive cargo does not")
	check(not little.objective_ok({"type": "wreck"}) and junior.objective_ok({"type": "wreck"}), "wrecking: mild")
	for t in ["hit", "rampage", "clear", "ambush", "rc_bomb"]:
		check(not junior.objective_ok({"type": t}) and teen.objective_ok({"type": t}), "%s: teens and up" % t)
	check(not little.objective_ok({"type": "all_of", "objectives": [{"type": "goto"}, {"type": "hit"}]}), "a group is as mature as its worst child")
	var no_cops := ContentRules.from_values("custom", {"police": "off", "crime_missions": "all"})
	check(not no_cops.objective_ok({"type": "escape"}), "no stars to escape without police")
	check(not junior.mission_ok({"objectives": [{"type": "goto"}], "rating": "all"}), "a mission can carry its own rating")
	check(not junior.pack_ok({"rating": "all"}) and teen.pack_ok({"rating": "all"}), "and so can a pack")


func test_packs_are_filtered() -> void:
	for dir in ["res://missions/streets", "res://missions/toys", "res://missions/training",
			"res://cities/bruma/missions/harbour_lights"]:
		_check_filtered(dir)
	var streets := MissionPack.load_from("res://missions/streets", "en")
	streets.restrict(ContentRules.for_profile("little"))
	check(streets.missions.size() < MissionPack.load_from("res://missions/streets", "en").missions.size(), "streets loses missions for little ones")


func _check_filtered(dir: String) -> void:
	var id: String = dir.get_file()
	var full := MissionPack.load_from(dir, "en")
	check(full.is_valid(), "%s loads (%s)" % [id, str(full.errors)])
	var before := full.missions.size()
	full.restrict(ContentRules.full())
	eq(full.missions.size(), before, "%s: the full profile keeps every mission" % id)
	for profile in ["little", "junior"]:
		var p := MissionPack.load_from(dir, "en")
		p.restrict(ContentRules.for_profile(profile))
		var types := _types(p)
		for bad in ["hit", "rampage", "clear", "ambush", "rc_bomb"]:
			check(not types.has(bad), "%s / %s: no %s left" % [id, profile, bad])
		if profile == "little":
			for bad in ["wreck", "escape", "survive"]:
				check(not types.has(bad), "%s / little: no %s left" % [id, bad])
		for conv in p.dialogue.values():
			for node in conv["nodes"].values():
				for c in node.get("choices", []):
					for e in c.get("do", []):
						check(not e.has("start_mission") or p.missions.has(str(e["start_mission"])),
								"%s / %s: no offer of a removed mission" % [id, profile])
		for key in p.dialogue:
			var nodes: Dictionary = p.dialogue[key]["nodes"]
			for c in nodes.get("start", {}).get("choices", []):
				# Plain talk with no effects anywhere is fine; an offer that lost what it offered is not.
				if c.has("next") and not c.get("chat", false) and _offers_something(full.dialogue[key]["nodes"], str(c["next"]), {}):
					check(_offers_something(nodes, str(c["next"]), {}), "%s / %s: %s \"%s\" leads to something" % [id, profile, key, c["text"]])
		for m in p.missions.values():
			for need in m.get("requires", {}).get("done", []):
				check(p.missions.has(str(need)) or full.missions.has(str(need)) == false, "%s / %s: %s does not wait for a removed mission" % [id, profile, m["id"]])


## Whether some choice under `node_id` does more than leave.
func _offers_something(nodes: Dictionary, node_id: String, seen: Dictionary) -> bool:
	if seen.has(node_id):
		return false
	seen[node_id] = true
	for c in nodes[node_id].get("choices", []):
		if c.has("next"):
			if _offers_something(nodes, str(c["next"]), seen):
				return true
		elif c.get("do", []).any(func(e): return e.keys() != ["end"]):
			return true
	return not nodes[node_id].has("choices")


func test_catalogue_flags_packs_without_missions_for_the_age() -> void:
	var city := CityPackage.load_from("res://cities/testtown")
	var plain := MissionPack.catalogue(city)
	var kids := MissionPack.catalogue(city, [], ContentRules.for_profile("little"))
	eq(plain.size(), kids.size(), "same packs")
	for i in plain.size():
		check(kids[i]["reasons"].size() >= plain[i]["reasons"].size(), "%s: never fewer reasons" % plain[i]["id"])


func test_parent_gate() -> void:
	var less := ContentRules.for_profile("little").toggles
	var more := ContentRules.for_profile("full").toggles
	check(ParentGate.needed(less, more), "more mature asks")
	check(not ParentGate.needed(more, less), "gentler never asks")
	check(not ParentGate.needed(more, more), "no change, no question")
	var mixed := less.duplicate()
	mixed["police"] = "full"
	check(ParentGate.needed(less, mixed), "one toggle up is enough")
	check(ParentGate.restricts(less) and ParentGate.restricts(mixed), "younger ages restrict")
	check(not ParentGate.restricts(more), "full restricts nothing")
	check(not ParentGate.new().opens("") and not ParentGate.new().opens("1234"), "no PIN: nothing opens it")
	var coded := ParentGate.new("4821")
	check(coded.opens("4821") and not coded.opens("1234") and not coded.opens(""), "only the PIN opens it")
	check(ParentGate.valid_code("0042") and not ParentGate.valid_code("42") and not ParentGate.valid_code("12a4") and not ParentGate.valid_code("-123"), "codes are four digits")


func test_settings_menu_asks_the_gate_for_more_mature_content() -> void:
	var s := GameSettings.game()
	s.persist = false
	var menu := SettingsMenu.new(s)
	check(not menu.choose_profile("little"), "the first restriction asks for a new PIN")
	eq(menu.page, "gate", "the PIN page")
	eq(menu.gate["mode"], "set", "choosing a PIN")
	eq(ContentRules.from_settings(s).profile, "full", "nothing changed yet")
	for d in "12":
		menu.gate_press(d)
	check(not menu.gate_ok(), "a short PIN is refused")
	eq(ContentRules.from_settings(s).profile, "full", "still full")
	for d in "1234":
		menu.gate_press(d)
	check(not menu.gate_ok(), "once is not enough")
	for d in "1235":
		menu.gate_press(d)
	check(not menu.gate_ok() and s.get_value("parent_code") == "", "two that differ keep nothing")
	for twice in 2:
		for d in "1234":
			menu.gate_press(d)
		menu.gate_ok()
	check(menu.gate.is_empty(), "a PIN is kept")
	eq(s.get_value("parent_code"), "1234", "the PIN is saved")
	eq(ContentRules.from_settings(s).profile, "little", "and the age applies")
	check(not menu.choose_profile("full"), "going up asks for the PIN")
	eq(menu.gate["mode"], "check", "checking the PIN")
	for d in "9999":
		menu.gate_press(d)
	check(not menu.gate_ok(), "a wrong PIN")
	eq(ContentRules.from_settings(s).profile, "little", "still little")
	for d in "1234":
		menu.gate_press(d)
	check(menu.gate_ok(), "the right PIN")
	eq(ContentRules.from_settings(s).profile, "full", "now full")
	check(menu.choose_profile("junior"), "going gentler with a PIN set never asks")
	menu.set_parent_code()
	for d in "1234":
		menu.gate_press(d)
	check(menu.gate_ok(), "the old PIN first")
	eq(menu.gate["mode"], "set", "then a new one")
	for twice in 2:
		for d in "5678":
			menu.gate_press(d)
		menu.gate_ok()
	check(menu.gate.is_empty(), "the new PIN is kept")
	eq(s.get_value("parent_code"), "5678", "the new PIN is saved")
	check(not menu.cycle_toggle("weapons"), "weapons toy -> real needs the PIN")
	for d in "1234":
		menu.gate_press(d)
	check(not menu.gate_ok(), "the old PIN no longer works")
	for d in "5678":
		menu.gate_press(d)
	check(menu.gate_ok(), "the new PIN opens it")
	eq(ContentRules.from_settings(s).value("weapons"), "real", "weapons are real")
	eq(ContentRules.from_settings(s).profile, "custom", "and the age is custom")
	menu.free()


## With no PIN, a step up only chooses one: it must be asked for again, with that PIN.
func test_a_new_pin_does_not_step_up_by_itself() -> void:
	var s := GameSettings.game()
	s.persist = false
	ContentRules.apply_profile(s, "little")
	var menu := SettingsMenu.new(s)
	check(not menu.choose_profile("full"), "going up is held")
	eq(menu.gate["mode"], "set", "a PIN is chosen first")
	menu.back()
	eq(ContentRules.from_settings(s).profile, "little", "backing out changes nothing")
	menu.choose_profile("full")
	for twice in 2:
		for d in "2468":
			menu.gate_press(d)
		menu.gate_ok()
	eq(s.get_value("parent_code"), "2468", "the PIN is kept")
	eq(ContentRules.from_settings(s).profile, "little", "but the age waits")
	check(not menu.choose_profile("full"), "asked again")
	eq(menu.gate["mode"], "check", "with the PIN")
	menu.free()


func test_wrong_pins_make_the_keypad_wait() -> void:
	eq([ParentGate.wait_after(2), ParentGate.wait_after(3), ParentGate.wait_after(4)], [0.0, 30.0, 60.0], "the waits")
	eq(ParentGate.wait_after(40), ParentGate.WAIT_MAX, "with a ceiling")
	var s := GameSettings.game()
	s.persist = false
	ContentRules.apply_profile(s, "little")
	s.set_value("parent_code", "1234")
	var menu := SettingsMenu.new(s)
	var now := [1000.0]
	menu.clock = func() -> float: return now[0]
	menu.choose_profile("full")
	for i in 3:
		for d in "0000":
			menu.gate_press(d)
		check(not menu.gate_ok(), "wrong")
	for d in "1234":
		menu.gate_press(d)
	check(not menu.gate_ok(), "even the right one waits")
	now[0] += 31.0
	for d in "1234":
		menu.gate_press(d)
	check(menu.gate_ok(), "and works after the wait")
	eq(s.get_value("parent_fails"), 0, "the count starts again")
	menu.free()


func test_kid_wording_table_for_packs() -> void:
	var dir := "user://kid_table_test"
	DirAccess.make_dir_recursive_absolute(dir + "/lang")
	for f in [["es.json", {"Hit the thug": "Golpea al matón", "Go": "Ve"}], ["kid.es.json", {"Hit the thug": "Alcanza al bromista"}],
			["kid.en.json", {"Hit the thug": "Tag the joker"}]]:
		var file := FileAccess.open("%s/lang/%s" % [dir, f[0]], FileAccess.WRITE)
		file.store_string(JSON.stringify(f[1]))
		file.close()
	eq(MissionPack.load_table(dir, "es_ES", false)["Hit the thug"], "Golpea al matón", "the normal table")
	var kid := MissionPack.load_table(dir, "es_ES", true)
	eq(kid["Hit the thug"], "Alcanza al bromista", "the kid wording wins")
	eq(kid["Go"], "Ve", "the rest stays translated")
	eq(MissionPack.load_table(dir, "en", true), {"Hit the thug": "Tag the joker"}, "English has a kid table too")
	check(MissionPack.load_table(dir, "en", false).is_empty(), "and none without the profile")
	check(MissionPack.load_table("res://missions/streets", "en", true).is_empty(), "a pack with no kid table changes nothing")
	for f in ["es.json", "kid.es.json", "kid.en.json"]:
		DirAccess.remove_absolute("%s/lang/%s" % [dir, f])
	DirAccess.remove_absolute(dir + "/lang")
	DirAccess.remove_absolute(dir)


func test_toy_gun_follows_weapons_and_harm() -> void:
	var gun := ToyLoadout.item("gun")
	var rules := ContentRules.for_profile("full")
	check(rules.toy_part_ok(gun) and not rules.soft_toy_hits(), "full: the gun, as it was")
	rules.toggles["weapons"] = "none"
	check(not rules.toy_part_ok(gun), "no weapons: no toy gun")
	check(rules.toy_part_ok(ToyLoadout.item("battery")), "other parts stay")
	rules.toggles["weapons"] = "toy"
	check(rules.toy_part_ok(gun) and rules.soft_toy_hits(), "toy weapons: a gun that hurts nobody")
	rules.toggles["weapons"] = "real"
	rules.toggles["people_harm"] = "tumble"
	check(rules.soft_toy_hits(), "soft people_harm: soft hits")


func test_melee_push_only_pushes() -> void:
	var rules := ContentRules.for_profile("full")
	check(not rules.soft_melee(), "full punches hurt")
	rules.toggles["melee"] = "push"
	check(rules.soft_melee() and not rules.soft_hits(), "push: punches only, guns as they were")
