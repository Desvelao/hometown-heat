class_name GameSettings
extends RefCounted
## Small settings file (settings.json in the data folder, DataDirs): defaults, typed get/set and save. Pure (no nodes).
## Only keys listed in `defaults` are kept, and only with the default's type.

const FILE := "settings.json" ## in DataDirs
## Every setting the game reads, with its default (and so its type).
const DEFAULTS := {
	"city": Packs.DEFAULT_CITY,
	"vehicle": "sedan",
	"mission_pack": "",
	"mission_packs": [], ## packs switched on together (empty: the one chosen by default)
	"quality": "high", ## high, low
	"vehicle_amount": "normal", ## few, normal, many: parked and driving vehicles (Parking.LEVELS)
	"music_volume": 0.8, ## 0..1: the radio
	"sfx_volume": 1.0, ## 0..1: effects and menu sounds
	"touch_controls": "auto", ## auto (touch screens), on, off
	"touch_size": "medium", ## small, medium, large
	"touch_side": "right", ## which side the action buttons are on
	"tilt_steering": false,
	"breakable_props": true, ## cars knock over trees and lamps (PropField); off: they pass through
	"night_lights": true, ## headlights and lamps light the road at night (NightLights); off: they only glow
	"weather": true, ## rain, storms, fog and clouds come and go (Weather); off: always clear
	"weather_gameplay": true, ## weather changes play: less grip, shorter police sight, quieter streets
	"vehicle_jobs": true, ## ambulance, fire truck, police and truck jobs (VehicleJobs): start with the horn, see the phone
	"street_events": "normal", ## off, few, normal, many: random street events (StreetEvents, data/events.json)
	"street_names": false, ## the current street on the HUD and street names on the phone's map
	"hotwiring": false, ## stealing a parked car starts a wire-matching puzzle (Hotwire)
	"lockpicking": false, ## missions: picking a lock or cracking a safe is a puzzle (LockpickScreen, SafeScreen); off: it passes on arrival
	"bindings": {}, ## changed controls only: {action: {"key": code, "button": index}} (InputSetup)
	"hints": true, ## first-time hints (Tutorial)
	"hints_seen": [], ## Tutorial ids already shown
	"language": "auto", ## auto (the device's, if the game has it), or one of LANGUAGES
	"text_size": "medium", ## small, medium, large (TEXT_SCALE)
	"subtitles": true, ## captions for sounds and radio tracks
	"hold_mode": "hold", ## hold, toggle: fire, run and drift held down or switched on and off
	"aim_assist": "normal", ## off, low, normal, high (AIM_CONE)
	"content_profile": "full", ## player age (ContentRules): little, junior, teen, full, or custom (the toggles below)
	"content_weapons": "real", ## none, toy, real
	"content_melee": "full", ## off, push, full
	"content_people_harm": "knock", ## dodge, tumble, knock
	"content_car_taking": "full", ## borrow, parked_only, full
	"content_police": "full", ## off, tag, chase, full
	"content_car_wrecks": "full", ## breakdown, full
	"content_crime_missions": "all", ## off, mild, all
	"content_explosives": "on", ## off, on
	"content_wording": "full", ## kid, full
	"parent_code": "", ## the parent PIN: 4 digits that unlock more mature content (chosen the first time the game is restricted)
	"parent_fails": 0, ## wrong PINs in a row
	"parent_locked_until": 0.0, ## unix time the keypad stays shut until (ParentGate)
	"content_chosen": false, ## the first-run "who is playing?" question was answered
}
const TOUCH_SCALE := {"small": 0.85, "medium": 1.0, "large": 1.2}
const TEXT_SCALE := {"small": 0.85, "medium": 1.0, "large": 1.25}
## Auto-aim half angle in degrees per `aim_assist` ("off" still forgives a little: straight ahead).
const AIM_CONE := {"off": 5.0, "low": 20.0, "normal": 40.0, "high": 60.0}
## Languages the game is translated into (i18n/ui.csv, missions/<pack>/lang/); English is the base.
const LANGUAGES := ["en", "es"]

var defaults: Dictionary
var values: Dictionary = {}
var path: String
var persist := true ## false: save() keeps the file as it is (test runs)


func _init(p_defaults: Dictionary, p_path: String = "") -> void:
	defaults = p_defaults
	path = p_path if p_path != "" else DataDirs.path(FILE)


func load_file() -> void:
	values = {}
	var d: Variant = _read(path)
	if d == null: # missing or half written: the one before (with its PIN and age) is better than the defaults
		d = _read(path + ".bak")
	if d == null:
		return
	for k in d:
		if defaults.has(k):
			set_value(k, d[k])


## The settings object in `p_path`, or null.
static func _read(p_path: String) -> Variant:
	if not FileAccess.file_exists(p_path):
		return null
	var json := JSON.new() # quiet: a broken file is handled, not an engine error
	if json.parse(FileAccess.get_file_as_string(p_path)) != OK or typeof(json.data) != TYPE_DICTIONARY:
		return null
	return json.data


## The game's settings file with DEFAULTS.
static func game(p_path: String = "") -> GameSettings:
	return GameSettings.new(DEFAULTS.duplicate(true), p_path)


func get_value(key: String) -> Variant:
	return values.get(key, defaults.get(key))


func set_value(key: String, v: Variant) -> void:
	if not defaults.has(key):
		return
	if typeof(defaults[key]) == TYPE_INT and typeof(v) == TYPE_FLOAT and v == floorf(v):
		v = int(v) # JSON has only floats
	elif typeof(defaults[key]) == TYPE_FLOAT and typeof(v) == TYPE_INT:
		v = float(v)
	if typeof(v) == typeof(defaults[key]):
		values[key] = v


## Next value in `options` after the current one (for cycle buttons).
func cycle(key: String, options: Array) -> Variant:
	var i := options.find(get_value(key))
	var nv = options[(i + 1) % options.size()]
	set_value(key, nv)
	return nv


func save() -> bool:
	if not persist:
		return true
	# Written aside and moved into place (as SaveGame): a kill mid-write must not lose the parental settings.
	var f := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(values))
	f.close()
	if _read(path) != null: # never put a broken file over a good backup
		DirAccess.rename_absolute(path, path + ".bak")
	return DirAccess.rename_absolute(path + ".tmp", path) == OK


## The locale for a `language` setting on a device whose locale is `os_locale` (e.g. "es_ES"). Pure.
static func locale_for(language: String, os_locale: String) -> String:
	var want := os_locale.get_slice("_", 0).to_lower() if language == "auto" else language
	return want if LANGUAGES.has(want) else "en"


## Switches the game's text to the language setting (menus and HUD at once; mission packs on their next load).
static func apply_language(s: GameSettings) -> void:
	TranslationServer.set_locale(locale_for(str(s.get_value("language")), OS.get_locale()))
