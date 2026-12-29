extends "res://tests/test_case.gd"


func test_split_name() -> void:
	eq(TitleLogo.split_name("Harbour Lights"), PackedStringArray(["HARBOUR", "LIGHTS"]), "two words")
	eq(TitleLogo.split_name("Heat"), PackedStringArray(["", "HEAT"]), "one word")
	eq(TitleLogo.split_name("a big city"), PackedStringArray(["A BIG", "CITY"]), "three words")
	eq(TitleLogo.split_name(""), PackedStringArray(["", ""]), "empty")


func test_logo_builds() -> void:
	var logo := TitleLogo.new()
	logo.size = Vector2(560, 315)
	check(logo.custom_minimum_size.x > 0, "has a minimum size")
	logo.free()
