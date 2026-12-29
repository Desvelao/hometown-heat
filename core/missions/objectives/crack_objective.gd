extends ObjectiveHandler
## "crack": pick the lock (`kind` "lock", the default) or crack the safe (`kind` "safe") at the place, on foot.
## `difficulty` (0..4) makes the puzzle harder. With the setting `lockpicking` off it passes on arrival.

var _open := false


func start() -> void:
	mark(target, float(o.get("radius", 3.0)))


func update(_dt: float) -> void:
	if _open or md.world.crack_open() or not md.world.on_foot():
		return
	if not Objectives.reached(me().global_position, target, float(o.get("radius", 3.0))):
		return
	if not md.world.settings.get_value("lockpicking"):
		done = true
		return
	_open = true
	md.world.crack(str(o.get("kind", "lock")), int(o.get("difficulty", 1)), _result)


func leave() -> void:
	if _open: # the mission is over with the puzzle still up: close it
		_open = false
		md.world.crack_cancel()
	super()


func _result(ok: bool) -> void:
	if not _open:
		return # a late answer: the mission already closed the puzzle
	_open = false
	if ok:
		done = true
	else:
		md.world.crack_failed()


func hud_text() -> String:
	return "GET OUT AND REACH THE SPOT" if not md.world.on_foot() else super()
