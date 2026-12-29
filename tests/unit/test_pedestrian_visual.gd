extends "res://tests/test_case.gd"
## The Comic 3D person (models/comic3d/people.glb, built by tools/modelkit) and how it is animated.


func test_anim_for() -> void:
	eq(Pedestrian.anim_for(0.0, false), &"idle", "standing")
	eq(Pedestrian.anim_for(Pedestrian.WALK, false), &"walk", "walking")
	eq(Pedestrian.anim_for(Pedestrian.RUN, false), &"run", "running")
	eq(Pedestrian.anim_for(Pedestrian.RUN * 0.9, false), &"run", "an officer's run is a run")
	eq(Pedestrian.anim_for(Pedestrian.RUN, true), &"down", "knocked down whatever the speed")
	near(Pedestrian.anim_rate(&"walk", Pedestrian.WALK_ANIM_SPEED), 1.0, 0.001, "own pace")
	near(Pedestrian.anim_rate(&"idle", 0.0), 1.0, 0.001, "idle does not stop")


func test_model() -> void:
	var visual := Pedestrian._build_visual(Color.RED, "a")
	var anim := visual.find_child("AnimationPlayer", true, false) as AnimationPlayer
	for n in [&"idle", &"walk", &"run", &"down"]:
		check(anim.has_animation(n), "has %s" % n)
	eq(anim.get_animation(&"walk").loop_mode, Animation.LOOP_LINEAR, "walking loops")
	eq(anim.get_animation(&"down").loop_mode, Animation.LOOP_NONE, "falling does not")

	var body := visual.get_node("Model").find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	eq(body.mesh.get_surface_count(), 1, "one surface")
	near(body.mesh.get_aabb().size.y, Pedestrian.HEIGHT, 0.06, "as tall as its collision capsule")
	near(body.mesh.get_aabb().position.y, 0.0, 0.02, "stands on the ground")
	var arrays := body.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var shoes_z := 0.0
	var shoes := 0
	var slots := {}
	for i in verts.size():
		var slot := int(colors[i].r * 8.0)
		slots[slot] = true
		if slot == 4 and verts[i].y < 0.2:
			shoes_z += verts[i].z
			shoes += 1
	eq(slots.size(), 5, "five colour slots")
	check(shoes > 0 and shoes_z / shoes < 0.0, "faces -z, as cars do (the feet point forward)")
	visual.free()


func test_looks_are_stable() -> void:
	var looks := func(key: String) -> Array:
		var visual := Pedestrian._build_visual(Color.RED, key)
		var body := visual.get_node("Model").find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		var mat := body.get_surface_override_material(0) as ShaderMaterial
		var out := [mat.get_shader_parameter("skin"), mat.get_shader_parameter("hair"), mat.get_shader_parameter("trousers")]
		visual.free()
		return out
	eq(looks.call("Ped7"), looks.call("Ped7"), "the same person looks the same")
	var seen := {}
	for i in 20:
		seen[str(looks.call("Ped%d" % i))] = true
	check(seen.size() > 5, "people differ")
