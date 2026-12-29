extends ObjectiveHandler
## "clear": take down every armed hostile at the place.


func start() -> void:
	mark(target, 10.0)
	var n := int(o.get("hostiles", 4))
	for i in n:
		var a := TAU * float(i) / float(n)
		spawn_thug("Thug%d" % i, Places.roadside(md.graph, target + Vector3(cos(a), 0, sin(a)) * 6.0) + Vector3.UP * 0.3,
				"smg" if i % 3 == 2 else "pistol")


func update(dt: float) -> void:
	for t in hostiles:
		if not t.knocked:
			md.thug_ai(t, me(), dt)
	if standing() == 0:
		done = true


func hud_text() -> String:
	return tr("%s  (%d LEFT)") % [super(), standing()]


func leave() -> void:
	super()
	free_hostiles()
