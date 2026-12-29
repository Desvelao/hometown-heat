class_name SafeCrack
extends RefCounted
## The safe cracking puzzle (setting `lockpicking`): turn the dial, feel the warmth rise near the current number
## and press SET. Pure; randomness is passed in.

const SIZE := 100 ## dial numbers 0..99
const TRIES := 3
const PENALTY := 2.0 ## seconds lost per wrong number
const TOLERANCE := 1 ## how far from the number still counts
const WARM_RANGE := 25.0 ## numbers away at which warmth reaches 0

var difficulty: int
var combo: Array[int] = []
var entered := 0 ## numbers locked in so far
var value := 0 ## the dial now
var _left: float
var _tries := TRIES


func _init(p_difficulty: int, rng: RandomNumberGenerator) -> void:
	difficulty = maxi(p_difficulty, 0)
	for i in numbers():
		var n := rng.randi_range(0, SIZE - 1)
		while not combo.is_empty() and _distance(n, combo[-1]) < 10:
			n = rng.randi_range(0, SIZE - 1)
		combo.append(n)
	_left = time_limit()


func numbers() -> int:
	return mini(2 + difficulty, 4)


func time_limit() -> float:
	return maxf(15.0, 40.0 - 4.0 * difficulty)


func time_left() -> float:
	return maxf(_left, 0.0)


func tries_left() -> int:
	return _tries


## Which way the dial must turn for the current number: 1 clockwise, -1 counter-clockwise (a visual cue).
func direction() -> int:
	return 1 if entered % 2 == 0 else -1


func turn(v: int) -> void:
	value = posmod(v, SIZE)


static func _distance(a: int, b: int) -> int:
	var d := absi(a - b)
	return mini(d, SIZE - d)


## 0..1: how close the dial is to the current number.
func warmth() -> float:
	if solved():
		return 1.0
	return clampf(1.0 - float(_distance(value, combo[entered])) / WARM_RANGE, 0.0, 1.0)


## Locks the dial's number in: true if right. A wrong one costs a try and time.
func set_number() -> bool:
	if solved() or failed():
		return false
	if _distance(value, combo[entered]) <= TOLERANCE:
		entered += 1
		return true
	_tries -= 1
	_left -= PENALTY
	return false


func tick(dt: float) -> void:
	if not solved():
		_left -= dt


func solved() -> bool:
	return entered >= combo.size()


func failed() -> bool:
	return not solved() and (_left <= 0.0 or _tries <= 0)
