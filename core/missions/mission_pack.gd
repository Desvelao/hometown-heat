class_name MissionPack
extends RefCounted
## A pack of missions: crews, missions and conversations as data.
##   missions/<id>/                generic: refers only to kinds of place, plays on any compatible map
##   cities/<city>/missions/<id>/  map-specific: may use that map's own places ({"anchor": id})
## Both may come with the game or from a content pack (Packs).
## Files: pack.json, missions/*.json, dialogue/*.json (format in docs/missions.md).

const SHARED_ID := "all" ## the id of several packs played together (and of their shared save)
const PICKS := ["nearest", "far", "random"]
const GIVERS := ["payphone", "boss", "phone"]
const OBJECTIVES := ["goto", "get_car", "deliver", "race", "wreck", "tail", "escape", "clear", "defend", "talk",
		"survive", "collect", "multi_drop", "wait", "hit", "rampage", "stunt", "service", "passenger", "escort", "chase",
		"rivals", "shake", "ambush", "rescue", "tow", "fire", "crack", "drill", "rc_race", "rc_deliver", "rc_bomb", "drone_recon", "any_of", "all_of"]
const GROUPS := ["any_of", "all_of"]
const NOT_IN_GROUPS := ["talk", "race", "rivals", "any_of", "all_of", "rc_race", "rc_deliver", "rc_bomb", "drone_recon"]
const FAIL_IF := ["car_destroyed", "busted", "wasted", "wanted", "seen_shooting", "left_car"]
## Fields an objective cannot do without, besides its type.
const REQUIRED := {"collect": ["place"], "multi_drop": ["place"], "wait": ["place"], "hit": ["place"],
		"passenger": ["place", "to"], "escort": ["place", "to"], "chase": ["place"], "ambush": ["place"], "rescue": ["place", "to"], "tow": ["place", "to"], "fire": ["place"], "crack": ["place"], "drill": ["skill"], "rc_deliver": ["place"], "rc_bomb": ["place"], "drone_recon": ["place"]}
const CHOICES := {"what": ["cars", "people", "any"], "unit": ["metres", "seconds"], "service": ["respray", "upgrade"], "kind": ["lock", "safe"],
		"skill": ["reverse", "top_speed", "brake_stop", "handbrake_turn", "horn", "radio"], "targets": ["car", "thugs"]}

## Set by the scene from the age profile (ContentRules.kid_wording): packs load their `lang/kid.<lang>.json` table,
## a younger wording of the same text, over the normal one.
static var kid_wording := false

var dir: String
var id := ""
var title := ""
var kind := "generic" ## "generic" or "city:<id>"
var primary := false ## a map's own pack that replaces the generic story by default
var data := {}
var crews: Array = []
var missions := {} ## id -> Dictionary
var dialogue := {} ## id -> Dictionary
var errors: Array[String] = []


## Whether a pack id may be part of a save file name. Pure.
static func is_safe_id(text: String) -> bool:
	return RegEx.create_from_string("^[a-z0-9_]+$").search(text) != null


static func load_from(p_dir: String, locale: String = "") -> MissionPack:
	var pack := MissionPack.new()
	pack.dir = p_dir.trim_suffix("/")
	var d = JSON.parse_string(FileAccess.get_file_as_string(pack.dir + "/pack.json"))
	if typeof(d) != TYPE_DICTIONARY:
		pack.errors.append("no readable pack.json in %s" % pack.dir)
		return pack
	var table := load_table(pack.dir, locale if locale != "" else TranslationServer.get_locale(), kid_wording)
	translate(d, table)
	pack.data = d
	pack.id = str(d.get("id", pack.dir.get_file()))
	if not is_safe_id(pack.id):
		pack.errors.append("pack id %s: only a-z, 0-9 and _" % pack.id)
		pack.id = pack.dir.get_file() # still listed, with the reason; never played
		pack.title = pack.id
		return pack
	pack.title = str(d.get("title", pack.id))
	pack.kind = str(d.get("kind", "generic"))
	pack.primary = bool(d.get("primary", false))
	pack.crews = d.get("crews", [])
	for m in d.get("side_jobs", []):
		pack.missions[str(m["id"])] = m
	for sub in ["missions", "dialogue"]:
		var folder: String = pack.dir + "/" + sub
		if not DirAccess.dir_exists_absolute(folder):
			continue
		for f in DirAccess.get_files_at(folder):
			if not f.ends_with(".json"):
				continue
			var item = JSON.parse_string(FileAccess.get_file_as_string(folder + "/" + f))
			if typeof(item) != TYPE_DICTIONARY or not item.has("id"):
				pack.errors.append("%s/%s is not a valid %s file" % [sub, f, sub])
				continue
			translate(item, table)
			(pack.missions if sub == "missions" else pack.dialogue)[str(item["id"])] = item
	pack.errors.append_array(pack.validate())
	return pack


## Fields whose text the player reads: these are looked up in the pack's language table.
const TEXT_FIELDS := ["text", "title", "description", "name"]


## The pack's text table for `locale` ("es_ES" uses lang/es.json): {English: translation}. {} for English
## or a language the pack has no table for. With `kid`, the optional lang/kid.<lang>.json (English text -> a
## younger wording, in that language; "en" too) is laid over it.
static func load_table(p_dir: String, locale: String, kid: bool = false) -> Dictionary:
	var lang := locale.get_slice("_", 0).to_lower()
	var base := p_dir.trim_suffix("/") + "/lang/"
	var out := {}
	if lang != "en" and FileAccess.file_exists("%s%s.json" % [base, lang]):
		var t = JSON.parse_string(FileAccess.get_file_as_string("%s%s.json" % [base, lang]))
		if typeof(t) == TYPE_DICTIONARY:
			out = t
	if kid and FileAccess.file_exists("%skid.%s.json" % [base, lang]):
		var k = JSON.parse_string(FileAccess.get_file_as_string("%skid.%s.json" % [base, lang]))
		if typeof(k) == TYPE_DICTIONARY:
			out.merge(k, true)
	return out


## Replaces, in place, every text field of `item` (and below) that `table` translates. Names without an
## entry (crews, bosses) stay as they are. Pure.
static func translate(item: Variant, table: Dictionary) -> void:
	if table.is_empty():
		return
	if typeof(item) == TYPE_DICTIONARY:
		for k in item:
			var v = item[k]
			if typeof(v) == TYPE_STRING and TEXT_FIELDS.has(k) and table.has(v):
				item[k] = str(table[v])
			elif typeof(v) in [TYPE_DICTIONARY, TYPE_ARRAY]:
				translate(v, table)
	elif typeof(item) == TYPE_ARRAY:
		for v in item:
			translate(v, table)


## Ids this pack defines that `other` defines too (missions, conversations, crews): the packs cannot be on together.
func clashes_with(other: MissionPack) -> Array[String]:
	var out: Array[String] = []
	for m in missions:
		if other.missions.has(m):
			out.append(str(m))
	for d in dialogue:
		if other.dialogue.has(d):
			out.append(str(d))
	for c in crews:
		if not other.crew(str(c["id"])).is_empty():
			out.append(str(c["id"]))
	return out


## The conversations a payphone may ring with: one per active pack that has one.
func payphone_dialogue_ids() -> Array:
	if data.has("payphone_dialogues"):
		return data["payphone_dialogues"]
	var id := str(data.get("payphone_dialogue", "payphone"))
	return [id] if dialogue.has(id) else []


## Several packs played together as one (they share a save, so the id is "all"). One pack is returned as it is.
## Packs must not clash (`clashes_with`).
static func merged(packs: Array[MissionPack]) -> MissionPack:
	if packs.size() == 1:
		return packs[0]
	var out := MissionPack.new()
	out.id = SHARED_ID
	out.dir = packs[0].dir if not packs.is_empty() else ""
	var titles: Array[String] = []
	var jobs := []
	var templates := []
	var payphones := []
	for p in packs:
		titles.append(p.title)
		out.crews.append_array(p.crews)
		out.missions.merge(p.missions)
		out.dialogue.merge(p.dialogue)
		jobs.append_array(p.data.get("side_jobs", []))
		templates.append_array(p.data.get("job_templates", []))
		payphones.append_array(p.payphone_dialogue_ids())
	out.title = " + ".join(titles)
	out.data = {"id": out.id, "title": out.title, "kind": "generic", "side_jobs": jobs, "job_templates": templates,
			"payphone_dialogues": payphones}
	return out


## Drops what `rules` does not allow, so every screen that lists or starts missions (conversations, the phone, side
## jobs and generated jobs) simply never sees it: missions with a mature objective, the choices that would start
## them, and the whole pack when its own `rating` is above the profile.
func restrict(rules: ContentRules) -> void:
	var gone := {}
	for mid in missions.keys():
		if not rules.pack_ok(data) or not rules.mission_ok(missions[mid]):
			gone[mid] = true
			missions.erase(mid)
	if data.has("side_jobs"):
		data["side_jobs"] = data["side_jobs"].filter(func(m): return not gone.has(str(m["id"])))
	if data.has("job_templates"):
		data["job_templates"] = data["job_templates"].filter(func(t): return rules.pack_ok(data) and rules.mission_ok(t))
	if gone.is_empty():
		return
	# What came after a removed mission does not wait for it.
	for m in missions.values():
		_forget_done(m.get("requires", {}), gone)
	for conv in dialogue.values():
		_prune(conv.get("nodes", {}), gone)
		for node in conv.get("nodes", {}).values():
			for c in node.get("choices", []):
				_forget_done(c.get("if", {}), gone)


static func _forget_done(cond: Dictionary, gone: Dictionary) -> void:
	if cond.has("done"):
		cond["done"] = cond["done"].filter(func(id): return not gone.has(str(id)))


## Whether picking `choice` still does or shows something: an effect besides leaving, or a next node not in `dead`.
static func leads_somewhere(choice: Dictionary, dead: Dictionary) -> bool:
	if choice.has("next"):
		return not dead.has(str(choice["next"]))
	return choice.get("do", []).any(func(e): return e.keys() != ["end"])


## Takes the offers of removed missions out of one conversation, then every choice that only led to them.
static func _prune(nodes: Dictionary, gone: Dictionary) -> void:
	var dead := {} # nodes that lost an offer and have nothing left to lead to
	var changed := true
	while changed:
		changed = false
		for node_id in nodes:
			var node: Dictionary = nodes[node_id]
			if not node.has("choices"):
				continue
			var kept := []
			for c in node["choices"]:
				var offers_gone: bool = c.get("do", []).any(func(e): return e.has("start_mission") and gone.has(str(e["start_mission"])))
				if not offers_gone and not (c.has("next") and dead.has(str(c["next"]))):
					kept.append(c)
			if kept.size() == node["choices"].size():
				continue
			changed = true
			if not kept.any(func(c): return leads_somewhere(c, dead)):
				dead[node_id] = true
			if kept.is_empty():
				kept.append({"text": "OK", "do": [{"end": true}]}) # the offer is gone: the talk just ends
			node["choices"] = kept


func is_valid() -> bool:
	return errors.is_empty()


func crew(crew_id: String) -> Dictionary:
	for c in crews:
		if str(c["id"]) == crew_id:
			return c
	return {}


func side_jobs() -> Array:
	return data.get("side_jobs", [])


func validate() -> Array[String]:
	var e: Array[String] = []
	var crew_ids := crews.map(func(c): return str(c.get("id", "")))
	for m in missions.values():
		var mid := str(m["id"])
		if not str(m.get("giver", "")) in GIVERS:
			e.append("%s: giver must be one of %s" % [mid, GIVERS])
		if str(m.get("crew", "")) != "" and not crew_ids.has(str(m["crew"])):
			e.append("%s: unknown crew %s" % [mid, m["crew"]])
		e.append_array(_check_mission_rules(mid, m, crew_ids))
		e.append_array(_check_crews("%s: requires" % mid, m.get("requires", {}).get("respect", {}), crew_ids))
		for need in m.get("requires", {}).get("done", []):
			if not missions.has(need):
				e.append("%s: requires unknown mission %s" % [mid, need])
	for d in dialogue.values():
		var nodes: Dictionary = d.get("nodes", {})
		if not nodes.has("start"):
			e.append("dialogue %s: no start node" % d["id"])
		for n in nodes.values():
			for c in n.get("choices", []):
				var where := "dialogue %s" % d["id"]
				e.append_array(_check_crews(where, c.get("if", {}).get("respect_at_least", {}), crew_ids))
				for effect in c.get("do", []):
					e.append_array(_check_crews(where, effect.get("respect", {}), crew_ids))
				if c.has("next") and not nodes.has(str(c["next"])):
					e.append("dialogue %s: choice goes to missing node %s" % [d["id"], c["next"]])
				for effect in c.get("do", []):
					if effect.has("start_mission") and not missions.has(str(effect["start_mission"])):
						e.append("dialogue %s: starts unknown mission %s" % [d["id"], effect["start_mission"]])
	for c in crews:
		if not dialogue.has("%s_boss" % c["id"]):
			e.append("crew %s: no %s_boss dialogue" % [c["id"], c["id"]])
	var ids := {}
	for t in data.get("job_templates", []):
		var tid := str(t.get("id", ""))
		if tid == "" or ids.has(tid):
			e.append("job_templates: every template needs its own id")
		ids[tid] = true
		e.append_array(_check_mission_rules("template %s" % tid, t, crew_ids))
	return e


## Objectives and fail conditions of one mission or job template.
func _check_mission_rules(mid: String, m: Dictionary, crew_ids: Array) -> Array[String]:
	var e: Array[String] = []
	if m.has("rating") and not ContentRules.LEVELS.has(str(m["rating"])):
		e.append("%s: rating is one of %s" % [mid, ContentRules.LEVELS.keys()])
	for part in ["reward", "bonus"]:
		e.append_array(_check_crews("%s: %s" % [mid, part], m.get(part, {}).get("respect", {}), crew_ids))
	var objs: Array = m.get("objectives", [])
	if objs.is_empty():
		e.append("%s: no objectives" % mid)
	for o in objs:
		e.append_array(_check_objective(mid, o, crew_ids))
	for f in m.get("fail_if", []):
		if not str(f) in FAIL_IF:
			e.append("%s: unknown fail_if %s" % [mid, f])
		elif f == "wanted" and all_objectives(m).any(func(o): return str(o.get("type", "")) in ["escape", "survive"]):
			e.append("%s: fail_if wanted cannot go with escape or survive" % mid)
	return e


func _check_objective(mid: String, o: Dictionary, crew_ids: Array) -> Array[String]:
	var e: Array[String] = []
	var type := str(o.get("type", ""))
	if not type in OBJECTIVES:
		e.append("%s: unknown objective type %s" % [mid, o.get("type")])
		return e
	if type == "talk" and not dialogue.has(str(o.get("dialogue", ""))):
		e.append("%s: talk needs a dialogue of this pack, not '%s'" % [mid, o.get("dialogue", "")])
	for field in REQUIRED.get(type, []):
		if not o.has(field):
			e.append("%s: %s needs %s" % [mid, type, field])
	for field in CHOICES:
		if o.has(field) and not str(o[field]) in CHOICES[field]:
			e.append("%s: %s is one of %s" % [mid, field, CHOICES[field]])
	for key in ["place", "to"]:
		if not o.has(key):
			continue
		if typeof(o[key]) != TYPE_DICTIONARY:
			e.append("%s: %s must be an object" % [mid, key])
		else:
			e.append_array(_check_place("%s: %s" % [mid, key], o[key], crew_ids))
	if o.get("optional", false) and (not o.has("time") or type in ["defend", "survive"]):
		e.append("%s: an optional objective needs a time it can run out of" % mid)
	if type in GROUPS:
		var children: Array = o.get("objectives", [])
		if children.is_empty():
			e.append("%s: %s needs objectives" % [mid, type])
		for c in children:
			if str(c.get("type", "")) in NOT_IN_GROUPS:
				e.append("%s: %s cannot be inside %s" % [mid, c.get("type"), type])
			else:
				e.append_array(_check_objective(mid, c, crew_ids))
	return e


## A respect table ({crew: n}) naming only crews of the pack: a typo would make a counter nothing raises.
static func _check_crews(where: String, respect: Variant, crew_ids: Array) -> Array[String]:
	var e: Array[String] = []
	if typeof(respect) != TYPE_DICTIONARY:
		e.append("%s: respect maps crews to numbers" % where)
		return e
	for crew in respect:
		if not crew_ids.has(str(crew)):
			e.append("%s: respect of unknown crew %s" % [where, crew])
	return e


## A place spec (core/missions/places.gd) whose parts are of the right kind.
static func _check_place(where: String, spec: Dictionary, crew_ids: Array) -> Array[String]:
	var e: Array[String] = []
	if spec.has("crew_home") and not crew_ids.has(str(spec["crew_home"])):
		e.append("%s: crew_home of unknown crew %s" % [where, spec["crew_home"]])
	for key in ["type", "fallback"]:
		if spec.has(key) and typeof(spec[key]) != TYPE_ARRAY:
			e.append("%s: %s is a list of place types" % [where, key])
	if not str(spec.get("pick", "nearest")) in PICKS:
		e.append("%s: pick is one of %s" % [where, PICKS])
	return e


## Every objective of a mission, the ones inside groups included.
static func all_objectives(m: Dictionary) -> Array:
	var out := []
	for o in m.get("objectives", []):
		out.append(o)
		out.append_array(all_objectives(o))
	return out


## Whether this city has what a side job or template needs (a respray shop, the places it names): the phone
## only offers the ones it can host.
static func playable(m: Dictionary, city: CityPackage) -> bool:
	for o in all_objectives(m):
		if str(o.get("type", "")) == "service" and city.anchors_of("respray").is_empty() and city.anchors_of("garage").is_empty():
			return false
		for key in ["place", "to"]:
			if o.has(key) and not _has_place(o[key], city):
				return false
	return true


static func _has_place(spec: Dictionary, city: CityPackage) -> bool:
	var group := Places.needs(spec)
	if group.is_empty():
		return true
	for t in group:
		if str(t).begins_with("anchor:"):
			if not city.anchor_by_id(str(t).substr(7)).is_empty():
				return true
		elif not city.anchors_of(str(t)).is_empty():
			return true
	return false


## [] when the pack can be played on `city`, else the reasons (for the pack choice screen).
func compatible_with(city: CityPackage) -> Array[String]:
	var reasons: Array[String] = []
	if kind.begins_with("city:") and kind.substr(5) != city.city_id():
		reasons.append("made for %s" % kind.substr(5))
	if city.load_graph().get("edges", []).is_empty():
		reasons.append("the map has no road network")
	for m in missions.values():
		for o in all_objectives(m):
			for key in ["place", "to"]:
				if o.has(key) and not _has_place(o[key], city):
					reasons.append("%s needs a %s" % [m["id"], " or ".join(Places.needs(o[key]))])
	return reasons


## Every pack available for a city: its own (<city>/missions/*) then the generic ones (Packs).
static func available_for(city: CityPackage) -> Array[String]:
	var out: Array[String] = []
	var own := city.dir + "/missions"
	if DirAccess.dir_exists_absolute(own):
		for d in DirAccess.get_directories_at(own):
			out.append(own + "/" + d)
	out.append_array(Packs.mission_dirs())
	return out


## The pack to play: `wanted_id` if given and compatible, else the city's own pack marked "primary", else a
## generic one that names the city in "default_for", else the first compatible generic one without
## "default_for", else any compatible one. null if none fits.
static func choose(city: CityPackage, wanted_id: String = "") -> MissionPack:
	var own_primary: MissionPack = null
	var for_city: MissionPack = null
	var generic: MissionPack = null
	var any: MissionPack = null
	for path in available_for(city):
		var pack := MissionPack.load_from(path)
		if not pack.is_valid() or not pack.compatible_with(city).is_empty():
			continue
		if wanted_id != "" and pack.id == wanted_id:
			return pack
		if pack.primary and pack.kind.begins_with("city:") and own_primary == null:
			own_primary = pack
		var cities: Array = pack.data.get("default_for", [])
		if cities.has(city.city_id()) and for_city == null:
			for_city = pack
		if pack.kind == "generic" and cities.is_empty() and generic == null:
			generic = pack
		if any == null:
			any = pack
	if own_primary != null:
		return own_primary
	if for_city != null:
		return for_city
	return generic if generic != null else any


## The packs to play when the player switched several on: the `ids` that load, fit the city and do not clash with
## one already taken (the first wins). Falls back to `choose(city, wanted)` when none is left.
static func choose_many(city: CityPackage, ids: Array, wanted: String = "") -> Array[MissionPack]:
	var out: Array[MissionPack] = []
	var known := {}
	for path in available_for(city):
		var pack := MissionPack.load_from(path)
		if pack.is_valid() and pack.compatible_with(city).is_empty():
			known[pack.id] = pack
	for id in ids:
		var pack: MissionPack = known.get(str(id))
		if pack != null and not out.any(func(o): return not o.clashes_with(pack).is_empty()):
			out.append(pack)
	if out.is_empty():
		var one := choose(city, wanted)
		if one != null:
			out.append(one)
	return out


## Every pack for a city with whether it fits: [{id, title, kind, path, reasons: Array[String]}]. A pack that
## clashes with one of the `active_ids` says so in `reasons`.
static func catalogue(city: CityPackage, active_ids: Array = [], rules: ContentRules = null) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var packs: Array[MissionPack] = []
	for path in available_for(city):
		packs.append(MissionPack.load_from(path))
	for pack in packs:
		var reasons: Array[String] = pack.errors.duplicate() if not pack.is_valid() else pack.compatible_with(city)
		if reasons.is_empty() and not active_ids.has(pack.id):
			for other in packs:
				if active_ids.has(other.id) and other.is_valid() and not other.clashes_with(pack).is_empty():
					reasons.append("clashes with %s" % other.title)
					break
		if reasons.is_empty() and rules != null and pack.is_valid() \
				and (not rules.pack_ok(pack.data) or (not pack.missions.is_empty() and not pack.missions.values().any(func(m): return rules.mission_ok(m)))):
			reasons.append("not for the player's age")
		out.append({"id": pack.id, "title": pack.title, "kind": pack.kind, "path": pack.dir, "reasons": reasons})
	return out
