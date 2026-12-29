extends "res://tests/test_case.gd"


func test_silhouette_wraps_the_car() -> void:
	for d in VehicleDef.load_list("res://data/vehicles.json") + VehicleDef.load_list("res://data/remote.json"):
		var visual := Car._build_visual(d)
		var sil := visual.get_node("Silhouette") as MeshInstance3D
		check(sil != null, "%s has a silhouette" % d.id)
		var box: AABB = sil.get_aabb()
		box.position += sil.position
		# Wheels reach the ground, below the box: the camera looks down through the box first, so that is harmless.
		box = box.expand(Vector3(box.position.x, 0.0, box.position.z))
		for part in visual.find_children("*", "MeshInstance3D", true, false):
			if part == sil:
				continue
			var a: AABB = (part as MeshInstance3D).get_aabb()
			a.position += part.position + ((part.get_parent() as Node3D).position if part.get_parent() != visual else Vector3.ZERO)
			check(box.encloses(a), "%s: %s is inside the silhouette box" % [d.id, part.name])
		check(sil.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "%s: silhouette casts no shadow" % d.id)
		visual.free()
