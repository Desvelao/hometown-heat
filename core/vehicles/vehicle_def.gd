class_name VehicleDef
extends RefCounted
## One vehicle class from data/vehicles.json. Speeds in m/s, accelerations in m/s², steer in rad/s,
## grip in 1/s (how fast a sideways slide dies out), size [width, height, length] in metres.
## A class with a `rider` ({pose: "sit" | "stand", at: [height, back]}) is a two-wheeler: its rider shows.

const THROW_IMPACT := 9.0 ## m/s of head-on impact that throws a rider off

var id: String
var display_name: String
var max_speed: float
var reverse_speed: float
var accel: float
var brake: float
var steer: float
var grip: float
var drift_grip: float
var toughness: float
var mass: float
var size: Vector3
var color: Color
var siren := false ## light bar (police, ambulance, fire truck)
var police := false ## a police vehicle: hurting it is a crime, officers drive it
var security := 2 ## 0 none, 1 cheap .. 5 sports: how hard it is to hotwire (Hotwire)
var engine := "engine" ## the engine loop in data/sfx.json (Sfx)
var price := 0 ## dealer price; 0 = not for sale
var blast := 7.0 ## metres: how far its explosion reaches (the RC car of the remote missions is small)


var rider_pose := "" ## "sit" or "stand" on a two-wheeler, "" in a closed vehicle
var rider_at := Vector3.ZERO ## where the rider's feet-level origin goes on the vehicle


func two_wheeler() -> bool:
	return rider_pose != ""


## Pure: whether an impact of `impact` m/s throws the rider off.
func throws_rider(impact: float) -> bool:
	return two_wheeler() and impact >= THROW_IMPACT


static func from_dict(d: Dictionary) -> VehicleDef:
	var v := VehicleDef.new()
	v.id = str(d["id"])
	v.display_name = str(d.get("name", v.id))
	v.max_speed = float(d["max_speed"])
	v.reverse_speed = float(d.get("reverse_speed", v.max_speed * 0.25))
	v.accel = float(d["accel"])
	v.brake = float(d.get("brake", v.accel * 2.5))
	v.steer = float(d["steer"])
	v.grip = float(d["grip"])
	v.drift_grip = float(d.get("drift_grip", v.grip * 0.2))
	v.toughness = float(d.get("toughness", 100))
	v.mass = float(d.get("mass", 1200))
	var s: Array = d.get("size", [1.8, 1.4, 4.4])
	v.size = Vector3(float(s[0]), float(s[1]), float(s[2]))
	v.color = Color(str(d.get("color", "#cccccc")))
	v.siren = bool(d.get("siren", false))
	v.police = bool(d.get("police", false))
	v.security = int(d.get("security", 2))
	v.engine = str(d.get("engine", "engine"))
	v.price = int(d.get("price", 0))
	v.blast = float(d.get("blast", 7.0))
	var r: Dictionary = d.get("rider", {})
	if not r.is_empty():
		v.rider_pose = str(r.get("pose", "sit"))
		var at: Array = r.get("at", [0, 0])
		v.rider_at = Vector3(0.0, float(at[0]), float(at[1]))
	return v


func copy() -> VehicleDef:
	var v := VehicleDef.new()
	for prop in ["id", "display_name", "max_speed", "reverse_speed", "accel", "brake", "steer", "grip", "drift_grip",
			"toughness", "mass", "size", "color", "siren", "police", "security", "engine", "price", "blast",
			"rider_pose", "rider_at"]:
		v.set(prop, get(prop))
	return v


## Every vehicle class, in file order.
static func load_list(path: String) -> Array[VehicleDef]:
	var out: Array[VehicleDef] = []
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_ARRAY:
		push_error("VehicleDef: expected a JSON array in %s" % path)
		return out
	for d in parsed:
		out.append(VehicleDef.from_dict(d))
	return out
