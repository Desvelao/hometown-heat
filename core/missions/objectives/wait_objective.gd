extends ObjectiveHandler
## "wait": stay on the spot for `seconds`; leaving starts over.

var progress := 0.0


func start() -> void:
	mark(target, float(o.get("radius", 5.0)))


func update(dt: float) -> void:
	var inside: bool = Objectives.reached(me().global_position, target, float(o.get("radius", 5.0))) \
			and (not o.get("on_foot", false) or md.world.on_foot())
	progress = Objectives.wait_progress(progress, inside, dt)
	if progress >= float(o.get("seconds", 10.0)):
		done = true


func hud_text() -> String:
	return "%s  (%d)" % [tr(super()), ceili(float(o.get("seconds", 10.0)) - progress)]
