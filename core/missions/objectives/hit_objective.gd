extends ObjectiveHandler
## "hit": take down one marked person, who runs or shoots back.

const SCARE := 20.0 ## metres: closer than this a runner bolts

var person: Pedestrian


func start() -> void:
	person = spawn_person("Mark", Places.roadside(md.graph, target if raw == Vector3.INF else raw) + Vector3.UP * 0.3,
			Color("#8f1d2c"), str(o.get("name", "TARGET")))
	person.speed_scale = 0.85
	if o.get("armed", false):
		person.arsenal.give("pistol", -1)
	hostiles.append(person)
	mark_on(person)


func update(dt: float) -> void:
	if person.knocked:
		done = true
		return
	var car: Car = md.world.car
	if car != null and car.model.speed() > Traffic.KNOCK_SPEED:
		var rel := person.global_position - car.global_position
		if absf(rel.dot(car.global_transform.basis.x)) < car.def.size.x / 2.0 + 0.4 \
				and absf(rel.dot(car.global_transform.basis.z)) < car.def.size.z / 2.0 + 0.4:
			person.knock_down(car.velocity)
			return
	var d := flat_distance(person.global_position, me().global_position)
	if d > MissionDirector.TARGET_ESCAPE:
		fail("THE TARGET GOT AWAY")
	elif o.get("flees", false):
		var away := person.global_position - me().global_position
		person.running = d < SCARE
		person.move = Vector2(away.x, away.z).normalized() if d < SCARE else Vector2.ZERO
	elif o.get("armed", false):
		md.thug_ai(person, me(), dt)


func leave() -> void:
	super()
	if is_instance_valid(person):
		person.move = Vector2.ZERO


func hud_target() -> Variant:
	return person.global_position
