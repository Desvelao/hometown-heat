extends "res://core/missions/objectives/target_objective.gd"
## "chase": stop a runner without wrecking it: box it in until it gives up.

const BOXED_TIME := 2.0

var _boxed := 0.0
var _ran := false ## it has got going: standing where it started does not count


func start() -> void:
	super()
	target_car.crash_proof = true


func new_driver(lane: int) -> AiDriver:
	var d := FleeDriver.new(md.graph, lane, 0.0, md.rng)
	d.boost = 1.4
	d.look_back(Vector2(me().global_position.x, me().global_position.z))
	return d


func update(dt: float) -> void:
	var at := me().global_position
	(driver as FleeDriver).threat = Vector2(at.x, at.z)
	drive(dt, 1.0, [at])
	if target_car.wrecked:
		fail("YOU WRECKED IT")
		return
	var d := target_car.global_position.distance_to(at)
	_ran = _ran or target_car.model.speed() > 4.0
	_boxed = _boxed + dt if _ran and Objectives.boxed_in(target_car.model.speed(), d) else 0.0
	if _boxed >= BOXED_TIME:
		target_car.input = DriveInput.make(0.0, 0.0, 0.0, true)
		done = true
	elif d > MissionDirector.TARGET_ESCAPE:
		fail("THE TARGET GOT AWAY")
