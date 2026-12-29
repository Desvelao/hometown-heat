class_name BuildingGuard
extends RefCounted
## Keeps people out of buildings: where a spot would be inside a footprint, the nearest street spot instead.
## Pure; `buildings` is `CityMap.buildings` (footprints as ground points, x and z).


static func inside(buildings: Array, pos: Vector3) -> bool:
	var p := Vector2(pos.x, pos.z)
	for poly: PackedVector2Array in buildings:
		if poly.size() >= 3 and Geometry2D.is_point_in_polygon(p, poly):
			return true
	return false


## The footprints whose bounding box comes within `radius` of `centre`: one pass over the city's, so later checks
## (`inside`, `path_clear`) test a few dozen polygons instead of thousands.
## `boxes`, when given, are the footprints' bounding boxes (CityMap.boxes), saving their computing.
static func near(buildings: Array, centre: Vector3, radius: float, boxes: Array = []) -> Array:
	var out := []
	var c := Vector2(centre.x, centre.z)
	var known := boxes.size() == buildings.size()
	for i in buildings.size():
		var poly: PackedVector2Array = buildings[i]
		if poly.size() < 3:
			continue
		var box: Rect2 = boxes[i] if known else CityMap.box_of(poly)
		var closest := Vector2(clampf(c.x, box.position.x, box.end.x), clampf(c.y, box.position.y, box.end.y))
		if closest.distance_to(c) <= radius:
			out.append(poly)
	return out


## The footprints whose bounding box comes within `margin` of `path`'s (a RoadGraph.path): the few a line along it
## can run into.
static func near_path(buildings: Array, path: Array, margin: float) -> Array:
	var pts: PackedVector2Array = path[0]
	var area := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		area = area.expand(p)
	area = area.grow(margin)
	var out := []
	for poly: PackedVector2Array in buildings:
		if poly.size() < 3:
			continue
		var box := Rect2(poly[0], Vector2.ZERO)
		for p in poly:
			box = box.expand(p)
		if area.intersects(box, true):
			out.append(poly)
	return out


## No point of `path` (a RoadGraph.path: [points, cumulative lengths]) taken every `step` metres is inside a footprint.
static func path_clear(buildings: Array, path: Array, step: float = 2.0) -> bool:
	var length := RoadGraph.length(path)
	var s := 0.0
	while s <= length:
		var at: Vector2 = RoadGraph.sample(path, s)[0]
		if inside(buildings, Vector3(at.x, 0.0, at.y)):
			return false
		s += step
	var end: Vector2 = RoadGraph.sample(path, length)[0]
	return not inside(buildings, Vector3(end.x, 0.0, end.y))


## `pos` itself when it is in the open, else beside the nearest road (or on its centre line when that is covered too).
static func free_spot(buildings: Array, graph: RoadGraph, pos: Vector3) -> Vector3:
	if not inside(buildings, pos):
		return pos
	var side := Places.roadside(graph, pos)
	if not inside(buildings, side):
		return Vector3(side.x, pos.y, side.z)
	var centre := Places.snap(graph, pos)
	return Vector3(centre.x, pos.y, centre.z)
