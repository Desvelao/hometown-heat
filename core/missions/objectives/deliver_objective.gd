extends ObjectiveHandler
## "deliver": stop the mission car (or the car you are in) at the place, in good enough shape.


func start() -> void:
	mark(target, 6.0)
	if md.mission_car == null and md.world.car != null:
		md.mission_car = md.world.car


## False, failing the objective, when the car is too battered.
func _car_ok() -> bool:
	var car := md.mission_car
	if car == null and md.world.car != null:
		car = md.world.car
		md.mission_car = car
	if car != null and not Objectives.deliver_ok(car.condition(), float(o.get("min_condition", 0.0))):
		if o.get("explosive", false) and not car.wrecked:
			car.damage(10000.0) # the cargo goes off: the car burns, then BOOM
		fail("THE CARGO BLEW UP" if o.get("explosive", false) else "THE GOODS ARE DAMAGED")
		return false
	if car != null and car.wrecked:
		fail("THE CAR IS WRECKED")
		return false
	return true


func _stopped_at(spot: Vector3) -> bool:
	return md.world.car == md.mission_car and md.mission_car != null \
			and Objectives.reached(me().global_position, spot, 6.0) and md.mission_car.model.speed() < 3.0


func update(_dt: float) -> void:
	if _car_ok() and _stopped_at(target):
		done = true


func hud_text() -> String:
	return "GET BACK IN THE CAR" if md.world.car != md.mission_car else super()


func hud_target() -> Variant:
	if md.world.car != md.mission_car and md.mission_car != null:
		return md.mission_car.global_position
	return target
