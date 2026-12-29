extends ObjectiveHandler
## "get_car": sit in the marked car.


func start() -> void:
	md.mission_car = park_car("MissionCar", "sedan")
	mark_on(md.mission_car)


func update(_dt: float) -> void:
	if md.mission_car.wrecked:
		fail("THE CAR IS WRECKED")
	elif md.world.car == md.mission_car:
		done = true


func hud_target() -> Variant:
	return md.mission_car.global_position
