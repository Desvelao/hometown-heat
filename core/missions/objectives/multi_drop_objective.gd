extends "res://core/missions/objectives/collect_objective.gd"
## "multi_drop": stop the mission car at `count` places, in any order.


func start() -> void:
	super()
	if md.mission_car == null and md.world.car != null:
		md.mission_car = md.world.car


func update(_dt: float) -> void:
	if md.mission_car == null and md.world.car != null:
		md.mission_car = md.world.car
	var car := md.mission_car
	if car == null:
		nearest()
		return
	if car.wrecked:
		fail("THE CAR IS WRECKED")
		return
	if not Objectives.deliver_ok(car.condition(), float(o.get("min_condition", 0.0))):
		fail("THE GOODS ARE DAMAGED")
		return
	if md.world.car == car and car.model.speed() < 3.0:
		for i in range(spots.size() - 1, -1, -1):
			if Objectives.reached(car.global_position, spots[i], 6.0):
				Sfx.ui(md, "cash")
				take(i)
	if not done:
		nearest()


func hud_text() -> String:
	if md.world.car != md.mission_car:
		return "GET BACK IN THE CAR" if md.mission_car != null else "GET A CAR"
	return super()
