extends ObjectiveHandler
## "all_of" and "any_of": several objectives at once; all of them, or whichever comes first.

var live: Array[ObjectiveHandler] = []
var _all: Array[ObjectiveHandler] = []


func start() -> void:
	for c in o.get("objectives", []):
		var child := md.make_handler(c)
		_all.append(child)
		var err := child.begin()
		if err != "":
			fail(err)
			return
		live.append(child)


## A group has no place of its own: "auto" is the time of its longest part.
func auto_time(from: Vector3) -> float:
	var out := 0.0
	for child in live:
		out = maxf(out, child.auto_time(from))
	return out


func _any() -> bool:
	return str(o.get("type", "")) == "any_of"


func update(dt: float) -> void:
	for child in live.duplicate():
		child.tick(dt)
		if child.failure != "" and child.timed_out and child.o.get("optional", false):
			child.leave() # skipped, as at the top level: it no longer counts
			live.erase(child)
			md.world.hud.toast("TOO SLOW: SKIPPED", 2.0)
		elif child.failure != "":
			child.leave()
			live.erase(child)
			if not _any() or live.is_empty():
				fail(child.failure)
				return
		elif child.done:
			child.leave()
			live.erase(child)
			if _any():
				done = true
				return
	if live.is_empty():
		done = true


func on_event(kind: String, value: Variant) -> void:
	for child in live:
		child.on_event(kind, value)


func wants_service(kind: String) -> bool:
	return live.any(func(c): return c.wants_service(kind))


func thugs() -> Array[Pedestrian]:
	var out: Array[Pedestrian] = []
	for child in _all:
		out.append_array(child.thugs())
	return out


func cars() -> Array[Car]:
	var out: Array[Car] = []
	for child in _all:
		out.append_array(child.cars())
	return out


func driven() -> Array[Car]:
	var out: Array[Car] = []
	for child in live:
		out.append_array(child.driven())
	return out


func hud_text() -> String:
	return super() if _any() else tr("%s  (%d LEFT)") % [super(), live.size()]


func hud_time() -> float:
	var out := time_left
	for child in live:
		var t := child.hud_time()
		if t >= 0.0 and (out < 0.0 or t < out):
			out = t
	return out


func hud_target() -> Variant:
	var best: Variant = null
	var from := me().global_position
	for child in live:
		var t = child.hud_target()
		if t != null and (best == null or flat_distance(t, from) < flat_distance(best, from)):
			best = t
	return best


func leave() -> void:
	super()
	for child in live:
		child.leave()


func cleanup(failed: bool) -> void:
	super(failed)
	for child in _all:
		child.cleanup(failed)
