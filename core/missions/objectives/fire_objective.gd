extends ObjectiveHandler
## "fire": `count` cars burn at road points near `place`. Stay within EXTINGUISH_RANGE of one for EXTINGUISH_TIME seconds
## (in a fire truck, or anything) to put it out. Left alone for `seconds`, a fire blows up and the objective fails.

var fires: Array[Car] = []
var _progress: Array[float] = []
var _left: Array[float] = []


func start() -> void:
	var spots := Places.resolve_many(o.get("place", {"road": {"min": 100, "max": 300}}), int(o.get("count", 1)), md.context(me().global_position))
	if spots.is_empty():
		fail("NO PLACE FOR THIS JOB HERE")
		return
	for i in spots.size():
		var c := spawn_car("Fire%d" % i, "sedan")
		var dir := md.road_dir(spots[i])
		var at := md.free_spot(spots[i], dir)
		c.place(at + Vector3.UP * 0.6, atan2(-dir.x, -dir.y))
		c.ignite()
		owned.append(c)
		fires.append(c)
		_progress.append(0.0)
		_left.append(float(o.get("seconds", 60)))
		mark_on(c)
	target = fires[0].global_position
	md.world.hud.toast(tr("THERE ARE FIRES"), 2.0)


func update(dt: float) -> void:
	var at := me().global_position
	for i in range(fires.size() - 1, -1, -1):
		var f := fires[i]
		_left[i] -= dt
		if _left[i] <= 0.0:
			f.hold_fire = false # it goes up
			f.damage(f.def.toughness * 10.0)
			fail("THE FIRE BLEW UP")
			return
		var near := flat_distance(f.global_position, at) <= Objectives.EXTINGUISH_RANGE
		_progress[i] = Objectives.extinguish_progress(_progress[i], near, dt)
		if _progress[i] >= Objectives.EXTINGUISH_TIME:
			f.extinguish()
			Sfx.ui(md, "pickup")
			fires.remove_at(i)
			_progress.remove_at(i)
			_left.remove_at(i)
	if fires.is_empty():
		done = true
		return
	var best := INF
	for f in fires:
		if flat_distance(f.global_position, at) < best:
			best = flat_distance(f.global_position, at)
			target = f.global_position


func hud_text() -> String:
	return tr("%s  (%d LEFT)") % [super(), fires.size()]


func hud_time() -> float:
	return -1.0 if _left.is_empty() else _left.min()


func hud_target() -> Variant:
	return target
