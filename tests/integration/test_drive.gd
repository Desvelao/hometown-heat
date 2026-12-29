extends SceneTree
## Plays scenes/test_drive.tscn headless with an autopilot: full throttle up the central avenue over the
## ramp, a right turn, a vehicle switch and a reset. Run: scripts/godot_run.sh tests/integration/test_drive.gd

var failures := 0
const SETTINGS := "user://test_drive_settings.json"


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
	var scene: Node = (load("res://scenes/test_drive.tscn") as PackedScene).instantiate()
	scene.city_id = "testtown" # the route below is Testtown's central avenue
	scene.settings = GameSettings.game(SETTINGS) # never the player's own settings file
	scene.traffic_density = 0.0 # scripted route: empty streets
	root.add_child(scene)
	await _physics(30) # spawn is 1 m up: let the car settle
	var car: Car = scene.car
	check(car != null, "the scene spawns a car")
	var start := car.global_position
	check(car.is_on_floor(), "the car rests on the ground (y=%.2f)" % start.y)

	# Full throttle north: crosses the junction at z=0 and the ramp at z=-50.
	scene.autopilot = DriveInput.make(1.0)
	await _physics(330)
	var pos := car.global_position
	check(start.z - pos.z > 80.0, "drove north (%.1f m)" % (start.z - pos.z))
	check(absf(pos.x - start.x) < 3.0, "kept straight on the avenue (x=%.2f)" % pos.x)
	check(car.max_height > start.y + 1.0, "the ramp launched the car (peak y=%.2f)" % car.max_height)
	check(car.speed_kmh() > 60.0, "at speed (%d km/h)" % car.speed_kmh())
	check(city_bounds(scene).has_point(Vector2(pos.x, pos.z)), "inside the city bounds")

	# Still flying after the ramp: wait for the landing, then turn.
	for i in 120:
		if car.is_on_floor():
			break
		await physics_frame
	check(car.is_on_floor(), "landed after the jump")
	scene.autopilot = DriveInput.make(0.6, 1.0)
	await _physics(40)
	check(car.model.heading < -0.3, "steering right turns the car (heading %.2f)" % car.model.heading)

	var before: String = car.def.id
	var truck: Car = scene.car
	var hitch := Car.tow_hitch(truck, truck)
	var behind := truck.to_local(hitch.origin)
	check(behind.z > truck.def.size.z / 2.0 and absf(behind.x) < 0.1 and behind.y > 0.0, "a towed car hangs behind the truck")
	scene.cam.snap()
	var over: Vector3 = scene.cam.global_position - truck.global_position
	check(absf(over.x) < 0.1 and over.y > 30.0 and over.z > 0.0, "the camera sits above and south of the car")
	scene.next_vehicle()
	check(car.def.id != before, "Tab switches the vehicle class")

	scene.autopilot = DriveInput.new()
	scene.reset_car()
	await _physics(10)
	check(car.global_position.distance_to(start) < 1.0, "reset returns to the spawn")
	check(car.global_position.y > -0.5, "never fell through the ground")

	await _pause_menu(scene)
	DirAccess.remove_absolute(SETTINGS)

	print("integration: test_drive %s" % ("passed" if failures == 0 else "FAILED"))
	quit(1 if failures > 0 else 0)


func _action(name: String) -> InputEventAction:
	var e := InputEventAction.new()
	e.action = name
	e.pressed = true
	return e


## Esc / Start pauses; SETTINGS changes apply; RESUME and Esc unpause; Esc on the phone only closes the phone.
func _pause_menu(scene: Node) -> void:
	var vp: Viewport = scene.get_viewport()
	vp.push_input(_action("pause"))
	check(scene.pause_menu != null, "the pause action opens the pause menu")
	check(paused, "the game is paused under it")
	var car: Car = scene.car
	var at := car.global_position
	await _physics(10)
	check(car.global_position == at, "nothing moves while paused")
	scene.pause_menu.open_settings()
	var sm: SettingsMenu = scene.pause_menu.settings_menu
	check(sm != null, "SETTINGS opens over the pause menu")
	var music: float = scene.settings.get_value("music_volume")
	sm.step("music_volume", -0.1)
	check(is_equal_approx(scene.settings.get_value("music_volume"), music - 0.1), "MUSIC − lowers the volume")
	near_db(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Music")), Sfx.volume_db(music - 0.1), "and the Music bus follows")
	sm.cycle("touch_side", SettingsMenu.SIDES)
	check(scene.touch.left_handed, "TOUCH BUTTONS: LEFT mirrors the touch controls")
	var loaded := GameSettings.game(SETTINGS)
	loaded.load_file()
	check(loaded.get_value("touch_side") == "left", "settings are saved at once")
	vp.push_input(_action("ui_cancel"))
	check(scene.pause_menu.settings_menu == null, "Esc leaves SETTINGS first")
	check(paused, "still paused")
	vp.push_input(_action("ui_cancel"))
	await process_frame
	check(scene.pause_menu == null and not paused, "Esc again resumes")
	scene.open_pause()
	scene.pause_menu.resume()
	check(scene.pause_menu == null and not paused, "RESUME resumes")
	scene.missions.open_phone()
	check(scene.missions.phone != null, "the phone opens")
	vp.push_input(_action("ui_cancel"))
	await process_frame
	check(scene.missions.phone == null and scene.pause_menu == null, "Esc on the phone closes the phone, no pause")


func near_db(a: float, b: float, msg: String) -> void:
	check(absf(a - b) < 0.01, "%s (%.2f vs %.2f)" % [msg, a, b])


func city_bounds(scene: Node) -> Rect2:
	return (scene.city as CityPackage).bounds()
