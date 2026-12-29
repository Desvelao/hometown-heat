extends ObjectiveHandler
## "collect": pick up `count` things, in any order.

var spots: Array[Vector3] = []
var _spot_marks: Array[MissionMarker] = []


func start() -> void:
	spots = Places.resolve_many(o.get("place", {}), int(o.get("count", 3)), md.context(me().global_position))
	if spots.is_empty():
		fail("NO PLACE FOR THIS JOB HERE")
		return
	for s in spots:
		_spot_marks.append(mark(s, 3.0))
	target = spots[0]


func take(i: int) -> void:
	spots.remove_at(i)
	var m: MissionMarker = _spot_marks.pop_at(i)
	markers.erase(m)
	m.queue_free()
	if spots.is_empty():
		done = true


func nearest() -> void:
	var from := me().global_position
	var best := INF
	for s in spots:
		if flat_distance(s, from) < best:
			best = flat_distance(s, from)
			target = s


func _can_take() -> bool:
	return not o.get("on_foot", false) or md.world.on_foot()


func update(_dt: float) -> void:
	var radius := 3.0 if md.world.on_foot() else 5.0
	for i in range(spots.size() - 1, -1, -1):
		if _can_take() and Objectives.reached(me().global_position, spots[i], radius):
			Sfx.ui(md, "pickup")
			take(i)
	if not done:
		nearest()


func hud_text() -> String:
	return tr("%s  (%d LEFT)") % [super(), spots.size()]
