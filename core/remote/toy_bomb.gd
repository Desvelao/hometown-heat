class_name ToyBomb
extends Node3D
## The drone's bomb: falls and goes off on whatever it lands on.

const GRAVITY := 18.0
const RADIUS := 5.0
const HIT_MASK := 1 | 2 ## buildings and ground, cars

signal exploded(knocked: Array[Pedestrian])

var _speed := 0.0
var _done := false


func _ready() -> void:
	add_child(Drone._part(Vector3(0.3, 0.45, 0.3), Vector3.ZERO, Color("#111111")))


func _physics_process(dt: float) -> void:
	if _done:
		return
	_speed += GRAVITY * dt
	var next := global_position + Vector3.DOWN * _speed * dt
	var hit := get_world_3d().direct_space_state.intersect_ray(
			PhysicsRayQueryParameters3D.create(global_position, next, HIT_MASK))
	if hit.is_empty() and next.y > 0.05:
		global_position = next
		return
	_explode(hit.get("position", Vector3(next.x, 0.05, next.z)))


func _explode(at: Vector3) -> void:
	_done = true
	global_position = at
	visible = false
	Blast.boom(get_parent(), at + Vector3.UP * 3.5)
	Sfx.at(self, "explosion", at)
	exploded.emit(Blast.hurt(get_tree(), at, RADIUS))
	queue_free()
