class_name Ambience
extends RefCounted
## Background sound by area and time: a traffic hum where the city is busy,
## a crowd murmur in the centre by day, crickets and quiet at night, near silence in industrial areas at
## night. Pure: Sfx asks for the levels and fades its loops towards them.

const LOOPS := ["amb_traffic", "amb_crowd", "amb_night"]
const TOP_DB := -8.0 ## the loudest any of them gets
const FADE := 1.5 ## per second, in 0..1 units


## Loudness 0..1 of each loop for an area (`density`, `industrial` from CityPackage.density_near, 0..1)
## at a `night` value (DayNight, 0 day .. 1 night).
static func amounts(density: float, industrial: float, night: float) -> Dictionary:
	var d := clampf(density, 0.0, 1.0)
	var ind := clampf(industrial, 0.0, 1.0)
	var n := clampf(night, 0.0, 1.0)
	var empty := ind * n # industrial at night: nobody there
	var traffic := (0.25 + 0.75 * d) * (1.0 - 0.6 * n) * (1.0 - 0.9 * empty)
	var crowd := d * (1.0 - ind) * (1.0 - 0.85 * n)
	var quiet := n * (1.0 - 0.6 * d) * (1.0 - 0.7 * ind)
	return {"amb_traffic": traffic, "amb_crowd": crowd, "amb_night": quiet}


## Volume in dB for a 0..1 amount: silent at 0, TOP_DB at 1.
static func to_db(amount: float) -> float:
	return -80.0 if amount <= 0.01 else TOP_DB + linear_to_db(clampf(amount, 0.0, 1.0))


## One fade step from `current` towards `target` (both 0..1).
static func approach(current: float, target: float, dt: float) -> float:
	return move_toward(current, target, FADE * dt)
