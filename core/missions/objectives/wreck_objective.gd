extends "res://core/missions/objectives/target_objective.gd"
## "wreck": destroy the fleeing car.


func update(dt: float) -> void:
	drive(dt, 1.25)
	if target_car.wrecked:
		done = true
	elif target_car.global_position.distance_to(me().global_position) > MissionDirector.TARGET_ESCAPE:
		fail("THE TARGET GOT AWAY")
