extends EventHandler
## "chase": a police car chases a suspect car. Ram the suspect's car until it gives up (an assist), then stop the
## driver, who runs off on foot. The police car only follows: the suspect's car is crash-proof against walls and
## traffic, and only the player's ramming (and shots) wear it down. Ramming the police car is a crime as always
## (the scene's crash check).

const STOP_CONDITION := 0.35 ## the suspect's car gives up below this condition
const BOXED := 3.0 ## seconds the suspect's car stands still with a car next to it
const ESCAPE := 160.0
const PACE := 0.85
const RUN_AWAY := 110.0 ## metres between the player and the runner: he got away

var suspect: Car
var cop: Car
var runner: Pedestrian
var _flee: FleeDriver
var _pursuit: PursuitDriver
var _walker: PedWalker
var _still := 0.0
var _assist := false


func start() -> String:
	var la := lane_at(at)
	var path := se.graph.path(la[0], se.graph.drive_offset(la[0]))
	var pose := RoadGraph.sample(path, la[1])
	var dir: Vector2 = pose[1]
	var pos := Vector3(pose[0].x, 0.0, pose[0].y)
	suspect = car_at("sports", pos, dir)
	suspect.running = true
	suspect.crash_proof = true
	suspect.model.velocity = dir * 8.0
	_flee = FleeDriver.new(se.graph, la[0], la[1], se.rng)
	_flee.boost = 1.2
	_flee.look_back(Vector2(pos.x, pos.z) - dir * 12.0)
	cop = car_at("police", pos - Vector3(dir.x, 0.0, dir.y) * 12.0, dir)
	cop.siren_on = true
	cop.running = true
	cop.crash_proof = true
	cop.model.velocity = dir * 8.0
	_pursuit = PursuitDriver.new(se.graph)
	return ""


func update(dt: float) -> void:
	if runner == null:
		_drive(dt)
	else:
		_on_foot(dt)


func _drive(dt: float) -> void:
	if suspect.wrecked or suspect.condition() < STOP_CONDITION or _still > BOXED or _flee.done:
		_bail()
		return
	var threat := cop.global_position
	if flat(me().global_position, suspect.global_position) < flat(threat, suspect.global_position):
		threat = me().global_position
	_flee.look_back(Vector2(threat.x, threat.z))
	suspect.input = _flee.update(suspect, [], dt)
	if not cop.wrecked:
		cop.input = _pursuit.update(cop, suspect.global_position, suspect.velocity, dt)
	var pinned := flat(cop.global_position, suspect.global_position) < 7.0 or flat(me().global_position, suspect.global_position) < 7.0
	_still = _still + dt if suspect.model.speed() < 1.0 and pinned else 0.0
	if flat(me().global_position, suspect.global_position) > ESCAPE:
		finish("missed")


## The suspect's car gives up: its driver runs, the police car pulls up.
func _bail() -> void:
	suspect.input = DriveInput.make(0.0, 0.0, 0.0, true)
	suspect.stop_engine()
	if is_instance_valid(cop) and not cop.wrecked:
		cop.input = DriveInput.make(0.0, 0.0, 0.0, true)
	if _assist:
		var money := EventRules.money(id, "assist")
		se.give(money, tr("ASSIST +$%d") % money)
	var left := -suspect.global_transform.basis.x
	runner = person("Suspect", suspect.global_position + left * (suspect.def.size.x / 2.0 + 0.8), BAD)
	hostiles.append(runner)
	_walker = walker_for(runner, true)
	_walker.pace = PACE
	se.world.hud.toast(tr("THE SUSPECT IS RUNNING!"), 3.0)


func _on_foot(dt: float) -> void:
	if is_instance_valid(cop) and not cop.wrecked:
		cop.input = DriveInput.make(0.0, 0.0, 0.0, true)
	if down(runner) or hits.has(runner):
		if is_instance_valid(runner) and not runner.knocked:
			runner.move = Vector2.ZERO
		finish("helped", EventRules.money(id, "reward"), "GOT HIM!")
		return
	_walker.update(runner, dt)
	if _walker.done:
		_walker = walker_for(runner, true)
		_walker.pace = PACE
	if flat(me().global_position, runner.global_position) > RUN_AWAY:
		finish("missed")


func on_car_hit(c: Car, impact: float) -> void:
	if c == suspect and impact > 3.0:
		_assist = true
		suspect.damage(Car.damage_for(impact))


func on_car_shot(c: Car) -> void:
	if c == suspect:
		_assist = true


func focus() -> Vector3:
	if is_instance_valid(runner):
		return runner.global_position
	if is_instance_valid(suspect):
		return suspect.global_position
	return at


func hud_text() -> String:
	return tr("CATCH THE SUSPECT!") if runner != null else tr("STOP THE SUSPECT'S CAR!")
