class_name TrafficLights
extends Node3D
## Traffic lights at the junctions citygen marked in graph.json ("signals"). Roads arriving along a
## junction's main axis (its first road) get green while the cross roads wait, then the other way round.
## Each junction starts at its own offset so a city's lights don't all change at once.

const GREEN := 10.0
const AMBER := 2.5
const CYCLE := (GREEN + AMBER) * 2.0
const COLORS := {"green": Color("#2fb45a"), "amber": Color("#ffb400"), "red": Color("#ff2d55")}

var graph: RoadGraph
var time := 0.0
var _axis := {} ## node -> Vector2 (main axis direction)
var _offset := {} ## node -> seconds
var _heads := [] ## [{node, group, mesh: MeshInstance3D}]


## "green", "amber" or "red" for `group` (0 main axis, 1 cross roads) `t` seconds into the cycle. Pure.
static func state(t: float, group: int) -> String:
	var p := fmod(t, CYCLE)
	if group == 1:
		p = fmod(p + GREEN + AMBER, CYCLE)
	if p < GREEN:
		return "green"
	if p < GREEN + AMBER:
		return "amber"
	return "red"


func setup(p_graph: RoadGraph, signals: Array) -> void:
	for c in get_children():
		c.queue_free()
	graph = p_graph
	_axis.clear()
	_offset.clear()
	_heads.clear()
	for n in signals:
		n = int(n)
		var lanes: Array = graph.walk_out.get(n, [])
		if lanes.is_empty():
			continue
		var p := graph.path(lanes[0], 0.0)
		_axis[n] = RoadGraph.sample(p, 0.5)[1]
		_offset[n] = float(rand_from_seed(n * 7919)[0] % 1000) / 1000.0 * CYCLE
		_build(n)


func has_light(node: int) -> bool:
	return _axis.has(node)


## Which light a car on `lane` sees at its end: "none" where there is no traffic light.
func light_for_lane(lane: int) -> String:
	var node := graph.end_node(lane)
	if not _axis.has(node):
		return "none"
	var p := graph.path(lane, 0.0)
	var dir: Vector2 = RoadGraph.sample(p, RoadGraph.length(p) - 0.5)[1]
	return state(time + _offset[node], group_for(node, dir))


func group_for(node: int, dir: Vector2) -> int:
	return 0 if absf(dir.dot(_axis[node])) >= 0.707 else 1


func _process(dt: float) -> void:
	time += dt
	for h in _heads:
		var mat := h["mesh"].material_override as ShaderMaterial
		var color: Color = COLORS[state(time + _offset[h["node"]], h["group"])]
		mat.set_shader_parameter("albedo", color)
		h["pool"].material_override = NightLights.material(color, 0.25)


## A pole on the right of each approach with a coloured head (glowing at night).
func _build(n: int) -> void:
	var center := Vector3(graph.nodes[n].x, 0.0, graph.nodes[n].y)
	var lanes: Array = graph.walk_out.get(n, [])
	for lane in lanes:
		var e := graph.edge_of(lane)
		var p := graph.path(lane, 0.0)
		var out: Vector2 = RoadGraph.sample(p, 0.5)[1]
		var right := Vector2(-out.y, out.x)
		var at: Vector2 = Vector2(center.x, center.z) + out * (e["width"] / 2.0 + 1.0) - right * (e["width"] / 2.0 + 0.8)
		var pole := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.18, 4.2, 0.18)
		pole.mesh = pm
		pole.material_override = PropBuilder._material(Color("#2b2f3a"), 0.04)
		pole.position = Vector3(at.x, 2.1, at.y)
		add_child(pole)
		var head := MeshInstance3D.new()
		var hm := BoxMesh.new()
		hm.size = Vector3(0.5, 0.5, 0.5)
		head.mesh = hm
		var mat := PropBuilder._material(Color("#ff2d55"), 0.05)
		mat.set_shader_parameter("glow", 1.0)
		head.material_override = mat
		head.position = Vector3(at.x, 4.3, at.y)
		add_child(head)
		var pool := NightLights.patch(Vector2(3.5, 3.5), at, NightLights.material(COLORS["red"], 0.25))
		NightLights.register(pool)
		add_child(pool)
		_heads.append({"node": n, "group": group_for(n, -out), "mesh": head, "pool": pool})
