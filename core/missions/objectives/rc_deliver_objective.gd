extends "res://core/missions/objectives/remote_objective.gd"
## "rc_deliver": the RC car carries `item` to `place` (a spot on the street inside its radio range). With `return`
## it then comes back to the player. The "place" arrow and marker show where it is.

var _going_back := false
var _home := Vector3.ZERO


func start() -> void:
	super()
	if failure != "":
		return
	keep_in_reach()
	_home = me().global_position
	mark(target, 4.0, str(o.get("item", "parcel")).to_upper())


func update_toy(_dt: float) -> void:
	if not _going_back:
		if not Objectives.reached(toy.global_position, target, 4.0):
			return
		Sfx.ui(md, "pickup")
		if not o.get("return", false):
			done = true
			return
		_going_back = true
		clear_markers()
		target = _home
		mark(target, 4.0, tr("BACK"))
	elif Objectives.reached(toy.global_position, _home, 4.5):
		done = true


func hud_text() -> String:
	return tr("%s  (BRING IT BACK)") % super() if _going_back else super()
