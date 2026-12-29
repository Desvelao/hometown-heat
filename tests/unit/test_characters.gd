extends "res://tests/test_case.gd"
## The player's characters (data/characters.json): their models, how they are worn and how they are saved.


func _def(id: String) -> VehicleDef:
	for d in VehicleDef.load_list("res://data/vehicles.json"):
		if d.id == id:
			return d
	return null


func _param(visual: Node, slot: String) -> Variant:
	var body := visual.get_node("Model").find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	return (body.get_surface_override_material(0) as ShaderMaterial).get_shader_parameter(slot)


func test_data() -> void:
	var seen := {}
	for c in CharacterDef.all():
		check(not seen.has(c.id), "%s is listed once" % c.id)
		seen[c.id] = true
		check(c.price >= 0, "%s has a price" % c.id)
	eq(CharacterDef.find(CharacterDef.DEFAULT).price, 0, "the default is free")
	eq(CharacterDef.find("no_such").id, CharacterDef.DEFAULT, "an unknown id is the default")
	check(CharacterDef.find("skater").owned_by([]), "a free one is everyone's")
	check(not CharacterDef.find("boss").owned_by([]), "a priced one is not")
	check(CharacterDef.find("boss").owned_by(["boss"]), "until bought")


func test_every_character_has_a_model() -> void:
	var pack := ModelPack.current()
	for c in CharacterDef.all():
		check(pack.data["characters"].has(c.id), "%s is in the pack" % c.id)
		var model := pack.person_scene(c.id).instantiate()
		var anim := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
		for n in ["idle", "walk", "run", "down", "ride", "stand"]:
			check(anim.has_animation(n), "%s has %s" % [c.id, n])
		var mesh := (model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh
		near(mesh.get_aabb().size.y, Pedestrian.HEIGHT, 0.06, "%s is as tall as the capsule" % c.id)
		near(mesh.get_aabb().position.y, 0.0, 0.02, "%s stands on the ground" % c.id)
		model.free()


func test_the_look_stays() -> void:
	var boss := CharacterDef.find("boss")
	var ped := Pedestrian.new()
	ped._add_visual()
	ped.set_look(boss)
	ped.refresh_model()
	eq(ped.shirt, boss.colors["shirt"], "the shirt")
	eq(_param(ped.get_node("Visual"), "skin"), boss.colors["skin"], "the skin, whatever the name")
	eq(_param(ped.get_node("Visual"), "accent"), boss.colors["accent"], "the accent")
	var bike := Car.new()
	bike.configure(_def("motorbike"))
	bike.set_rider(ped.shirt, "Player", ped.look)
	eq(bike.rider()["look"], boss, "the same on a bike")
	eq(_param(bike._visual.get_node("Rider"), "accent"), boss.colors["accent"], "drawn on the bike")
	bike.free()
	ped.free()


func test_saved() -> void:
	var p := Progress.load_or_new("test_city", "test_characters")
	p.character = "boss"
	p.characters = ["boss"]
	check(p.save(), "saved")
	var back := Progress.load_or_new("test_city", "test_characters")
	eq(back.character, "boss", "worn")
	eq(back.characters, ["boss"], "bought")
	back.delete()
	var old := Progress.migrate({"money": 5}, 5)
	eq(old["character"], CharacterDef.DEFAULT, "a v5 save gets the default")
	eq(old["characters"], [], "with nothing bought")
