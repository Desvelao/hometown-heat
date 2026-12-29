extends ObjectiveHandler
## Base of the remote-control objectives: the player stays where they are (and can be hurt) while an RC car or a
## drone, spawned beside them, is flown from the game scene (`begin_remote`). The scene ends the session when the
## signal or the battery runs out, the toy is destroyed or the player lets go; a remote objective that has not
## passed by then fails with the reason. Subclasses choose `kind()` and fill in `update_toy`.

const REACH := 0.85 ## share of the radio range that targets are kept within
const MIN_SPOT := 30.0 ## metres: a moved target is not put nearer than this

var toy: CharacterBody3D


func kind() -> String:
	return "rc"


## An armed RC car may be blown up with HORN.
func armed() -> bool:
	return false


## How far from the player (straight line) this toy's targets may be. Mission toys are stock.
func reach() -> float:
	return float(RemoteSession.RANGE[kind()]) * REACH


## The distances a target should be at: the place's own road ring where it has one. [min, max]
func ring() -> Array[float]:
	var road: Dictionary = o.get("place", {}).get("road", {})
	return [float(road.get("min", MIN_SPOT)), float(road.get("max", reach()))]


## Moves a target the RC car cannot drive to (out of radio range, or only by leaving it) to a road spot it can.
func keep_in_reach() -> void:
	var from: Vector3 = me().global_position
	var points := Places.reachable_points(md.graph, from, reach())
	if points.any(func(q): return flat_distance(q, target) <= 5.0):
		return
	var r := ring()
	var spot = Places.pick_in_ring(points, from, r[0], r[1], md.rng)
	if spot != null:
		target = spot
		raw = Vector3.INF


func start() -> void:
	if not md.world.has_method("begin_remote"):
		fail("NO REMOTE CONTROL HERE")
		return
	toy = _spawn_toy()
	md.world.begin_remote(toy, kind(), armed())


func _spawn_toy() -> CharacterBody3D:
	var out := ToyFactory.spawn(md, kind(), me().global_position, md.world.on_foot())
	owned.append(out)
	return out


func toy_position() -> Vector3:
	return toy.global_position if is_instance_valid(toy) else me().global_position


func toy_wrecked() -> bool:
	return not is_instance_valid(toy) or (toy is Car and (toy as Car).wrecked) or (toy is Drone and (toy as Drone).wrecked)


func update(dt: float) -> void:
	if is_instance_valid(toy):
		update_toy(dt)
	if done or failure != "":
		return
	if md.world.remote != toy:
		var why: String = md.world.remote_lost
		fail(why if why != "" else "YOU LET GO OF THE TOY")


func update_toy(_dt: float) -> void:
	pass


func hud_target() -> Variant:
	return target if target != Vector3.ZERO else null


func leave() -> void:
	if is_instance_valid(toy):
		if md.world.remote == toy:
			md.world.end_remote()
		toy.queue_free()
	super()
