extends ObjectiveHandler
## Base of the objectives about a car that drives the streets: it follows its lane with `driver`.

var target_car: Car
var driver: AiDriver


func start() -> void:
	target_car = spawn_car("Target", "sedan")
	owned.append(target_car)
	driver = new_driver(md.lane_near(target))
	var pose: Array = driver.pose(0.0)
	target_car.place(Vector3(pose[0].x, 0.6, pose[0].y), atan2(-pose[1].x, -pose[1].y))
	mark_on(target_car)


func new_driver(lane: int) -> AiDriver:
	return AiDriver.new(md.graph, lane, 0.0, md.rng)


## `boost` scales the target speed (a fleeing car drives fast).
func drive(dt: float, boost: float, obstacles: Array = []) -> void:
	if target_car == null or target_car.wrecked or driver == null:
		return
	var inp := driver.update(target_car, obstacles, dt)
	if boost > 1.0:
		inp.throttle = minf(1.0, inp.throttle * boost + 0.2) if inp.brake == 0.0 else inp.throttle
	target_car.input = inp
	if driver.done:
		driver = new_driver(md.lane_near(target_car.global_position))


func leave() -> void:
	super()
	halt(target_car)


func hud_target() -> Variant:
	return target if target_car == null else target_car.global_position
