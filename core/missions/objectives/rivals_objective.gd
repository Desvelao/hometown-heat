extends "res://core/missions/objectives/race_objective.gd"
## "rivals": a race against other cars through the same checkpoints.

const HEAD_START := 3.0 ## seconds they wait after you are ready

var racers: Array[Dictionary] = [] ## {car, driver, next}
var _course: Array[Vector3] = []
var _wait := HEAD_START


func start() -> void:
	super()
	if failure != "":
		return
	_course = checkpoints.duplicate()
	var from := me().global_position
	var route := RouteDriver.plan(md.graph, Vector2(from.x, from.z), _course.map(func(c): return Vector2(c.x, c.z)), false)
	var ahead := 0.0
	for i in int(o.get("rivals", 2)):
		var car := spawn_car("Rival%d" % i, "sports")
		car.crash_proof = true
		owned.append(car)
		# Lined up ahead of the player on the way to the first checkpoint: behind, they would drive into them.
		ahead += 8.0
		var driver := on_route(car, route, ahead)
		for attempt in 8:
			if not md.world.car_within(car.global_position, 5.0):
				break
			ahead += 7.0
			driver = on_route(car, route, ahead)
		driver.boost = 1.3 + 0.1 * float(i)
		racers.append({"car": car, "driver": driver, "next": 0})


func update(dt: float) -> void:
	if not _no_car():
		_wait -= dt
	if _wait <= 0.0:
		for r in racers:
			var car: Car = r["car"]
			if car.wrecked or r["next"] >= _course.size():
				continue
			car.input = steer(car, r["driver"], dt)
			if Objectives.reached(car.global_position, _course[r["next"]], 10.0):
				r["next"] += 1
				if r["next"] >= _course.size():
					fail("THEY GOT THERE FIRST")
					return
	super(dt)


func driven() -> Array[Car]:
	var out: Array[Car] = []
	for r in racers:
		if is_instance_valid(r["car"]):
			out.append(r["car"])
	return out


func leave() -> void:
	super()
	for r in racers:
		halt(r["car"])
