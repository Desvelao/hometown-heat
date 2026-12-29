extends "res://core/missions/objectives/defend_objective.gd"
## "escort": see a car safely `to` a place; it waits for you, and waves of attackers meet it on the way.

const CRUISE := 9.0 ## m/s
const WAIT_FOR := 40.0 ## metres: farther behind than this, it stops

var _to := Vector3.ZERO
var _driver: RouteDriver
var _whole := 1.0
var _sent := 0
var waiting := false


func start() -> void:
	var spot = Places.resolve(o.get("to", {}), md.context(target))
	if spot == null:
		fail("NO PLACE FOR THIS JOB HERE")
		return
	_to = spot
	asset = spawn_car("Asset", "van")
	asset.crash_proof = true
	mark_on(asset)
	mark(_to, 8.0)
	_driver = on_route(asset, RouteDriver.plan(md.graph, Vector2(target.x, target.z), [Vector2(_to.x, _to.z)]), 0.0)
	_driver.cap = CRUISE
	target = asset.global_position
	_whole = maxf(1.0, flat_distance(target, _to))


func begin() -> String:
	# Not "defend"'s clock: an escort only has one when the mission gives it a `time`.
	var from: Vector3 = me().global_position
	var ctx := md.context(from)
	var spot = Places.resolve(o.get("place", {}), ctx)
	if spot == null:
		return "NO PLACE FOR THIS JOB HERE"
	target = spot
	start()
	if failure != "":
		return failure
	if str(o.get("time", "")) == "auto":
		time_left = Objectives.auto_time(md.graph, from, target) + Objectives.auto_time(md.graph, target, _to)
		time_left *= float(o.get("time_scale", 1.0))
	elif o.has("time"):
		time_left = float(o["time"])
	return ""


func on_timeout() -> void:
	timed_out = true
	fail("OUT OF TIME")


func update(dt: float) -> void:
	if asset == null or not is_instance_valid(asset) or asset.wrecked:
		fail("THEY DESTROYED IT")
		return
	waiting = flat_distance(asset.global_position, me().global_position) > WAIT_FOR
	asset.input = DriveInput.make(0.0, 0.0, 0.0, true) if waiting else steer(asset, _driver, dt)
	var waves := int(o.get("waves", 1))
	if _sent < waves and 1.0 - flat_distance(asset.global_position, _to) / _whole >= float(_sent + 1) / float(waves + 1):
		_sent += 1
		spawn_wave(asset.global_position, int(o.get("per_wave", 2)))
	attack(asset, dt)
	if Objectives.reached(asset.global_position, _to, 12.0):
		asset.input = DriveInput.make(0.0, 0.0, 0.0, true)
		owned.append(asset)
		asset = null
		done = true


func driven() -> Array[Car]:
	var out: Array[Car] = []
	if asset != null and is_instance_valid(asset):
		out.append(asset)
	return out


func leave() -> void:
	super()
	halt(asset)


func hud_text() -> String:
	return "THEY'RE WAITING FOR YOU" if waiting else str(o.get("text", ""))


func hud_target() -> Variant:
	return _to if asset == null else asset.global_position
