class_name RemoteSession
extends RefCounted
## One remote-control session (an RC car or a drone): battery, signal and the drone's flight rules. Pure: time and
## input are passed in, so tests are deterministic.

const KINDS := ["rc", "drone"]
const RANGE := {"rc": 90.0, "drone": 140.0} ## metres from the player's body before the signal is gone
const BATTERY := {"rc": 180.0, "drone": 120.0} ## seconds
const FADE_FROM := 0.6 ## the signal starts to weaken past this part of the range
const DRONE_SPEED := 14.0 ## m/s
const DRONE_CLIMB := 6.0 ## m/s
const DRONE_MIN_HEIGHT := 3.0
const DRONE_MAX_HEIGHT := 25.0

var kind := "rc"
var battery := 0.0
var signal_range := 0.0
var capacity := 0.0 ## seconds of a full battery


func _init(p_kind: String = "rc", battery_mult: float = 1.0, range_mult: float = 1.0) -> void:
	kind = p_kind if p_kind in KINDS else "rc"
	capacity = float(BATTERY[kind]) * battery_mult
	battery = capacity
	signal_range = float(RANGE[kind]) * range_mult


## 1 next to the player's body, 0 at the edge of the range and beyond.
func signal_strength(distance: float) -> float:
	var start := signal_range * FADE_FROM
	if distance <= start:
		return 1.0
	return clampf(1.0 - (distance - start) / (signal_range - start), 0.0, 1.0)


func signal_lost(distance: float) -> bool:
	return distance >= signal_range


## Drains the battery; false once it is empty.
func tick(dt: float) -> bool:
	battery = maxf(0.0, battery - dt)
	return battery > 0.0


func battery_fraction() -> float:
	return battery / capacity


## One frame of drone flight. `move` is the horizontal wish (x, z; length up to 1) and `climb` -1..1.
## Returns [velocity: Vector3, height: float] given the current height above the ground.
static func drone_step(velocity: Vector3, move: Vector2, climb: float, height: float, dt: float,
		speed: float = DRONE_SPEED) -> Array:
	var wish := Vector3(move.x, 0.0, move.y).limit_length(1.0) * speed
	var flat := Vector3(velocity.x, 0.0, velocity.z).lerp(wish, 1.0 - exp(-4.0 * dt))
	var vy := clampf(climb, -1.0, 1.0) * DRONE_CLIMB
	var h := clampf(height + vy * dt, DRONE_MIN_HEIGHT, DRONE_MAX_HEIGHT)
	return [Vector3(flat.x, (h - height) / dt if dt > 0.0 else 0.0, flat.z), h]
