extends ObjectiveHandler
## "passenger": pick someone up at `place` and take them `to` another.

var person: Pedestrian
var stage := "waiting" ## waiting, boarding, riding
var _to := Vector3.ZERO
var _boarding := 0.0


func start() -> void:
	var spot = Places.resolve(o.get("to", {}), md.context(target))
	if spot == null:
		fail("NO PLACE FOR THIS JOB HERE")
		return
	_to = spot
	person = spawn_person("Passenger", Places.roadside(md.graph, target if raw == Vector3.INF else raw) + Vector3.UP * 0.2,
			Color("#2ec4b6"), str(o.get("name", "PASSENGER")))
	owned.append(person)
	target = person.global_position
	mark(target, 6.0)


func auto_time(from: Vector3) -> float:
	return Objectives.auto_time(md.graph, from, target) + Objectives.auto_time(md.graph, target, _to)


func _board(hidden: bool) -> void:
	person.visible = not hidden
	person.collision_layer = 0 if hidden else 4
	person.process_mode = Node.PROCESS_MODE_DISABLED if hidden else Node.PROCESS_MODE_INHERIT


func update(dt: float) -> void:
	var car: Car = md.world.car
	if stage == "waiting":
		if person.knocked:
			fail("YOUR PASSENGER IS HURT")
		elif car != null and car.model.speed() < 2.0 and flat_distance(car.global_position, person.global_position) < 8.0:
			md.mission_car = car
			stage = "boarding"
			_boarding = 0.0
	elif stage == "boarding":
		var to := md.mission_car.global_position - person.global_position
		person.move = Vector2(to.x, to.z).normalized() * 0.8
		_boarding += dt
		if car != md.mission_car or Vector2(to.x, to.z).length() > 12.0:
			stage = "waiting"
			person.move = Vector2.ZERO
		elif Vector2(to.x, to.z).length() < 2.8 or _boarding > 3.0:
			person.move = Vector2.ZERO
			_board(true)
			stage = "riding"
			target = _to
			clear_markers()
			mark(target, 6.0)
	else:
		var ride := md.mission_car
		if ride.wrecked or not Objectives.deliver_ok(ride.condition(), float(o.get("min_condition", 0.0))):
			fail("YOUR PASSENGER HAS HAD ENOUGH")
		elif car == ride and Objectives.reached(ride.global_position, target, 6.0) and ride.model.speed() < 3.0:
			person.place(ride.global_position - ride.global_transform.basis.x * (ride.def.size.x / 2.0 + 0.8) + Vector3.UP * 0.2)
			_board(false)
			done = true


func hud_text() -> String:
	if stage == "riding" and md.world.car != md.mission_car:
		return "GET BACK IN THE CAR"
	if stage == "waiting" and md.world.on_foot():
		return "GET A CAR"
	return super()


func hud_target() -> Variant:
	if stage == "riding" and md.world.car != md.mission_car:
		return md.mission_car.global_position
	return target
