class_name Water
extends Node3D
## The water of one chunk (areas of kind "water"): a car that drives in sinks and a person drowns. Anywhere on a
## road or its sidewalks is dry, bridges included, so whoever keeps to the streets stays out. One node per chunk
## with its water and its roads (a bridge may belong to the chunk next to the water it crosses).

const GROUP := "water_fields"
const DRY_SIDE := RoadGraph.SIDEWALK + 1.0 ## metres beyond a road's edge that are still street

static var soft := false ## age profile (ContentRules.soft_hits): people are stopped at the edge instead of drowning

var polygons: Array[PackedVector2Array] = []
var roads: Array[Dictionary] = [] ## {points: PackedVector2Array, half: metres from the centre line that are dry}
var _bounds: Array[Rect2] = []


## From a chunk's data.
static func from_chunk(chunk: Dictionary) -> Water:
	var w := Water.new()
	w.name = "Water"
	for a in chunk.get("areas", []):
		if str(a.get("kind")) == "water":
			w.add_polygon(_points(a.get("polygon", [])))
	for r in chunk.get("roads", []):
		w.roads.append({"points": _points(r.get("points", [])), "half": float(r.get("width", 6.0)) / 2.0 + DRY_SIDE})
	return w


static func _points(list: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in list:
		out.append(Vector2(p[0], p[1]))
	return out


## Whether `pos` (x east, z south) is in the water, asking every chunk loaded in `tree`.
static func at(tree: SceneTree, pos: Vector3) -> bool:
	var p := Vector2(pos.x, pos.z)
	var fields := tree.get_nodes_in_group(GROUP)
	if not fields.any(func(f): return (f as Water).covers(p)):
		return false
	return not fields.any(func(f): return (f as Water).on_road(p))


func add_polygon(poly: PackedVector2Array) -> void:
	if poly.size() < 3:
		return
	var box := Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		box = box.expand(p)
	polygons.append(poly)
	_bounds.append(box)


## Inside one of this chunk's water areas (roads not considered). Pure.
func covers(p: Vector2) -> bool:
	for i in polygons.size():
		if _bounds[i].has_point(p) and Geometry2D.is_point_in_polygon(p, polygons[i]):
			return true
	return false


## On one of this chunk's roads or sidewalks. Pure.
func on_road(p: Vector2) -> bool:
	for r in roads:
		var pts: PackedVector2Array = r["points"]
		for i in range(1, pts.size()):
			if Geometry2D.get_closest_point_to_segment(p, pts[i - 1], pts[i]).distance_to(p) <= float(r["half"]):
				return true
	return false


## The comic splash over whatever fell in (a child of it, gone after a moment).
static func splash(on: Node3D) -> void:
	var l := PropBuilder._label("SPLASH!", 90, Color("#5fd0ff"))
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.position = Vector3(0, 3.0, 0)
	on.add_child(l)
	on.get_tree().create_timer(1.2).timeout.connect(l.queue_free)


func _enter_tree() -> void:
	add_to_group(GROUP)
