extends ObjectiveHandler
## "goto": be there.


func start() -> void:
	mark(target, float(o.get("radius", 6.0)))


func _no_car() -> bool:
	return o.get("need_car", false) and md.world.on_foot()


func update(_dt: float) -> void:
	if not _no_car() and Objectives.reached(me().global_position, target, float(o.get("radius", 6.0))):
		done = true


func hud_text() -> String:
	return "GET A CAR" if _no_car() else super()
