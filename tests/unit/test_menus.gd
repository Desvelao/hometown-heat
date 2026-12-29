extends "res://tests/test_case.gd"

const CREDITS := preload("res://core/ui/credits_screen.gd")
const PREVIEW := preload("res://core/ui/dialogue_preview.gd")


func test_credits_carry_the_engine_notices() -> void:
	var text := "\n".join(CREDITS.lines())
	check(text.contains("FreeType"), "bundled components are named")
	check(text.contains("SIL OPEN FONT LICENSE"), "the font's licence text ships")


func test_credits_name_the_map_data() -> void:
	var lines: Array = CREDITS.lines()
	check(lines.any(func(l): return l.contains("Port Bruma")), "each city's own credit")
	check(lines.any(func(l): return l.contains("Bangers")), "the font")
	check(lines.has("# MAP DATA"), "sections")
	check(lines.any(func(l): return l.begins_with("Permission is hereby granted")), "Godot's licence text")
	check(lines.any(func(l): return l.contains("SIL OPEN FONT LICENSE")), "the font's licence text")


func test_title_screen_lists_cities() -> void:
	var title: Control = load("res://scenes/title.tscn").instantiate()
	title._ready()
	check(title.cities.has("testtown") and title.cities.has("bruma"), "both cities to pick")
	eq(title._version.text, "v%s" % AppInfo.version(), "the version is shown")
	var first: String = title.city_id()
	title.next_city()
	check(title.city_id() != first, "the city button cycles")
	title.free()


func test_preview_finds_every_pack() -> void:
	var ids: Array = PREVIEW.all_packs().map(func(p): return p.id)
	check(ids.has("streets") and ids.has("tour") and ids.has("harbour_lights"), "generic and map-specific packs (%s)" % str(ids))


func test_pack_menu_switches_several_on() -> void:
	var cat: Array[Dictionary] = [
		{"id": "a", "title": "A", "kind": "generic", "path": "", "reasons": [] as Array[String]},
		{"id": "b", "title": "B", "kind": "generic", "path": "", "reasons": [] as Array[String]},
		{"id": "c", "title": "C", "kind": "generic", "path": "", "reasons": ["clashes with A"] as Array[String]}]
	var menu := PackMenu.new(cat, ["a"])
	var seen := []
	menu.changed.connect(func(ids): seen.append(ids))
	menu._ready()
	check(not menu.can_toggle("a"), "the last pack stays on")
	check(not menu.can_toggle("c"), "a clashing pack cannot be switched on")
	menu.toggle("b")
	eq(seen, [["a", "b"]], "B joins A")
	check(menu.can_toggle("a"), "now A may go")
	menu.toggle("a")
	eq(menu.active, ["b"], "only B is left")
	menu.toggle("c")
	eq(seen.size(), 2, "the clashing one did nothing")
	menu.free()


func _touch(pressed: bool, at: Vector2) -> InputEventScreenTouch:
	var t := InputEventScreenTouch.new()
	t.pressed = pressed
	t.position = at
	return t


func test_button_drag_is_a_scroll_not_a_press() -> void:
	var b := ComicButton.new("JOB")
	var presses := [0]
	b.pressed.connect(func(): presses[0] += 1)
	b._gui_input(_touch(true, Vector2(10, 10)))
	b._gui_input(_touch(false, Vector2(10, 10)))
	eq(presses[0], 1, "a tap presses")
	b._gui_input(_touch(true, Vector2(10, 10)))
	var d := InputEventScreenDrag.new()
	d.position = Vector2(10, 40)
	d.relative = Vector2(0, 30)
	b._gui_input(d)
	b._gui_input(_touch(false, Vector2(10, 40)))
	eq(presses[0], 1, "a drag does not press")
	b.free()


func _phone() -> PhoneMenu:
	var city := CityPackage.load_from("res://cities/testtown")
	var progress := Progress.new()
	progress.persist = false
	return PhoneMenu.new(MissionPack.choose(city, "streets"), progress, city)


func test_phone_apps_open_and_go_back() -> void:
	var phone := _phone()
	phone._ready()
	eq(phone.page, "", "starts on the home screen")
	for id in ["jobs", "missions", "contacts", "toys"]:
		phone.open_app(id)
		eq(phone.page, id, "opens %s" % id)
		phone.open_app("")
		eq(phone.page, "", "back home")
	var closed := [0]
	var maps := [0]
	phone.closed.connect(func(): closed[0] += 1)
	phone.map_requested.connect(func(): maps[0] += 1)
	phone.open_app("maps")
	eq([closed[0], maps[0]], [1, 1], "MAPS closes the phone for the map")
	phone.free()


func test_toys_app_shows_owned_toys() -> void:
	var phone := _phone()
	phone.progress.toys = ["drone", "bombs", "battery"]
	phone.progress.set_toy_loadout("drone", 0, ["bombs"])
	phone._ready()
	phone.open_app("toys")
	eq(phone.page, "toys", "opens")
	eq(phone._app.kind, "drone", "starts on the toy the player has")
	phone.free()


func test_developer_app_is_for_debug_builds() -> void:
	var phone := _phone()
	phone.developer = false
	phone._ready()
	check(not phone.apps().any(func(a): return a["id"] == "dev"), "not offered")
	phone.open_app("dev")
	eq(phone.page, "", "nor opened")
	phone.developer = true
	check(phone.apps().any(func(a): return a["id"] == "dev"), "offered in debug builds")
	phone.free()
