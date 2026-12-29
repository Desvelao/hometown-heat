extends "res://core/missions/objectives/remote_objective.gd"
## "rc_bomb": drive the armed RC car up to the target at `place` and blow it up (HORN, or by crashing it: it burns
## and goes off). `targets`: "car" (default; a parked car) or "thugs" (`count` guards). `radius` metres around
## the blast is what counts; the explosion wrecks the car and knocks the guards down.

var target_car: Car
var guards: Array[Pedestrian] = []


func armed() -> bool:
	return true


func start() -> void:
	super()
	if failure != "":
		return
	keep_in_reach()
	if str(o.get("targets", "car")) == "thugs":
		var at := Places.roadside(md.graph, target if raw == Vector3.INF else raw)
		for i in maxi(1, int(o.get("count", 2))):
			var thug := spawn_thug("Guard%d" % i, at + Vector3(float(i) * 1.6, 0.4, 0.0), "pistol")
			guards.append(thug)
			mark_on(thug)
	else:
		target_car = park_car("BombTarget", "sedan")
		owned.append(target_car)
		mark_on(target_car)


func blast_radius() -> float:
	return float(o.get("radius", RC_RADIUS))


const RC_RADIUS := 6.0


func _targets_near(at: Vector3) -> bool:
	if target_car != null:
		return is_instance_valid(target_car) and flat_distance(at, target_car.global_position) <= blast_radius()
	for g in guards:
		if is_instance_valid(g) and flat_distance(at, g.global_position) <= blast_radius():
			return true
	return false


func update_toy(_dt: float) -> void:
	if not toy_wrecked():
		return
	if not _targets_near(toy.global_position):
		fail("YOU MISSED THE TARGET")
		return
	if target_car != null:
		target_car.damage(target_car.def.toughness * 2.0)
	else:
		for g in guards:
			if is_instance_valid(g) and not g.knocked:
				g.knock_down((g.global_position - toy.global_position).normalized() * 8.0)
	done = true


func hud_target() -> Variant:
	if target_car != null and is_instance_valid(target_car):
		return target_car.global_position
	for g in guards:
		if is_instance_valid(g) and not g.knocked:
			return g.global_position
	return target


func cars() -> Array[Car]:
	return []
