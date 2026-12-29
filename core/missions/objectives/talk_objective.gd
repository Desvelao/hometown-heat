extends ObjectiveHandler
## "talk": the person standing at the place (the crew's boss for a crew_home), or a phone call without one.

var _npc: Pedestrian
var crew := "" ## the boss's crew, "" for someone else


func start() -> void:
	if not o.has("place"):
		if md.phone != null:
			md.phone.close()
		Sfx.ui(md, "phone")
		md.open_objective_talk(o)
		return
	crew = str(o["place"].get("crew_home", ""))
	if not md.bosses.has(crew):
		crew = ""
		var speaker: Dictionary = md.pack.dialogue[str(o["dialogue"])].get("speaker", {})
		var color := Color(str(speaker.get("portrait", {}).get("color", "#2b2f3a")))
		_npc = spawn_person("Contact", Places.roadside(md.graph, target if raw == Vector3.INF else raw) + Vector3.UP * 0.2,
				color, str(speaker.get("name", "")))
	target = who().global_position
	mark(target, MissionDirector.MEET_RANGE - 1.0)


## The person to meet, null for a phone call.
func who() -> Pedestrian:
	return md.bosses.get(crew) if crew != "" else _npc


func hud_target() -> Variant:
	var p := who()
	return target if p == null else p.global_position


func leave() -> void:
	super()
	if _npc != null and is_instance_valid(_npc):
		_npc.queue_free()
	_npc = null
	crew = ""
