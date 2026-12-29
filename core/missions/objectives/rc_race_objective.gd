extends "res://core/missions/objectives/remote_objective.gd"
## "rc_race": drive the RC car through `checkpoints` gates laid on the streets around the player (inside the radio
## range), in order.

var gates: Array[Vector3] = []
var total := 0


func start() -> void:
	super()
	if failure != "":
		return
	gates = Objectives.rc_course(md.graph, me().global_position, int(o.get("checkpoints", 4)),
			float(o.get("radius", 40.0)), md.rng, reach())
	if gates.is_empty():
		fail("NO ROADS TO RACE ON")
		return
	total = gates.size()
	_aim()


func _aim() -> void:
	clear_markers()
	target = gates[0]
	mark(target, 4.0, "%d/%d" % [total - gates.size() + 1, total])


func update_toy(_dt: float) -> void:
	if gates.is_empty() or not Objectives.reached(toy.global_position, target, 4.0):
		return
	gates.remove_at(0)
	Sfx.ui(md, "pickup")
	if gates.is_empty():
		done = true
		return
	_aim()


func hud_text() -> String:
	return "%s  (%d LEFT)" % [super(), gates.size()] if not gates.is_empty() else super()
