class_name CityMap
extends RefCounted
## The city as the maps draw it (roads, areas, building footprints from every chunk) and the rules the
## minimap and the phone's map share: fitting the city into a rectangle, minimap blips, the GPS route to a
## marked spot and arriving there. Ground coordinates: x east, y = world z (south).

const ARRIVE_M := 12.0 ## this close to the mark counts as there
const OFF_ROUTE_M := 25.0 ## this far from the route recomputes it
const RING_NEAR_M := 600.0 ## places this close but off the minimap sit on its ring

## Every kind of place the maps mark: the letter on its blip, its usual colour and its name in the legend. Both
## the places the scene gives the maps and the phone map's legend come from here.
const PLACES := {
	"safehouse": {"letter": "S", "color": Color("#7ed957"), "label": "SAFEHOUSE"},
	"gun": {"letter": "W", "color": Color("#ff9f1a"), "label": "WEAPONS"},
	"respray": {"letter": "R", "color": Color("#1e90ff"), "label": "RESPRAY"},
	"payphone": {"letter": "P", "color": Color.WHITE, "label": "PAYPHONE"},
	"toys": {"letter": "T", "color": Color("#8f5cff"), "label": "TOYS"},
	"dealer": {"letter": "C", "color": Color("#1e90ff"), "label": "CARS"},
	"boss": {"letter": "B", "color": Color("#8f5cff"), "label": "BOSS"}, # drawn in the crew's colour
	"event": {"letter": "!", "color": Color("#ff2d55"), "label": "STREET EVENT"},
}

var bounds := Rect2()
var roads: Array[Dictionary] = [] ## {kind, width, name (may be ""), points: PackedVector2Array}
var areas: Array[Dictionary] = [] ## {kind, points: PackedVector2Array}
var buildings: Array[PackedVector2Array] = []
var boxes: Array[Rect2] = [] ## the bounding box of each footprint in `buildings`
var _streets := {} ## Vector2i cell -> the named roads with a segment within reach of it (name_at)
var _streets_built := false
var _labels: Array[Dictionary] = []


static func from_package(city: CityPackage) -> CityMap:
	var m := CityMap.new()
	m.bounds = city.bounds()
	for id in city.chunk_ids():
		var c := city.load_chunk(id)
		for r in c.get("roads", []):
			m.roads.append({"kind": str(r.get("kind", "street")), "width": float(r.get("width", 6.0)), "name": str(r.get("name", "")), "points": _points(r.get("points", []))})
		for a in c.get("areas", []):
			m.areas.append({"kind": str(a.get("kind", "plaza")), "points": _points(a.get("polygon", []))})
		for b in c.get("buildings", []):
			var footprint := _points(b.get("footprint", []))
			m.buildings.append(footprint)
			m.boxes.append(box_of(footprint))
	return m


static func _points(src: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in src:
		out.append(Vector2(float(p[0]), float(p[1])))
	return out


static func box_of(poly: PackedVector2Array) -> Rect2:
	if poly.is_empty():
		return Rect2()
	var box := Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		box = box.expand(p)
	return box


## A place of `kind` for the maps at `position`; `color` replaces the kind's own.
static func place(kind: String, position: Vector3, color: Variant = null) -> Dictionary:
	var p: Dictionary = PLACES[kind]
	return {"position": position, "letter": p["letter"], "color": p["color"] if color == null else color}


## The map's legend, in the current language: each letter with its name, then the job and the mark.
static func legend() -> String:
	var parts: Array[String] = []
	for kind in PLACES:
		parts.append("%s %s" % [PLACES[kind]["letter"], TranslationServer.translate(PLACES[kind]["label"])])
	parts.append("◆ %s" % TranslationServer.translate("JOB"))
	parts.append("◉ %s" % TranslationServer.translate("MARK"))
	return "   ".join(parts)


# --- street names ------------------------------------------------------------------------------------

const STREET_CELL := 32.0 ## m, the street-name lookup grid
const STREET_SLACK := 4.0 ## m beyond a road's edge that still counts as on it


## As `street_at` over this city's roads, looking only at the segments round `ground`.
func name_at(ground: Vector2) -> String:
	if not _streets_built:
		_streets_built = true
		for r in roads:
			if str(r.get("name", "")) == "":
				continue
			var pts: PackedVector2Array = r["points"]
			var reach: float = float(r.get("width", 6.0)) / 2.0 + STREET_SLACK
			for i in range(pts.size() - 1):
				var area := Rect2(pts[i], Vector2.ZERO).expand(pts[i + 1]).grow(reach)
				var piece := {"name": r["name"], "width": r.get("width", 6.0), "points": PackedVector2Array([pts[i], pts[i + 1]])}
				var low := Vector2i((area.position / STREET_CELL).floor())
				var high := Vector2i((area.end / STREET_CELL).floor())
				for x in range(low.x, high.x + 1):
					for y in range(low.y, high.y + 1):
						_streets.get_or_add(Vector2i(x, y), []).append(piece)
	return street_at(_streets.get(Vector2i((ground / STREET_CELL).floor()), []), ground, STREET_SLACK)

## The name of the nearest named road within reach of `ground` (half its width plus `slack` metres), or "".
static func street_at(p_roads: Array, ground: Vector2, slack := 4.0) -> String:
	var best := ""
	var best_d := INF
	for r in p_roads:
		var nm: String = r.get("name", "")
		if nm == "":
			continue
		var pts: PackedVector2Array = r["points"]
		var reach: float = float(r.get("width", 6.0)) / 2.0 + slack
		for i in range(pts.size() - 1):
			var d := ground.distance_to(Geometry2D.get_closest_point_to_segment(ground, pts[i], pts[i + 1]))
			if d <= reach and d < best_d:
				best_d = d
				best = nm
	return best


## One label per street name, on the middle of its longest piece: {name, position: Vector2, angle: float
## (radians, kept upright for reading)}. Built once.
func street_labels() -> Array[Dictionary]:
	if not _labels.is_empty():
		return _labels
	var longest := {}
	for r in roads:
		var nm: String = r.get("name", "")
		var pts: PackedVector2Array = r["points"]
		if nm == "" or pts.size() < 2:
			continue
		var len := 0.0
		for i in range(pts.size() - 1):
			len += pts[i].distance_to(pts[i + 1])
		if not longest.has(nm) or len > longest[nm]["length"]:
			longest[nm] = {"length": len, "points": pts}
	for nm in longest:
		var pts: PackedVector2Array = longest[nm]["points"]
		var half: float = longest[nm]["length"] / 2.0
		for i in range(pts.size() - 1):
			var seg := pts[i].distance_to(pts[i + 1])
			if half <= seg:
				var dir := (pts[i + 1] - pts[i])
				var a := dir.angle()
				if absf(a) > PI / 2.0:
					a += PI
				_labels.append({"name": nm, "position": pts[i].lerp(pts[i + 1], half / maxf(seg, 0.001)),
						"angle": wrapf(a, -PI, PI), "length": longest[nm]["length"]})
				break
			half -= seg
	return _labels


# --- fitting the whole city into a rectangle (the phone's map) ---------------------------------------

## Pixels per metre when the city fits `rect`, aspect kept.
func fit_scale(rect: Rect2) -> float:
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		return 1.0
	return minf(rect.size.x / bounds.size.x, rect.size.y / bounds.size.y)


## Where the city's bounds land in `rect` (centred).
func fit_rect(rect: Rect2) -> Rect2:
	var s := fit_scale(rect)
	var size := bounds.size * s
	return Rect2(rect.position + (rect.size - size) / 2.0, size)


func to_map(world: Vector3, rect: Rect2) -> Vector2:
	var r := fit_rect(rect)
	return r.position + (Vector2(world.x, world.z) - bounds.position) * fit_scale(rect)


## The ground point under `p` (y = 0), kept inside the bounds.
func to_world(p: Vector2, rect: Rect2) -> Vector3:
	var r := fit_rect(rect)
	var g := bounds.position + (p - r.position) / fit_scale(rect)
	g = g.clamp(bounds.position, bounds.end)
	return Vector3(g.x, 0.0, g.y)


# --- the minimap ------------------------------------------------------------------------------------

## Moves markers drawn at `points` (pixels) apart until none covers another (`gap` between centres), each as
## little as it takes, so a crowd of places stays readable. Pure and the same every time.
static func spread(points: PackedVector2Array, gap: float) -> PackedVector2Array:
	var out := points.duplicate()
	for pass_i in 60:
		var moved := false
		for i in out.size():
			for j in range(i + 1, out.size()):
				var away := out[j] - out[i]
				var d := away.length()
				if d >= gap - 0.5:
					continue
				# Two on the very same spot part in a direction of their own.
				var dir := away / d if d > 0.01 else Vector2.from_angle(2.4 * j)
				var push := dir * (gap - d) / 2.0
				out[i] -= push
				out[j] += push
				moved = true
		if not moved:
			break
	return out


## A blip's offset from the minimap's centre, in pixels: `world` seen from `centre` on a round map of
## `radius_px` showing `metres` across; blips beyond the ring stay on its edge.
static func minimap_point(world: Vector3, centre: Vector3, radius_px: float, metres: float) -> Vector2:
	var d := Vector2(world.x - centre.x, world.z - centre.z) * (2.0 * radius_px / metres)
	return d.limit_length(radius_px)


## What the minimap shows of `places` ([{position: Vector3, letter: String, ...}]) seen from `centre`:
## [{index, offset: Vector2 (pixels from the centre), edge: bool}]. Every place inside the circle, plus the
## nearest one of each letter outside it within `near_m` metres, pinned to the ring (skipped when one of that
## letter is already inside).
static func minimap_places(places: Array, centre: Vector3, radius_px: float, metres: float, near_m := RING_NEAR_M) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var px_per_m := 2.0 * radius_px / metres
	var inside := {}
	var nearest := {} ## letter -> [index, distance]
	for i in places.size():
		var pl: Dictionary = places[i]
		var pos: Vector3 = pl["position"]
		var letter := str(pl.get("letter", ""))
		var d := Vector2(pos.x - centre.x, pos.z - centre.z).length()
		if d * px_per_m <= radius_px:
			out.append({"index": i, "offset": minimap_point(pos, centre, radius_px, metres), "edge": false})
			inside[letter] = true
		elif d <= near_m and (not nearest.has(letter) or d < nearest[letter][1]):
			nearest[letter] = [i, d]
	for letter in nearest:
		if inside.has(letter):
			continue
		var i: int = nearest[letter][0]
		out.append({"index": i, "offset": minimap_point(places[i]["position"], centre, radius_px, metres), "edge": true})
	return out


## The minimap shows more ground the faster the player goes.
static func minimap_metres(speed: float) -> float:
	return clampf(220.0 + speed * 4.0, 220.0, 380.0)


# --- the GPS ----------------------------------------------------------------------------------------

## The way along the roads from `from` to `to` (either direction of every road, like `RoadGraph.route`),
## starting at `from` and ending at `to`; a straight line without a road graph.
static func route(graph: RoadGraph, from: Vector3, to: Vector3) -> PackedVector2Array:
	var a := Vector2(from.x, from.z)
	var b := Vector2(to.x, to.z)
	var out := PackedVector2Array([a])
	if graph != null and not graph.is_empty():
		for lane in graph.route(a, b):
			var pts: PackedVector2Array = graph.path(lane, 0.0)[0]
			for p in pts:
				if out[out.size() - 1].distance_squared_to(p) > 0.01:
					out.append(p)
	out.append(b)
	return out


## Metres from `pos` to the nearest point of a polyline (INF for fewer than two points).
static func distance_to_route(route_pts: PackedVector2Array, pos: Vector3) -> float:
	var p := Vector2(pos.x, pos.z)
	var best := INF
	for i in range(1, route_pts.size()):
		best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, route_pts[i - 1], route_pts[i])))
	return best


static func arrived(player: Vector3, mark: Vector3) -> bool:
	return Vector2(player.x - mark.x, player.z - mark.z).length() <= ARRIVE_M
