extends ObjectiveHandler
## "race": every checkpoint, in order.

var checkpoints: Array[Vector3] = []
var total := 0


func start() -> void:
	checkpoints = Objectives.race_checkpoints(md.graph, me().global_position, int(o.get("checkpoints", 5)),
			float(o.get("spacing", 120.0)), md.rng)
	if checkpoints.is_empty():
		fail("NO ROADS TO RACE ON")
		return
	total = checkpoints.size()
	target = checkpoints[0]
	mark(target, 7.0, "1/%d" % total)


func auto_time(from: Vector3) -> float:
	var t := Objectives.auto_time(md.graph, from, checkpoints[0])
	for i in range(1, checkpoints.size()):
		t += checkpoints[i - 1].distance_to(checkpoints[i]) / Objectives.DRIVE_SPEED * 1.3
	return t


func _no_car() -> bool:
	return o.get("need_car", false) and md.world.on_foot()


func update(_dt: float) -> void:
	if _no_car() or not Objectives.reached(me().global_position, target, 8.0):
		return
	checkpoints.remove_at(0)
	clear_markers()
	if checkpoints.is_empty():
		done = true
		return
	target = checkpoints[0]
	mark(target, 7.0, tr("%d LEFT") % checkpoints.size())


func hud_text() -> String:
	return "GET A CAR" if _no_car() else super()
