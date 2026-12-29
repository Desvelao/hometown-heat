class_name RoadGraph
extends RefCounted
## The drivable network of a city (graph.json from citygen) as lanes. Every edge gives a forward lane
## (a -> b) and, unless one-way, a backward lane; lane id = edge * 2 (+ 1 for backward). Lanes are offset to
## the right of the centre line on two-way roads (right-hand traffic); people walk on either sidewalk.

const SPEED := {"highway": 22.0, "avenue": 14.0, "street": 10.0, "alley": 6.5} ## m/s
const SIDEWALK := 1.6 ## metres beyond the road edge
const PARKING_STRIP := 2.2 ## kept free for parked cars on two-way roads of PARKING_TWO_WAY metres or more
const PARKING_TWO_WAY := 10.0

var nodes := PackedVector2Array()
var edges: Array[Dictionary] = []
var out_lanes := {} ## node -> Array[int] lanes leaving it (traffic)
var walk_out := {} ## node -> Array[int] lanes leaving it, both directions (pedestrians)
var _paths := {} ## "lane:offset" -> [points, cumulative lengths]


static func from_dict(d: Dictionary) -> RoadGraph:
	var g := RoadGraph.new()
	for n in d.get("nodes", []):
		g.nodes.append(Vector2(n[0], n[1]))
	for e in d.get("edges", []):
		var pts := PackedVector2Array()
		for p in e["points"]:
			pts.append(Vector2(p[0], p[1]))
		var edge := {"a": int(e["a"]), "b": int(e["b"]), "kind": str(e["kind"]), "width": float(e["width"]),
				"oneway": bool(e.get("oneway", false)), "points": pts}
		var i := g.edges.size()
		g.edges.append(edge)
		g.out_lanes.get_or_add(edge["a"], []).append(i * 2)
		g.walk_out.get_or_add(edge["a"], []).append(i * 2)
		g.walk_out.get_or_add(edge["b"], []).append(i * 2 + 1)
		if not edge["oneway"]:
			g.out_lanes.get_or_add(edge["b"], []).append(i * 2 + 1)
	return g


func is_empty() -> bool:
	return edges.is_empty()


func edge_of(lane: int) -> Dictionary:
	return edges[lane >> 1]


func forward(lane: int) -> bool:
	return lane & 1 == 0


func end_node(lane: int) -> int:
	var e := edge_of(lane)
	return e["b"] if forward(lane) else e["a"]


func reverse(lane: int) -> int:
	return lane ^ 1


func speed(lane: int) -> float:
	return SPEED.get(edge_of(lane)["kind"], 10.0)


## Lane offset of traffic: the middle of the right half on two-way roads (minus the parking strip on wide
## ones, see Parking), the centre on one-way roads.
func drive_offset(lane: int) -> float:
	var e := edge_of(lane)
	if e["oneway"]:
		return 0.0
	var half: float = e["width"] / 2.0
	return (half - (PARKING_STRIP if e["width"] >= PARKING_TWO_WAY else 0.0)) / 2.0


## People walk beyond the road edge, on the right of their direction.
func walk_offset(lane: int) -> float:
	return edge_of(lane)["width"] / 2.0 + SIDEWALK


## Lanes a car may take at the end of `lane` (no U-turn unless it is a dead end).
func next_lanes(lane: int) -> Array:
	var all: Array = out_lanes.get(end_node(lane), [])
	var out := all.filter(func(l): return l != reverse(lane))
	return out if not out.is_empty() else all


func next_walk_lanes(lane: int) -> Array:
	var all: Array = walk_out.get(end_node(lane), [])
	var out := all.filter(func(l): return l != reverse(lane))
	return out if not out.is_empty() else all


## [points, cumulative lengths] of a lane, offset `offset` metres to its right (cached).
func path(lane: int, offset: float) -> Array:
	var key := "%d:%.2f" % [lane, offset]
	if _paths.has(key):
		return _paths[key]
	var src: PackedVector2Array = edge_of(lane)["points"]
	if not forward(lane):
		src = src.duplicate()
		src.reverse()
	var pts := offset_polyline(src, offset)
	var cum := PackedFloat32Array([0.0])
	for i in range(1, pts.size()):
		cum.append(cum[i - 1] + pts[i - 1].distance_to(pts[i]))
	_paths[key] = [pts, cum]
	return _paths[key]


## A polyline moved `offset` metres to the right of its direction (x east, z south: right of north is east).
static func offset_polyline(pts: PackedVector2Array, offset: float) -> PackedVector2Array:
	if is_zero_approx(offset) or pts.size() < 2:
		return pts
	var out := PackedVector2Array()
	for i in pts.size():
		var d_in := (pts[i] - pts[i - 1]).normalized() if i > 0 else Vector2.ZERO
		var d_out := (pts[i + 1] - pts[i]).normalized() if i < pts.size() - 1 else Vector2.ZERO
		var d := (d_in + d_out).normalized()
		if d == Vector2.ZERO:
			d = d_out if d_out != Vector2.ZERO else d_in
		var right := Vector2(-d.y, d.x)
		var scale := 1.0
		if d_in != Vector2.ZERO and d_out != Vector2.ZERO:
			scale = 1.0 / maxf(d_in.dot(d), 0.5)
		out.append(pts[i] + right * offset * scale)
	return out


## Point and direction `s` metres along a path from path().
static func sample(p: Array, s: float) -> Array:
	var pts: PackedVector2Array = p[0]
	var cum: PackedFloat32Array = p[1]
	var length := cum[cum.size() - 1]
	s = clampf(s, 0.0, length)
	for i in range(1, pts.size()):
		if cum[i] >= s or i == pts.size() - 1:
			var seg := cum[i] - cum[i - 1]
			var t := 0.0 if seg <= 0.0 else (s - cum[i - 1]) / seg
			return [pts[i - 1].lerp(pts[i], t), (pts[i] - pts[i - 1]).normalized()]
	return [pts[0], Vector2.UP]


## Distance along a path of the point nearest `pos`, searching from `from_s` forwards (cheap and stable).
static func project(p: Array, pos: Vector2, from_s: float) -> float:
	var pts: PackedVector2Array = p[0]
	var cum: PackedFloat32Array = p[1]
	var best_s := from_s
	var best_d := INF
	for i in range(1, pts.size()):
		if cum[i] < from_s - 5.0:
			continue
		var q := Geometry2D.get_closest_point_to_segment(pos, pts[i - 1], pts[i])
		var d := q.distance_squared_to(pos)
		if d < best_d:
			best_d = d
			best_s = cum[i - 1] + pts[i - 1].distance_to(q)
	return best_s


static func length(p: Array) -> float:
	var cum: PackedFloat32Array = p[1]
	return cum[cum.size() - 1]


func nearest_node(pos: Vector2) -> int:
	var best := -1
	var best_d := INF
	for i in nodes.size():
		var d := nodes[i].distance_squared_to(pos)
		if d < best_d:
			best = i
			best_d = d
	return best


## Lanes from the node nearest `from` to the node nearest `to` (A*, either direction of every road: the
## police ignore one-way signs; `legal` obeys them). [] when there is no way or both are the same node.
func route(from: Vector2, to: Vector2, legal := false) -> Array[int]:
	var out: Array[int] = []
	var start := nearest_node(from)
	var goal := nearest_node(to)
	if start < 0 or goal < 0 or start == goal:
		return out
	var open := {start: true}
	var came := {} ## node -> lane used to reach it
	var g := {start: 0.0}
	var f := {start: nodes[start].distance_to(nodes[goal])}
	while not open.is_empty():
		var cur := -1
		var cur_f := INF
		for n in open:
			if f[n] < cur_f:
				cur = n
				cur_f = f[n]
		if cur == goal:
			while came.has(cur):
				var lane: int = came[cur]
				out.push_front(lane)
				cur = edge_of(lane)["a"] if forward(lane) else edge_of(lane)["b"]
			return out
		open.erase(cur)
		for lane in (out_lanes if legal else walk_out).get(cur, []):
			var nxt := end_node(lane)
			var cost: float = g[cur] + RoadGraph.length(path(lane, 0.0))
			if cost < g.get(nxt, INF):
				g[nxt] = cost
				f[nxt] = cost + nodes[nxt].distance_to(nodes[goal])
				came[nxt] = lane
				open[nxt] = true
	return out
