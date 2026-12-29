extends "res://tests/test_case.gd"
## The models (models/comic3d/) and drawing people and cars with them.


func _defs() -> Array[VehicleDef]:
	return VehicleDef.load_list("res://data/vehicles.json") + VehicleDef.load_list("res://data/remote.json")


func test_every_file_exists() -> void:
	var files := ModelPack.current().files()
	check(not files.is_empty(), "the pack is read")
	for f in files:
		check(ResourceLoader.exists(f), "%s exists" % f)


func test_vehicle_models_fit_their_class() -> void:
	var pack := ModelPack.current()
	for d in _defs():
		var scene := pack.vehicle_scene(d.id)
		check(scene != null, "%s has a model" % d.id)
		if scene == null:
			continue
		var model := scene.instantiate() as Node3D
		var mesh := (model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh
		var box := mesh.get_aabb()
		near(box.size.x, d.size.x, 0.03, "%s width" % d.id)
		near(box.size.z, d.size.z, 0.03, "%s length" % d.id)
		near(box.end.y, d.size.y, 0.05, "%s height" % d.id)
		near(box.position.y, 0.0, 0.02, "%s stands on the ground" % d.id)
		# The lamps (slot 4) are at the nose, which faces -z.
		var arrays := mesh.surface_get_arrays(0)
		var lamps_z := 0.0
		for i in arrays[Mesh.ARRAY_VERTEX].size():
			if int(arrays[Mesh.ARRAY_COLOR][i].r * 8.0) == 4:
				lamps_z += arrays[Mesh.ARRAY_VERTEX][i].z
		check(lamps_z < 0.0, "%s faces -z" % d.id)
		model.free()


func test_paint() -> void:
	var car := Car.new()
	car.configure(_defs()[1])
	eq(car.body_color(), car.def.color, "the class colour")
	car.repaint(Color.GREEN)
	eq(car.body_color(), Color.GREEN, "repainted")
	car.free()


const PET := preload("res://core/events/handlers/pet_event.gd")


func test_pet_model() -> void:
	check(ModelPack.current().pet_scene() != null, "the lost pet has a model")
	var rng := RandomNumberGenerator.new()
	var pet: Node3D = PET.make_pet(rng)
	var anim := pet.find_child("AnimationPlayer", true, false) as AnimationPlayer
	check(anim != null, "the model is rigged")
	for a in [&"idle", &"trot", &"run"]:
		check(anim != null and anim.has_animation(a) and anim.get_animation(a).loop_mode == Animation.LOOP_LINEAR, "%s loops" % a)
	pet.free()
	eq(PET.gait(0.0), &"idle", "standing: idle")
	eq(PET.gait(PET.TROT), &"trot", "wandering: trot")
	eq(PET.gait(PET.BOLT), &"run", "bolting: run")
