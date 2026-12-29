extends "res://tests/test_case.gd"

const TOWN := "res://cities/testtown"


func test_testtown_loads() -> void:
	var p := CityPackage.load_from(TOWN)
	check(p.is_valid(), "valid: %s" % ", ".join(p.errors))
	eq(p.city_name(), "Testtown", "name")
	check(p.bounds().has_point(Vector2(p.spawn_position().x, p.spawn_position().z)), "spawn inside the bounds")
	eq(p.chunk_ids(), ["0_0"] as Array[String], "one chunk")
	var chunk := p.load_chunk("0_0")
	check(chunk.get("roads", []).size() > 5 and chunk.get("buildings", []).size() > 20, "roads and buildings")
	eq(p.anchors_of("police").size(), 1, "one police anchor")
	check(p.anchors_of("police")[0]["position"] is Vector3, "anchor positions are Vector3")


func test_invalid_manifests_are_reported() -> void:
	check(not CityPackage.load_from("res://cities/nowhere").is_valid(), "missing package")
	var e := CityPackage.validate_city({"format": 2, "id": "x", "bounds": {"min": [0, 0], "max": [10, 10]},
			"chunks": [{"id": "0_0", "file": "c.json"}], "spawn": {"position": [50, 0, 5]}})
	check(e.size() == 3, "format, name and spawn are reported (%s)" % ", ".join(e))
	check(not CityPackage.validate_city({"format": 1}).is_empty(), "empty manifest is invalid without crashing")


func test_chunk_builder() -> void:
	var p := CityPackage.load_from(TOWN)
	var chunk := p.load_chunk("0_0")
	var node := ChunkBuilder.build_chunk(chunk)
	var counts: Dictionary = node.get_meta("counts")
	eq(counts["buildings"], chunk["buildings"].size(), "every building built")
	eq(counts["ramps"], 2, "two ramps")
	var buildings := node.get_node("Buildings") as StaticBody3D
	check(buildings != null, "buildings merged into one static body")
	var mesh := (buildings.get_node("Mesh") as MeshInstance3D).mesh
	eq(mesh.get_surface_count(), 1, "one mesh surface for all buildings")
	var shape := (buildings.get_child(1) as CollisionShape3D).shape as ConcavePolygonShape3D
	check(shape.get_faces().size() > chunk["buildings"].size() * 12, "collision faces for walls and roofs")
	node.free()


func test_l_shaped_building_geometry() -> void:
	var st := {"buildings": [{"id": "b1", "kind": "office", "height": 10, "footprint": [[0, 0], [20, 0], [20, 8], [8, 8], [8, 20], [0, 20]]}]}
	var node := ChunkBuilder.build_chunk(st)
	var arrays := ((node.get_node("Buildings/Mesh") as MeshInstance3D).mesh as ArrayMesh).surface_get_arrays(0)
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var uv2: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var walls := 0
	var outline := 0
	var roof := 0
	for i in uv.size():
		if uv[i].x == ChunkBuilder.KIND_OUTLINE:
			outline += 1
		elif uv2[i].x >= 0.0:
			walls += 1
			check(uv[i] == Vector2(2.0, 10.0), "walls carry (office kind, height)")
		elif uv[i].x == 2.0:
			roof += 1
	eq(walls, 6 * 6, "6 walls of 2 triangles, with wall coordinates in UV2")
	eq(roof, 4 * 3, "a 4-triangle concave roof")
	eq(outline, 6 * 4 * 6, "4 outline quads per wall: 2 corner strips, the foot band and the roof rim")
	node.free()


func test_roads_have_a_casing_under_every_fill() -> void:
	var node := ChunkBuilder.build_chunk({"roads": [{"kind": "street", "width": 8, "points": [[0, 0], [50, 0]]}]})
	var arrays := ((node.get_node("Roads") as MeshInstance3D).mesh as ArrayMesh).surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var casing_y := -1.0
	var fill_y := -1.0
	var casing_w := 0.0
	for i in verts.size():
		if colors[i].is_equal_approx(ChunkBuilder.INK):
			casing_y = verts[i].y
			casing_w = maxf(casing_w, absf(verts[i].z) * 2.0)
		elif colors[i].is_equal_approx(ChunkBuilder.ROAD_COLOR["street"]):
			fill_y = verts[i].y
	check(casing_y >= 0.0 and casing_y < fill_y, "casing (%.3f) under the fill (%.3f)" % [casing_y, fill_y])
	near(casing_w, 8.0 + ChunkBuilder.CASING * 2.0, 0.01, "casing is wider than the road")
	node.free()


func test_props_are_multimeshes() -> void:
	var props := [
		{"type": "tree", "position": [0, 0], "size": 1.0}, {"type": "tree", "position": [5, 5], "size": 1.2},
		{"type": "lamp", "position": [10, 0], "heading_deg": 90},
		{"type": "awning", "position": [20, 0], "heading_deg": 0, "width": 4, "label": "BAKERY", "color": "#ff2d55"},
		{"type": "awning", "position": [30, 0], "heading_deg": 0, "width": 3, "label": "BAR", "color": "#2ec4b6"},
	]
	var node := ChunkBuilder.build_chunk({"props": props}, 1)
	var root := node.get_node("Props")
	eq((root.get_node("Trees") as MultiMeshInstance3D).multimesh.instance_count, 2, "trees in one MultiMesh")
	eq((root.get_node("Lamps") as MultiMeshInstance3D).multimesh.instance_count, 1, "lamps")
	var awnings := (root.get_node("Awnings") as MultiMeshInstance3D).multimesh
	eq(awnings.instance_count, 2, "awnings")
	# (The headless renderer keeps no instance data, so the colours themselves are checked on screenshots.)
	check(awnings.use_custom_data, "awning colours travel as custom data")
	var signs := root.get_children().filter(func(c): return c is Label3D)
	eq(signs.size(), 1, "signs are capped (1 here)")
	eq((signs[0] as Label3D).text, "BAKERY", "sign shows the category")
	node.free()


func test_billboard_on_tallest_office() -> void:
	var b := [{"id": "a", "kind": "office", "height": 30, "footprint": [[0, 0], [20, 0], [20, 20], [0, 20]]},
			{"id": "b", "kind": "residential", "height": 40, "footprint": [[30, 0], [50, 0], [50, 20], [30, 20]]}]
	var node := ChunkBuilder.build_chunk({"buildings": b})
	var board := node.get_node_or_null("Props/Billboard") as Node3D
	check(board != null and is_equal_approx(board.position.y, 30.0), "billboard on the office roof")
	node.free()


func test_the_shipped_city() -> void:
	var p := CityPackage.load_from("res://cities/bruma")
	check(p.is_valid(), "bruma valid: %s" % ", ".join(p.errors))
	check(p.chunk_ids().size() > 4, "several 256 m chunks")
	var r := p.chunk_rect(p.chunk_ids()[0])
	check(r.size.x > 0.0 and r.size.x <= 256.0, "chunk bounds from the manifest")
	check(p.bounds().has_point(Vector2(p.spawn_position().x, p.spawn_position().z)), "spawn inside")
	var buildings := 0
	for id in p.chunk_ids():
		var node := ChunkBuilder.build_chunk(p.load_chunk(id))
		buildings += int(node.get_meta("counts")["buildings"])
		node.free()
	check(buildings > 200, "every chunk builds (%d buildings)" % buildings)


func test_list_ids() -> void:
	var ids := CityPackage.list_ids()
	check(ids.has("testtown") and ids.has("bruma"), "both packages are found (%s)" % str(ids))


func test_buildings_use_the_see_through_shader() -> void:
	var node := ChunkBuilder.build_chunk(CityPackage.load_from(TOWN).load_chunk("0_0"))
	var mat := (node.get_node("Buildings/Mesh") as MeshInstance3D).material_override as ShaderMaterial
	check(mat != null and mat.shader.resource_path == "res://core/city/building.gdshader", "building material is the fade shader")
	node.free()


func test_bad_chunk_entries_and_anchors_are_reported() -> void:
	var city := {"format": 1, "id": "x", "name": "X", "bounds": {"min": [0, 0], "max": [10, 10]},
			"spawn": {"position": [5, 0, 5]}, "chunks": [{"id": "0_0", "file": "c.json"}],
			"anchors": [{"id": "n1", "type": "police", "position": [1, 1]}]}
	eq(CityPackage.validate_city(city), [] as Array[String], "sound")
	city["chunks"] = [{"id": "0_0"}]
	city["anchors"] = [{"id": "n1", "type": "police"}, {"id": "n2", "type": "Bad Type", "position": [1, 1]}, 7]
	eq(CityPackage.validate_city(city).size(), 4, "the chunk without a file and three anchors")
