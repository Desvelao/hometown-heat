class_name Combat
extends RefCounted
## Shooting and punching. Pure target picking (unit-tested) and the shot itself: a ray against buildings,
## cars and people, damage on what it hits, and a comic tracer / "POW!".

const CONE := deg_to_rad(40.0) ## auto-aim half angle around where the shooter faces
const RAY_MASK := 1 | 2 | 4 ## buildings and ground, cars, people


## Index of the best target in `positions` for a shooter at `from` facing `facing` (radians, rotation.y):
## inside the cone (half angle `cone`, radians: the aim assist setting) and range, nearest first. -1 if none.
## Pure.
static func pick_target(from: Vector3, facing: float, positions: Array, range_m: float, cone: float = CONE) -> int:
	var fwd := Vector2(-sin(facing), -cos(facing))
	var best := -1
	var best_d := INF
	for i in positions.size():
		var p: Vector3 = positions[i]
		var rel := Vector2(p.x - from.x, p.z - from.z)
		var d := rel.length()
		if d > range_m or d < 0.05:
			continue
		if absf(fwd.angle_to(rel)) > cone:
			continue
		if d < best_d:
			best = i
			best_d = d
	return best


## Fires `weapon` from `shooter` (a Pedestrian) at `target` (a Node3D, or null: straight ahead). Returns what
## was hit (a Pedestrian, a Car, or null). `rng` decides misses. Damage is applied here. `soft`: nothing is
## hurt (people tumble and get up, cars are left alone); toys with the "splash" effect are always soft.
static func fire(shooter: Node3D, weapon: WeaponDef, target: Node3D, rng: RandomNumberGenerator, soft: bool = false) -> Object:
	soft = soft or weapon.effect == "splash"
	var from := shooter.global_position + Vector3.UP * 1.2
	var facing := shooter.rotation.y
	var aim := from + Vector3(-sin(facing), 0.0, -cos(facing)) * weapon.range_m
	if target != null:
		aim = target.global_position + Vector3.UP * 1.0
		if rng.randf() > weapon.accuracy:
			aim += Vector3(rng.randf_range(-1.5, 1.5), rng.randf_range(0.5, 1.5), rng.randf_range(-1.5, 1.5))
	if weapon.melee:
		if target != null and target.global_position.distance_to(shooter.global_position) <= weapon.range_m + 0.3:
			_hurt(target, weapon.damage, shooter, soft)
			_pow(shooter, target.global_position + Vector3.UP * 1.8, "BOP!" if soft else "POW!")
			Sfx.at(shooter, "punch", target.global_position)
			return target
		return null
	var snd := Sfx.find(shooter)
	if snd != null:
		snd.play_at("shot_" + weapon.id if snd.defs.has("shot_" + weapon.id) else "shot", from)
	var space := shooter.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, from + (aim - from).normalized() * weapon.range_m, RAY_MASK)
	q.exclude = [shooter.get_rid()]
	var hit := space.intersect_ray(q)
	var end := from + (aim - from).normalized() * weapon.range_m
	var victim: Object = null
	if not hit.is_empty():
		end = hit["position"]
		victim = hit["collider"]
		_hurt(victim, weapon.damage, shooter, soft)
	_tracer(shooter, from, end, weapon.pow_text if weapon.pow_text != "" else "BANG!", soft)
	return victim


static func _hurt(victim: Object, damage: float, by: Node3D, soft: bool = false) -> void:
	if soft:
		if victim is Pedestrian and not victim.knocked:
			var away: Vector3 = victim.global_position - by.global_position
			away.y = 0.0
			victim.tumble(away.normalized() * 3.0)
		return
	if victim is Pedestrian:
		victim.hurt(damage, by.global_position)
	elif victim is Car:
		victim.damage(damage * 0.4)
	elif victim is Drone and victim.fragile:
		victim.damage(damage)


static func _tracer(owner: Node3D, a: Vector3, b: Vector3, word: String = "BANG!", soft: bool = false) -> void:
	var mi := MeshInstance3D.new()
	var mesh := ImmediateMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color("#5fd0ff") if soft else Color("#ffd400")
	mesh.surface_begin(Mesh.PRIMITIVE_LINES, mat)
	mesh.surface_add_vertex(a)
	mesh.surface_add_vertex(b)
	mesh.surface_end()
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fx_parent(owner).add_child(mi)
	_pow(owner, a, word)
	owner.get_tree().create_timer(0.07).timeout.connect(mi.queue_free)


static func _pow(owner: Node3D, at: Vector3, text: String) -> void:
	var l := Label3D.new()
	l.text = text
	l.font = PropBuilder.FONT
	l.font_size = 70
	l.outline_size = 22
	l.modulate = Color("#ffd400")
	l.outline_modulate = Color("#111111")
	l.pixel_size = 0.02
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	_fx_parent(owner).add_child(l)
	l.global_position = at + Vector3.UP * 0.8
	l.reset_physics_interpolation()
	owner.get_tree().create_timer(0.25).timeout.connect(l.queue_free)


## Where short-lived effects go: the running scene, or (headless tests) next to the shooter.
static func _fx_parent(owner: Node3D) -> Node:
	var scene := owner.get_tree().current_scene
	return scene if scene != null else owner.get_parent()
