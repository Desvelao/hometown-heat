class_name Pickups
extends Node3D
## Things lying on the sidewalks: cash, health, armour and weapons. A few per chunk, picked
## by a hash of the chunk id like parked cars, coming and going with the chunks. Walk or drive over one to take
## it; it comes back a minute later.

signal picked(kind: String, value: Variant)

const PER_CHUNK := 3
const REACH := 1.6
const RESPAWN := 60.0
const KINDS := ["cash", "cash", "health", "armour", "pistol", "smg", "cash", "bribe"]
const LOOK := {
	"cash": ["$", "#7ed957"], "health": ["+", "#ff2d55"], "armour": ["▣", "#1e90ff"],
	"pistol": ["GUN", "#ffd400"], "smg": ["SMG", "#ff7a3d"], "bribe": ["★", "#ffffff"],
	"blaster": ["SPLASH", "#1e90ff"],
}

var rules: ContentRules ## the player's age profile: weapons become toys or cash, no bribes (null: all as is)
var items: Array[Dictionary] = [] ## {node, kind, base (before the age profile), chunk, cooldown}


func attach(streamer: CityStreamer) -> void:
	streamer.chunk_built.connect(_on_built)
	streamer.chunk_freed.connect(_on_freed)


func clear() -> void:
	for it in items:
		it["node"].queue_free()
	items.clear()


## Pure: sidewalk spots for a chunk's pick-ups, [{position, kind}].
static func spots(chunk: Dictionary, seed_id: String, count: int = PER_CHUNK) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var roads: Array = chunk.get("roads", []).filter(func(r): return r["kind"] in ["street", "avenue", "alley"])
	if roads.is_empty():
		return out
	for i in count:
		var h := rand_from_seed(hash(seed_id) + i * 104729)[0]
		var r: Dictionary = roads[h % roads.size()]
		var pts: Array = r["points"]
		var a := Vector2(pts[0][0], pts[0][1])
		var b := Vector2(pts[pts.size() - 1][0], pts[pts.size() - 1][1])
		if a.distance_to(b) < 4.0:
			continue
		var t := float((h >> 8) % 1000) / 1000.0 * 0.6 + 0.2
		var dir := (b - a).normalized()
		var side := 1.0 if (h >> 4) % 2 == 0 else -1.0
		var p := a.lerp(b, t) + Vector2(-dir.y, dir.x) * side * (float(r["width"]) / 2.0 + 1.4)
		out.append({"position": Vector3(p.x, 0.0, p.y), "kind": KINDS[(h >> 12) % KINDS.size()]})
	return out


func _on_built(id: String, chunk: Dictionary) -> void:
	for s in spots(chunk, id):
		var kind: String = s["kind"] if rules == null else rules.pickup_kind(s["kind"])
		var n := _make(kind)
		add_child(n)
		n.global_position = s["position"]
		n.reset_physics_interpolation()
		items.append({"node": n, "kind": kind, "base": s["kind"], "chunk": id, "cooldown": 0.0})


## The age profile changed: the boxes already lying there change with it.
func refresh() -> void:
	for it in items:
		var kind: String = it["base"] if rules == null else rules.pickup_kind(it["base"])
		if kind == it["kind"]:
			continue
		var old: Node3D = it["node"]
		var n := _make(kind)
		add_child(n)
		n.global_position = old.global_position
		n.visible = old.visible
		n.reset_physics_interpolation()
		old.queue_free()
		it["node"] = n
		it["kind"] = kind


func _on_freed(id: String) -> void:
	for i in range(items.size() - 1, -1, -1):
		if items[i]["chunk"] == id:
			items[i]["node"].queue_free()
			items.remove_at(i)


## Called by the scene every physics frame with the player's position.
func check(pos: Vector3, dt: float) -> void:
	for it in items:
		var n: Node3D = it["node"]
		if it["cooldown"] > 0.0:
			it["cooldown"] -= dt
			n.visible = it["cooldown"] <= 0.0
			continue
		n.rotation.y += dt * 2.0
		if Vector2(pos.x - n.global_position.x, pos.z - n.global_position.z).length() < REACH:
			it["cooldown"] = RESPAWN
			n.visible = false
			var value: Variant = randi_range(50, 200) if it["kind"] == "cash" else 1
			picked.emit(it["kind"], value)


func _make(kind: String) -> Node3D:
	var root := Node3D.new()
	root.name = "Pickup_%s" % kind
	var box := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.8, 0.8, 0.8)
	box.mesh = mesh
	box.position.y = 0.9
	box.material_override = PropBuilder._material(Color(LOOK[kind][1]), 0.08)
	root.add_child(box)
	var l := PropBuilder._label(LOOK[kind][0], 80, Color.WHITE)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.position.y = 1.9
	root.add_child(l)
	return root
