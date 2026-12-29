class_name Drone
extends CharacterBody3D
## A toy quadcopter of the remote missions. It flies above everything but buildings and walls (collision layer 1),
## turns like a car (`input.steer`), moves along its heading (`throttle` forward, `brake` back) and climbs or
## sinks with `climb` (-1..1). Cars, people and traffic ignore it.

const YAW_RATE := 2.4 ## rad/s
const SHOT_LAYER := 8

signal crashed

var input := DriveInput.new()
var climb := 0.0
var heading := 0.0
var health := 30.0
var wrecked := false
var top_speed := RemoteSession.DRONE_SPEED
var fragile := false ## free roam: flying into walls damages it (mission drones shrug it off)
var _rotors: Array[MeshInstance3D] = []


func _ready() -> void:
	collision_layer = SHOT_LAYER
	collision_mask = 1
	motion_mode = MOTION_MODE_FLOATING
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.5
	shape.shape = sphere
	add_child(shape)
	add_child(_part(Vector3(0.7, 0.18, 0.7), Vector3.ZERO, Color("#2d3039")))
	add_child(_part(Vector3(0.2, 0.12, 0.3), Vector3(0.0, 0.0, -0.45), Color("#ff2d55")))
	for corner in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		var arm := Vector3(corner.x * 0.55, 0.1, corner.y * 0.55)
		var rotor := _part(Vector3(0.7, 0.03, 0.12), arm, Color("#f4f4f4"))
		_rotors.append(rotor)
		add_child(rotor)


static func _part(size: Vector3, at: Vector3, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mat := ShaderMaterial.new()
	mat.shader = Car.TOON_SHADER
	mat.set_shader_parameter("albedo", color)
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = mat
	m.position = at
	return m


func place(at: Vector3, p_heading: float) -> void:
	global_position = at
	heading = p_heading
	rotation = Vector3(0.0, heading, 0.0)
	velocity = Vector3.ZERO
	reset_physics_interpolation()


func speed() -> float:
	return Vector3(velocity.x, 0.0, velocity.z).length()


func damage(amount: float) -> void:
	if wrecked or amount <= 0.0:
		return
	health -= amount
	if health <= 0.0:
		wrecked = true
		visible = false
		set_physics_process(false)
		crashed.emit()


func _physics_process(dt: float) -> void:
	heading -= input.steer * YAW_RATE * dt
	var forward := Vector2(-sin(heading), -cos(heading))
	var wish := forward * (input.throttle - input.brake)
	var r := RemoteSession.drone_step(velocity, wish, climb, global_position.y, dt, top_speed)
	velocity = r[0]
	var before := velocity
	move_and_slide()
	if fragile:
		for i in get_slide_collision_count():
			damage(Car.damage_for(-before.dot(get_slide_collision(i).get_normal())))
	rotation = Vector3(0.0, heading, 0.0)
	for rotor in _rotors:
		rotor.rotation.y += 40.0 * dt
