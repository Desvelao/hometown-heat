class_name DayNight
extends RefCounted
## The game clock: a full day every DAY_SECONDS of play. Pure: the scene applies the
## light, sky and the global "night" shader value it gives.

const DAY_SECONDS := 24.0 * 60.0 ## a game day lasts 24 real minutes
const DAY_SKY := Color("#9fc6e0")
const NIGHT_SKY := Color("#141a33")
const DUSK := Color("#ffb070")
const MOON := Color("#8fa4ff")

var hour := 10.0 ## 0..24


func advance(dt: float) -> void:
	hour = fmod(hour + dt * 24.0 / DAY_SECONDS, 24.0)


## 0 in full day (7:00-18:00), 1 in full night (21:00-5:00), ramps at dusk and dawn.
static func night_at(h: float) -> float:
	if h >= 7.0 and h <= 18.0:
		return 0.0
	if h >= 21.0 or h <= 5.0:
		return 1.0
	if h > 18.0:
		return (h - 18.0) / 3.0
	return 1.0 - (h - 5.0) / 2.0


func night() -> float:
	return night_at(hour)


func sun_energy() -> float:
	return lerpf(1.0, 0.45, night())


func sun_color() -> Color:
	var n := night()
	var dusk := 1.0 - absf(n - 0.5) * 2.0 if n > 0.0 and n < 1.0 else 0.0
	return Color.WHITE.lerp(MOON, n).lerp(DUSK, dusk * 0.6)


func sky_color() -> Color:
	return DAY_SKY.lerp(NIGHT_SKY, night())


## Sun (or moon) direction: it swings across the sky by day (8 degrees an hour, 06:00 to 18:00) and the moon
## swings back by night, so the light never jumps.
func sun_rotation() -> Vector3:
	var since := fposmod(hour - 6.0, 24.0) # hours since 06:00
	var swing := since - 6.0 if since <= 12.0 else 18.0 - since # -6 .. 6 .. -6
	return Vector3(-55.0, 30.0 + swing * 8.0, 0.0)


func clock_text() -> String:
	return "%02d:%02d" % [int(hour), int(fmod(hour, 1.0) * 60.0)]
