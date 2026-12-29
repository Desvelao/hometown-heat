class_name PropField
extends Node3D
## The breakable street furniture of one chunk (trees, street lamps, lanterns). Cars ask it after moving: a
## hard enough hit knocks the prop over and takes some of the car's speed, a gentle one stops the car. No
## physics bodies, so people, bullets and police sight are not affected. With `enabled` off (the
## `breakable_props` setting) cars pass through, as if the props were not there.

## Per type: how wide the trunk or pole is (m), the speed (m/s) that knocks it over, the share of speed a car of
## REF_MASS loses doing so, and the seconds it takes to fall.
const KINDS := {
	"tree": {"radius": 0.25, "break_at": 11.0, "loss": 0.45, "fall": 0.7},
	"lamp": {"radius": 0.12, "break_at": 6.0, "loss": 0.25, "fall": 0.45},
	"lantern": {"radius": 0.08, "break_at": 3.0, "loss": 0.1, "fall": 0.35},
}
const REF_MASS := 1400.0
const CELL := 8.0 ## m, the lookup grid
const DEBRIS_TIME := 8.0 ## seconds a fallen prop stays
const HIGH := 2.5 ## a car above this (on a bridge, jumping) passes over

static var enabled := true

var _cells := {} ## Vector2i -> Array of {type, pos: Vector2, radius, mesh: MultiMeshInstance3D, index, broken}


## Pure: what hitting a `type` at `speed` m/s with a car of `mass` kg does: {breaks, keep (share of speed)}.
static func outcome(type: String, speed: float, mass: float) -> Dictionary:
	var kind: Dictionary = KINDS[type]
	if speed < float(kind["break_at"]):
		return {"breaks": false, "keep": 0.0}
	var loss := float(kind["loss"]) * clampf(REF_MASS / maxf(mass, 1.0), 0.3, 1.3) # a bus barely notices
	return {"breaks": true, "keep": 1.0 - loss}


## Takes prop `index` of `type`, drawn by instance `index` of `mesh` and lit by the same one of `pool`.
func add(type: String, pos: Vector2, size: float, mesh: MultiMeshInstance3D, index: int,
		pool: MultiMeshInstance3D = null) -> void:
	_cells.get_or_add(_cell(pos), []).append({"type": type, "pos": pos, "radius": float(KINDS[type]["radius"]) * size,
			"mesh": mesh, "index": index, "pool": pool, "broken": false})


func _enter_tree() -> void:
	add_to_group("prop_fields")


static func _cell(p: Vector2) -> Vector2i:
	return Vector2i((p / CELL).floor())


## Resolves `car` against the props it overlaps. Returns how many it knocked over.
func check(car: Car) -> int:
	if not enabled or car.global_position.y > HIGH:
		return 0
	var half := Vector2(car.def.size.x, car.def.size.z) / 2.0
	var reach := half.length() + 1.0
	var centre := Vector2(car.global_position.x, car.global_position.z)
	var low := _cell(centre - Vector2(reach, reach))
	var high := _cell(centre + Vector2(reach, reach))
	var broken := 0
	for x in range(low.x, high.x + 1):
		for y in range(low.y, high.y + 1):
			for prop in _cells.get(Vector2i(x, y), []):
				if not prop["broken"] and _hit(car, prop, half):
					broken += 1
	return broken


## True if the car knocked `prop` over.
func _hit(car: Car, prop: Dictionary, half: Vector2) -> bool:
	var rel: Vector2 = prop["pos"] - Vector2(car.global_position.x, car.global_position.z)
	var forward := car.model.forward()
	var right := car.model.right()
	var ahead := rel.dot(forward)
	var across := rel.dot(right)
	var deep_ahead: float = half.y + float(prop["radius"]) - absf(ahead)
	var deep_across: float = half.x + float(prop["radius"]) - absf(across)
	if deep_ahead <= 0.0 or deep_across <= 0.0 or car.model.velocity.dot(rel) <= 0.0:
		return false # apart, or already moving away
	var speed := car.model.speed()
	var result := outcome(prop["type"], speed, car.def.mass)
	if result["breaks"]:
		var direction := car.model.velocity.normalized()
		car.model.velocity *= float(result["keep"])
		_fell(prop, direction)
		Sfx.at(car, Sfx.impact_sound(speed * 0.6)[0], car.global_position)
		return true
	# Too slow: out of the prop by the shortest way, and no more speed into it.
	var normal := forward * signf(ahead) if deep_ahead < deep_across else right * signf(across)
	var push := normal * minf(deep_ahead, deep_across)
	car.global_position -= Vector3(push.x, 0.0, push.y)
	car.model.velocity -= normal * maxf(0.0, car.model.velocity.dot(normal))
	return false


## Hides the standing instance and drops a copy of it the way the car was going.
func _fell(prop: Dictionary, direction: Vector2) -> void:
	prop["broken"] = true
	var pool: MultiMeshInstance3D = prop["pool"]
	if pool != null: # its light goes out
		pool.multimesh.set_instance_transform(prop["index"], Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
	var source: MultiMeshInstance3D = prop["mesh"]
	if source == null:
		return
	var at := source.multimesh.get_instance_transform(prop["index"])
	at.origin = Vector3(prop["pos"].x, 0.0, prop["pos"].y) # the headless renderer keeps no instance data
	source.multimesh.set_instance_transform(prop["index"], Transform3D(Basis.from_scale(Vector3.ZERO), at.origin))
	var debris := MeshInstance3D.new()
	debris.name = "Debris"
	debris.mesh = source.multimesh.mesh
	if source.multimesh.use_custom_data: # a lantern's ball takes its colour from the instance: give the copy its own
		var color := source.multimesh.get_instance_custom_data(prop["index"])
		debris.set_surface_override_material(debris.mesh.get_surface_count() - 1, PropBuilder._material(color, 0.05, true))
	debris.transform = at
	add_child(debris)
	var axis := Vector3.UP.cross(Vector3(direction.x, 0.0, direction.y)).normalized()
	var start := at.basis
	var tween := debris.create_tween()
	tween.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS) # physics interpolation smooths it
	tween.tween_method(func(angle: float): debris.basis = Basis(axis, angle) * start,
			0.0, deg_to_rad(86.0), float(KINDS[prop["type"]]["fall"])).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tween.tween_interval(DEBRIS_TIME)
	tween.tween_callback(debris.queue_free)
