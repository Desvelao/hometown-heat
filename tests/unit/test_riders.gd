extends "res://tests/test_case.gd"
## Riders on two-wheelers, weapons in the hand and being thrown off.


func _def(id: String) -> VehicleDef:
	for d in VehicleDef.load_list("res://data/vehicles.json"):
		if d.id == id:
			return d
	return null


func test_two_wheelers() -> void:
	eq(_def("motorbike").rider_pose, "sit", "the motorbike's rider sits")
	eq(_def("scooter").rider_pose, "stand", "the scooter's rider stands")
	eq(_def("motorbike").copy().rider_at, _def("motorbike").rider_at, "copied")
	check(not _def("sedan").two_wheeler(), "a sedan hides its driver")
	check(_def("motorbike").throws_rider(VehicleDef.THROW_IMPACT), "a hard crash throws")
	check(not _def("motorbike").throws_rider(VehicleDef.THROW_IMPACT - 0.1), "a bump does not")
	check(not _def("sedan").throws_rider(40.0), "nobody is thrown out of a car")


func test_rider_shows() -> void:
	var bike := Car.new()
	bike.configure(_def("motorbike"))
	check(not bike._visual.has_node("Rider"), "empty")
	bike.set_rider(Color.RED, "Player")
	check(bike._visual.has_node("Rider"), "ridden")
	bike.clear_rider()
	check(not bike._visual.has_node("Rider"), "got off")
	bike.configure(_def("sedan"))
	bike.set_rider(Color.RED, "Player")
	check(not bike._visual.has_node("Rider"), "unseen inside a car")
	bike.free()
	var model := ModelPack.current().person_scene().instantiate()
	var anim := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	check(anim.has_animation("ride") and anim.has_animation("stand"), "the model has the riding poses")
	model.free()


func test_weapon_in_the_hand() -> void:
	var ped := Pedestrian.new()
	ped._add_visual()
	eq(ped._held, null, "bare hands")
	ped.arsenal.give("pistol")
	ped._process(0.0)
	check(ped._held != null and ped._held.visible, "the pistol shows")
	ped.refresh_model()
	check(ped._held != null and ped._held.is_inside_tree() == ped.is_inside_tree(), "kept on redraw")
	ped.arsenal.clear()
	ped._process(0.0)
	eq(ped._held, null, "put away")
	ped.free()


func test_tumble_is_not_death() -> void:
	var ped := Pedestrian.new()
	ped._add_visual()
	ped.tumble(Vector3.FORWARD)
	check(ped.stun > 0.0 and not ped.knocked, "down but alive")
	ped._get_up()
	eq(ped.stun, 0.0, "up again")
	ped.knock_down(Vector3.FORWARD)
	ped.tumble(Vector3.FORWARD)
	eq(ped.stun, 0.0, "the dead do not tumble")
	ped.free()
