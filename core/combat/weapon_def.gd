class_name WeaponDef
extends RefCounted
## One weapon from data/weapons.json. damage per hit, range in metres, rate = seconds between shots,
## ammo = rounds a pick-up gives (-1: unlimited, fists), accuracy = chance a shot at a target hits,
## rating = who may use it (ContentRules): "melee", "toy" or "real" (default: melee for fists, else real);
## effect = "splash" for a toy that only makes people jump and run (no damage), pow = the comic word it shows;
## held = the boxes drawn in the hand ({size, at, color}, metres, -z is forward; none: nothing to see),
## price = what a weapon shop asks (none: not sold).

const PATH := "res://data/weapons.json"

var id: String
var display_name: String
var damage: float
var range_m: float
var rate: float
var ammo: int
var accuracy: float
var melee := false
var held: Array = []
var rating := "real"
var effect := ""
var price := 0 ## what a weapon shop asks; 0: not for sale
var pow_text := ""

static var _all := {}


static func from_dict(d: Dictionary) -> WeaponDef:
	var w := WeaponDef.new()
	w.id = str(d["id"])
	w.display_name = str(d.get("name", w.id))
	w.damage = float(d["damage"])
	w.range_m = float(d["range"])
	w.rate = float(d["rate"])
	w.ammo = int(d.get("ammo", -1))
	w.accuracy = float(d.get("accuracy", 1.0))
	w.melee = bool(d.get("melee", false))
	w.held = d.get("held", [])
	w.rating = str(d.get("rating", "melee" if w.melee else "real"))
	w.effect = str(d.get("effect", ""))
	w.pow_text = str(d.get("pow", ""))
	w.price = int(d.get("price", 0))
	return w


static func get_def(id: String) -> WeaponDef:
	if _all.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		for d in (parsed if typeof(parsed) == TYPE_ARRAY else []):
			var w := from_dict(d)
			_all[w.id] = w
	return _all.get(id, _all.get("fist"))


static func ids() -> Array:
	get_def("fist")
	return _all.keys()
