class_name CityPackage
extends RefCounted
## A city package written by citygen (format in cities/format.md): the manifest plus on-demand chunks.
## The game never knows which city it is in; it asks the package for bounds, spawn and anchors.

const FORMAT := 1

var dir: String
var data: Dictionary = {}
var errors: Array[String] = []
var _index := {} ## see _chunk_index
var _graph := {} ## see load_graph


static func load_from(p_dir: String) -> CityPackage:
	var p := CityPackage.new()
	p.dir = p_dir.trim_suffix("/")
	var path := p.dir + "/city.json"
	if not FileAccess.file_exists(path):
		p.errors.append("no city.json in %s" % p.dir)
		return p
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		p.errors.append("city.json is not a JSON object")
		return p
	p.data = parsed
	p.errors = validate_city(parsed)
	return p


func is_valid() -> bool:
	return errors.is_empty()


func city_name() -> String:
	return str(data.get("name", ""))


func attribution() -> String:
	return str(data.get("attribution", ""))


## Playable area on the ground plane: x east, y = world z.
func bounds() -> Rect2:
	var b: Dictionary = data["bounds"]
	var mn := Vector2(b["min"][0], b["min"][1])
	var mx := Vector2(b["max"][0], b["max"][1])
	return Rect2(mn, mx - mn)


func spawn_position() -> Vector3:
	var p: Array = data["spawn"]["position"]
	return Vector3(p[0], p[1], p[2])


func spawn_heading() -> float:
	return deg_to_rad(float(data["spawn"].get("heading_deg", 0.0)))


func chunk_ids() -> Array[String]:
	var out: Array[String] = []
	for c in data.get("chunks", []):
		out.append(str(c["id"]))
	return out


## The ground area a chunk covers, or an empty Rect2 when the manifest does not say (then it is always loaded).
func chunk_rect(id: String) -> Rect2:
	return _chunk_index().get(id, {}).get("rect", Rect2())


## id -> {entry: the manifest's, rect: Rect2}, built once: lookups happen inside per-chunk loops.
func _chunk_index() -> Dictionary:
	if _index.is_empty():
		for c in data.get("chunks", []):
			var rect := Rect2()
			if typeof(c.get("bounds")) == TYPE_DICTIONARY:
				var mn := Vector2(c["bounds"]["min"][0], c["bounds"]["min"][1])
				var mx := Vector2(c["bounds"]["max"][0], c["bounds"]["max"][1])
				rect = Rect2(mn, mx - mn)
			_index[str(c["id"])] = {"entry": c, "rect": rect}
	return _index


## How busy and how industrial the area around `pos` is: the average of the chunks within `radius` metres
## (citygen writes "density" and "industrial" per chunk). {density: 0..1, industrial: 0..1}.
func density_near(pos: Vector3, radius: float = 200.0) -> Dictionary:
	var d := 0.0
	var ind := 0.0
	var n := 0
	var p := Vector2(pos.x, pos.z)
	for c in data.get("chunks", []):
		var r := chunk_rect(str(c["id"]))
		if r.size != Vector2.ZERO and r.grow(radius).has_point(p):
			d += float(c.get("density", 0.6))
			ind += float(c.get("industrial", 0.0))
			n += 1
	return {"density": d / n if n > 0 else 0.6, "industrial": ind / n if n > 0 else 0.0}


## Folder names under `root` that hold a city.json, sorted (the cities the game can load).
static func list_ids(root: String = "res://cities") -> Array[String]:
	var out: Array[String] = []
	for d in DirAccess.get_directories_at(root):
		if FileAccess.file_exists("%s/%s/city.json" % [root, d]):
			out.append(d)
	out.sort()
	return out


## The chunk's contents, or {} (with an error pushed) when the file is missing or broken.
func load_chunk(id: String) -> Dictionary:
	var found: Dictionary = _chunk_index().get(id, {})
	if not found.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string("%s/%s" % [dir, found["entry"]["file"]]))
		if typeof(parsed) == TYPE_DICTIONARY:
			return parsed
		push_error("CityPackage: chunk %s in %s is unreadable" % [id, dir])
		return {}
	push_error("CityPackage: no chunk %s in %s" % [id, dir])
	return {}


## The traffic road network (graph.json, written by citygen), or {} for a package without one.
## graph.json, parsed once (callers share it: do not change it); {} when there is none.
func load_graph() -> Dictionary:
	var file := str(data.get("graph", ""))
	if file == "":
		return {}
	if _graph.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string("%s/%s" % [dir, file]))
		_graph = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	return _graph


## The anchor with this id (OSM "n123" or an editor POI "p1"), as {name, type, position: Vector3}; {} if none.
func anchor_by_id(id: String) -> Dictionary:
	for a in data.get("anchors", []):
		if str(a.get("id", "")) == id:
			return {"name": str(a.get("name", id)), "type": str(a.get("type", "")), "position": Vector3(a["position"][0], 0.0, a["position"][1])}
	return {}


func city_id() -> String:
	return str(data.get("id", dir.get_file()))


## Anchors of one type ("police", "hospital", ...) as [{id, name, position: Vector3, price, slots}], for missions.
## `price` (default 0) and `slots` (default 3) are optional anchor fields: what a safehouse costs and how many cars
## its garage holds.
func anchors_of(type: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for a in data.get("anchors", []):
		if a.get("type") == type:
			out.append({"id": str(a.get("id", "")), "name": str(a.get("name", type)),
					"position": Vector3(a["position"][0], 0.0, a["position"][1]),
					"price": int(a.get("price", 0)), "slots": int(a.get("slots", Progress.GARAGE_SLOTS))})
	return out


static func validate_city(d: Dictionary) -> Array[String]:
	var e: Array[String] = []
	if int(d.get("format", 0)) != FORMAT:
		e.append("format must be %d (got %s)" % [FORMAT, str(d.get("format"))])
	for k in ["id", "name"]:
		if str(d.get(k, "")) == "":
			e.append("%s is missing" % k)
	var b = d.get("bounds")
	var bounds_ok: bool = typeof(b) == TYPE_DICTIONARY and _is_point(b.get("min")) and _is_point(b.get("max")) \
			and b["min"][0] < b["max"][0] and b["min"][1] < b["max"][1]
	if not bounds_ok:
		e.append("bounds needs min [x, z] < max [x, z]")
	var chunks = d.get("chunks")
	if typeof(chunks) != TYPE_ARRAY or chunks.is_empty():
		e.append("chunks must be a non-empty list")
	else:
		for c in chunks:
			if typeof(c) != TYPE_DICTIONARY or str(c.get("id", "")) == "" or str(c.get("file", "")) == "":
				e.append("chunk entry needs id and file: %s" % str(c))
	var anchors = d.get("anchors", [])
	var type_re := RegEx.create_from_string("^[a-z][a-z0-9_]*$")
	for a in (anchors if typeof(anchors) == TYPE_ARRAY else [anchors]):
		if typeof(a) != TYPE_DICTIONARY or type_re.search(str(a.get("type", ""))) == null or not _is_point(a.get("position")):
			e.append("bad anchor %s" % str(a))
	var spawn = d.get("spawn")
	if typeof(spawn) != TYPE_DICTIONARY or typeof(spawn.get("position")) != TYPE_ARRAY or spawn["position"].size() != 3:
		e.append("spawn.position must be [x, y, z]")
	elif bounds_ok:
		var p: Array = spawn["position"]
		if p[0] < b["min"][0] or p[0] > b["max"][0] or p[2] < b["min"][1] or p[2] > b["max"][1]:
			e.append("spawn.position is outside the bounds")
	return e


static func _is_point(p: Variant) -> bool:
	return typeof(p) == TYPE_ARRAY and p.size() == 2 and typeof(p[0]) in [TYPE_FLOAT, TYPE_INT] and typeof(p[1]) in [TYPE_FLOAT, TYPE_INT]
