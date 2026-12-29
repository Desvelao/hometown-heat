class_name Wanted
extends RefCounted
## The wanted level. Crimes add heat; heat sets the stars (0-5). Out of sight of
## the police and with no new crime for COOL_DOWN seconds, the level drops a star at a time. The police
## (core/police/police.gd) answer each star. Pure: the scene calls report() and tick().

signal changed(stars: int)

const CRIMES := {
	"steal_car_in_view": 1.0, ## taking a car someone sees (or dragging its driver out)
	"hit_pedestrian": 1.0,
	"hit_police_car": 3.0,
	"fire_weapon": 3.0,
	"break_in": 1.0, ## a failed lock or safe job: the noise carries
	"theft": 1.0, ## keeping what a street event's thief dropped (StreetEvents)
	"hurt_police": 6.0,
}
const STAR_HEAT: Array[float] = [1.0, 3.0, 6.0, 10.0, 15.0] ## heat needed for 1..5 stars
const COOL_DOWN := 20.0 ## seconds unseen by the police (and without a crime) before a star drops
const SEARCH_BASE := 60.0 ## metres: the search zone's radius at 0 stars...
const SEARCH_PER_STAR := 25.0 ## ...plus this for every star

var heat := 0.0
var stars := 0
var search_centre := Vector2.ZERO ## ground x/z of the circle the police search (where they last saw the player)
var has_centre := false
var rules: ContentRules ## the player's age profile: it scales each crime's heat (0: ignored); null: all count
var hold := false ## missions: the level does not cool down
var _quiet := 0.0


static func stars_for(h: float) -> int:
	var n := 0
	for need in STAR_HEAT:
		if h >= need:
			n += 1
	return n


## Radius of the search zone in metres (0 without stars).
func search_radius() -> float:
	return SEARCH_BASE + SEARCH_PER_STAR * stars if stars > 0 else 0.0


## `pos` (ground x/z) is inside the search zone.
func in_search(pos: Vector2) -> bool:
	return stars > 0 and has_centre and pos.distance_to(search_centre) <= search_radius()


## The police know where the player is: the search zone moves there.
func spot(pos: Vector2) -> void:
	search_centre = pos
	has_centre = true


func report(crime: String) -> void:
	var add: float = CRIMES.get(crime, 0.0)
	if rules != null:
		add *= rules.crime_heat(crime)
	if add <= 0.0:
		return
	heat += add
	_quiet = 0.0
	_set_stars(stars_for(heat))


## `seen`: some police unit can see the player, or the player is still inside the search zone; the level
## only cools down while neither holds.
func tick(dt: float, seen: bool = false) -> void:
	if stars == 0 or hold:
		return
	if seen:
		_quiet = 0.0
		return
	_quiet += dt
	if _quiet >= COOL_DOWN:
		_quiet = 0.0
		heat = STAR_HEAT[stars - 2] if stars >= 2 else 0.0
		_set_stars(stars - 1)


## Sets the level to at least `n` stars (missions that start with the police on your tail).
func force(n: int) -> void:
	n = clampi(n, 0, STAR_HEAT.size())
	if n > stars:
		heat = STAR_HEAT[n - 1]
		_quiet = 0.0
		_set_stars(n)


## Sets the level to exactly `n` stars (developer tools).
func set_stars(n: int) -> void:
	n = clampi(n, 0, STAR_HEAT.size())
	heat = STAR_HEAT[n - 1] if n > 0 else 0.0
	_quiet = 0.0
	_set_stars(n)


## A bribe: one star less.
func drop_star() -> void:
	if stars > 0:
		heat = STAR_HEAT[stars - 2] if stars >= 2 else 0.0
		_quiet = 0.0
		_set_stars(stars - 1)


func clear() -> void:
	heat = 0.0
	_quiet = 0.0
	_set_stars(0)


func _set_stars(n: int) -> void:
	if n != stars:
		stars = n
		if n == 0:
			has_centre = false
		changed.emit(stars)
