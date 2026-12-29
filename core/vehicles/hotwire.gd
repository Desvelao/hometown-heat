class_name Hotwire
extends RefCounted
## The hotwiring puzzle (setting `hotwiring`): match every wire to its terminal before time runs out.
## Harder with a car's `security` (VehicleDef): more wires, less time per wire. Pure; randomness is passed in.

const PENALTY := 1.0 ## seconds lost per wrong link
const MAX_WIRES := 5

var security: int
var order: Array[int] = [] ## order[slot] = the wire that belongs on terminal slot `slot`
var linked: Array[bool] = [] ## per wire
var _left: float


func _init(p_security: int, rng: RandomNumberGenerator) -> void:
	security = p_security
	for i in wires():
		order.append(i)
		linked.append(false)
	for i in range(order.size() - 1, 0, -1): # Fisher-Yates
		var j := rng.randi_range(0, i)
		var t := order[i]
		order[i] = order[j]
		order[j] = t
	_left = time_limit()


func wires() -> int:
	return mini(2 + (security + 1) / 2, MAX_WIRES)


func time_limit() -> float:
	return 4.0 * wires() + 5.0 - security


func time_left() -> float:
	return maxf(_left, 0.0)


## Links `wire` to terminal slot `slot`: true if it is the right one. A wrong link costs time.
func link(wire: int, slot: int) -> bool:
	if solved() or failed() or wire < 0 or wire >= linked.size() or slot < 0 or slot >= order.size() or linked[wire]:
		return false
	if order[slot] == wire:
		linked[wire] = true
		return true
	_left -= PENALTY
	return false


func tick(dt: float) -> void:
	if not solved():
		_left -= dt


func solved() -> bool:
	return not linked.has(false)


func failed() -> bool:
	return not solved() and _left <= 0.0
