class_name DroneReconObjective
extends "res://core/missions/objectives/remote_objective.gd"
## "drone_recon": fly the drone over each of `count` spots (within 25 m, at least 5 m up) and hold it there for
## `seconds` to scout it. With `guards`, an armed watcher at each spot shoots the drone down when it comes
## low and close.

const SCAN_RANGE := 25.0
const SCAN_HEIGHT := 5.0
const GUARD_RANGE := 30.0
const GUARD_HEIGHT := 12.0
const GUARD_DPS := 6.0

var spots: Array[Vector3] = []
var _progress := 0.0
var _spot_marks: Array[MissionMarker] = []
var _watchers: Array[Pedestrian] = []
var _warned := false


func kind() -> String:
	return "drone"


func start() -> void:
	super()
	if failure != "":
		return
	spots = Places.resolve_many(o.get("place", {}), int(o.get("count", 2)), md.context(me().global_position))
	_keep_spots_in_reach()
	if spots.is_empty():
		fail("NO PLACE FOR THIS JOB HERE")
		return
	for s in spots:
		_spot_marks.append(mark(s, SCAN_RANGE * 0.4, ""))
		if o.get("guards", false):
			var w := spawn_thug("Watcher", Places.roadside(md.graph, s) + Vector3.UP * 0.4, "pistol")
			_watchers.append(w)
	target = spots[0]


## A drone flies over anything, so only the straight line counts: spots out of radio range are swapped for road
## points inside it.
func _keep_spots_in_reach() -> void:
	var from: Vector3 = me().global_position
	var count := int(o.get("count", 2))
	spots.assign(spots.filter(func(s): return flat_distance(from, s) <= reach()))
	if spots.size() >= count:
		return
	var points := Places.road_samples(md.graph, from, reach())
	var r := ring()
	while spots.size() < count:
		var spot = Places.pick_in_ring(points, from, r[0], r[1], md.rng, spots)
		if spot == null:
			return
		spots.append(spot)


func seconds() -> float:
	return float(o.get("seconds", 3.0))


## The drone counts as scouting a spot: close enough and high enough.
static func scouting(drone_pos: Vector3, spot: Vector3) -> bool:
	return Vector2(drone_pos.x - spot.x, drone_pos.z - spot.z).length() <= SCAN_RANGE and drone_pos.y >= SCAN_HEIGHT


func _nearest() -> int:
	var best := 0
	var best_d := INF
	for i in spots.size():
		var d := flat_distance(toy.global_position, spots[i])
		if d < best_d:
			best_d = d
			best = i
	return best


func update_toy(dt: float) -> void:
	if spots.is_empty():
		return
	var drone := toy as Drone
	for w in _watchers:
		if is_instance_valid(w) and not w.knocked and flat_distance(w.global_position, drone.global_position) < GUARD_RANGE \
				and drone.global_position.y < GUARD_HEIGHT:
			drone.damage(GUARD_DPS * dt)
			if not _warned:
				_warned = true
				md.world.hud.toast(tr("THEY SPOTTED THE DRONE! FLY HIGHER"), 2.5)
	var i := _nearest()
	target = spots[i]
	_progress = Objectives.wait_progress(_progress, scouting(drone.global_position, spots[i]), dt)
	if _progress < seconds():
		return
	_progress = 0.0
	Sfx.ui(md, "pickup")
	spots.remove_at(i)
	var m: MissionMarker = _spot_marks.pop_at(i)
	markers.erase(m)
	m.queue_free()
	if spots.is_empty():
		done = true


func hud_text() -> String:
	if spots.is_empty():
		return super()
	return tr("%s  (%d LEFT, SCANNING %d%%)") % [super(), spots.size(), int(clampf(_progress / seconds(), 0.0, 1.0) * 100.0)]
