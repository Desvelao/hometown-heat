extends "res://core/missions/objectives/target_objective.gd"
## "tail": follow it for a while, not too close and not too far.

var _left := 0.0
var _spotted := 0.0
var _lost := 0.0


func start() -> void:
	super()
	_left = float(o.get("seconds", 60.0))


func update(dt: float) -> void:
	drive(dt, 0.8)
	var d := target_car.global_position.distance_to(me().global_position)
	var state := Objectives.tail_state(d, float(o.get("min", 12.0)), float(o.get("max", 70.0)))
	_spotted = _spotted + dt if state == "spotted" else 0.0
	_lost = _lost + dt if state == "lost" else 0.0
	_left -= dt
	if target_car.wrecked:
		fail("YOU WRECKED IT")
	elif _spotted > MissionDirector.SPOTTED_TIME:
		fail("YOU WERE SPOTTED")
	elif _lost > MissionDirector.LOST_TIME:
		fail("YOU LOST THEM")
	elif _left <= 0.0:
		target_car.queue_free()
		target_car = null
		done = true


func hud_time() -> float:
	return _left
