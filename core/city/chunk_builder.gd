class_name ChunkBuilder
extends RefCounted
## Turns a city package into nodes in the comic style E look: ground and boundary walls for the whole city,
## and per chunk the roads, buildings, ramps, areas and props. Each chunk's buildings, with their outlines and
## roof props, are one mesh and one collision shape. All colours are rule-based
## (kind + a hash of the id), so every generated city gets the same look without hand-made art.

const INK := Color("#111111")
## Road fills; the black "casing" drawn under all of them becomes the curbs and merges at junctions.
const ROAD_COLOR := {
	"highway": Color("#34426a"), "avenue": Color("#3b4a6b"), "street": Color("#3f4d6e"),
	"alley": Color("#55607c"), "path": Color("#d8c69a"),
}
## Fill heights: wider roads a hair above narrower ones, every fill above every casing.
const ROAD_Y := {"path": 0.02, "alley": 0.025, "street": 0.03, "avenue": 0.035, "highway": 0.04}
const CASING_Y := 0.014
const CASING := 0.4 ## metres of black on each side of a road
const BUILDING_PALETTE := {
	"residential": [Color("#ff7a3d"), Color("#ff5fa2"), Color("#ffcf33"), Color("#ffa36e")],
	"commercial": [Color("#2ec4b6"), Color("#ff2d55"), Color("#1e90ff")],
	"office": [Color("#8f5cff"), Color("#4d7cff")],
	"industrial": [Color("#6b7894"), Color("#9aa05a")],
	"civic": [Color("#f2e3b3"), Color("#c9a8ff")],
}
const KIND_ID := {"residential": 0.0, "commercial": 1.0, "office": 2.0, "industrial": 3.0, "civic": 4.0}
const KIND_PROP := 5.0
const KIND_OUTLINE := 9.0
const AREA_COLOR := {"park": Color("#7ed957"), "water": Color("#3fa9f5"), "plaza": Color("#d8c69a")}
const YELLOW := Color("#ffd400")
const WHITE := Color("#ffffff")
const WALL_HEIGHT := 30.0
const ROOF_RIM := 0.3
const CORNER := 0.25
const BASE_BAND := 0.3
const OUTSET := 0.02 ## outline quads sit this far off their surface

const BUILDING_SHADER := preload("res://core/city/building.gdshader")
const BUILDING_LOW_SHADER := preload("res://core/city/building_low.gdshader")
const FLAT_SHADER := preload("res://core/art/flat.gdshader")
const GROUND_SHADER := preload("res://core/art/ground.gdshader")

static var _building_material: ShaderMaterial
static var _flat_material: ShaderMaterial
static var _ground_material: ShaderMaterial


## Shared by every chunk: facades, outlines and the see-through fade (building.gdshader).
static func building_material() -> ShaderMaterial:
	if _building_material == null:
		_building_material = ShaderMaterial.new()
		_building_material.shader = BUILDING_SHADER
	return _building_material


## The dithered fade round the car costs phone GPUs on every building: the low quality setting drops it.
static func set_see_through(on: bool) -> void:
	building_material().shader = BUILDING_SHADER if on else BUILDING_LOW_SHADER


## Vertex-coloured comic material for roads, areas, ramps and props.
static func flat_material() -> ShaderMaterial:
	if _flat_material == null:
		_flat_material = ShaderMaterial.new()
		_flat_material.shader = FLAT_SHADER
	return _flat_material


static func ground_material() -> ShaderMaterial:
	if _ground_material == null:
		_ground_material = ShaderMaterial.new()
		_ground_material.shader = GROUND_SHADER
	return _ground_material


## Ground and walls plus every chunk at once (small cities and tests; the game streams with CityStreamer).
static func build_world(pkg: CityPackage) -> Node3D:
	var world := Node3D.new()
	world.name = "City"
	world.add_child(build_ground(pkg))
	for id in pkg.chunk_ids():
		var chunk := build_chunk(pkg.load_chunk(id))
		chunk.name = "Chunk_%s" % id
		world.add_child(chunk)
	return world


static func build_chunk(chunk: Dictionary, labels_cap: int = -1) -> Node3D:
	var root := Node3D.new()
	root.name = "Chunk"
	var roads: Array = chunk.get("roads", [])
	if not roads.is_empty():
		root.add_child(_roads(roads))
	var areas: Array = chunk.get("areas", [])
	if not areas.is_empty():
		root.add_child(_areas(areas))
	if not roads.is_empty() or areas.any(func(a): return str(a.get("kind")) == "water"):
		root.add_child(Water.from_chunk(chunk))
	var rails: Array = chunk.get("rails", [])
	if not rails.is_empty():
		root.add_child(_rails(rails))
	var bridges := roads.filter(func(r): return r.get("bridge", false))
	if not bridges.is_empty():
		root.add_child(_bridges(bridges))
	var buildings: Array = chunk.get("buildings", [])
	if not buildings.is_empty():
		root.add_child(_buildings(buildings))
	for r in chunk.get("ramps", []):
		root.add_child(_ramp(r))
	var props := PropBuilder.build(chunk.get("props", []), buildings, labels_cap)
	if props.get_child_count() > 0:
		root.add_child(props)
	else:
		props.free()
	root.set_meta("counts", {"roads": roads.size(), "buildings": buildings.size(), "ramps": chunk.get("ramps", []).size(),
			"areas": areas.size(), "props": chunk.get("props", []).size()})
	return root


## Stable 0..1 value for a feature id (colour picks, roof props) so a city looks the same on every run.
static func id_hash(id: String, salt: int = 0) -> float:
	# rand_from_seed mixes the bits: neighbouring OSM ids would otherwise give neighbouring values.
	return float(rand_from_seed(hash(id) + salt * 7919)[0] % 10007) / 10007.0


static func building_color(b: Dictionary) -> Color:
	var palette: Array = BUILDING_PALETTE.get(str(b.get("kind")), BUILDING_PALETTE["residential"])
	return palette[int(id_hash(str(b.get("id", "")), 1) * palette.size()) % palette.size()]


# --- ground and walls ---------------------------------------------------------------------------------

## The paved ground under the whole city and invisible walls on its bounds (built once, never streamed).
static func build_ground(pkg: CityPackage) -> Node3D:
	var b := pkg.bounds()
	var body := StaticBody3D.new()
	body.name = "Ground"
	var margin := 40.0
	var size := Vector3(b.size.x + margin * 2.0, 1.0, b.size.y + margin * 2.0)
	var center := Vector3(b.get_center().x, -0.5, b.get_center().y)
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = ground_material()
	mi.mesh = mesh
	mi.position = center
	body.add_child(mi)
	_add_box_shape(body, size, center)
	var h := WALL_HEIGHT
	var cx := b.get_center().x
	var cz := b.get_center().y
	_add_box_shape(body, Vector3(b.size.x + 2.0, h, 1.0), Vector3(cx, h / 2.0, b.position.y - 0.5))
	_add_box_shape(body, Vector3(b.size.x + 2.0, h, 1.0), Vector3(cx, h / 2.0, b.end.y + 0.5))
	_add_box_shape(body, Vector3(1.0, h, b.size.y + 2.0), Vector3(b.position.x - 0.5, h / 2.0, cz))
	_add_box_shape(body, Vector3(1.0, h, b.size.y + 2.0), Vector3(b.end.x + 0.5, h / 2.0, cz))
	return body


static func _add_box_shape(body: StaticBody3D, size: Vector3, pos: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	cs.position = pos
	body.add_child(cs)


# --- roads --------------------------------------------------------------------------------------------

static func _roads(roads: Array) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Casing first and lowest: where no other road's fill covers it, it shows as a black curb.
	for r in roads:
		var w := float(r.get("width", 8.0)) + CASING * 2.0
		_each_segment(r, func(a: Vector2, b: Vector2, dir: Vector2):
			_strip(st, a - dir * w / 2.0, b + dir * w / 2.0, w, CASING_Y, INK))
	for r in roads:
		var kind := str(r.get("kind", "street"))
		var y: float = ROAD_Y.get(kind, 0.03)
		var c: Color = ROAD_COLOR.get(kind, ROAD_COLOR["street"])
		var w := float(r.get("width", 8.0))
		_each_segment(r, func(a: Vector2, b: Vector2, dir: Vector2):
			# Extended by half a width so corners and junctions are filled.
			_strip(st, a - dir * w / 2.0, b + dir * w / 2.0, w, y, c)
			if kind in ["highway", "avenue"]:
				_strip(st, a + dir * 2.0, b - dir * 2.0, 0.3, y + 0.004, YELLOW)
			elif kind == "street":
				_dashes(st, a, b, y + 0.004))
	var mi := MeshInstance3D.new()
	mi.name = "Roads"
	mi.mesh = st.commit()
	mi.material_override = flat_material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static func _each_segment(r: Dictionary, fn: Callable) -> void:
	var pts: Array = r.get("points", [])
	for i in pts.size() - 1:
		var a := Vector2(pts[i][0], pts[i][1])
		var b := Vector2(pts[i + 1][0], pts[i + 1][1])
		if a.distance_to(b) > 0.01:
			fn.call(a, b, (b - a).normalized())


static func _strip(st: SurfaceTool, a: Vector2, b: Vector2, w: float, y: float, c: Color) -> void:
	var n := (b - a).normalized().orthogonal() * (w / 2.0)
	_quad(st, _v3(a + n, y), _v3(b + n, y), _v3(b - n, y), _v3(a - n, y), Vector3.UP, c)


static func _dashes(st: SurfaceTool, a: Vector2, b: Vector2, y: float) -> void:
	var length := a.distance_to(b)
	var dir := (b - a) / length
	var t := 4.0
	while t + 3.0 < length - 4.0:
		_strip(st, a + dir * t, a + dir * (t + 3.0), 0.25, y, WHITE)
		t += 9.0


# --- railways and bridges -----------------------------------------------------------------------------

## Track beds with two rails and sleepers; tram tracks lie in the street (above the road surface).
static func _rails(rails: Array) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in rails:
		var tram := str(r.get("kind")) == "tram"
		var y := 0.047 if tram else 0.03
		_each_segment(r, func(a: Vector2, b: Vector2, dir: Vector2):
			if not tram:
				_strip(st, a - dir * 1.5, b + dir * 1.5, 4.2, y - 0.006, Color("#6b5a4a"))
				var length := a.distance_to(b)
				var t := 0.0
				while t < length:
					_strip(st, a + dir * t, a + dir * minf(t + 0.25, length), 2.6, y - 0.003, Color("#3a2e24"))
					t += 0.9
			var side := Vector2(-dir.y, dir.x) * 0.72
			for k: float in [-1.0, 1.0]:
				_strip(st, a + side * k, b + side * k, 0.12, y, Color("#c9ccd4")))
	var mi := MeshInstance3D.new()
	mi.name = "Rails"
	mi.mesh = st.commit()
	mi.material_override = flat_material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Low parapet walls along both edges of bridge roads (solid: cars bounce off them).
static func _bridges(roads: Array) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "Bridges"
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in roads:
		var w := float(r.get("width", 8.0))
		_each_segment(r, func(a: Vector2, b: Vector2, dir: Vector2):
			var side := Vector2(-dir.y, dir.x) * (w / 2.0 + 0.2)
			for k: float in [-1.0, 1.0]:
				var m := (a + b) / 2.0 + side * k
				var size := Vector3(0.35, 0.9, a.distance_to(b))
				var basis := Basis(Vector3.UP, atan2(-dir.x, -dir.y))
				var c := Vector3(m.x, 0.45, m.y)
				for f in [[Vector3.UP, size.y / 2.0], [Vector3.RIGHT, size.x / 2.0], [Vector3.LEFT, size.x / 2.0]]:
					var n: Vector3 = basis * f[0]
					var u: Vector3 = basis * (Vector3.BACK * size.z / 2.0)
					var v: Vector3 = basis * (Vector3.UP * size.y / 2.0 if f[0] != Vector3.UP else Vector3.RIGHT * size.x / 2.0)
					var o: Vector3 = c + n * float(f[1])
					_quad(st, o - u - v, o + u - v, o + u + v, o - u + v, n, Color("#c9c1a3") if f[0] == Vector3.UP else Color("#9a927a"))
				var cs := CollisionShape3D.new()
				var box := BoxShape3D.new()
				box.size = size
				cs.shape = box
				cs.transform = Transform3D(basis, c)
				body.add_child(cs))
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = flat_material()
	body.add_child(mi)
	return body


# --- areas --------------------------------------------------------------------------------------------

static func _areas(areas: Array) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for a in areas:
		var poly := _poly(a.get("polygon", []))
		var kind := str(a.get("kind"))
		var c: Color = AREA_COLOR.get(kind, AREA_COLOR["plaza"])
		var idx := Geometry2D.triangulate_polygon(poly)
		for i in range(0, idx.size(), 3):
			_tri(st, _v3(poly[idx[i]], 0.008), _v3(poly[idx[i + 1]], 0.008), _v3(poly[idx[i + 2]], 0.008), Vector3.UP, c)
		if kind != "plaza":
			for i in poly.size():
				_strip(st, poly[i], poly[(i + 1) % poly.size()], 0.35, 0.011, INK)
	var mi := MeshInstance3D.new()
	mi.name = "Areas"
	mi.mesh = st.commit()
	mi.material_override = flat_material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


# --- buildings ----------------------------------------------------------------------------------------

static func _buildings(buildings: Array) -> Node3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := PackedVector3Array()
	for b in buildings:
		var poly := _poly(b.get("footprint", []))
		if poly.size() < 3:
			continue
		var h := float(b.get("height", 8.0))
		var roof := building_color(b)
		var kind: float = KIND_ID.get(str(b.get("kind")), 0.0)
		var uv := Vector2(kind, h)
		var ink := Vector2(KIND_OUTLINE, h)
		var ccw := _signed_area(poly) > 0.0
		for j in poly.size():
			var a := poly[j]
			var c := poly[(j + 1) % poly.size()]
			var e := c - a
			var length := e.length()
			if length < 0.05:
				continue
			var dir := e / length
			var n2 := Vector2(dir.y, -dir.x) if ccw else Vector2(-dir.y, dir.x) # outward
			var n := Vector3(n2.x, 0.0, n2.y)
			var v := [_v3(a, 0.0), _v3(c, 0.0), _v3(c, h), _v3(a, h)]
			_bquad(st, v, n, roof, uv, [Vector2(0, 0), Vector2(length, 0), Vector2(length, h), Vector2(0, h)])
			faces.append_array([v[0], v[1], v[2], v[0], v[2], v[3]])
			# Outlines: corner strips at both ends of the wall, a band at its foot, a rim on the roof.
			var o := n2 * OUTSET
			var cw := minf(CORNER, length / 2.0)
			_wall_rect(st, a + o, a + o + dir * cw, 0.0, h, n, ink)
			_wall_rect(st, c + o - dir * cw, c + o, 0.0, h, n, ink)
			_wall_rect(st, a + o, c + o, 0.0, BASE_BAND, n, ink)
			var rim := [_v3(a, h + 0.03), _v3(c, h + 0.03), _v3(c - n2 * ROOF_RIM, h + 0.03), _v3(a - n2 * ROOF_RIM, h + 0.03)]
			_bquad(st, rim, Vector3.UP, INK, ink, [])
		var idx := Geometry2D.triangulate_polygon(poly)
		for k in range(0, idx.size(), 3):
			var t := [_v3(poly[idx[k]], h), _v3(poly[idx[k + 1]], h), _v3(poly[idx[k + 2]], h)]
			_btri(st, t[0], t[1], t[2], Vector3.UP, roof, uv, [])
			faces.append_array(t)
		_roof_props(st, b, poly, h)
	var root := StaticBody3D.new()
	root.name = "Buildings"
	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = st.commit()
	mi.material_override = building_material()
	root.add_child(mi)
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	root.add_child(cs)
	return root


static func _wall_rect(st: SurfaceTool, a: Vector2, c: Vector2, y0: float, y1: float, n: Vector3, uv: Vector2) -> void:
	_bquad(st, [_v3(a, y0), _v3(c, y0), _v3(c, y1), _v3(a, y1)], n, INK, uv, [])


## AC units and water tanks on roofs over 8 m: up to three hashed boxes, only where they fit on the roof.
static func _roof_props(st: SurfaceTool, b: Dictionary, poly: PackedVector2Array, h: float) -> void:
	if h < 8.0 or absf(_signed_area(poly)) < 60.0:
		return
	var id := str(b.get("id", ""))
	var centre := Vector2.ZERO
	for p in poly:
		centre += p
	centre /= poly.size()
	var count := int(id_hash(id, 2) * 4.0)
	for i in count:
		var off := Vector2(id_hash(id, 10 + i) - 0.5, id_hash(id, 20 + i) - 0.5) * 6.0
		var p := centre + off
		if not Geometry2D.is_point_in_polygon(p, poly):
			continue
		var tank := id_hash(id, 30 + i) > 0.7
		var size := Vector3(1.6, 1.8, 1.6) if tank else Vector3(1.3, 0.9, 0.9)
		var color := Color("#8a6d4a") if tank else Color("#b9bcc4")
		_box(st, Vector3(p.x, h + size.y / 2.0, p.y), size, color)


## An axis-aligned box in the building mesh (roof props: flat shaded, no windows, black base rim).
static func _box(st: SurfaceTool, c: Vector3, s: Vector3, color: Color) -> void:
	var hx := s.x / 2.0
	var hy := s.y / 2.0
	var hz := s.z / 2.0
	var uv := Vector2(KIND_PROP, 0.0)
	var p := func(x: float, y: float, z: float) -> Vector3: return c + Vector3(x * hx, y * hy, z * hz)
	_bquad(st, [p.call(-1, 1, -1), p.call(1, 1, -1), p.call(1, 1, 1), p.call(-1, 1, 1)], Vector3.UP, color, uv, [])
	_bquad(st, [p.call(-1, -1, 1), p.call(1, -1, 1), p.call(1, 1, 1), p.call(-1, 1, 1)], Vector3.BACK, color, uv, [])
	_bquad(st, [p.call(-1, -1, -1), p.call(1, -1, -1), p.call(1, 1, -1), p.call(-1, 1, -1)], Vector3.FORWARD, color, uv, [])
	_bquad(st, [p.call(1, -1, -1), p.call(1, -1, 1), p.call(1, 1, 1), p.call(1, 1, -1)], Vector3.RIGHT, color, uv, [])
	_bquad(st, [p.call(-1, -1, -1), p.call(-1, -1, 1), p.call(-1, 1, 1), p.call(-1, 1, -1)], Vector3.LEFT, color, uv, [])


# --- ramps --------------------------------------------------------------------------------------------

## A wedge rising along its heading: low edge at the back, high edge (and a vertical drop) at the front.
static func _ramp(r: Dictionary) -> StaticBody3D:
	var l := float(r.get("length", 12.0))
	var w := float(r.get("width", 6.0))
	var h := float(r.get("height", 2.0))
	var hw := w / 2.0
	var hl := l / 2.0
	var bl := Vector3(-hw, 0, hl)
	var br := Vector3(hw, 0, hl)
	var fl := Vector3(-hw, 0, -hl)
	var fr := Vector3(hw, 0, -hl)
	var tl := Vector3(-hw, h, -hl)
	var tr := Vector3(hw, h, -hl)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var slope := Vector3(0, l, h).normalized()
	_quad(st, bl, br, tr, tl, slope, YELLOW)
	# Black chevron stripes across the slope.
	var lift := slope * 0.02
	for i in range(1, 6, 2):
		var t0 := float(i) / 6.0
		var t1 := float(i + 1) / 6.0 - 0.06
		_quad(st, bl.lerp(tl, t0) + lift, br.lerp(tr, t0) + lift, br.lerp(tr, t1) + lift, bl.lerp(tl, t1) + lift, slope, INK)
	_quad(st, fl, fr, tr, tl, Vector3(0, 0, -1), Color("#c9a400"))
	_tri(st, bl, fl, tl, Vector3(-1, 0, 0), Color("#c9a400"))
	_tri(st, br, fr, tr, Vector3(1, 0, 0), Color("#c9a400"))
	var body := StaticBody3D.new()
	body.name = "Ramp"
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = flat_material()
	body.add_child(mi)
	var shape := ConvexPolygonShape3D.new()
	shape.points = PackedVector3Array([bl, br, fl, fr, tl, tr])
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	var p: Array = r.get("position", [0, 0])
	body.position = Vector3(p[0], 0.0, p[1])
	body.rotation.y = deg_to_rad(float(r.get("heading_deg", 0.0)))
	return body


# --- helpers ------------------------------------------------------------------------------------------

static func _poly(points: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in points:
		out.append(Vector2(p[0], p[1]))
	return out


static func _v3(p: Vector2, y: float) -> Vector3:
	return Vector3(p.x, y, p.y)


static func _signed_area(poly: PackedVector2Array) -> float:
	var s := 0.0
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		s += a.x * b.y - b.x * a.y
	return s / 2.0


## Adds a triangle facing `normal` whatever order the corners come in (Godot's front faces are clockwise).
static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, normal: Vector3, color: Color) -> void:
	if (b - a).cross(c - a).dot(normal) > 0.0:
		var t := b
		b = c
		c = t
	for v in [a, b, c]:
		st.set_color(color)
		st.set_normal(normal)
		st.add_vertex(v)


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, color: Color) -> void:
	_tri(st, a, b, c, normal, color)
	_tri(st, a, c, d, normal, color)


## Building-mesh triangle: every vertex carries UV (kind, height) and UV2 (wall coordinates, or -1 off walls).
static func _btri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, normal: Vector3, color: Color, uv: Vector2, uv2s: Array) -> void:
	var v := [a, b, c]
	var w: Array = uv2s if uv2s.size() == 3 else [Vector2(-1, -1), Vector2(-1, -1), Vector2(-1, -1)]
	if (b - a).cross(c - a).dot(normal) > 0.0:
		v = [a, c, b]
		w = [w[0], w[2], w[1]]
	for i in 3:
		st.set_color(color)
		st.set_normal(normal)
		st.set_uv(uv)
		st.set_uv2(w[i])
		st.add_vertex(v[i])


static func _bquad(st: SurfaceTool, v: Array, normal: Vector3, color: Color, uv: Vector2, uv2s: Array) -> void:
	var w: Array = uv2s if uv2s.size() == 4 else [Vector2(-1, -1), Vector2(-1, -1), Vector2(-1, -1), Vector2(-1, -1)]
	_btri(st, v[0], v[1], v[2], normal, color, uv, [w[0], w[1], w[2]])
	_btri(st, v[0], v[2], v[3], normal, color, uv, [w[0], w[2], w[3]])
