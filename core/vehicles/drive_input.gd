class_name DriveInput
extends RefCounted
## What the driver asks of a car this frame. Players fill it from actions and touch controls; tests and
## (later) AI fill it directly.

const TILT_FULL := 4.0 ## m/s² along the screen's x axis, from neutral, for full lock
const TILT_DEAD := 0.07 ## share of full lock ignored: a hand is never quite still
const TILT_NEUTRAL_MAX := 3.0 ## m/s²: held further over than this is taken as steering, not as level

static var tilt_neutral := NAN ## the reading that means straight ahead; NAN: take the next one

var throttle := 0.0 ## 0..1
var brake := 0.0 ## 0..1; reverses once stopped
var steer := 0.0 ## -1 (left) .. 1 (right)
var handbrake := false


static func make(p_throttle: float, p_steer: float = 0.0, p_brake: float = 0.0, p_handbrake: bool = false) -> DriveInput:
	var d := DriveInput.new()
	d.throttle = p_throttle
	d.steer = p_steer
	d.brake = p_brake
	d.handbrake = p_handbrake
	return d


## The way the phone is held now becomes straight ahead (the next accelerometer reading).
static func recalibrate_tilt() -> void:
	tilt_neutral = NAN


## How far right the phone is turned, in m/s². Android gives the accelerometer in screen coordinates (x right,
## y up), so turning the phone right like a steering wheel makes x negative. Pure.
static func tilt_reading(a: Vector3) -> float:
	return -a.x


## Steering (-1..1) for a tilt reading against the neutral one. Pure.
static func tilt_steer(reading: float, neutral: float) -> float:
	var v := clampf((reading - neutral) / TILT_FULL, -1.0, 1.0)
	return signf(v) * maxf(0.0, absf(v) - TILT_DEAD) / (1.0 - TILT_DEAD)


## Keyboard / gamepad actions (core/input/input_setup.gd), merged with the touch controls and, if enabled,
## tilt steering. The strongest source wins.
static func from_player(touch: TouchControls = null, tilt: bool = false) -> DriveInput:
	var d := DriveInput.new()
	d.throttle = Input.get_action_strength("accelerate")
	d.brake = Input.get_action_strength("brake")
	d.steer = Input.get_axis("steer_left", "steer_right")
	d.handbrake = Input.is_action_pressed("handbrake")
	if touch != null and touch.visible:
		if touch.gas:
			d.throttle = 1.0
		if touch.brake:
			d.brake = 1.0
		d.handbrake = d.handbrake or touch.drift
		if absf(touch.steer) > absf(d.steer):
			d.steer = touch.steer
	if tilt:
		var a := Input.get_accelerometer()
		if a != Vector3.ZERO:
			if is_nan(tilt_neutral):
				tilt_neutral = clampf(tilt_reading(a), -TILT_NEUTRAL_MAX, TILT_NEUTRAL_MAX)
			var tilted := tilt_steer(tilt_reading(a), tilt_neutral)
			if absf(tilted) > absf(d.steer):
				d.steer = tilted
	d.steer = clampf(d.steer, -1.0, 1.0)
	return d


## On foot: where the player wants to walk (x east, y south; length 0..1) from keys, stick and touch.
static func walk_from_player(touch: TouchControls = null) -> Vector2:
	var v := Vector2(Input.get_axis("steer_left", "steer_right"),
			clampf(Input.get_axis("accelerate", "brake") + Input.get_axis("move_up", "move_down"), -1.0, 1.0))
	if touch != null and touch.visible and touch.stick.length() > v.length():
		v = touch.stick
	return v.limit_length(1.0)
