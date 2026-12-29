extends EventHandler
## "race": street racers wait at a start line. Drive into it to join; after a countdown everyone races through the
## same checkpoints (Objectives.race_checkpoints) and the first through the last one wins. Nobody is hurt: the
## racers' cars take no damage from their own bumps.

const START_REACH := 8.0
const COUNTDOWN := 3.0
const RACE_TIME := 150.0 ## seconds the race may take once started

var start_pos := Vector3.ZERO
var checkpoints: Array[Vector3] = []
var racers: Array[Dictionary] = [] ## {car, driver, next}
var racing := false
var next := 0 ## the player's next checkpoint
var _count := -1.0 ## seconds of countdown left, -1 while waiting for the player


func start() -> String:
	var la := lane_at(at)
	var pose := RoadGraph.sample(se.graph.path(la[0], se.graph.drive_offset(la[0])), la[1])
	start_pos = Vector3(pose[0].x, 0.0, pose[0].y)
	at = start_pos
	checkpoints = Objectives.race_checkpoints(se.graph, start_pos, int(d.get("checkpoints", 4)), float(d.get("spacing", 120.0)), se.rng)
	if checkpoints.is_empty():
		return "NO ROADS TO RACE ON"
	var route := RouteDriver.plan(se.graph, Vector2(start_pos.x, start_pos.z), checkpoints.map(func(c): return Vector2(c.x, c.z)), false)
	if route.get("lanes", []).is_empty():
		return "NO ROADS TO RACE ON"
	var ahead := 6.0
	for i in int(d.get("racers", 2)):
		var c := car_at("sports" if i % 2 == 0 else "compact", start_pos, pose[1])
		c.crash_proof = true
		var driver := on_route(c, route, ahead)
		ahead += 8.0
		driver.boost = 1.2 + 0.08 * float(i)
		racers.append({"car": c, "driver": driver, "next": 0})
	mark(start_pos, START_REACH, tr("RACE"))
	return ""


func update(dt: float) -> void:
	if not racing:
		for r in racers:
			r["car"].input = DriveInput.make(0.0, 0.0, 0.0, true)
		if _count < 0.0:
			if not on_foot() and flat(me().global_position, start_pos) < START_REACH:
				_count = COUNTDOWN
				se.world.hud.flash("3", 1.0)
			return
		var before := ceili(_count)
		_count -= dt
		if ceili(_count) != before and _count > 0.0:
			se.world.hud.flash(str(ceili(_count)), 1.0)
		if _count <= 0.0:
			_go()
		return
	for r in racers:
		var c: Car = r["car"]
		if c.wrecked or r["next"] >= checkpoints.size():
			continue
		var driver: RouteDriver = r["driver"]
		c.input = driver.update(c, [], dt)
		if driver.jammed:
			se.world.traffic.clear_way(c)
		if Objectives.reached(c.global_position, checkpoints[r["next"]], 10.0):
			r["next"] += 1
			if r["next"] >= checkpoints.size():
				se.world.hud.toast(tr("YOU LOST THE RACE"), 3.0)
				finish("lost")
				return
	if not on_foot() and Objectives.reached(me().global_position, checkpoints[next], 8.0):
		next += 1
		for n in nodes:
			if is_instance_valid(n):
				n.queue_free()
		nodes.clear()
		if next >= checkpoints.size():
			finish("helped", EventRules.money(id, "reward"), "YOU WON THE RACE!")
			return
		mark(checkpoints[next], 7.0, tr("%d LEFT") % (checkpoints.size() - next))


func _go() -> void:
	racing = true
	time_left = maxf(time_left, RACE_TIME)
	se.world.hud.flash("GO!", 1.0)
	for n in nodes:
		if is_instance_valid(n):
			n.queue_free()
	nodes.clear()
	mark(checkpoints[0], 7.0, "1/%d" % checkpoints.size())


func focus() -> Vector3:
	return checkpoints[next] if racing else start_pos


func hud_text() -> String:
	if racing:
		return tr("WIN THE RACE! (%d LEFT)") % (checkpoints.size() - next)
	if _count >= 0.0:
		return tr("GET READY...")
	return tr("DRIVE TO THE START TO RACE")
