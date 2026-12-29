extends ObjectiveHandler
## "shake": a car full of guns follows you (no police): get out of its sight and stay out.

const SHOT_EVERY := 1.5 ## seconds: slow enough to leave time to get away
const GRACE := 10.0 ## seconds it has to find you before being lost counts

var follower: Car
var _driver: PursuitDriver
var _gun := Arsenal.new()
var _lost := 0.0
var _found := false
var _time := 0.0
var _reload := SHOT_EVERY


func start() -> void:
	var at = Places.road_point(md.graph, me().global_position, 30.0, 50.0, md.rng)
	if at == null:
		fail("NO PLACE FOR THIS JOB HERE")
		return
	follower = spawn_car("Follower", "sedan")
	follower.crash_proof = true
	owned.append(follower)
	var dir := md.road_dir(at)
	follower.place(at + Vector3.UP * 0.6, atan2(-dir.x, -dir.y))
	_driver = PursuitDriver.new(md.graph)
	_gun.give("pistol", -1)
	mark_on(follower)


func _sees(at: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(follower.global_position + Vector3.UP * 1.5, at + Vector3.UP * 1.2, 1)
	return md.get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func update(dt: float) -> void:
	var body := me()
	var d := follower.global_position.distance_to(body.global_position)
	var seen := _sees(body.global_position)
	if not follower.wrecked:
		follower.input = _driver.update(follower, body.global_position, body.velocity, dt)
		_gun.tick(dt)
		_reload -= dt
		if _reload <= 0.0 and seen and d < MissionDirector.THUG_RANGE and _gun.try_fire():
			_reload = SHOT_EVERY
			md.shoot(follower, _gun.weapon(), body)
	_time += dt
	var away := follower.wrecked or Objectives.shaken(d, float(o.get("distance", 90.0)), seen)
	_found = _found or not away
	_lost = _lost + dt if away and (_found or _time > GRACE) else 0.0
	if _lost >= float(o.get("seconds", 8.0)):
		done = true


func leave() -> void:
	super()
	halt(follower)


func hud_target() -> Variant:
	return null
