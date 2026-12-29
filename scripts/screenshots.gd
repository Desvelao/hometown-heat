extends SceneTree
## Takes the game screenshots of the documentation (docs/images/): the real scenes in Port Bruma, on a real
## renderer (scripts/screenshots.sh, `make screenshots`). Settings and saves go to the container's throwaway home.

const OUT := "res://docs/images"
const SIZE := Vector2i(1280, 720)

var scene: Node


func _initialize() -> void:
	_run.call_deferred()
	create_timer(600.0).timeout.connect(func():
		printerr("FAIL: timed out")
		quit(2))


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


## Puts the player's car on the road nearest `at`, camera and city with it.
func _drive_to(at: Vector2, heading: float) -> void:
	var spot := Places.snap(scene.road_graph, Vector3(at.x, 0.0, at.y))
	scene.autopilot = DriveInput.make(0.0)
	scene.car.place(spot + Vector3.UP * 0.6, heading)
	scene.streamer.update_now(true)
	scene.cam.snap()


func _shot(file: String) -> void:
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	img.save_png("%s/%s.png" % [OUT, file])
	print("shot: %s/%s.png" % [OUT, file])


func _run() -> void:
	root.size = SIZE
	var settings := GameSettings.game()
	settings.load_file()
	settings.set_value("content_chosen", true)
	settings.set_value("language", "en")
	settings.set_value("hints", false)
	settings.set_value("street_events", "off")
	settings.set_value("touch_controls", "off")
	settings.save()

	var title: Node = (load("res://scenes/title.tscn") as PackedScene).instantiate()
	root.add_child(title)
	await _frames(20)
	await _shot("title")
	title.queue_free()
	await _frames(2)

	scene = (load("res://scenes/test_drive.tscn") as PackedScene).instantiate()
	scene.city_id = "bruma"
	root.add_child(scene)
	await _frames(30)
	scene.hud._fps.modulate.a = 0.0 # debug builds only
	scene.weather.force("clear")
	scene.clock.hour = 11.0
	_drive_to(Vector2(-240, 392), PI / 2.0) # the harbour
	await _frames(60 * 8) # traffic and people fill the streets
	scene.autopilot = DriveInput.make(0.4)
	await _frames(60)
	await _shot("driving_day")
	scene.autopilot = DriveInput.make(0.0, 1.0)
	await _frames(90)

	scene.clock.hour = 22.5
	_drive_to(Vector2(-367, 150), 0.0) # the old town
	await _frames(60 * 6)
	await _shot("driving_night")

	scene.clock.hour = 17.0
	_drive_to(Vector2(-247, 150), 0.0) # the market
	await _frames(60 * 4)
	scene.exit_car()
	scene.autowalk = Vector2.ZERO
	await _frames(90)
	await _shot("on_foot")

	scene.open_wardrobe()
	await _frames(20)
	await _shot("wardrobe")
	scene.menu.close()
	await _frames(5)

	var md: MissionDirector = scene.missions
	var boss: Node3D = md.bosses["faro"]
	scene.ped.place(boss.global_position + Vector3(1.6, 0.3, 0.6))
	scene.streamer.update_now(true)
	scene.cam.snap()
	await _frames(60)
	md.talk({"kind": "boss", "crew": "faro"})
	await _frames(120)
	await _shot("conversation")
	md.dialogue_box.queue_free()
	md.dialogue_box = null
	await _frames(5)

	scene.set_mark(boss.global_position + Vector3(160, 0, 120))
	scene.open_map()
	await _frames(30)
	await _shot("map")
	scene.map_screen.close()
	await _frames(5)

	md.open_phone()
	md.phone.developer = false # debug builds only
	md.phone.open_app("")
	await _frames(20)
	await _shot("phone")
	md.phone.close()
	await _frames(5)

	scene.clock.hour = 12.0
	scene.enter_car(scene.parked.all_cars()[0])
	_drive_to(Vector2(-247, 150), 0.0)
	await _frames(60 * 3)
	scene.wanted.force(3)
	for i in 60 * 30: # until a patrol car is in the picture
		await physics_frame
		var me: Vector3 = scene.player_body().global_position
		if scene.police.units.any(func(u): return u["car"].global_position.distance_to(me) < 11.0):
			break
	await _shot("police")
	quit(0)
