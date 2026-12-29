extends SceneTree
## `make models-review`: people, the street events' pet and vehicles as the game draws them (its shaders, light and
## FollowCam's angle), saved to build/preview/: people.png, characters.png, pets.png and vehicles_<pack>.png (one per
## model pack, every vehicle class in two rows) at 1080p pixel size and enlarged, and closer views (*_close.png).
## Needs a display (xvfb-run); the headless renderer compiles no shaders.

const OUT := "res://build/preview"
const SHIRTS: Array[Color] = [Color("#ff2d55"), Color("#1d2a4a"), Color("#3a86ff"), Color("#ffbe0b"), Color("#f4f4f4")]
## The character sheet: one column each, in these headings and speeds (POSES columns).
const CHARACTER_POSES := [0, 1, 2, 5]
## Column: heading (radians), speed (m/s), knocked, seconds into the animation.
const POSES: Array = [
	[PI, 0.0, false, 0.0], [0.0, 0.0, false, 0.0], [PI / 2.0, 4.0, false, 0.12],
	[-PI / 2.0, 7.5, false, 0.1], [PI * 0.75, 4.0, false, 0.36], [PI, 0.0, true, 1.0],
]
const SPACING := 2.2
const PET := preload("res://core/events/handlers/pet_event.gd")
## The pet sheet: one row per coat (PET.FURS), these columns: heading (radians), animation, seconds in.
const PET_POSES: Array = [[PI, &"idle", 0.0], [0.0, &"idle", 0.5], [PI / 2.0, &"trot", 0.12], [-PI / 2.0, &"run", 0.1],
		[PI * 0.75, &"trot", 0.3]]
const PET_SPACING := 1.5
## The vehicle sheets: one per pack, the classes in VEHICLE_ROWS rows, turned so length and side both show.
const VEHICLE_ROWS := 2
const VEHICLE_TURN := 0.5
const VEHICLE_GAP := 0.8 ## metres between two vehicles' footprints
const VEHICLE_ROW := 9.0 ## metres between rows (the bus is 11 m long, turned)
const ON_FOOT_HEIGHT := 28.0 ## the camera's height over a player on foot (scenes/test_drive.gd CAM_HEIGHT)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	FileAccess.open(OUT + "/.gdignore", FileAccess.WRITE).close() # the sheets are not game assets
	RenderingServer.global_shader_parameter_set("night", 0.0)
	var view := SubViewport.new()
	view.size = Vector2i(1920, 1080)
	view.own_world_3d = true
	view.msaa_3d = root.msaa_3d
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)

	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("#e8d9b8")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	view.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.shadow_enabled = true
	view.add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(200, 200)
	var paving := ShaderMaterial.new()
	paving.shader = load("res://core/art/ground.gdshader")
	plane.material = paving
	ground.mesh = plane
	view.add_child(ground)

	var camera := FollowCam.new()
	view.add_child(camera)
	camera.set_physics_process(false)
	var back := 1.0 / tan(deg_to_rad(camera.pitch_deg))

	var people := Node3D.new()
	view.add_child(people)
	for row in SHIRTS.size():
		for col in POSES.size():
			_person(people, row, col)
	await _shot(view, camera, camera.base_height, back, "people", Vector2i(560, 480), 3)
	await _shot(view, camera, 16.0, back, "people_close", Vector2i(1200, 900), 1)
	view.remove_child(people)
	people.queue_free()

	var cast := Node3D.new()
	view.add_child(cast)
	var defs_c := CharacterDef.all()
	for row in CHARACTER_POSES.size():
		for col in defs_c.size():
			var ped := _person(cast, row, CHARACTER_POSES[row])
			ped.set_look(defs_c[col])
			ped.position = Vector3((col - (defs_c.size() - 1) / 2.0) * SPACING, 0, (row - (CHARACTER_POSES.size() - 1) / 2.0) * SPACING)
			_pose(ped, POSES[CHARACTER_POSES[row]])
	await _shot(view, camera, camera.base_height, back, "characters", Vector2i(560, 400), 3)
	await _shot(view, camera, 16.0, back, "characters_close", Vector2i(1200, 800), 1)
	view.remove_child(cast)
	cast.queue_free()

	var pets := Node3D.new()
	view.add_child(pets)
	_pets(pets)
	await _shot(view, camera, ON_FOOT_HEIGHT, back, "pets", Vector2i(400, 360), 4)
	await _shot(view, camera, 10.0, back, "pets_close", Vector2i(1500, 1000), 1)
	view.remove_child(pets)
	pets.queue_free()

	var defs := VehicleDef.load_list("res://data/vehicles.json")
	var rows := _vehicle_rows(defs)
	var cars := Node3D.new()
	view.add_child(cars)
	for r in rows.size():
		var z := (r - (rows.size() - 1) / 2.0) * VEHICLE_ROW
		for item: Array in rows[r]:
			var car := Car.new()
			cars.add_child(car)
			car.configure(item[0])
			car.set_physics_process(false)
			car.position = Vector3(item[1], 0, z)
			car.rotation.y = VEHICLE_TURN
	await _shot(view, camera, camera.base_height, back, "vehicles", Vector2i(1100, 600), 2)
	await _shot(view, camera, 31.0, back, "vehicles_close", Vector2i(1840, 900), 1)
	view.remove_child(cars)
	cars.queue_free()
	quit()


## The vehicle classes in VEHICLE_ROWS rows, each [[def, x], ...]: packed side by side by their footprint at
## VEHICLE_TURN with VEHICLE_GAP between them, each row centred.
func _vehicle_rows(defs: Array[VehicleDef]) -> Array:
	var per := ceili(defs.size() / float(VEHICLE_ROWS))
	var out := []
	for start in range(0, defs.size(), per):
		var row := []
		var x := 0.0
		for d in defs.slice(start, start + per):
			var foot := absf(d.size.x * cos(VEHICLE_TURN)) + absf(d.size.z * sin(VEHICLE_TURN))
			row.append([d, x + foot / 2.0])
			x += foot + VEHICLE_GAP
		var width := x - VEHICLE_GAP
		for item: Array in row:
			item[1] -= width / 2.0
		out.append(row)
	return out


## A row per coat, a column per pose, and a person at the end of each row for scale.
func _pets(parent: Node3D) -> void:
	var rng := RandomNumberGenerator.new()
	var rows: int = PET.FURS.size()
	var cols := PET_POSES.size() + 1
	for row in rows:
		var z := (row - (rows - 1) / 2.0) * PET_SPACING
		for col in PET_POSES.size():
			var pose: Array = PET_POSES[col]
			var pet: Node3D = PET.make_pet(rng, row)
			parent.add_child(pet)
			pet.position = Vector3((col - (cols - 1) / 2.0) * PET_SPACING, 0, z)
			pet.rotation.y = pose[0]
			var anim := pet.find_child("AnimationPlayer", true, false) as AnimationPlayer
			if anim != null:
				anim.play(pose[1])
				anim.seek(pose[2], true)
				anim.pause()
		var ped := _person(parent, 0, 0)
		ped.position = Vector3((cols - 1 - (cols - 1) / 2.0) * PET_SPACING, 0, z)


func _person(parent: Node3D, row: int, col: int) -> Pedestrian:
	var pose: Array = POSES[col]
	var ped := Pedestrian.new()
	ped.name = "P%d_%d" % [row, col]
	ped.shirt = SHIRTS[row]
	parent.add_child(ped)
	ped.set_physics_process(false)
	ped.position = Vector3((col - (POSES.size() - 1) / 2.0) * SPACING, 0, (row - (SHIRTS.size() - 1) / 2.0) * SPACING)
	_pose(ped, pose)
	return ped


## Also after a new look, which redraws the person.
func _pose(ped: Pedestrian, pose: Array) -> void:
	ped.rotation.y = pose[0]
	ped.velocity = Vector3(pose[1], 0, 0)
	ped.knocked = pose[2]
	var anim := ped.find_child("AnimationPlayer", true, false) as AnimationPlayer
	anim.play(Pedestrian.anim_for(pose[1], pose[2]))
	anim.seek(pose[3], true)
	anim.pause()
	ped.find_child("Silhouette", true, false).visible = false


## Renders from `height` and saves the middle `crop`, with a copy `zoom` times larger under it.
func _shot(view: SubViewport, camera: Camera3D, height: float, back: float, file: String, crop: Vector2i, zoom: int) -> void:
	camera.position = Vector3(0, height, height * back)
	camera.look_at(Vector3.ZERO, Vector3.UP)
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var full := view.get_texture().get_image()
	var real := full.get_region(Rect2i((view.size - crop) / 2, crop))
	var out := real
	if zoom > 1:
		var big := real.duplicate() as Image
		big.resize(crop.x * zoom, crop.y * zoom, Image.INTERPOLATE_NEAREST)
		out = Image.create_empty(big.get_width(), crop.y + big.get_height(), false, real.get_format())
		out.fill(Color("#202024"))
		out.blit_rect(real, Rect2i(Vector2i.ZERO, crop), Vector2i.ZERO)
		out.blit_rect(big, Rect2i(Vector2i.ZERO, big.get_size()), Vector2i(0, crop.y))
	out.save_png("%s/%s.png" % [OUT, file])
	print("sheet: %s/%s.png" % [OUT, file])
