extends ObjectiveHandler
## "service": take a car to a respray shop, or fit an upgrade there.


func start() -> void:
	var from := me().global_position
	var best := INF
	for s in md.world.resprays.spots:
		if flat_distance(s, from) < best:
			best = flat_distance(s, from)
			target = s
	if best == INF:
		fail("NO PLACE FOR THIS JOB HERE")
		return
	mark(target, ResprayShops.RADIUS)


func wants_service(kind: String) -> bool:
	return str(o.get("service", "respray")) == kind


func on_event(kind: String, value: Variant) -> void:
	if kind == "service" and wants_service(str(value)):
		done = true
