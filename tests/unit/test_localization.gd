extends "res://tests/test_case.gd"
## Localization: every text the player reads has a Spanish line, in
## i18n/ui.csv for the game and in missions/<pack>/lang/es.json for mission packs.

const CSV := "res://i18n/ui.csv"
const STREETS := "res://missions/streets"
const STORY := "res://cities/bruma/missions/harbour_lights"
const SCHOOL := "res://missions/training"
## Upper-case literals in the code that are not text for the player (ids, bus names, button names, dev tools).
const NOT_TEXT := ["SFX", "UI", "LB", "RB", "START", "D-UP", "D-DOWN", "D-LEFT", "D-RIGHT", "II", "# CITIES",
		"# GODOT ENGINE LICENCE", "# THIRD-PARTY COMPONENTS", "# BANGERS FONT LICENCE", "PACK: ", "STATE  ·  $%d", "%d FPS", "ENGLISH", "ESPAÑOL"]
const SKIP_FILES := ["dialogue_preview.gd", "dev_app.gd"]
## Shapes Bangers lacks; Godot draws them with the system's fallback font (desktop and Android have them).
const FALLBACK_SYMBOLS := "▶◆◉"


func _table() -> Dictionary:
	var out := {}
	var f := FileAccess.open(CSV, FileAccess.READ)
	var head := f.get_csv_line()
	var es := Array(head).find("es")
	while not f.eof_reached():
		var row := f.get_csv_line()
		if row.size() > es and row[0] != "":
			out[row[0]] = row[es]
	return out


func _scripts(dir: String) -> Array[String]:
	var out: Array[String] = []
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd") and not SKIP_FILES.has(f):
			out.append(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		out.append_array(_scripts(dir.path_join(d)))
	return out


static func _markers(s: String) -> Array:
	var out := []
	var re := RegEx.create_from_string("%[sd]|\\{[a-z_]+\\}")
	for m in re.search_all(s):
		out.append(m.get_string())
	out.sort()
	return out


func test_every_row_is_translated() -> void:
	var t := _table()
	check(t.size() > 100, "the table loaded (%d rows)" % t.size())
	for k in t:
		check(str(t[k]).strip_edges() != "", "Spanish for %s" % k)
		eq(_markers(t[k]), _markers(k), "same %%s / {action} in the Spanish of %s" % k)


func test_no_row_is_there_twice() -> void:
	var seen := {}
	var f := FileAccess.open(CSV, FileAccess.READ)
	while not f.eof_reached():
		var key := f.get_csv_line()[0]
		check(key == "" or not seen.has(key), "%s is there once" % key)
		seen[key] = true


func test_code_text_is_in_the_table() -> void:
	var t := _table()
	var literal := RegEx.create_from_string("\"((?:[^\"\\\\]|\\\\.)*)\"") # every string, left to right
	var shown := RegEx.create_from_string("^[^a-z]*[A-Z]{2,}") # starts in capitals: text for the player
	var missing: Array[String] = []
	for path in _scripts("res://core") + _scripts("res://scenes"):
		var lines := FileAccess.get_file_as_string(path).split("\n")
		for i in lines.size():
			var line := lines[i].strip_edges()
			if line.begins_with("#") or line.contains("push_error") or line.contains("printerr"):
				continue
			for m in literal.search_all(line):
				var s := m.get_string(1)
				var in_tr := m.get_start() >= 3 and line.substr(m.get_start() - 3, 3) == "tr("
				if not in_tr and shown.search(s) == null:
					continue
				if NOT_TEXT.has(s) or t.has(s):
					continue
				if RegEx.create_from_string("^[A-Z][A-Z_]+$").search(s) != null and s.contains("_"):
					continue # an id or a constant name
				missing.append("%s:%d %s" % [path.get_file(), i + 1, s])
	eq(missing, [] as Array[String], "every player text in the code has a Spanish line")


func test_data_names_are_in_the_table() -> void:
	var t := _table()
	for v in JSON.parse_string(FileAccess.get_file_as_string("res://data/vehicles.json")):
		check(t.has(str(v.get("name", "")).to_upper()), "vehicle %s" % v.get("name"))
	for job in VehicleJobs.all():
		check(t.has(str(job["title"]).to_upper()), "job title %s" % job["title"])
		check(t.has(str(job["reward"]["perk_text"])), "job perk %s" % job["reward"]["perk_text"])
	for id in WeaponDef.ids():
		check(t.has(WeaponDef.get_def(id).display_name.to_upper()), "weapon %s" % id)
	for c in CharacterDef.all():
		check(t.has(c.display_name), "character %s" % c.display_name)
	for u in Car.UPGRADES.values():
		check(t.has(u["name"]), "upgrade %s" % u["name"])
	for row in InputSetup.REBINDABLE:
		check(t.has(row[1]), "control label %s" % row[1])
	for id in Tutorial.TOGGLE_TEXT:
		check(t.has(Tutorial.TOGGLE_TEXT[id]), "toggle hint %s" % id)
	for id in Tutorial.TEXT:
		var v = Tutorial.TEXT[id]
		for s in (v.values() if typeof(v) == TYPE_DICTIONARY else [v]):
			check(t.has(s), "hint %s" % s)
	for id in EventRules.ids():
		var ev := EventRules.def(id)
		check(t.has(EventRules.text(id)), "street event %s" % id)
		if ev.has("item"):
			check(t.has(str(ev["item"])), "street event item %s" % ev["item"])
	for sec in JSON.parse_string(FileAccess.get_file_as_string("res://data/credits.json"))["sections"]:
		check(t.has(sec["title"]), "credits heading %s" % sec["title"])


func test_translation_is_loaded() -> void:
	var before := TranslationServer.get_locale()
	TranslationServer.set_locale("es")
	eq(TranslationServer.translate("PLAY"), "JUGAR", "the Spanish table is in the game")
	eq(Tutorial.text("run", "keys"), "MANTÉN SPACE PARA CORRER", "hints in Spanish, with the key")
	TranslationServer.set_locale("en")
	eq(TranslationServer.translate("PLAY"), "PLAY", "English is the base")
	TranslationServer.set_locale(before)


func test_language_setting() -> void:
	eq(GameSettings.locale_for("auto", "es_ES"), "es", "a Spanish phone gets Spanish")
	eq(GameSettings.locale_for("auto", "ca_ES"), "en", "a language the game lacks gets English")
	eq(GameSettings.locale_for("en", "es_ES"), "en", "the setting wins over the device")
	eq(GameSettings.locale_for("es", "en_US"), "es", "Spanish by choice")
	eq(GameSettings.locale_for("xx", "en_US"), "en", "a stray value falls back to English")


## Every text a pack shows (titles, objectives, lines, choices) has an entry in its Spanish table; names
## without one (crews, bosses) stay as they are.
func test_streets_pack_in_spanish() -> void:
	_check_pack_table(STREETS)
	var es := MissionPack.load_from(STREETS, "es")
	eq(es.title, "Calles", "the pack title in Spanish")
	eq(str(es.missions["neon_1"]["title"]), "Carrera de medianoche", "mission titles")
	eq(str(es.dialogue["payphone"]["speaker"]["name"]), "Una voz", "speakers")
	eq(str(es.dialogue["neon_boss"]["speaker"]["name"]), "Vex", "names stay")
	check(es.is_valid(), "still valid: %s" % [es.errors])
	var en := MissionPack.load_from(STREETS, "en")
	eq(en.title, "Streets", "English is untouched")


func _check_pack_table(dir: String, min_size: int = 50) -> void:
	var table := MissionPack.load_table(dir, "es_ES")
	check(table.size() > min_size, "the Spanish table of %s loads" % dir)
	var missing: Array[String] = []
	var files: Array[String] = [dir + "/pack.json"]
	for sub in ["missions", "dialogue"]:
		for f in DirAccess.get_files_at(dir + "/" + sub):
			if f.ends_with(".json"):
				files.append("%s/%s/%s" % [dir, sub, f])
	for f in files:
		_collect(JSON.parse_string(FileAccess.get_file_as_string(f)), table, missing, f.get_file())
	eq(missing, [] as Array[String], "every text of %s has Spanish" % dir)
	for k in table:
		eq(_markers(table[k]), _markers(k), "same markers in %s" % k)


func test_bruma_story_in_spanish() -> void:
	_check_pack_table(STORY)


func _collect(item: Variant, table: Dictionary, missing: Array[String], where: String) -> void:
	if typeof(item) == TYPE_DICTIONARY:
		for k in item:
			var v = item[k]
			if typeof(v) == TYPE_STRING and k in ["text", "title", "description"] and not table.has(v):
				missing.append("%s: %s" % [where, v])
			elif typeof(v) in [TYPE_DICTIONARY, TYPE_ARRAY]:
				_collect(v, table, missing, where)
	elif typeof(item) == TYPE_ARRAY:
		for v in item:
			_collect(v, table, missing, where)


## Bangers draws every character the game's text uses, in every language (no missing-glyph boxes).
func test_font_covers_the_text() -> void:
	var font: Font = Hud.FONT
	var t := _table()
	var missing := {}
	for k in t:
		for v in [k, t[k]]:
			var s := str(v)
			for i in s.length():
				var ch := s.unicode_at(i)
				if ch > 32 and not font.has_char(ch) and not FALLBACK_SYMBOLS.contains(s.substr(i, 1)):
					missing[s.substr(i, 1)] = s
	eq(missing, {}, "every character is in the font")


func test_school_pack_in_spanish() -> void:
	_check_pack_table(SCHOOL, 30)
	var es := MissionPack.load_from(SCHOOL, "es")
	eq(es.title, "Autoescuela", "the pack title in Spanish")
	check(es.is_valid(), "still valid: %s" % [es.errors])


func test_lesson_text_names_the_controls() -> void:
	eq(Tutorial.fill("No tokens", "keys"), "No tokens", "plain text stays")
	eq(Tutorial.fill("Hold {brake}", "keys"), "Hold S", "the key")
	eq(Tutorial.fill("Hold {brake}", "touch"), "Hold BRAKE", "the touch button")
	eq(Tutorial.fill("Tap {drift}", "touch"), "Tap DRIFT", "the car's drift button")
	eq(Tutorial.fill("Tap {drift}", "keys"), "Tap SPACE", "the handbrake key")
	eq(Tutorial.fill("Hold {brake}", "keys", {"brake": {"key": KEY_X}}), "Hold X", "rebinds count")


func test_every_language_has_a_name_and_a_column() -> void:
	var header := FileAccess.get_file_as_string("res://i18n/ui.csv").get_slice("\n", 0).strip_edges().split(",")
	for id in GameSettings.LANGUAGES:
		check(SettingsMenu.LANGUAGE_NAMES.has(id), "%s has its name" % id)
		check(header.has(id), "%s has a column in i18n/ui.csv" % id)
