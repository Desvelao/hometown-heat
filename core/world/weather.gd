class_name Weather
extends RefCounted
## Weather: clear, cloudy, rain, storm or fog, changing every few game hours. Pure: the scene
## reads the blended values and applies light, fog, rain and the shaders' "wet". `enabled` false keeps the sky clear
## (setting `weather`); `gameplay` false keeps the weather cosmetic (setting `weather_gameplay`): the gameplay
## multipliers then stay at 1.

const KINDS := ["clear", "cloudy", "rain", "storm", "fog"]
## Per kind: wet road 0..1, rain 0..1, fog 0..1, sun share, sky grey 0..1, and the gameplay multipliers
## (grip of tyres, share of traffic and people out, how far police see).
const DATA := {
	"clear": {"wet": 0.0, "rain": 0.0, "fog": 0.0, "sun": 1.0, "grey": 0.0, "grip": 1.0, "traffic": 1.0, "sight": 1.0},
	"cloudy": {"wet": 0.0, "rain": 0.0, "fog": 0.0, "sun": 0.8, "grey": 0.35, "grip": 1.0, "traffic": 1.0, "sight": 1.0},
	"rain": {"wet": 0.8, "rain": 0.6, "fog": 0.15, "sun": 0.6, "grey": 0.6, "grip": 0.72, "traffic": 0.75, "sight": 0.8},
	"storm": {"wet": 1.0, "rain": 1.0, "fog": 0.3, "sun": 0.4, "grey": 0.85, "grip": 0.55, "traffic": 0.5, "sight": 0.6},
	"fog": {"wet": 0.3, "rain": 0.0, "fog": 0.8, "sun": 0.75, "grey": 0.5, "grip": 0.9, "traffic": 0.85, "sight": 0.5},
}
## Weight of the next kind after each one (clear is the most likely; storms come after rain).
const NEXT := {
	"clear": {"clear": 0.0, "cloudy": 6.0, "fog": 1.0, "rain": 0.5, "storm": 0.0},
	"cloudy": {"clear": 5.0, "cloudy": 0.0, "fog": 1.0, "rain": 3.0, "storm": 0.3},
	"rain": {"clear": 1.0, "cloudy": 4.0, "fog": 0.5, "rain": 0.0, "storm": 1.5},
	"storm": {"clear": 0.0, "cloudy": 2.0, "fog": 0.0, "rain": 4.0, "storm": 0.0},
	"fog": {"clear": 4.0, "cloudy": 3.0, "fog": 0.0, "rain": 1.0, "storm": 0.0},
}
const MIN_HOURS := 2.0 ## game hours a kind lasts
const MAX_HOURS := 6.0
const BLEND_SECONDS := 20.0 ## real seconds to fade from one kind to the next
const FOG_NIGHT := 1.6 ## fog is this much likelier at night

var enabled := true
var gameplay := true
var kind := "clear"
var previous := "clear"
var blend := 1.0 ## 0 still the previous kind .. 1 fully the current one
var time_left := 0.0 ## real seconds until the next change


## Moves on `dt` real seconds. `night` (0..1) makes fog likelier. A change picks the next kind with `rng`.
func advance(dt: float, rng: RandomNumberGenerator, night: float = 0.0) -> void:
	if not enabled:
		if kind != "clear":
			_change("clear")
		blend = minf(1.0, blend + dt / BLEND_SECONDS)
		return
	blend = minf(1.0, blend + dt / BLEND_SECONDS)
	time_left -= dt
	if time_left <= 0.0:
		_change(pick_next(kind, rng, night))
		time_left = rng.randf_range(MIN_HOURS, MAX_HOURS) * DayNight.DAY_SECONDS / 24.0


## Changes to `next` at once, for as long as a kind can last (developer tools).
func force(next: String) -> void:
	if not KINDS.has(next):
		return
	_change(next)
	blend = 1.0
	time_left = MAX_HOURS * DayNight.DAY_SECONDS / 24.0


## The next kind after `from`, by weight. Pure.
static func pick_next(from: String, rng: RandomNumberGenerator, night: float = 0.0) -> String:
	var weights: Dictionary = NEXT[from]
	var total := 0.0
	for k in KINDS:
		total += _weight(weights, k, night)
	var r := rng.randf() * total
	for k in KINDS:
		r -= _weight(weights, k, night)
		if r <= 0.0 and _weight(weights, k, night) > 0.0:
			return k
	return "clear"


static func _weight(weights: Dictionary, k: String, night: float) -> float:
	var w := float(weights.get(k, 0.0))
	return w * lerpf(1.0, FOG_NIGHT, night) if k == "fog" else w


func _change(next: String) -> void:
	previous = kind
	kind = next
	blend = 0.0


func _mix(key: String) -> float:
	return lerpf(float(DATA[previous][key]), float(DATA[kind][key]), blend)


func wetness() -> float:
	return _mix("wet")


func rain_amount() -> float:
	return _mix("rain")


func fog_amount() -> float:
	return _mix("fog")


## Share of the sun's light.
func sun_factor() -> float:
	return _mix("sun")


## 0 blue sky .. 1 grey sky.
func grey() -> float:
	return _mix("grey")


func is_raining() -> bool:
	return rain_amount() > 0.05


func is_stormy() -> bool:
	return kind == "storm" and blend > 0.5


## Name for the HUD (translatable); "" in clear weather.
func label() -> String:
	return "" if kind == "clear" else kind.to_upper()


func grip_mult() -> float:
	return _mix("grip") if gameplay and enabled else 1.0


func traffic_mult() -> float:
	return _mix("traffic") if gameplay and enabled else 1.0


func sight_mult() -> float:
	return _mix("sight") if gameplay and enabled else 1.0


func to_dict() -> Dictionary:
	return {"kind": kind, "time_left": time_left}


func from_dict(d: Dictionary) -> void:
	var k := str(d.get("kind", "clear"))
	kind = k if KINDS.has(k) else "clear"
	previous = kind
	blend = 1.0
	time_left = float(d.get("time_left", 0.0))
