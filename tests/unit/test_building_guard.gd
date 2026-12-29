extends "res://tests/test_case.gd"


func _boxes() -> Array:
	return [PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)])]


func test_inside_and_outside() -> void:
	eq(BuildingGuard.inside(_boxes(), Vector3(5, 0, 5)), true, "in the box")
	eq(BuildingGuard.inside(_boxes(), Vector3(15, 0, 5)), false, "beside it")


func test_free_spot_leaves_the_open_alone() -> void:
	var p := Vector3(15, 1, 5)
	eq(BuildingGuard.free_spot(_boxes(), null, p), p, "unchanged outside")


func test_free_spot_moves_out_of_a_building() -> void:
	var g := RoadGraph.new()
	g.edges.append({"a": 0, "b": 1, "kind": "street", "width": 8.0, "oneway": false, "points": PackedVector2Array([Vector2(15, -20), Vector2(15, 30)])})
	var out := BuildingGuard.free_spot(_boxes(), g, Vector3(5, 1, 5))
	eq(BuildingGuard.inside(_boxes(), out), false, "now outside the footprint")


## A street running north-south at x = 15, 8 m wide: its sidewalk line passes 5.6 m to the side.
func _street() -> RoadGraph:
	var g := RoadGraph.new()
	g.edges.append({"a": 0, "b": 1, "kind": "street", "width": 8.0, "oneway": false, "points": PackedVector2Array([Vector2(15, -20), Vector2(15, 30)])})
	return g


func test_near_keeps_only_nearby_footprints() -> void:
	var far := PackedVector2Array([Vector2(500, 500), Vector2(510, 500), Vector2(510, 510)])
	var list := _boxes() + [far]
	eq(BuildingGuard.near(list, Vector3(15, 0, 5), 20.0).size(), 1, "the box beside, not the far one")
	eq(BuildingGuard.near(list, Vector3(1000, 0, 1000), 20.0).size(), 0, "nothing far away")


func test_path_clear() -> void:
	var g := _street()
	check(BuildingGuard.path_clear(_boxes(), g.path(0, 0.0)), "the street's own line is clear")
	var through := RoadGraph.new()
	through.edges.append({"a": 0, "b": 1, "kind": "street", "width": 8.0, "oneway": false, "points": PackedVector2Array([Vector2(5, -20), Vector2(5, 30)])})
	check(not BuildingGuard.path_clear(_boxes(), through.path(0, 0.0)), "a line through the box is not")


func test_pet_keeps_out_of_buildings() -> void:
	var pet := preload("res://core/events/handlers/pet_event.gd")
	var g := _street()
	for lane in [0, 1]:
		var off: float = pet.pick_offset(g, lane, _boxes())
		check(BuildingGuard.path_clear(_boxes(), g.path(lane, off)), "lane %d: the pet's line is in the open (%.1f m)" % [lane, off])
	eq(pet.pick_offset(g, 0, []), g.walk_offset(0), "no buildings: the sidewalk")
	var big := [PackedVector2Array([Vector2(0, 0), Vector2(12, 0), Vector2(12, 10), Vector2(0, 10)])]
	var off: float = pet.pick_offset(g, 0, big) # the building reaches over the road's edge on this side
	check(off < 4.0 and BuildingGuard.path_clear(big, g.path(0, off)), "built over the road's edge: nearer the middle, in the open (%.1f m)" % off)
	var roofed := [PackedVector2Array([Vector2(-50, -50), Vector2(80, -50), Vector2(80, 80), Vector2(-50, 80)])]
	eq(pet.pick_offset(g, 0, roofed), -1.0, "a passage under a building: no line in the open, the pet does not take it")
	var two := _street()
	two.edges.append({"a": 2, "b": 3, "kind": "street", "width": 8.0, "oneway": false, "points": PackedVector2Array([Vector2(200, -20), Vector2(200, 30)])})
	eq(pet.clear_lane_near(two, Vector3(15, 0, 5), roofed), 2, "it starts on the nearest road in the open instead")
	eq(BuildingGuard.near_path(_boxes(), g.path(0, 0.0), 3.0).size(), 0, "a footprint 5 m away is not near a 3 m margin")
	eq(BuildingGuard.near_path(_boxes(), g.path(0, 0.0), 6.0).size(), 1, "it is within 6 m")
