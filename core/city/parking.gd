class_name Parking
extends RefCounted
## Where parked cars go in a chunk: by the curb of streets and avenues, away from junctions, picked by a
## hash of the chunk id so the same cars are in the same places every time the chunk loads.

## Per `vehicle_amount` setting: metres between candidate spots along a road, share of them that hold a
## vehicle, most cars per chunk, two-wheelers in narrow streets too, and the traffic car limit's multiplier.
const LEVELS := {
	"few": {"spacing": 24.0, "chance": 0.25, "cap": 4, "narrow": false, "traffic": 0.6},
	"normal": {"spacing": 24.0, "chance": 0.45, "cap": 6, "narrow": false, "traffic": 1.0},
	"many": {"spacing": 16.0, "chance": 0.8, "cap": 12, "narrow": true, "traffic": 1.4},
}
const NARROW_WIDTH := 4.5 ## one-way streets and alleys from here to MIN_WIDTH hold two-wheelers
const NARROW_CURB_OFFSET := 0.5
const NARROW_CAP := 6 ## per chunk, on top of the cars
const JUNCTION_CLEARANCE := 12.0
const CURB_OFFSET := 1.3 ## metres from the road edge to the car's centre line
const MIN_WIDTH := 7.0
const BOTH_SIDES := 9.0 ## narrower roads only park on the right (of their drawn direction), so traffic fits


static func level(amount: String) -> Dictionary:
	return LEVELS.get(amount, LEVELS["normal"])


## [{position: Vector3, heading: float, narrow: bool}]: the cars' spots (at most the level's cap, or
## `max_spots` if given), then the two-wheelers' spots in narrow streets.
static func spots(chunk: Dictionary, seed_id: String, max_spots: int = -1, amount: String = "normal") -> Array[Dictionary]:
	var lv := level(amount)
	var cap: int = lv["cap"] if max_spots < 0 else max_spots
	var cars: Array[Dictionary] = []
	var narrow: Array[Dictionary] = []
	var n := 0
	for r in chunk.get("roads", []):
		var kind := str(r.get("kind"))
		var w := float(r.get("width", 0.0))
		var two_way := not bool(r.get("oneway", false))
		var tight: bool = lv["narrow"] and not two_way and kind in ["street", "alley"] \
				and w >= NARROW_WIDTH and w < MIN_WIDTH
		if not tight and not (kind in ["street", "avenue"] and w >= MIN_WIDTH):
			continue
		var pts: Array = r.get("points", [])
		for i in pts.size() - 1:
			var a := Vector2(pts[i][0], pts[i][1])
			var b := Vector2(pts[i + 1][0], pts[i + 1][1])
			var length := a.distance_to(b)
			if length < JUNCTION_CLEARANCE * 2.0 + 5.0:
				continue
			var dir := (b - a) / length
			var right := Vector2(-dir.y, dir.x)
			var t := JUNCTION_CLEARANCE
			while t < length - JUNCTION_CLEARANCE:
				n += 1
				var both := w >= (RoadGraph.PARKING_TWO_WAY if two_way else BOTH_SIDES)
				var out := narrow if tight else cars
				if out.size() < (NARROW_CAP if tight else cap) and _hash(seed_id, n) < float(lv["chance"]) \
						and (both or not two_way):
					var side := 1.0 if (not both or _hash(seed_id, n + 1000) < 0.5) else -1.0
					var curb := NARROW_CURB_OFFSET if tight else CURB_OFFSET
					var p := a + dir * t + right * side * (w / 2.0 - curb)
					# Parked facing the traffic direction of its side of the road.
					var d := dir * side
					out.append({"position": Vector3(p.x, 0.6, p.y), "heading": atan2(-d.x, -d.y), "narrow": tight})
				t += float(lv["spacing"])
	cars.append_array(narrow)
	return cars


## 0..1, well mixed: Godot's string hash alone barely changes between "a:1" and "a:2".
static func _hash(s: String, i: int) -> float:
	return float(rand_from_seed(hash(s) + i * 7919)[0] % 10007) / 10007.0
