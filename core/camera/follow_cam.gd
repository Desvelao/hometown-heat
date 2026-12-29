class_name FollowCam
extends Camera3D
## 3/4 top-down camera with a fixed north-up view: follows the car with smoothing, looks ahead in the
## direction of travel and rises with speed so fast driving shows more road.

@export var pitch_deg := 76.0
@export var base_height := 42.0
@export var height_per_speed := 0.6 ## extra metres per m/s
@export var look_ahead := 0.6 ## seconds of travel to look ahead

var target: CharacterBody3D ## the car being driven, or the player on foot
var _focus := Vector3.ZERO
var _height := 0.0


func _ready() -> void:
	fov = 50.0
	far = 600.0


func snap() -> void:
	if target == null:
		return
	_focus = target.global_position
	_height = base_height
	_apply()
	reset_physics_interpolation()


func _physics_process(dt: float) -> void:
	if target == null:
		return
	var v := Vector3(target.velocity.x, 0.0, target.velocity.z)
	var want := target.global_position + v * look_ahead
	_focus = _focus.lerp(want, 1.0 - exp(-5.0 * dt))
	_height = lerpf(_height, base_height + v.length() * height_per_speed, 1.0 - exp(-1.5 * dt))
	_apply()


func _apply() -> void:
	var back := _height / tan(deg_to_rad(pitch_deg))
	global_position = _focus + Vector3(0.0, _height, back)
	look_at(_focus, Vector3.UP)
	# Buildings in front of this point fade (core/city/building.gdshader).
	RenderingServer.global_shader_parameter_set("occlusion_focus", target.global_position + Vector3.UP)
