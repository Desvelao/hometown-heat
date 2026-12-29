class_name Lockpick
extends RefCounted
## The lock picking puzzle (setting `lockpicking`): each pin has a marker bouncing up and down; tap a pin while its
## marker is in its zone to set it. A wrong tap breaks a pick and unsets the pins. Pure; randomness
## is passed in.

const MAX_PINS := 6
const PICKS := 3

var difficulty: int
var zones: Array[float] = [] ## centre of each pin's zone, 0..1
var sizes: Array[float] = [] ## half height of each zone
var speeds: Array[float] = [] ## markers per second
var phases: Array[float] = []
var set_pins: Array[bool] = []
var _t := 0.0
var _left: float
var _picks := PICKS


func _init(p_difficulty: int, rng: RandomNumberGenerator) -> void:
	difficulty = maxi(p_difficulty, 0)
	for i in pins():
		zones.append(rng.randf_range(0.2, 0.8))
		sizes.append(maxf(0.07, 0.16 - 0.015 * difficulty))
		speeds.append(rng.randf_range(0.45, 0.7) + 0.08 * difficulty)
		phases.append(rng.randf())
		set_pins.append(false)
	_left = time_limit()


func pins() -> int:
	return mini(2 + difficulty, MAX_PINS)


func time_limit() -> float:
	return maxf(12.0, 30.0 - 3.0 * difficulty)


func time_left() -> float:
	return maxf(_left, 0.0)


func picks_left() -> int:
	return _picks


## Marker height of pin `i`, 0..1 (a triangle wave).
func marker(i: int) -> float:
	var x := fposmod(phases[i] + _t * speeds[i], 1.0)
	return 1.0 - absf(2.0 * x - 1.0)


func in_zone(i: int) -> bool:
	return absf(marker(i) - zones[i]) <= sizes[i]


## Taps pin `i`: true if it was set. A tap outside the zone breaks a pick and unsets every pin.
func tap(i: int) -> bool:
	if solved() or failed() or i < 0 or i >= set_pins.size() or set_pins[i]:
		return false
	if in_zone(i):
		set_pins[i] = true
		return true
	_picks -= 1
	set_pins.fill(false)
	return false


func tick(dt: float) -> void:
	if not solved():
		_t += dt
		_left -= dt


func solved() -> bool:
	return not set_pins.has(false)


func failed() -> bool:
	return not solved() and (_left <= 0.0 or _picks <= 0)
