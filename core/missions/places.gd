class_name Places
extends RefCounted
## Turns a mission's place spec into a spot in the current city, so one mission plays on any map:
##   {"type": ["garage"], "fallback": ["fuel", "road"], "pick": "nearest" | "far" | "random"}
##   {"anchor": "p3"}                 one anchor by id (map-specific packs: OSM ids or editor POIs)
##   {"anchor": "paco_bar", "type": ["bar"], "fallback": ["road"]}
##                                    that anchor where the city has it, else by type (any pack)
##   {"anchor": "market_office", "road": {"min": 30, "max": 80}}   the same, else a road point
##   {"crew_home": "velvet"}
##   {"road": {"min": 200, "max": 500}}  a road point at that distance from the player
## Results snap to the nearest road, so a target is never inside a building.

const FAR := 300.0 ## metres: "far" picks among places at least this far, else the farthest
const SAMPLE := 4.0 ## metres between the road points of road_samples() and reachable_points()


## Vector3 on the road, or null when the spec cannot be met in this city. When an anchor was used, its own
## position is left in ctx["raw"] (people stand on its side of the road).
## ctx: {city: CityPackage, graph: RoadGraph, from: Vector3, homes: Dictionary, rng: RandomNumberGenerator}
static func resolve(spec: Dictionary, ctx: Dictionary) -> Variant:
	var city: CityPackage = ctx["city"]
	var graph: RoadGraph = ctx["graph"]
	var from: Vector3 = ctx["from"]
	var rng: RandomNumberGenerator = ctx["rng"]
	if spec.has("anchor"):
		var a := city.anchor_by_id(str(spec["anchor"]))
		if not a.is_empty():
			ctx["raw"] = a["position"]
			return snap(graph, a["position"])
		if not spec.has("type") and not spec.has("road"):
			return null
	if spec.has("crew_home"):
		return ctx.get("homes", {}).get(str(spec["crew_home"]))
	if spec.has("road"):
		return road_point(graph, from, float(spec["road"].get("min", 100.0)), float(spec["road"].get("max", 400.0)), rng)
	var types: Array = Array(spec.get("type", [])) + Array(spec.get("fallback", []))
	for t in types:
		if t == "road":
			return road_point(graph, from, 150.0, 400.0, rng)
		var found := city.anchors_of(str(t))
		if found.is_empty():
			continue
		var pick := str(spec.get("pick", "nearest"))
		found.sort_custom(func(x, y): return x["position"].distance_to(from) < y["position"].distance_to(from))
		var chosen: Dictionary = found[0]
		if pick == "far":
			var far := found.filter(func(x): return x["position"].distance_to(from) >= FAR)
			chosen = far[rng.randi() % far.size()] if not far.is_empty() else found[found.size() - 1]
		elif pick == "random":
			chosen = found[rng.randi() % found.size()]
		ctx["raw"] = chosen["position"]
		return snap(graph, chosen["position"])
	return null


## Up to `n` different spots for one spec ("collect", "multi_drop"): distinct anchors for a kind of place,
## else (and to make up the number) road points. [] when the spec cannot be met here.
static func resolve_many(spec: Dictionary, n: int, ctx: Dictionary) -> Array[Vector3]:
	var city: CityPackage = ctx["city"]
	var graph: RoadGraph = ctx["graph"]
	var from: Vector3 = ctx["from"]
	var rng: RandomNumberGenerator = ctx["rng"]
	var out: Array[Vector3] = []
	if spec.has("type"):
		var found: Array[Vector3] = []
		var named: Array[Vector3] = [] # the anchor the spec names, when the city has it: always the first spot
		if spec.has("anchor"):
			var a := city.anchor_by_id(str(spec["anchor"]))
			if not a.is_empty():
				named.append(snap(graph, a["position"]))
		for t in Array(spec.get("type", [])) + Array(spec.get("fallback", [])):
			if t == "road":
				break
			for a in city.anchors_of(str(t)):
				var at := snap(graph, a["position"])
				if _apart(found, at) and _apart(named, at):
					found.append(at)
		if str(spec.get("pick", "nearest")) == "random":
			for i in range(found.size() - 1, 0, -1):
				var j := rng.randi() % (i + 1)
				var swap := found[i]
				found[i] = found[j]
				found[j] = swap
		else:
			var far := str(spec.get("pick", "nearest")) == "far"
			found.sort_custom(func(x, y):
				var a: float = x.distance_to(from)
				var b: float = y.distance_to(from)
				return a > b if far else a < b)
		out.assign((named + found).slice(0, n))
	elif not spec.has("road"):
		var one = resolve(spec, ctx)
		if one != null:
			out.append(one)
	if out.is_empty() and not spec.has("road") and resolve(spec, ctx) == null:
		return out
	for attempt in n * 20:
		if out.size() >= n:
			break
		var p = resolve(spec, ctx) if spec.has("road") else road_point(graph, from, 80.0, 350.0, rng)
		if p != null and _apart(out, p):
			out.append(p)
	return out


static func _apart(spots: Array[Vector3], p: Vector3) -> bool:
	return spots.all(func(q): return q.distance_to(p) >= 25.0)


## The place types a spec needs from a city, as one group (any of them will do), or [] when it can always be
## met (a road fallback, a crew home, a road point). Anchor ids are reported as "anchor:<id>".
static func needs(spec: Dictionary) -> Array:
	if spec.has("crew_home") or spec.has("road"):
		return []
	var types: Array = Array(spec.get("type", [])) + Array(spec.get("fallback", []))
	if types.has("road"):
		return []
	return ["anchor:%s" % spec["anchor"]] + types if spec.has("anchor") else types


## The nearest point on any road centre line (y = 0), or `pos` itself in a city without roads.
static func snap(graph: RoadGraph, pos: Vector3) -> Vector3:
	if graph == null or graph.is_empty():
		return Vector3(pos.x, 0.0, pos.z)
	var p := Vector2(pos.x, pos.z)
	var best := p
	var best_d := INF
	for e in graph.edges:
		var pts: PackedVector2Array = e["points"]
		for i in range(1, pts.size()):
			var q := Geometry2D.get_closest_point_to_segment(p, pts[i - 1], pts[i])
			var d := q.distance_squared_to(p)
			if d < best_d:
				best = q
				best_d = d
	return Vector3(best.x, 0.0, best.y)


## Beside the road at the nearest point (on the sidewalk), on the side `pos` is on: where people stand. A
## spot on the centre line takes the side across the road from that stretch.
static func roadside(graph: RoadGraph, pos: Vector3) -> Vector3:
	if graph == null or graph.is_empty():
		return pos
	var on := snap(graph, pos)
	var p := Vector2(pos.x, pos.z)
	var side := (p - Vector2(on.x, on.z))
	var width := 8.0
	var across := Vector2.RIGHT
	var best_d := INF
	for e in graph.edges:
		var pts: PackedVector2Array = e["points"]
		for i in range(1, pts.size()):
			var q := Geometry2D.get_closest_point_to_segment(Vector2(on.x, on.z), pts[i - 1], pts[i])
			var d := q.distance_squared_to(Vector2(on.x, on.z))
			if d < best_d:
				best_d = d
				width = e["width"]
				if pts[i] != pts[i - 1]:
					across = (pts[i] - pts[i - 1]).orthogonal()
	if side.length() < 0.1:
		side = across
	return on + Vector3(side.normalized().x, 0.0, side.normalized().y) * (width / 2.0 + 1.6)


## A random road point `min`..`max` metres from `from` (nearest to that ring if none is found).
static func road_point(graph: RoadGraph, from: Vector3, min_d: float, max_d: float, rng: RandomNumberGenerator) -> Variant:
	if graph == null or graph.is_empty():
		return null
	if min_d <= 0.0:
		return snap(graph, from) # "from here": a random search would rarely land this close
	var best: Variant = null
	var best_miss := INF
	for attempt in 40:
		var p := graph.path((rng.randi() % graph.edges.size()) * 2, 0.0)
		var at: Vector2 = RoadGraph.sample(p, rng.randf() * RoadGraph.length(p))[0]
		var pos := Vector3(at.x, 0.0, at.y)
		var d := Vector2(from.x - at.x, from.z - at.y).length()
		if d >= min_d and d <= max_d:
			return pos
		var miss := minf(absf(d - min_d), absf(d - max_d))
		if miss < best_miss:
			best = pos
			best_miss = miss
	# A narrow ring in a big city is easily missed by random tries: look at every road before giving up on it.
	var all := road_samples(graph, from, INF)
	var ring := all.filter(func(q): return _flat(q, from) >= min_d and _flat(q, from) <= max_d)
	return ring[rng.randi() % ring.size()] if not ring.is_empty() else best


## Road points every SAMPLE metres, those within `radius` metres of `from`.
static func road_samples(graph: RoadGraph, from: Vector3, radius: float) -> Array[Vector3]:
	var out: Array[Vector3] = []
	if graph != null:
		for e in graph.edges:
			var pts: PackedVector2Array = e["points"]
			_walk(pts, from, INF, out)
	if radius < INF:
		return out.filter(func(q): return _flat(q, from) <= radius)
	return out


## Road points a toy car can drive to from the road nearest `from` without ever being more than `reach` metres
## (straight line) from `from`, where its radio is. One-way signs do not count.
static func reachable_points(graph: RoadGraph, from: Vector3, reach: float) -> Array[Vector3]:
	var out: Array[Vector3] = []
	if graph == null or graph.is_empty():
		return out
	var p := Vector2(from.x, from.z)
	var start := 0
	var segment := 1
	var on := Vector2.ZERO
	var best_d := INF
	for i in graph.edges.size():
		var pts: PackedVector2Array = graph.edges[i]["points"]
		for j in range(1, pts.size()):
			var q := Geometry2D.get_closest_point_to_segment(p, pts[j - 1], pts[j])
			var d := q.distance_squared_to(p)
			if d < best_d:
				best_d = d
				start = i
				segment = j
				on = q
	if on.distance_to(p) > reach:
		return out
	var queue: Array[int] = [] # nodes the car got to
	var first: PackedVector2Array = graph.edges[start]["points"]
	var ahead := PackedVector2Array([on])
	ahead.append_array(first.slice(segment))
	var back := first.slice(0, segment)
	back.append(on)
	back.reverse()
	if _walk(ahead, from, reach, out):
		queue.append(graph.edges[start]["b"])
	if _walk(back, from, reach, out):
		queue.append(graph.edges[start]["a"])
	var seen := {}
	while not queue.is_empty():
		var node: int = queue.pop_back()
		if seen.has(node):
			continue
		seen[node] = true
		for lane in graph.walk_out.get(node, []):
			var pts: PackedVector2Array = graph.edge_of(lane)["points"]
			if not graph.forward(lane):
				pts = pts.duplicate()
				pts.reverse()
			if _walk(pts, from, reach, out):
				queue.append(graph.end_node(lane))
	return out


## Adds a point every SAMPLE metres of `pts` to `out`, as far as it stays within `reach` of `from`. True when the
## whole line does.
static func _walk(pts: PackedVector2Array, from: Vector3, reach: float, out: Array[Vector3]) -> bool:
	for i in range(1, pts.size()):
		var steps := maxi(1, ceili(pts[i - 1].distance_to(pts[i]) / SAMPLE))
		for s in range(0 if i == 1 else 1, steps + 1):
			var at := pts[i - 1].lerp(pts[i], float(s) / steps)
			var q := Vector3(at.x, 0.0, at.y)
			if _flat(q, from) > reach:
				return false
			out.append(q)
	return true


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## A random one of `points` `min`..`max` metres from `from` (the closest to that ring if none is), at least 25 m
## from every spot in `taken`; null when there is none.
static func pick_in_ring(points: Array[Vector3], from: Vector3, min_d: float, max_d: float,
		rng: RandomNumberGenerator, taken: Array[Vector3] = []) -> Variant:
	var ring: Array[Vector3] = []
	var best: Variant = null
	var best_miss := INF
	for q in points:
		if not _apart(taken, q):
			continue
		var d := _flat(q, from)
		var miss := maxf(min_d - d, d - max_d)
		if miss <= 0.0:
			ring.append(q)
		elif miss < best_miss:
			best = q
			best_miss = miss
	return ring[rng.randi() % ring.size()] if not ring.is_empty() else best


## Each crew a home: its own `anchor` where the city has it, else the first of its `home` types with an anchor
## not taken by another crew, nearest the spawn; a road point otherwise. Bosses stand beside the road there. -> {crew id: Vector3 on the road}
## `raw`, when given, gets the own position of each home's anchor.
static func crew_homes(crews: Array, city: CityPackage, graph: RoadGraph, raw: Dictionary = {}) -> Dictionary:
	var out := {}
	var taken: Array[Vector3] = []
	var spawn := city.spawn_position()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(city.city_id())
	for crew in crews: # anchored homes first, so another crew's type search does not take them
		var own := city.anchor_by_id(str(crew.get("anchor", "")))
		if not own.is_empty():
			taken.append(own["position"])
			raw[str(crew["id"])] = own["position"]
			out[str(crew["id"])] = snap(graph, own["position"])
	for crew in crews:
		if out.has(str(crew["id"])):
			continue
		var spot: Variant = null
		for t in crew.get("home", []):
			var found := city.anchors_of(str(t)).filter(func(a): return not taken.has(a["position"]))
			if found.is_empty():
				continue
			found.sort_custom(func(x, y): return x["position"].distance_to(spawn) < y["position"].distance_to(spawn))
			taken.append(found[0]["position"])
			raw[str(crew["id"])] = found[0]["position"]
			spot = snap(graph, found[0]["position"])
			break
		if spot == null:
			spot = road_point(graph, spawn, 120.0, 300.0, rng)
		out[str(crew["id"])] = spot if spot != null else spawn
	return out
