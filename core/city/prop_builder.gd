class_name PropBuilder
extends RefCounted
## Street furniture for one chunk (comic style E), from the chunk's `props` (written by citygen):
## trees, street lamps and shop awnings, one MultiMesh per kind so thousands cost a few draw calls, plus
## shop signs (Label3D, capped on low quality) and a rooftop billboard on the chunk's tallest office or shop.
## Brand names are invented (data/art.json); shop signs show a category word, never a real shop's name.

const LABEL_RANGE := 110.0 ## metres from the camera: shop signs and billboard words
const ART := "res://data/art.json"
const FONT := preload("res://assets/fonts/Bangers-Regular.ttf")
const TOON := preload("res://core/art/toon_albedo.gdshader")
const OUTLINE := preload("res://core/art/outline_hull.gdshader")
const AWNING := preload("res://core/art/awning.gdshader")
const LANTERN := preload("res://core/art/lantern.gdshader")
const TYPES := ["tree", "lamp", "awning", "lantern", "crossing"]
## Night light on the ground under a prop: its width (m), how far ahead the lamp hangs, and its strength.
const POOLS := {
	"lamp": {"size": 7.0, "ahead": 1.3, "power": 0.3},
	"lantern": {"size": 3.5, "ahead": 0.95, "power": 0.3},
}
const LAMP_LIGHT := Color("#ffd98a")

static var _meshes := {}
static var _art := {}


static func build(props: Array, buildings: Array, labels_cap: int = -1) -> Node3D:
	var root := Node3D.new()
	root.name = "Props"
	var by_type := {}
	for p in props:
		by_type.get_or_add(str(p.get("type", "")), []).append(p)
	var field := PropField.new()
	field.name = "Breakables"
	for type in TYPES:
		var items: Array = by_type.get(type, [])
		if items.is_empty():
			continue
		var mesh := _multimesh(type, items)
		root.add_child(mesh)
		var pool: MultiMeshInstance3D = null
		if POOLS.has(type):
			pool = _pools(type, items)
			root.add_child(pool)
		if PropField.KINDS.has(type):
			for i in items.size():
				var pos: Array = items[i].get("position", [0, 0])
				field.add(type, Vector2(pos[0], pos[1]), float(items[i].get("size", 1.0)), mesh, i, pool)
	if field._cells.is_empty():
		field.free()
	else:
		root.add_child(field)
	var named: Array = by_type.get("awning", []).filter(func(a): return str(a.get("label", "")) != "")
	for a in spread_pick(named, labels_cap):
		root.add_child(_sign(a))
	var billboard := _billboard(buildings)
	if billboard != null:
		root.add_child(billboard)
	return root


## At most `cap` of `items` (all with a negative cap), taken evenly through the list, so a capped chunk's signs
## are not all in one corner of it. Pure.
static func spread_pick(items: Array, cap: int) -> Array:
	if cap < 0 or items.size() <= cap:
		return items
	var out := []
	for i in cap:
		out.append(items[i * items.size() / cap])
	return out


static func art() -> Dictionary:
	if _art.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(ART))
		_art = parsed if typeof(parsed) == TYPE_DICTIONARY else {"billboards": ["POW!"], "sign_colors": ["#ffd400"]}
	return _art


# --- multimeshes --------------------------------------------------------------------------------------

static func _multimesh(type: String, items: Array) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = type in ["awning", "lantern"]
	mm.mesh = mesh_for(type)
	mm.instance_count = items.size()
	for i in items.size():
		var p: Dictionary = items[i]
		var pos: Array = p.get("position", [0, 0])
		var basis := Basis(Vector3.UP, deg_to_rad(float(p.get("heading_deg", 0.0))))
		if type == "tree":
			var s := float(p.get("size", 1.0))
			basis = Basis(Vector3.UP, float(i) * 2.399).scaled(Vector3.ONE * s) # golden-angle spin per tree
		elif type == "awning" or type == "crossing":
			basis = basis * Basis.from_scale(Vector3(float(p.get("width", 4.0)), 1.0, 1.0))
		mm.set_instance_transform(i, Transform3D(basis, Vector3(pos[0], 0.0, pos[1])))
		if type in ["awning", "lantern"]:
			mm.set_instance_custom_data(i, Color(str(p.get("color", "#ff2d55"))))
	var mi := MultiMeshInstance3D.new()
	mi.name = type.capitalize() + "s"
	mi.multimesh = mm
	return mi


static func _pools(type: String, items: Array) -> MultiMeshInstance3D:
	var look: Dictionary = POOLS[type]
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = NightLights.quad()
	mm.instance_count = items.size()
	var size := float(look["size"])
	for i in items.size():
		var p: Dictionary = items[i]
		var pos: Array = p.get("position", [0, 0])
		var turn := Basis(Vector3.UP, deg_to_rad(float(p.get("heading_deg", 0.0))))
		var at := Vector3(pos[0], NightLights.HEIGHT, pos[1]) + turn * Vector3(0, 0, -float(look["ahead"]))
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(size, 1.0, size)), at))
		mm.set_instance_color(i, Color(str(p.get("color", "#ff2d55"))) if type == "lantern" else LAMP_LIGHT)
	var mi := MultiMeshInstance3D.new()
	mi.name = type.capitalize() + "Lights"
	mi.multimesh = mm
	mi.material_override = NightLights.material(Color.WHITE, float(look["power"]))
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	NightLights.register(mi)
	return mi


## The shared mesh of one prop type (built once). Local space: ground at y = 0, -z is the heading.
static func mesh_for(type: String) -> Mesh:
	if not _meshes.has(type):
		match type:
			"tree":
				_meshes[type] = _tree_mesh()
			"lamp":
				_meshes[type] = _lamp_mesh()
			"lantern":
				_meshes[type] = _lantern_mesh()
			"crossing":
				_meshes[type] = _crossing_mesh()
			_:
				_meshes[type] = _awning_mesh()
	return _meshes[type]


static func _material(color: Color, outline: float = 0.0, along_normal := false) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = TOON
	m.set_shader_parameter("albedo", color)
	if outline > 0.0:
		var o := ShaderMaterial.new()
		o.shader = OUTLINE
		o.set_shader_parameter("width", outline)
		o.set_shader_parameter("along_normal", along_normal)
		m.next_pass = o
	return m


static func _add(mesh: ArrayMesh, primitive: PrimitiveMesh, offset: Vector3, material: Material) -> void:
	var arrays := primitive.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i in verts.size():
		verts[i] += offset
	arrays[Mesh.ARRAY_VERTEX] = verts
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(mesh.get_surface_count() - 1, material)


static func _tree_mesh() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.18
	trunk.bottom_radius = 0.25
	trunk.height = 3.0
	trunk.radial_segments = 6
	_add(mesh, trunk, Vector3(0, 1.5, 0), _material(Color("#7a4a2a")))
	var crown := SphereMesh.new()
	crown.radius = 2.2
	crown.height = 3.8
	crown.radial_segments = 10
	crown.rings = 5
	_add(mesh, crown, Vector3(0, 4.4, 0), _material(Color("#2f9e44"), 0.18, true))
	var light := SphereMesh.new()
	light.radius = 0.8
	light.height = 1.0
	light.radial_segments = 8
	light.rings = 3
	_add(mesh, light, Vector3(-0.7, 5.6, -0.4), _material(Color("#69db7c")))
	return mesh


static func _lamp_mesh() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var pole := BoxMesh.new()
	pole.size = Vector3(0.18, 5.0, 0.18)
	_add(mesh, pole, Vector3(0, 2.5, 0), _material(Color("#2b2f3a"), 0.04))
	var arm := BoxMesh.new()
	arm.size = Vector3(0.12, 0.12, 1.4)
	_add(mesh, arm, Vector3(0, 4.95, -0.7), _material(Color("#2b2f3a")))
	var head := BoxMesh.new()
	head.size = Vector3(0.5, 0.25, 0.7)
	var lit := _material(Color("#fff6c8"), 0.05)
	lit.set_shader_parameter("glow", 1.0)
	_add(mesh, head, Vector3(0, 4.85, -1.3), lit)
	return mesh


## A short pole with an arm and a round paper lantern (colour per instance, glowing at night).
static func _lantern_mesh() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var pole := BoxMesh.new()
	pole.size = Vector3(0.12, 3.6, 0.12)
	_add(mesh, pole, Vector3(0, 1.8, 0), _material(Color("#2b2f3a"), 0.03))
	var arm := BoxMesh.new()
	arm.size = Vector3(0.08, 0.08, 1.0)
	_add(mesh, arm, Vector3(0, 3.55, -0.5), _material(Color("#2b2f3a")))
	var ball := SphereMesh.new()
	ball.radius = 0.35
	ball.height = 0.6
	ball.radial_segments = 8
	ball.rings = 4
	var m := ShaderMaterial.new()
	m.shader = LANTERN
	var o := ShaderMaterial.new()
	o.shader = OUTLINE
	o.set_shader_parameter("width", 0.05)
	o.set_shader_parameter("along_normal", true)
	m.next_pass = o
	_add(mesh, ball, Vector3(0, 3.1, -0.95), m)
	return mesh


## Zebra stripes across a road 1 m wide (scaled to the road's width per instance), 3 m along it.
static func _crossing_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stripes := 7
	for i in stripes:
		var x0 := -0.5 + (float(i) + 0.2) / stripes
		var x1 := -0.5 + (float(i) + 0.75) / stripes
		var q := [Vector3(x0, 0.055, -1.5), Vector3(x1, 0.055, -1.5), Vector3(x1, 0.055, 1.5), Vector3(x0, 0.055, 1.5)]
		for k in [0, 1, 2, 0, 2, 3]: # clockwise seen from above: front faces
			st.set_color(Color.WHITE)
			st.set_normal(Vector3.UP)
			st.add_vertex(q[k])
	var mesh := st.commit()
	mesh.surface_set_material(0, ChunkBuilder.flat_material())
	return mesh


## A 1 m wide awning (scaled to the shop's width per instance), sloping down and out from the wall at 3 m.
static func _awning_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var depth := 1.4
	var top := 3.4
	var drop := 0.6
	var q: Array[Vector3] = [Vector3(-0.5, top, 0.0), Vector3(0.5, top, 0.0), Vector3(0.5, top - drop, -depth), Vector3(-0.5, top - drop, -depth)]
	var uvs := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	var n: Vector3 = (q[1] - q[0]).cross(q[3] - q[0]).normalized()
	if n.y < 0.0:
		n = -n
	for i in [0, 1, 2, 0, 2, 3]:
		st.set_normal(n)
		st.set_uv(uvs[i])
		st.add_vertex(q[i])
	# Valance: the short front flap.
	var f: Array[Vector3] = [q[3], q[2], q[2] + Vector3(0, -0.35, 0), q[3] + Vector3(0, -0.35, 0)]
	for i in [0, 1, 2, 0, 2, 3]:
		st.set_normal(Vector3.FORWARD)
		st.set_uv(uvs[i])
		st.add_vertex(f[i])
	var mesh := st.commit()
	var m := ShaderMaterial.new()
	m.shader = AWNING
	mesh.surface_set_material(0, m)
	return mesh


# --- signs and billboards -----------------------------------------------------------------------------

static func _label(text: String, size: int, color: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = FONT
	l.font_size = size
	l.outline_size = int(size * 0.35)
	l.modulate = color
	l.outline_modulate = Color("#111111")
	l.pixel_size = 0.02
	l.double_sided = true
	return l


## Text this far from the camera is too small to read and not worth drawing. The camera rides 40 to 70 m up.
static func _cull_far(l: Label3D) -> void:
	l.visibility_range_end = LABEL_RANGE
	l.visibility_range_end_margin = 10.0


## A shop's category word over its awning, always turned to the camera.
static func _sign(a: Dictionary) -> Label3D:
	var colors: Array = art()["sign_colors"]
	var l := _label(str(a["label"]), 64, Color(colors[abs(hash(str(a.get("label")))) % colors.size()]))
	l.name = "Sign"
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = false
	_cull_far(l)
	var pos: Array = a["position"]
	var out := Basis(Vector3.UP, deg_to_rad(float(a.get("heading_deg", 0.0)))) * Vector3(0, 0, -0.8)
	l.position = Vector3(pos[0], 4.4, pos[1]) + out
	return l


## A billboard on the tallest office or commercial building (12 m or more), facing south (the camera side).
static func _billboard(buildings: Array) -> Node3D:
	var best := {}
	for b in buildings:
		if str(b.get("kind")) in ["office", "commercial"] and float(b.get("height", 0.0)) >= 12.0:
			if best.is_empty() or float(b["height"]) > float(best["height"]):
				best = b
	if best.is_empty():
		return null
	var poly: Array = best["footprint"]
	var c := Vector2.ZERO
	for p in poly:
		c += Vector2(p[0], p[1])
	c /= poly.size()
	if not Geometry2D.is_point_in_polygon(c, ChunkBuilder._poly(poly)):
		return null
	var h := float(best["height"])
	var root := Node3D.new()
	root.name = "Billboard"
	root.position = Vector3(c.x, h, c.y)
	var board := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(8.0, 3.0, 0.3)
	board.mesh = box
	board.material_override = _material(Color.WHITE, 0.12)
	board.position = Vector3(0, 3.2, 0)
	root.add_child(board)
	for side in [-1.0, 1.0]:
		var post := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.25, 1.8, 0.25)
		post.mesh = pm
		post.material_override = _material(Color("#2b2f3a"))
		post.position = Vector3(side * 2.8, 0.9, 0)
		root.add_child(post)
	var brands: Array = art()["billboards"]
	var text := _label(brands[abs(hash(str(best.get("id", "")))) % brands.size()], 140, Color("#ff2d55"))
	text.position = Vector3(0, 3.2, 0.2)
	text.rotation.x = deg_to_rad(-30.0) # lean back towards the high camera
	_cull_far(text)
	root.add_child(text)
	return root
