extends SceneTree
## The phone's map in Testtown: PHONE -> MAP opens it (also during a job), a tap marks a spot on a road,
## the HUD's GPS arrow and route follow it, a tap on the mark clears it, and arriving clears it too.

var failures := 0


func check(cond: bool, msg: String) -> void:
	if not cond:
		failures += 1
		printerr("FAIL: " + msg)


func _initialize() -> void:
	_run.call_deferred()
	create_timer(120.0).timeout.connect(func():
		printerr("FAIL: timed out")
		quit(2))


func _physics(n: int) -> void:
	for i in n:
		await physics_frame


func _run() -> void:
	Progress.load_or_new("testtown", "streets").delete()
	var scene: Node = (load("res://scenes/test_drive.tscn") as PackedScene).instantiate()
	scene.city_id = "testtown"
	scene.mission_pack_id = "streets"
	scene.traffic_density = 0.0
	root.add_child(scene)
	await _physics(10)
	var hud: Hud = scene.hud
	check(scene.city_map != null and scene.city_map.roads.size() > 0, "the map is built")
	check(hud.minimap != null and hud.minimap.visible, "the minimap is on screen")

	scene.missions.open_phone()
	check(scene.missions.phone != null, "the phone is open")
	await _physics(2)
	var sc: TouchScroll = scene.missions.phone.scroll
	check(sc != null and sc.size.y >= 120.0, "the phone's list scrolls (%s)" % str(sc.size if sc != null else Vector2.ZERO))
	sc.custom_minimum_size.y = 120.0 # shorter than its content, as on a small screen
	await process_frame
	await process_frame
	var mid := sc.get_global_rect().get_center()
	var down := InputEventScreenTouch.new()
	down.pressed = true
	down.position = mid
	sc._input(down)
	var drag := InputEventScreenDrag.new()
	drag.position = mid - Vector2(0, 60)
	drag.relative = Vector2(0, -60)
	sc._input(drag)
	check(sc.scroll_vertical > 0, "a finger drag scrolls the list (%d)" % sc.scroll_vertical)
	scene.missions.phone.open_map()
	await _physics(2)
	check(scene.missions.phone == null, "the phone closed for the map")
	var ms: MapScreen = scene.map_screen
	check(ms != null, "the map is open")
	check(not ms.places.is_empty(), "places on the map (%d)" % ms.places.size())
	check(ms.view_rect().size.x > 100.0, "the map has room (%s)" % str(ms.view_rect()))

	var start: Vector3 = scene.player_body().global_position
	var spot := Vector3(150, 0, -150)
	ms.tap(scene.city_map.to_map(spot, ms.view_rect()))
	check(scene.mark != null, "a tap marks a spot")
	check(scene.mark.distance_to(spot) < 60.0, "near the tap (%s)" % str(scene.mark))
	check(hud.mark == scene.mark and hud.route.size() >= 2, "the HUD has the GPS arrow and route")
	check(ms.mark == scene.mark and ms.route.size() >= 2, "the map shows the mark and route")
	check(scene.player_body().global_position.distance_to(start) < 1.0, "the world waits while the map is open")

	ms.tap(scene.city_map.to_map(scene.mark, ms.view_rect()))
	check(scene.mark == null and hud.mark == null and hud.route.is_empty(), "a tap on the mark clears it")
	ms.tap(scene.city_map.to_map(spot, ms.view_rect()))
	var mark: Vector3 = scene.mark
	ms.close()
	await _physics(2)
	check(scene.map_screen == null, "the map closed")

	scene.car.place(mark + Vector3(3, 0.6, 0), scene.car.model.heading)
	await _physics(3)
	check(scene.mark == null and hud.mark == null, "arriving clears the mark")

	root.remove_child(scene)
	scene.free()
	Progress.load_or_new("testtown", "streets").delete()
	if failures == 0:
		print("map: all checks passed")
	quit(1 if failures > 0 else 0)
