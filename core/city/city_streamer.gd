class_name CityStreamer
extends Node3D
## Keeps only the chunks near `target` in the scene: the ground and bounds walls are built once, chunks
## within `view_distance` of the target are built, and those beyond it (plus a margin, so a car on a border
## does not make one flicker) are freed. Phones see less than PCs.

signal chunk_built(id: String, chunk: Dictionary)
signal chunk_freed(id: String)

const CHECK_EVERY := 0.5 ## seconds
const MAX_BUILDS_PER_CHECK := 1 ## one chunk a frame: entering a dense area must not stall one
const UNLOAD_MARGIN := 64.0 ## metres

var pkg: CityPackage
var target: Node3D
var view_distance := 200.0 if OS.has_feature("mobile") else 400.0
var labels_cap := 25 ## shop signs per chunk (Label3D); the low quality setting lowers it
var _chunks := {} ## id -> Node3D
var _timer := 0.0


## Builds the ground; call update_now(true) once listeners are connected to load the first chunks.
func setup(p_pkg: CityPackage, p_target: Node3D) -> void:
	pkg = p_pkg
	target = p_target
	name = "City"
	add_child(ChunkBuilder.build_ground(pkg))


func loaded_ids() -> Array:
	var ids := _chunks.keys()
	ids.sort()
	return ids


func _physics_process(dt: float) -> void:
	_timer -= dt
	if _timer <= 0.0:
		_timer = CHECK_EVERY
		update_now(false)


## Loads what is in range and frees what is far. `all_at_once` skips the per-check build limit (start, teleports).
## Returns how many chunks in range are still to be built.
func update_now(all_at_once: bool) -> int:
	if pkg == null or target == null:
		return 0
	var p := Vector2(target.global_position.x, target.global_position.z)
	var wanted: Array[String] = []
	var distance := {}
	for id in pkg.chunk_ids():
		var d := _distance(pkg.chunk_rect(id), p)
		if d <= view_distance:
			wanted.append(id)
			distance[id] = d
		elif _chunks.has(id) and d > view_distance + UNLOAD_MARGIN:
			_chunks[id].queue_free()
			_chunks.erase(id)
			chunk_freed.emit(id)
	# Nearest first, so the chunk under the car is never the one waiting.
	wanted.sort_custom(func(a, b): return distance[a] < distance[b])
	var built := 0
	for id in wanted:
		if _chunks.has(id):
			continue
		if not all_at_once and built >= MAX_BUILDS_PER_CHECK:
			_timer = 0.0 # come back next frame for the rest
			break
		var data := pkg.load_chunk(id)
		var node := ChunkBuilder.build_chunk(data, labels_cap)
		node.name = "Chunk_%s" % id
		add_child(node)
		_chunks[id] = node
		built += 1
		chunk_built.emit(id, data)
	return wanted.filter(func(id): return not _chunks.has(id)).size()


static func _distance(r: Rect2, p: Vector2) -> float:
	if r.size == Vector2.ZERO:
		return 0.0 # no bounds in the manifest: always load
	var c := p.clamp(r.position, r.end)
	return c.distance_to(p)
