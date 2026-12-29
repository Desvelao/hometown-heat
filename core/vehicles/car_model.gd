class_name CarModel
extends RefCounted
## Arcade car handling on the ground plane, without nodes (unit-tested in tests/unit/test_car_model.gd).
## velocity is [x, z] in m/s; heading is Godot's rotation.y (0 faces -z, positive turns left).
##
## Each step turns the car first and then splits the old velocity along the new heading: the part that
## no longer lines up is a sideways slide, which `grip` kills quickly and the handbrake's `drift_grip`
## lets live, so drifts come out of the same rule as normal cornering.

const ROLL_DRAG := 2.5 ## m/s² when coasting
const HANDBRAKE_DRAG := 6.0 ## m/s² while the handbrake is held
const DRIFT_SLIDE := 3.0 ## m/s of sideways speed that counts as drifting
const STEER_FULL_AT := 6.0 ## m/s: below this, steering fades out (no turning on the spot)
const HANDBRAKE_STEER := 1.35 ## extra turn rate on the handbrake

var def: VehicleDef
var velocity := Vector2.ZERO
var heading := 0.0
var airborne := false
var grip_scale := 1.0 ## weather: wet roads grip less (Weather.grip_mult)
var tyres_popped := false ## spike strip: less grip and a lower top speed until repaired


func _init(p_def: VehicleDef = null) -> void:
	def = p_def


func forward() -> Vector2:
	return Vector2(-sin(heading), -cos(heading))


func right() -> Vector2:
	return Vector2(cos(heading), -sin(heading))


func forward_speed() -> float:
	return velocity.dot(forward())


func lateral_speed() -> float:
	return velocity.dot(right())


func speed() -> float:
	return velocity.length()


func is_drifting() -> bool:
	return not airborne and absf(lateral_speed()) > DRIFT_SLIDE


func step(inp: DriveInput, dt: float) -> void:
	if airborne:
		return # no grip in the air: keep the momentum, gravity is the body's job
	var fwd := forward_speed()

	# Steering needs speed, softens near top speed and flips when reversing.
	var moving := clampf(absf(fwd) / STEER_FULL_AT, 0.0, 1.0)
	var fast := lerpf(1.0, 0.6, clampf(absf(fwd) / def.max_speed, 0.0, 1.0))
	var yaw := -inp.steer * def.steer * moving * fast * signf(fwd)
	if inp.handbrake:
		yaw *= HANDBRAKE_STEER
	heading = wrapf(heading + yaw * dt, -PI, PI)

	fwd = velocity.dot(forward())
	var lat := velocity.dot(right())

	if inp.throttle > 0.0 and fwd < -0.5:
		fwd = move_toward(fwd, 0.0, def.brake * inp.throttle * dt)
	elif inp.throttle > 0.0:
		var top := def.max_speed * (0.45 if tyres_popped else 1.0)
		var taper := 1.0 - 0.7 * clampf(fwd / top, 0.0, 1.0)
		fwd = minf(fwd + def.accel * taper * inp.throttle * dt, top)
	if inp.brake > 0.0 and fwd > 0.5:
		fwd = move_toward(fwd, 0.0, def.brake * lerpf(1.0, grip_scale, 0.5) * inp.brake * dt)
	elif inp.brake > 0.0 and inp.throttle == 0.0:
		fwd = maxf(fwd - def.accel * 0.6 * inp.brake * dt, -def.reverse_speed)
	if inp.throttle == 0.0 and inp.brake == 0.0:
		fwd = move_toward(fwd, 0.0, ROLL_DRAG * dt)
	if inp.handbrake:
		fwd = move_toward(fwd, 0.0, HANDBRAKE_DRAG * dt)

	var grip := def.drift_grip if inp.handbrake else def.grip
	lat *= exp(-grip * grip_scale * (0.4 if tyres_popped else 1.0) * dt)
	velocity = forward() * fwd + right() * lat
