extends Node3D
## Free roam: a city package, the player (in a car or on foot), parked cars to take, the follow camera, HUD
## and touch controls, a minimap, and the phone's map where the player marks a spot for the GPS.
## Traffic and people fill the streets (core/traffic/); taking cars and hitting people raise the wanted level.
## Keys: WASD/arrows drive or walk, Space handbrake (in a car) or run (on foot), F/Enter get in or out of
## the nearest car, Tab next vehicle class, R back to the spawn, G graphics quality, Esc / Start /
## Android back pause (PauseMenu: resume, settings, quit to the title).
## The city comes from `--city=<id>` (desktop), else the `city` setting.

const DEBUG_ACTIONS: Array[String] = ["switch_vehicle", "toggle_quality"]
const VEHICLES := "res://data/vehicles.json"
const FALL_LIMIT := -20.0
const ENTER_RANGE := 3.5 ## metres from a car's centre to its door, roughly
const CAM_HEIGHT := {"car": 42.0, "foot": 28.0, "rc": 14.0, "drone": 30.0}
const LABELS_CAP := {"high": 25, "low": 8}

const RAM_RIDER := 3.0 ## m/s of impact that knocks an AI rider off

var city: CityPackage
var city_id := "" ## set before adding the scene to force a city (tests)
## A test run from the citygen editor (--at=x,z and/or --mission=<id>, or set before adding the scene):
## nothing is saved, neither progress nor settings.
var start_at: Variant = null ## Vector2 (x, z) to start at
var start_mission := "" ## a mission to start at once, its requirements taken as met
var test_run := false
var streamer: CityStreamer
var parked: ParkedCars
var traffic: Traffic
var police: Police
var resprays: ResprayShops
var wanted := Wanted.new()
var missions: MissionDirector
var street_events: StreetEvents ## random street events (setting `street_events`, data/events.json)
var jobs: JobVehicles ## the vehicles that start the vehicle jobs (setting `vehicle_jobs`)
var progress: Progress ## money, respect, finished missions (saved per city and mission pack)
var pack: MissionPack
var money: int:
	get:
		return progress.money if progress != null else Progress.START_MONEY
const RESPAWN_DELAY := 2.5
const JOB_NEXT_DELAY := 2.0 ## seconds between two rounds of a vehicle job
const REGEN_PER_S := 1.5 ## the paramedic perk
const JOB_ARMOUR := 50.0 ## the vigilante perk
const HIT_SPEED := 6.0 ## m/s: a car this fast knocks the player down
var _respawning := 0.0
var _job_hint := false ## the hint on the HUD is the vehicle job's
var _job_next := -1.0 ## seconds until the next round of the job just passed (-1: none)
var _job_next_id := ""
var pickups: Pickups
var clock := DayNight.new()
var weather := Weather.new()
var rain: GPUParticles3D ## follows the player while it rains
var _flash := 0.0 ## seconds left of a lightning flash
var _weather_rng := RandomNumberGenerator.new()
var lights: TrafficLights
var env: Environment
var radio: Radio
var sfx: Sfx
var businesses: Businesses
var menu: MenuPanel ## shop / safehouse / upgrades menu, while open
var city_map: CityMap ## what the minimap and the phone's map draw
var road_graph: RoadGraph
var _street_time := 0.0
var hotwire_screen: HotwireScreen ## the hotwiring puzzle, while open
var crack_screen: Node ## the lock picking or safe puzzle, while open
var map_screen: MapScreen ## the phone's map, while open
var pause_menu: PauseMenu ## while paused
var mark = null ## Vector3: the spot marked on the map (the GPS arrow), or null
var _route_timer := 0.0
var _places_timer := 0.0 ## the minimap's places are refreshed when it runs out
var _garage_lock := false ## just took a car out: not stored again until it leaves the garage
var autofire := false ## tests: hold the trigger
var _fire_reported := 0.0 ## seconds until firing in view counts as a crime again
var _rng := RandomNumberGenerator.new()
var _crash_car: Car ## the car whose crashes we listen to (the one the player drives)
var car: Car ## the car the player drives, or null on foot
var ped: Pedestrian ## the player on foot (hidden while driving)
var remoting := RemoteControl.new(self) ## the toy the player steers; the names below are views of its state
var remote: CharacterBody3D:
	get:
		return remoting.remote
var remote_session: RemoteSession:
	get:
		return remoting.remote_session
var remote_armed: bool:
	get:
		return remoting.remote_armed
var remote_lost: String:
	get:
		return remoting.remote_lost
var toy_free: bool:
	get:
		return remoting.toy_free
var toy_stats: Dictionary:
	get:
		return remoting.toy_stats
var toy_rounds: int:
	get:
		return remoting.toy_rounds
var toy_bombs: int:
	get:
		return remoting.toy_bombs
var _was_on_job := false
var toys: Node3D ## free-roam toys and their bombs
var cam: FollowCam
var hud: Hud
var touch: TouchControls
var vehicles: Array[VehicleDef] = []
var vehicle_index := 1
var settings := GameSettings.game()
var rules := ContentRules.full() ## what the player's age profile allows (settings `content_*`): see ContentRules
## Set by tests (and later AI or replays) to drive or walk without player input.
var autopilot: DriveInput = null
var autowalk = null ## Vector2 or null
var traffic_density := 1.0 ## set before adding the scene; 0 = empty streets (scripted tests)
var loading: LoadingScreen ## set before adding the scene to build it over several frames
var mission_pack_id := "" ## set before adding the scene to force a mission pack (tests)
var sun: DirectionalLight3D
var tutorial: Tutorial ## first-time hints
var _away_pause := false ## the pause menu was opened by leaving the window
var _pad := false ## the gamepad was used last (hints name its buttons)
var _walk_time := 0.0
var held := HeldInput.new() ## hold or toggle for fire, run and drift (settings `hold_mode`)
var captions := Captions.new() ## sound subtitles (settings `subtitles`)
var _clock_s := 0.0 ## seconds played, for caption timing
var _loops_wait := 0.0
var _drive_time := 0.0


## With a `loading` screen (PLAY on the title) the scene is built over several frames, standing still until it is
## whole; without one (tests, command line) `_ready` builds it all at once.
func _ready() -> void:
	if loading != null:
		process_mode = Node.PROCESS_MODE_DISABLED
	_read_test_args()
	settings.load_file()
	settings.persist = not test_run
	rules = ContentRules.from_settings(settings)
	Car.soft_wrecks = rules.soft_wrecks()
	Blast.soft = rules.soft_hits()
	Water.soft = rules.soft_hits()
	MissionPack.kid_wording = rules.kid_wording()
	GameSettings.apply_language(settings)
	Hud.apply_settings(settings)
	PropField.enabled = bool(settings.get_value("breakable_props"))
	InputSetup.ensure_actions(settings.get_value("bindings"))
	tutorial = Tutorial.new(settings.get_value("hints_seen"), settings.get_value("hints"), settings.get_value("hold_mode") == "toggle")
	held = HeldInput.new(settings.get_value("hold_mode") == "toggle")
	captions = Captions.new(settings.get_value("subtitles"))
	Sfx.apply_settings(settings)
	if city_id == "":
		city_id = _city_from_args()
	if city_id == "":
		city_id = str(settings.get_value("city"))
	if not Packs.city_ids().has(city_id):
		city_id = Packs.DEFAULT_CITY
	city = Packs.load_city(city_id)
	if not city.is_valid():
		push_error("test_drive: %s: %s" % [city_id, ", ".join(city.errors)])
		if loading != null:
			loading.queue_free()
		return
	_add_environment()
	_apply_weather_settings()
	sfx = Sfx.new()
	sfx.name = "Sfx"
	add_child(sfx)

	vehicles = VehicleDef.load_list(VEHICLES)
	for i in vehicles.size():
		if vehicles[i].id == settings.get_value("vehicle"):
			vehicle_index = i
	car = Car.new()
	car.name = "PlayerCar"
	add_child(car)
	car.configure(vehicles[vehicle_index])
	car.place(city.spawn_position(), city.spawn_heading())

	ped = Pedestrian.new()
	ped.name = "Player"
	ped.is_player = true
	add_child(ped)
	ped.arsenal.rules = rules
	_hide_ped()

	parked = ParkedCars.new()
	parked.name = "ParkedCars"
	parked.vehicles = vehicles
	parked.amount = str(settings.get_value("vehicle_amount"))
	add_child(parked)
	traffic = Traffic.new()
	traffic.name = "Traffic"
	traffic.amount = Parking.level(parked.amount)["traffic"]
	add_child(traffic)
	traffic.crime.connect(_on_crime)
	police = Police.new()
	police.name = "Police"
	add_child(police)
	police.crime.connect(_on_crime)
	police.busted.connect(func(): _game_over("BUSTED!"))
	toys = Node3D.new()
	toys.name = "Toys"
	add_child(toys)
	remoting.name = "RemoteControl"
	add_child(remoting)
	resprays = ResprayShops.new()
	resprays.name = "Resprays"
	add_child(resprays)
	resprays.refused.connect(func(reason): hud.toast(reason))
	resprays.resprayed.connect(func(c): sfx.play_at("spray", c.global_position))
	resprays.upgrade_offer.connect(open_upgrades)
	missions = MissionDirector.new()
	missions.name = "Missions"
	add_child(missions)
	missions.mission_passed.connect(func(_id): sfx.sting("passed"))
	missions.job_round_passed.connect(_on_job_round_passed)
	missions.mission_started.connect(_on_mission_started)
	missions.mission_started.connect(func(_id):
		if toy_free:
			end_remote())
	jobs = JobVehicles.new()
	jobs.name = "JobVehicles"
	add_child(jobs)
	street_events = StreetEvents.new()
	street_events.name = "StreetEvents"
	street_events.amount = str(settings.get_value("street_events"))
	add_child(street_events)
	street_events.paid.connect(_on_event_paid)
	street_events.crime.connect(_on_crime)
	street_events.respected.connect(func(crew: String, n: int):
		progress.add_respect(crew, n)
		progress.save())
	missions.mission_failed.connect(func(_id, _r): sfx.sting("failed"))
	radio = Radio.new()
	radio.name = "Radio"
	add_child(radio)
	radio.tuned.connect(func(n): hud.toast(tr(n)))
	radio.track_started.connect(func(t):
		if captions.enabled and t != "":
			hud.caption(tr("RADIO: %s") % t, 4.0))
	sfx.heard.connect(_caption_sound)
	businesses = Businesses.new()
	businesses.name = "Businesses"
	add_child(businesses)
	lights = TrafficLights.new()
	lights.name = "TrafficLights"
	add_child(lights)
	pickups = Pickups.new()
	pickups.name = "Pickups"
	add_child(pickups)
	pickups.picked.connect(_on_pickup)
	_apply_rules()
	if loading != null:
		await loading.step(0.2)
	_add_streamer(loading == null)
	if loading != null:
		var total := maxi(1, streamer.update_now(false))
		var left := total
		while left > 0:
			await loading.step(0.2 + 0.6 * (1.0 - float(left) / total))
			left = streamer.update_now(false)
		await loading.step(0.8)
	_setup_traffic()
	if loading != null:
		await loading.step(0.85)

	cam = FollowCam.new()
	cam.target = car
	cam.base_height = CAM_HEIGHT["car"]
	add_child(cam)
	cam.make_current()
	cam.snap()
	sfx.camera = cam
	sfx.body = car
	sfx.set_car(car)

	hud = Hud.new()
	hud.car = car
	hud.attribution = city.attribution()
	add_child(hud)
	wanted.changed.connect(func(n):
		hud.set_stars(n))
	hud.set_money(money)
	hud.camera = cam
	_build_map()
	_watch_crashes(car)
	touch = TouchControls.new(str(settings.get_value("touch_controls")))
	_configure_touch()
	add_child(touch)
	touch.pause_pressed.connect(open_pause)
	touch.enter_pressed.connect(enter_or_exit)
	touch.phone_pressed.connect(func(): missions.open_phone())
	touch.weapon_pressed.connect(func(): ped.arsenal.next_weapon())
	touch.set_armed(_has_weapons())
	touch.siren_pressed.connect(toggle_siren)
	touch.radio_pressed.connect(func():
		if not on_foot():
			radio.next_station())
	hud.ped = ped
	if loading != null:
		await loading.step(0.9)
	_setup_missions()
	if test_run:
		_start_test_run()
	if loading != null:
		await loading.step(1.0)
		process_mode = Node.PROCESS_MODE_INHERIT
		loading.queue_free()
		loading = null


## `pos` moved out of any building (the same spot in the open).
func clear_of_buildings(pos: Vector3) -> Vector3:
	if city_map == null:
		return pos
	return BuildingGuard.free_spot(city_map.buildings, road_graph, pos)


## The phone's STUCK app: the player (on foot) or their car onto the nearest street.
func unstick() -> void:
	var body := player_body()
	var here := body.global_position
	var spot := Places.roadside(road_graph, here) if on_foot() else Places.snap(road_graph, here)
	spot = clear_of_buildings(spot)
	if on_foot():
		ped.place(spot + Vector3.UP * 0.5, ped.heading)
	else:
		var dir: Vector2 = missions.road_dir(spot) if missions.graph != null else Vector2(0, -1)
		car.place(spot + Vector3.UP * 0.6, atan2(-dir.x, -dir.y))
	streamer.update_now(true)
	cam.snap()


func on_foot() -> bool:
	return car == null


func player_body() -> CharacterBody3D:
	return ped if on_foot() else car


## The street name on the HUD, four times a second, when the setting is on.
func _tick_street(dt: float) -> void:
	_street_time -= dt
	if _street_time > 0.0:
		return
	_street_time = 0.25
	if city_map == null or not settings.get_value("street_names"):
		hud.set_street("")
		return
	var p := player_body().global_position
	hud.set_street(city_map.name_at(Vector2(p.x, p.z)))


func _physics_process(dt: float) -> void:
	if city == null or not city.is_valid():
		return
	_tick_clock(dt)
	_tick_weather(dt)
	_tick_street(dt)
	hud.search = wanted.search_centre if wanted.stars > 0 and wanted.has_centre else null
	hud.search_radius = wanted.search_radius()
	hud.search_seen = police.seen
	if _respawning > 0.0:
		_respawning -= dt
		if _respawning <= 0.0:
			_respawn()
		return
	if _paused():
		# Talking, on the phone or in a menu: everything waits for the player.
		sfx.duck(0.3)
		sfx.horn_on = false
		if on_foot():
			ped.move = Vector2.ZERO
		else:
			car.input = DriveInput.make(0.0, 0.0, 0.0, true) # handbrake: stops without reversing
		remoting.hold()
		return
	sfx.horn_on = not on_foot() and Input.is_action_pressed("horn")
	if on_foot():
		_check_player_hit()
		if not ped.knocked and ped.is_on_floor() and Water.at(get_tree(), ped.global_position):
			ped.drown()
		if ped.knocked:
			_game_over("WASTED!")
			return
	elif _respray_check(dt):
		_pay(resprays.price)
		hud.toast("RESPRAYED!")
		missions.event("service", "respray")
	else:
		_check_garage()
	pickups.check(player_body().global_position, dt)
	street_events.tick(dt)
	remoting.tick(dt)
	_tick_vehicle_jobs(dt)
	_tick_captions(dt)
	_tick_mark(dt)
	_tick_places(dt)
	_fire_reported = maxf(0.0, _fire_reported - dt)
	if on_foot():
		ped.arsenal.tick(dt)
		if remote != null:
			ped.move = Vector2.ZERO # the player stands still, flying or driving the toy
			ped.running = false
		else:
			if autofire or held.held("fire", Input.is_action_pressed("attack") or (touch != null and touch.visible and touch.fire)):
				player_fire()
			ped.move = autowalk if autowalk != null else DriveInput.walk_from_player(touch)
			ped.running = held.held("run", Input.is_action_pressed("handbrake") or (touch != null and touch.visible and touch.drift))
		var near := nearest_car(ped.global_position)
		var place := businesses.at(ped.global_position)
		_tick_tutorial_on_foot(dt, near)
		if not missions.talk_target().is_empty():
			hud.hint(Tutorial.prompt("%s: TALK", "TAP ENTER TO TALK", _input_mode(), settings.get_value("bindings")))
		elif place != "":
			var texts := Businesses.prompt(place, rules.value("weapons") == "real")
			hud.hint(Tutorial.prompt(texts[0], texts[1], _input_mode(), settings.get_value("bindings")))
		else:
			hud.hint("" if near == null else Tutorial.prompt("%s: GET IN", "TAP ENTER TO GET IN", _input_mode(), settings.get_value("bindings")))
	else:
		if remote != null:
			car.input = DriveInput.make(0.0, 0.0, 0.0, true) # parked while the toy is out
		elif autopilot != null:
			car.input = autopilot
		else:
			car.input = DriveInput.from_player(touch, settings.get_value("tilt_steering"))
			car.input.handbrake = held.held("drift", car.input.handbrake)
		_tick_tutorial_driving(dt)
	if player_body().global_position.y < FALL_LIMIT:
		reset_player()


func _input(e: InputEvent) -> void:
	if e is InputEventJoypadButton or (e is InputEventJoypadMotion and absf(e.axis_value) > 0.5):
		_pad = true
	elif e is InputEventKey:
		_pad = false


func _caption_sound(id: String) -> void:
	if hud != null:
		hud.caption(tr(captions.heard(id, _clock_s)))


## Loops have no start to hear: sirens and a ringing payphone are checked twice a second while near.
func _tick_captions(dt: float) -> void:
	_clock_s += dt
	_loops_wait -= dt
	if _loops_wait > 0.0 or not captions.enabled:
		return
	_loops_wait = 0.5
	var here := player_body().global_position
	for u in police.units:
		var c = u.get("car")
		if is_instance_valid(c) and c.siren_on and c.global_position.distance_to(here) < Sfx.HEAR:
			_caption_sound("siren")
			break
	if missions != null and missions.ringing:
		for p in missions.payphones:
			if p.distance_to(here) < 40.0:
				_caption_sound("ring")


## How the player plays right now, for prompts and hints: "touch", "pad" or "keys".
func _input_mode() -> String:
	return "touch" if touch != null and touch.visible else ("pad" if _pad else "keys")


## Public name of the input mode ("touch", "pad", "keys"), for mission lessons.
func input_mode() -> String:
	return _input_mode()


## Mission text with `{action}` tokens replaced by the controls the player really uses.
func fill_controls(text: String) -> String:
	return Tutorial.fill(text, _input_mode(), settings.get_value("bindings"))


## Shows first-time hint `id` if the player has not seen it (settings `hints`, `hints_seen`). True if shown.
func tutor(id: String) -> bool:
	if tutorial == null or hud == null:
		return false
	var mode := _input_mode()
	var text := tutorial.show(id, mode, settings.get_value("bindings"))
	if text == "":
		return false
	hud.tip(text)
	settings.set_value("hints_seen", tutorial.seen)
	settings.save()
	return true


func _tick_tutorial_on_foot(dt: float, near: Car) -> void:
	tutor("walk")
	if ped.move.length() > 0.3:
		_walk_time += dt
		if _walk_time > 5.0:
			tutor("run")
	if near != null:
		tutor("enter_car")
	if missions.ringing and tutorial.wants("payphone"):
		for p in missions.payphones:
			if p.distance_to(ped.global_position) < 50.0:
				tutor("payphone")


func _tick_tutorial_driving(dt: float) -> void:
	_drive_time += dt
	if car.model.speed() > 12.0:
		tutor("drift")
	if _drive_time > 40.0:
		tutor("phone")


func _unhandled_input(e: InputEvent) -> void:
	if city == null or not city.is_valid():
		return
	if _paused():
		return
	if e.is_action_pressed("pause") or e.is_action_pressed("ui_cancel"):
		open_pause() # Esc, Start, Android back
		get_viewport().set_input_as_handled()
	elif e.is_action_pressed("enter_exit"):
		enter_or_exit()
	elif is_remote() and (e.is_action_pressed("radio") or e.is_action_pressed("switch_vehicle")
			or e.is_action_pressed("reset_car") or e.is_action_pressed("horn")
			or e.is_action_pressed("siren")):
		pass # those keys belong to the toy while it is out
	elif not OS.is_debug_build() and _is_debug_key(e):
		pass # vehicle swap and the quality key are for development builds only
	elif e.is_action_pressed("radio") and not on_foot():
		radio.next_station()
	elif e.is_action_pressed("siren"):
		toggle_siren()
	elif e.is_action_pressed("switch_weapon") and on_foot():
		ped.arsenal.next_weapon()
	elif e.is_action_pressed("horn") and start_vehicle_job():
		pass
	elif e.is_action_pressed("phone"):
		missions.open_phone()
	elif e.is_action_pressed("switch_vehicle") and not on_foot():
		next_vehicle()
	elif e.is_action_pressed("reset_car"):
		reset_player()
	elif e.is_action_pressed("toggle_quality"):
		set_quality("low" if settings.get_value("quality") == "high" else "high")



static func _is_debug_key(e: InputEvent) -> bool:
	return DEBUG_ACTIONS.any(func(a: String): return e.is_action_pressed(a))


## Talking, on the phone, in a menu, on the map or paused: the world waits.
func _paused() -> bool:
	return missions.busy() or menu != null or map_screen != null or hotwire_screen != null or crack_screen != null or pause_menu != null


## The pause menu (the tree stops until RESUME).
func open_pause() -> void:
	if pause_menu != null or city == null or not city.is_valid():
		return
	pause_menu = PauseMenu.new(settings)
	pause_menu.closed.connect(func():
		pause_menu = null
		_away_pause = false)
	pause_menu.quit.connect(func(): get_tree().change_scene_to_file("res://scenes/title.tscn"))
	pause_menu.changed.connect(_on_setting_changed)
	add_child(pause_menu)


## Going to the background (another app, the home button) pauses the game; on PC, coming back resumes it.
## Deferred: while a notification is going down the tree, no node can be added.
func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		_pause_on_leaving.call_deferred()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_resume_on_return.call_deferred()


func _pause_on_leaving() -> void:
	if is_inside_tree() and is_node_ready() and loading == null and missions != null and not _paused():
		open_pause()
		_away_pause = pause_menu != null


## Only the menu that leaving opened, and not while in its settings. Phones keep it: a tap resumes.
func _resume_on_return() -> void:
	if _away_pause and pause_menu != null and pause_menu.settings_menu == null and not OS.has_feature("mobile"):
		pause_menu.resume()


## A setting changed in SETTINGS (volumes and controls are applied by the menu itself).
func _on_setting_changed(key: String) -> void:
	match key:
		"quality":
			set_quality(str(settings.get_value("quality")))
		"touch_controls", "touch_size", "touch_side":
			_configure_touch()
		"text_size":
			Hud.apply_settings(settings)
			hud.restyle()
		"tilt_steering":
			DriveInput.recalibrate_tilt()
		"language":
			hud.toast(tr("MISSION TEXT CHANGES ON THE NEXT START"), 3.0)
		"subtitles":
			captions = Captions.new(settings.get_value("subtitles"))
		"hold_mode":
			held = HeldInput.new(settings.get_value("hold_mode") == "toggle")
			tutorial.toggle = held.toggle
		"weather", "weather_gameplay":
			_apply_weather_settings()
		"vehicle_jobs":
			_apply_vehicle_jobs()
		"street_events":
			street_events.set_amount(str(settings.get_value("street_events")))
		"vehicle_amount":
			parked.set_amount(str(settings.get_value("vehicle_amount")))
			traffic.amount = Parking.level(parked.amount)["traffic"]
		"content_profile", "content_weapons", "content_melee", "content_people_harm", "content_car_taking", \
		"content_police", "content_car_wrecks", "content_crime_missions", "content_explosives", "content_wording":
			_apply_rules()
			hud.toast(tr("MISSIONS CHANGE ON THE NEXT START"), 3.0)
		"hints", "hints_seen":
			tutorial = Tutorial.new(settings.get_value("hints_seen"), settings.get_value("hints"), held.toggle)


## Takes the age profile from the settings and hands it to everything that asks it (see ContentRules).
func _apply_rules() -> void:
	rules = ContentRules.from_settings(settings)
	Car.soft_wrecks = rules.soft_wrecks()
	Blast.soft = rules.soft_hits()
	Water.soft = rules.soft_hits()
	MissionPack.kid_wording = rules.kid_wording()
	wanted.rules = rules
	if police != null:
		police.rules = rules
	if traffic != null:
		traffic.rules = rules
	if pickups != null:
		pickups.rules = rules
		pickups.refresh()
	if street_events != null:
		street_events.rules = rules
		if street_events.running() and EventRules.resolve(street_events.current(), rules) != street_events.current():
			street_events.stop() # the new profile does not allow it
	if businesses != null:
		businesses.rules = rules
		businesses.refresh_signs()
	if ped != null:
		ped.arsenal.rules = rules
		if not ped.arsenal.allowed(ped.arsenal.current):
			ped.arsenal.next_weapon()
	if touch != null:
		touch.set_armed(_has_weapons())


## Whether the player can fire anything with this profile (else the on-foot FIRE and WEAPON buttons go away).
func _has_weapons() -> bool:
	return rules.value("weapons") != "none" or rules.value("melee") != "off"


func _configure_touch() -> void:
	touch.configure(str(settings.get_value("touch_controls")), str(settings.get_value("touch_size")),
			str(settings.get_value("touch_side")))
	if hud != null and hud.minimap != null:
		hud.minimap.right_side = touch.visible and touch.left_handed


# --- the map and the GPS ------------------------------------------------------------------------------

## The map of this city (both maps draw it); a city change drops the mark.
func _build_map() -> void:
	city_map = CityMap.from_package(city)
	hud.map_texture.build(city_map)
	clear_mark()
	_places_timer = 0.0


## The phone's map (PHONE -> MAP).
func open_map() -> void:
	if map_screen != null or city_map == null:
		return
	map_screen = MapScreen.new(city_map, hud.map_texture)
	map_screen.body = player_body()
	map_screen.show_names = settings.get_value("street_names")
	map_screen.target = hud.target
	map_screen.places = _map_places()
	map_screen.marked.connect(func(at: Vector3):
		set_mark(at)
		map_screen.show_mark(mark)
		map_screen.route = hud.route)
	map_screen.cleared.connect(clear_mark)
	map_screen.closed.connect(func(): map_screen = null)
	add_child(map_screen)
	map_screen.show_mark(mark)
	map_screen.route = hud.route


## Marks a spot (snapped to the nearest road) for the GPS arrow and route.
func set_mark(at: Vector3) -> void:
	mark = Places.snap(road_graph, at)
	hud.mark = mark
	_update_route()


func clear_mark() -> void:
	mark = null
	if hud != null:
		hud.mark = null
		hud.route = PackedVector2Array()


func _update_route() -> void:
	hud.route = CityMap.route(road_graph, player_body().global_position, mark)
	_route_timer = 2.0


## Arriving clears the mark; the route follows the player (every 2 s, or at once off the route).
func _tick_mark(dt: float) -> void:
	if mark == null:
		return
	var here := player_body().global_position
	if CityMap.arrived(here, mark):
		clear_mark()
		hud.toast("ARRIVED")
		return
	_route_timer -= dt
	if _route_timer <= 0.0 or CityMap.distance_to_route(hud.route, here) > CityMap.OFF_ROUTE_M:
		_update_route()


## The minimap's places, once a second (owned safehouses change colour, bosses move).
func _tick_places(dt: float) -> void:
	_places_timer -= dt
	if _places_timer > 0.0 or hud == null or businesses == null or resprays == null or missions == null:
		return
	_places_timer = 1.0
	hud.places = _map_places()


## Places worth knowing on both maps: safehouses, shops, respray garages, payphones and crew bosses.
func _map_places() -> Array:
	var out: Array = []
	for i in businesses.safehouses.size():
		out.append(CityMap.place("safehouse", businesses.safehouses[i], null if businesses.is_owned(i) else Color("#ffb020")))
	for pair in [["toys", businesses.toy_shops], ["dealer", businesses.car_dealers], ["gun", businesses.gun_shops],
			["respray", resprays.spots], ["payphone", missions.payphones]]:
		for p in pair[1]:
			out.append(CityMap.place(pair[0], p))
	var ev = street_events.blip()
	if ev != null:
		out.append(CityMap.place("event", ev))
	if pack != null:
		for c in pack.crews:
			var b = missions.bosses.get(str(c["id"]))
			if b != null and is_instance_valid(b):
				out.append(CityMap.place("boss", b.global_position, Color(str(c["color"]))))
	return out


# --- remote control (RC car, drone): core/remote/remote_control.gd ------------------------------------

func is_remote() -> bool:
	return remoting.remote != null


func begin_remote(body: CharacterBody3D, kind: String, armed: bool = false) -> void:
	remoting.begin_remote(body, kind, armed)


func end_remote() -> void:
	remoting.end_remote()


func toy_block_reason(kind: String) -> String:
	return remoting.toy_block_reason(kind)


func launch_toy(kind: String) -> bool:
	return remoting.launch_toy(kind)


func toy_shoot() -> bool:
	return remoting.toy_shoot()


func toy_trigger() -> bool:
	return remoting.toy_trigger()


func _report_toy_fire(at: Vector3) -> void:
	if _fire_reported <= 0.0 and (traffic.witness_near(at, 30.0) or police.seen):
		_fire_reported = 10.0
		_on_crime("fire_weapon")


# --- getting in and out -------------------------------------------------------------------------------

func enter_or_exit() -> void:
	if remote != null:
		end_remote() # LEAVE RC: the player gets control of their own body again
		return
	if on_foot() and ped.stun > 0.0:
		return
	if on_foot() and not missions.talk_target().is_empty():
		missions.talk(missions.talk_target())
		return
	if on_foot() and businesses.at(ped.global_position) != "":
		match businesses.at(ped.global_position):
			"gun":
				open_gun_shop()
			"toy":
				open_toy_shop()
			"dealer":
				open_dealer()
			"forsale":
				open_safehouse_sale(businesses.safehouse_at(ped.global_position))
			_:
				open_safehouse()
		return
	if on_foot():
		var c := nearest_car(ped.global_position)
		if c != null:
			steal(c)
	else:
		exit_car()


## Takes a car: an occupied one by dragging its driver out (always seen), a parked one quietly unless
## someone is watching. Either way the player gets in.
func steal(c: Car) -> void:
	if c.wrecked:
		return
	var taking := rules.value("car_taking")
	if traffic.occupied(c):
		if taking != "full":
			hud.toast(tr("THAT CAR IS IN USE"))
			return
		traffic.eject_driver(c, ped.global_position)
		_on_crime("steal_car_in_view")
	elif taking != "borrow" and not _is_ours(c) and traffic.witness_near(c.global_position, 20.0):
		_on_crime("steal_car_in_view")
	if taking != "borrow" and _needs_hotwiring(c):
		_hotwire(c)
		return
	enter_car(c)


## A street-parked car, with the option on: the player must hotwire it first.
func _needs_hotwiring(c: Car) -> bool:
	return settings.get_value("hotwiring") and c.def.security > 0 and not _is_ours(c) and parked.is_parked(c)


func _hotwire(c: Car) -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	hotwire_screen = HotwireScreen.new(Hotwire.new(c.def.security, rng))
	hotwire_screen.done.connect(func(ok: bool):
		hotwire_screen = null
		if ok and is_instance_valid(c) and not c.wrecked and on_foot():
			enter_car(c)
		else:
			hud.toast(tr("THE ENGINE WON'T START")))
	add_child(hotwire_screen)


func crack_open() -> bool:
	return crack_screen != null


## Opens the lock picking (`kind` "lock") or safe cracking ("safe") puzzle; `then` gets whether it was solved.
func crack(kind: String, difficulty: int, then: Callable) -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	crack_screen = SafeScreen.new(SafeCrack.new(difficulty, rng)) if kind == "safe" \
			else LockpickScreen.new(Lockpick.new(difficulty, rng))
	crack_screen.done.connect(func(ok: bool):
		crack_screen = null
		then.call(ok))
	add_child(crack_screen)


## Takes the puzzle down without an answer (what it was for is over).
func crack_cancel() -> void:
	if crack_screen != null:
		crack_screen.queue_free()
		crack_screen = null


## The puzzle was given up or lost: the noise draws attention.
func crack_failed() -> void:
	hud.toast(tr("THE LOCK HELD"))
	_on_crime("break_in")


## The starting car, or one the player already took, is not stolen again.
func _is_ours(c: Car) -> bool:
	return c.name == "PlayerCar" or c.has_meta("taken")


func _on_crime(kind: String) -> void:
	var before := wanted.stars
	wanted.report(kind)
	if wanted.stars > 0:
		var at := player_body().global_position
		wanted.spot(Vector2(at.x, at.z))
	missions.event("crime", kind)
	if wanted.stars > before:
		hud.toast(rules.say("WANTED!"))
		if not tutor("star"):
			tutor("respray")


## The closest car within reach of `pos`, or null.
func nearest_car(pos: Vector3) -> Car:
	var best: Car = null
	var best_d := ENTER_RANGE
	for c in _all_cars():
		if c.wrecked:
			continue
		var d := Vector2(c.global_position.x - pos.x, c.global_position.z - pos.z).length() - c.def.size.x / 2.0
		if d < best_d:
			best = c
			best_d = d
	return best


func enter_car(c: Car) -> void:
	c.fireproof = progress != null and progress.has_perk("fireproof")
	parked.claim(c) # a car the player took is never streamed away
	if police.release(c):
		traffic.release(c) # kept with the other cars left in the street
	c.set_meta("taken", true)
	_watch_crashes(c)
	car = c
	car.input = DriveInput.new()
	DriveInput.recalibrate_tilt()
	car.set_rider(ped.shirt, str(ped.name), ped.look)
	_hide_ped()
	_follow(car, "car")
	hud.car = car
	hud.hint("")
	held.release()
	tutor("drive")
	touch.set_siren(c.def.siren)
	touch.set_on_foot(false)
	radio.set_driving(true)


## Out by the driver's door (the car's left), leaving the car where it is.
func exit_car() -> void:
	var c := car
	c.siren_on = false
	c.clear_rider()
	c.input = DriveInput.new()
	c.stop_engine()
	held.release()
	var left := -c.global_transform.basis.x
	var spot := c.global_position + left * (c.def.size.x / 2.0 + 0.8)
	spot = clear_of_buildings(spot)
	spot.y = c.global_position.y + 0.2
	ped.process_mode = Node.PROCESS_MODE_INHERIT
	ped.visible = true
	ped.collision_layer = 4
	ped.place(spot, c.model.heading)
	car = null
	_follow(ped, "foot")
	hud.car = null
	touch.set_on_foot(true)
	radio.set_driving(false)


func _hide_ped() -> void:
	ped.visible = false
	ped.collision_layer = 0
	ped.process_mode = Node.PROCESS_MODE_DISABLED


func _follow(body: CharacterBody3D, mode: String) -> void:
	cam.target = body
	cam.base_height = CAM_HEIGHT[mode]
	streamer.target = body
	sfx.body = body
	sfx.set_car(body as Car)
	sfx.set_walker(body as Pedestrian)


func _all_cars() -> Array[Car]:
	var out: Array[Car] = []
	for n in get_children():
		if n is Car:
			out.append(n)
	out.append_array(parked.all_cars())
	out.append_array(traffic.all_cars())
	out.append_array(police.all_cars())
	out.append_array(missions.cars())
	out.append_array(street_events.cars())
	return out


## Whether any car but those in `ignore` is that close to a spot (metres, on the ground plane).
func car_within(pos: Vector3, radius: float, ignore: Array = []) -> bool:
	for c in _all_cars():
		if not ignore.has(c) and Vector2(c.global_position.x - pos.x, c.global_position.z - pos.z).length() < radius:
			return true
	return false


func vehicles_by_id(id: String) -> VehicleDef:
	for v in vehicles:
		if v.id == id:
			return v
	return vehicles[0]


# --- vehicle jobs -------------------------------------------------------------------------------------

## The vehicle jobs are on (setting `vehicle_jobs`) and a mission pack runs.
func vehicle_jobs_on() -> bool:
	return bool(settings.get_value("vehicle_jobs")) and pack != null


## Puts the option in force: the job vehicles appear or go, a running round ends, traffic may carry them.
func _apply_vehicle_jobs() -> void:
	var on := bool(settings.get_value("vehicle_jobs"))
	jobs.enabled = on and pack != null
	traffic.vehicle_jobs = on
	if not on:
		_job_next = -1.0
		missions.cancel_vehicle_job()
		if _job_hint:
			hud.hint("")
			_job_hint = false
	jobs.tick(JobVehicles.CHECK_EVERY)


## Switches the siren of the car being driven (nothing for cars without one).
func toggle_siren() -> void:
	if car != null and car.def.siren and not is_remote():
		car.siren_on = not car.siren_on


## The job the player's vehicle starts right now ({} when none, or the vehicle is moving or on a job).
func job_offer() -> Dictionary:
	if not vehicle_jobs_on() or car == null or missions.running() or car.wrecked or car.model.speed() > 3.0:
		return {}
	return VehicleJobs.for_vehicle(car.def.id)


## Starts a round of the job the vehicle offers. False when it offers none.
func start_vehicle_job() -> bool:
	var job := job_offer()
	if job.is_empty() or missions.busy():
		return false
	var err := missions.start_vehicle_job(str(job["id"]))
	if err != "":
		hud.toast(tr(err), 2.0)
	return err == ""


func _tick_vehicle_jobs(dt: float) -> void:
	jobs.tick(dt)
	if progress != null and progress.has_perk("regen") and not ped.knocked:
		ped.health = minf(100.0, ped.health + REGEN_PER_S * dt)
	var on_job := missions.active.has("vehicle_job")
	if on_job != _was_on_job and car != null and car.def.siren:
		car.siren_on = on_job # a job starts with it on; the player may switch it off
	_was_on_job = on_job
	if _job_next >= 0.0:
		_job_next -= dt
		if _job_next < 0.0:
			if car != null and not missions.running() and vehicle_jobs_on() and car.def.id == str(VehicleJobs.get_job(_job_next_id).get("vehicle", "")):
				missions.start_vehicle_job(_job_next_id)
	var job := job_offer()
	if not job.is_empty():
		var level := VehicleJobs.level(job, progress.job_rounds(str(job["id"])))
		var text := tr("%s LEVEL %d") % [tr(str(job["title"]).to_upper()), level]
		hud.hint(("%s: %s" % [InputSetup.describe("horn", settings.get_value("bindings"), "button" if _input_mode() == "pad" else "key"), text])
				if _input_mode() != "touch" else tr("OPEN THE PHONE: %s") % text)
		_job_hint = true
	elif _job_hint:
		hud.hint("")
		_job_hint = false


func _on_job_round_passed(job_id: String) -> void:
	_job_next = JOB_NEXT_DELAY
	_job_next_id = job_id


func _on_mission_started(_id: String) -> void:
	if missions.active.has("vehicle_job") and progress.has_perk("armour"):
		ped.armour = maxf(ped.armour, JOB_ARMOUR)


## The level-10 reward's perk is on now (it is also read from the progress whenever it matters).
func job_perk_gained(perk: String) -> void:
	if perk == "fireproof" and car != null:
		car.fireproof = true
	if perk == "armour":
		ped.armour = maxf(ped.armour, JOB_ARMOUR)


# --- combat -------------------------------------------------------------------------------------------

## People the player can aim at: passers-by, officers, mission thugs.
func targets() -> Array[Pedestrian]:
	var out: Array[Pedestrian] = []
	for p in traffic.peds:
		if not p["ped"].knocked:
			out.append(p["ped"])
	for o in police.officers:
		if not o.knocked:
			out.append(o)
	for t in missions.thugs():
		if not t.knocked:
			out.append(t)
	out.append_array(street_events.people())
	return out


## One shot (or punch) with the current weapon, auto-aimed at the nearest person in front.
func player_fire() -> void:
	if ped.stun > 0.0 or not ped.arsenal.try_fire():
		return
	var w := ped.arsenal.weapon()
	var people := targets()
	var i := Combat.pick_target(ped.global_position, ped.rotation.y, people.map(func(p): return p.global_position), w.range_m,
			deg_to_rad(float(GameSettings.AIM_CONE.get(str(settings.get_value("aim_assist")), 40.0))))
	var target: Pedestrian = people[i] if i >= 0 else null
	if target != null:
		var to := target.global_position - ped.global_position
		ped.heading = atan2(-to.x, -to.z)
		ped.rotation.y = ped.heading
	var soft := rules.soft_melee() if w.melee else rules.soft_hits()
	var victim = Combat.fire(ped, w, target, _rng, soft)
	_on_shot_landed(victim, soft, soft or w.effect == "splash") # water marks no car
	if not w.melee:
		traffic.scare_around(ped.global_position, 25.0)
		if w.effect != "splash" and _fire_reported <= 0.0 and (traffic.witness_near(ped.global_position, 30.0) or police.seen):
			_fire_reported = 10.0
			_on_crime("fire_weapon")


## What a shot or punch of the player's hit, by hand or by toy (`soft`: it hurts nobody): the mission and the
## street event hear of it, and hurting someone may be a crime.
func _on_shot_landed(victim: Object, soft: bool, cars_unmarked: bool) -> void:
	if victim is Pedestrian:
		_on_person_hit(victim, soft)
	elif victim is Car and not cars_unmarked:
		street_events.on_car_shot(victim)
		missions.event("car_hit", {"car": victim, "impact": 0.0})


func _on_person_hit(person: Pedestrian, soft: bool) -> void:
	var enemy: bool = missions.thugs().has(person) or street_events.hostiles().has(person)
	street_events.on_hit(person)
	if person.knocked:
		missions.event("knocked", person)
	var crime := CrimeRules.for_person(police.officers.has(person), enemy, soft)
	if crime != "":
		_on_crime(crime)


## The respray shop takes the car (free with the tow operator's perk).
func _respray_check(dt: float) -> bool:
	resprays.price = 0 if progress != null and progress.has_perk("respray") else ResprayShops.PRICE
	return resprays.check(car, wanted, police.seen, money, dt, missions.wants_service("respray"))


## A street event pays: helping out, or loot the player kept.
func _on_event_paid(amount: int, text: String) -> void:
	sfx.play_ui("cash")
	progress.add_money(amount)
	progress.save()
	hud.set_money(money)
	hud.toast(tr(text) if text != "" else "+$%d" % amount, 3.0)


func _on_pickup(kind: String, value: Variant) -> void:
	sfx.play_ui("cash" if kind == "cash" else "pickup")
	match kind:
		"cash":
			progress.add_money(int(value))
			progress.save()
			hud.set_money(money)
			hud.toast("+$%d" % int(value))
		"health":
			if on_foot():
				ped.health = 100.0
			else:
				car.repair()
			hud.toast("HEALTH")
		"armour":
			ped.armour = 100.0
			hud.toast("ARMOUR")
		"bribe":
			wanted.drop_star()
			hud.toast("BRIBE: ONE STAR LESS")
		_:
			if ped.arsenal.allowed(kind):
				ped.arsenal.give(kind)
				hud.toast(tr(WeaponDef.get_def(kind).display_name.to_upper()))


# --- shops, safehouse, garage, saves ------------------------------------------------------------------

func _open_menu(title: String, items: Array) -> void:
	if menu != null:
		return
	menu = MenuPanel.new(title, items)
	menu.closed.connect(func(): menu = null)
	add_child(menu)


func open_gun_shop() -> void:
	_open_menu(Businesses.shop_title(rules), ShopMenus.gun(rules, money, buy))


## Buys a shop item for the player on foot.
func buy(id: String) -> bool:
	if not Economy.can_buy_item(id, money, ped.arsenal):
		return false
	_pay(Businesses.item_price(id))
	match id:
		"armour":
			ped.armour = 100.0
		"health":
			ped.health = 100.0
		_:
			ped.arsenal.give(id)
	hud.toast(id.to_upper())
	return true


## The toy shop: the toys, their upgrades and what they can be armed with, each bought once.
func open_toy_shop() -> void:
	_open_menu(tr("TOY SHOP"), ShopMenus.toy_shop(rules, _open_toy_group))


func _open_toy_group(group: String, title: String) -> void:
	_open_menu(tr(title), ShopMenus.toy_group(group, rules, progress.toys, money, buy_toy, open_toy_shop))


## Buys a toy or a part for good. False when unknown, owned already or too dear.
func buy_toy(id: String) -> bool:
	if not Economy.buy_toy(progress, id):
		return false
	_money_changed()
	hud.toast(tr("BOUGHT: %s") % tr(str(ToyLoadout.item(id)["name"]).to_upper()))
	return true


## The car dealer: every class with a price, bought into the garage.
func open_dealer() -> void:
	_open_menu(tr("CAR DEALER"), ShopMenus.dealer(vehicles, money, buy_car))


## Buys a car class: it waits in the garage. False when it is not for sale, too dear or the garage is full.
func buy_car(id: String) -> bool:
	var def := vehicles_by_id(id)
	var why := Economy.buy_car(progress, def if def.id == id else null, garage_slots())
	if why == "full":
		hud.toast("GARAGE FULL")
	if why != "":
		return false
	_money_changed()
	hud.toast("NEW CAR IN YOUR GARAGE")
	return true


func open_safehouse_sale(i: int) -> void:
	if i < 0 or businesses.is_owned(i):
		return
	_open_menu(tr("SAFEHOUSE FOR SALE"), ShopMenus.safehouse_sale(businesses.price_of(i),
			int(businesses.safehouse_info[i]["slots"]), money, func(): buy_safehouse(i)))


## Buys safehouse `i` of the city: its save point and garage are yours for good.
func buy_safehouse(i: int) -> bool:
	if i < 0 or i >= businesses.safehouses.size() or businesses.is_owned(i) or money < businesses.price_of(i):
		return false
	var price := businesses.price_of(i)
	businesses.mark_owned(i)
	_pay(price)
	hud.toast("SAFEHOUSE BOUGHT")
	return true


func garage_slots() -> int:
	return businesses.garage_slots()


func _vehicle_name(id: String) -> String:
	return vehicles_by_id(id).display_name


func open_safehouse() -> void:
	_open_menu("SAFEHOUSE", ShopMenus.safehouse(progress.garage, _vehicle_name, save_game, take_out, open_wardrobe))


## The safehouse wardrobe: the characters, seen before they are worn or bought.
func open_wardrobe() -> void:
	if menu != null:
		return
	menu = WardrobeScreen.new(progress, choose_character)
	menu.closed.connect(func(): menu = null)
	add_child(menu)


## Wears character `id`, buying it first when it is not the player's yet. False when unknown or too dear.
func choose_character(id: String) -> bool:
	if not Economy.choose_character(progress, id):
		return false
	_money_changed()
	_apply_character()
	return true


## Draws the player as the chosen character, on foot and on a two-wheeler.
func _apply_character() -> void:
	if ped == null or progress == null:
		return
	ped.set_look(CharacterDef.find(progress.character))
	if car != null and not car.rider().is_empty():
		car.set_rider(ped.shirt, str(ped.name), ped.look)


## Saves where the player stands (a safehouse), the time, weapons, health and the garage.
func save_game() -> void:
	progress.position = ped.global_position if on_foot() else car.global_position
	progress.hour = clock.hour
	progress.weapons = ped.arsenal.ammo.duplicate()
	progress.health = ped.health
	progress.armour = ped.armour
	progress.save()
	hud.toast("GAME SAVED")


## A car parked in the safehouse garage (player driving, stopped) opens the garage menu.
func _check_garage() -> void:
	if car == null or not businesses.in_garage(car.global_position):
		_garage_lock = false
		return
	if _garage_lock or car.model.speed() > 1.5 or car.wrecked or car.def.siren:
		return
	_garage_lock = true
	var c := car
	_open_menu(tr("GARAGE"), ShopMenus.garage(progress.garage, Economy.garage_full(progress, garage_slots()),
			_vehicle_name, func(): store_car(c), take_out))


## Puts the player's car into the garage storage.
func store_car(c: Car) -> bool:
	if c == null or not Economy.store_car(progress, c.def.id, c.body_color(), c.upgrades(), garage_slots()):
		return false
	if c == car:
		exit_car()
	parked.forget(c)
	traffic.forget(c)
	c.queue_free()
	progress.save()
	hud.toast("CAR STORED")
	return true


## Takes garage car `i` out, next to the safehouse, and puts the player in it.
func take_out(i: int) -> Car:
	var g := Economy.take_car(progress, i)
	if g.is_empty():
		return null
	var c := Car.new()
	c.name = "GarageCar"
	parked.add_child(c)
	parked.claim_new(c)
	c.configure(vehicles_by_id(str(g["class"])))
	c.repaint(Color(str(g.get("color", "#ffffff"))))
	for u in g.get("upgrades", []):
		c.upgrade(str(u))
	c.place(businesses.garage_spot(player_body().global_position) + Vector3.UP * 0.6, 0.0)
	_garage_lock = true
	if on_foot():
		enter_car(c)
	progress.save()
	return c


func open_upgrades(c: Car) -> void:
	if c != car:
		return
	_open_menu("UPGRADES", ShopMenus.upgrades(c, money, fit_upgrade))


func fit_upgrade(kind: String) -> bool:
	var price: int = Car.UPGRADES[kind]["price"]
	if car == null or money < price or not car.upgrade(kind):
		return false
	_pay(price)
	hud.toast(Car.UPGRADES[kind]["name"])
	missions.event("service", "upgrade")
	return true


## Back where the player saved: on foot at the safehouse, with their weapons and the saved time.
func _restore_save() -> void:
	if progress == null or progress.position == null:
		return
	if not on_foot():
		exit_car()
	ped.place(clear_of_buildings(progress.position) + Vector3.UP * 0.3)
	ped.health = progress.health
	ped.armour = progress.armour
	for id in progress.weapons:
		ped.arsenal.ammo[id] = int(progress.weapons[id])
	clock.hour = progress.hour
	streamer.update_now(true)
	cam.snap()


# --- crime, damage, busted and wasted -----------------------------------------------------------------

## Crashes of the car the player drives: ramming the police is a crime; the car blowing up is WASTED.
func _watch_crashes(c: Car) -> void:
	if _crash_car == c:
		return
	if _crash_car != null and is_instance_valid(_crash_car):
		_crash_car.crashed.disconnect(_on_player_crash)
		_crash_car.destroyed.disconnect(_on_player_car_destroyed)
	_crash_car = c
	c.crashed.connect(_on_player_crash)
	c.destroyed.connect(_on_player_car_destroyed)


func _on_player_crash(other: Object, impact: float) -> void:
	if car != null and police.is_police(other) and impact > 3.0:
		_on_crime("hit_police_car")
	if other is Car and impact > 3.0:
		missions.event("car_hit", {"car": other, "impact": impact})
		street_events.on_car_hit(other, impact)
	if car == null:
		return
	if other is Car and impact > RAM_RIDER and traffic.unseat(other, car.velocity):
		_on_crime("hit_pedestrian")
	if car.def.throws_rider(impact):
		_throw_rider(impact)


## A hard crash on a two-wheeler: the player lands beside it, hurt, and gets up after a moment.
func _throw_rider(impact: float) -> void:
	var from := car.global_position
	var push := Vector3(car.model.forward().x, 0.0, car.model.forward().y) * minf(impact * 0.3, 6.0)
	exit_car()
	ped.hurt((impact - 5.0) * 2.5, from)
	ped.tumble(push)


func _on_player_car_destroyed() -> void:
	if car != null and car == _crash_car:
		if rules.soft_wrecks() and not car.sunk:
			hud.toast("POOF!")
			(func(): if car != null: exit_car()).call_deferred() # a breakdown: the player steps out, unhurt
			return
		_game_over("WASTED!")


## A car going fast enough runs the player over (the police ram from three stars).
func _check_player_hit() -> void:
	for c in get_tree().get_nodes_in_group("cars"):
		if c.model.speed() < HIT_SPEED:
			continue
		var rel: Vector3 = ped.global_position - c.global_position
		var local := Vector2(rel.dot(c.global_transform.basis.x), rel.dot(c.global_transform.basis.z))
		if absf(local.x) < c.def.size.x / 2.0 + 0.35 and absf(local.y) < c.def.size.z / 2.0 + 0.35:
			if rules.value("people_harm") == "knock":
				ped.knock_down(c.velocity)
			elif ped.stun <= 0.0:
				ped.tumble(c.velocity * 0.5)
			return


## A mission's reward: a weapon (`rounds` < 0: the usual amount).
func reward_weapon(id: String, rounds: int) -> void:
	if rounds < 0:
		ped.arsenal.give(id)
	else:
		ped.arsenal.give(id, rounds)


## A mission's reward: a car, waiting in the safehouse garage.
## A won car is never lost: it goes into the garage even when that is full, or before there is a safehouse to
## take it out of (buying and storing still respect the space).
func reward_vehicle(id: String) -> void:
	Economy.win_car(progress, vehicles_by_id(id))
	var text := "NEW CAR IN YOUR GARAGE" if garage_slots() > 0 else "A SAFEHOUSE WILL GIVE YOU YOUR NEW CAR"
	# After the money and perk messages that follow a reward, not under them.
	get_tree().create_timer(3.5).timeout.connect(func(): hud.toast(text))


func _pay(amount: int) -> void:
	progress.add_money(-amount)
	_money_changed()


func _money_changed() -> void:
	progress.save()
	hud.set_money(money)


## BUSTED or WASTED: a fine, no stars, and a fresh start on foot at the nearest police station (busted) or
## hospital (wasted) from the map, else the spawn.
func _game_over(text: String) -> void:
	if _respawning > 0.0:
		return
	end_remote()
	hud.big(rules.say(text))
	sfx.sting("busted" if text == "BUSTED!" else "wasted")
	missions.on_game_over("busted" if text == "BUSTED!" else "wasted")
	street_events.stop()
	_pay(rules.fine(maxi(50, money / 10)))
	_respawning = RESPAWN_DELAY
	set_meta("last_game_over", text)
	if car != null:
		car.input = DriveInput.new()


## A spot on the pavement beside the nearest road: anchors sit inside buildings, where the player gets stuck.
func _street_spot(pos: Vector3) -> Vector3:
	return Places.roadside(road_graph, pos) + Vector3.UP * 1.0


func _respawn() -> void:
	var text: String = get_meta("last_game_over", "WASTED!")
	var kinds := ["police", "hospital"] if text == "BUSTED!" else ["hospital", "police"]
	var at := _street_spot(city.spawn_position())
	var from := player_body().global_position
	for k in kinds:
		var best := INF
		for a in city.anchors_of(k):
			var p: Vector3 = a["position"]
			if p.distance_to(from) < best:
				best = p.distance_to(from)
				at = _street_spot(p)
		if best < INF:
			break
	if not on_foot():
		exit_car()
	ped.queue_free()
	ped = Pedestrian.new()
	ped.name = "Player"
	ped.is_player = true
	add_child(ped)
	ped.arsenal.rules = rules
	_apply_character()
	ped.place(at)
	hud.ped = ped
	_follow(ped, "foot")
	wanted.clear()
	police.clear()
	hud.big("")
	cam.snap()


# --- debug keys ---------------------------------------------------------------------------------------

func next_vehicle() -> void:
	vehicle_index = (vehicle_index + 1) % vehicles.size()
	var keep := car.model.velocity
	car.configure(vehicles[vehicle_index])
	car.model.velocity = keep
	car.siren_on = false
	touch.set_siren(car.def.siren)
	settings.set_value("vehicle", vehicles[vehicle_index].id)
	settings.save()


## Back to the spawn point, standing still (in the car if driving, on foot otherwise).
func reset_player() -> void:
	if on_foot():
		ped.place(clear_of_buildings(city.spawn_position()), city.spawn_heading())
	else:
		car.place(city.spawn_position(), city.spawn_heading())
	streamer.update_now(true)
	cam.snap()


## Kept for tests and older callers.
func reset_car() -> void:
	reset_player()


## Loads the next city package (NEXT CITY in the phone's DEVELOPER app).
func next_city() -> void:
	var ids := Packs.city_ids()
	var next_id: String = ids[(ids.find(city_id) + 1) % ids.size()]
	var pkg := Packs.load_city(next_id)
	if not pkg.is_valid():
		push_error("test_drive: %s: %s" % [next_id, ", ".join(pkg.errors)])
		return
	city_id = next_id
	city = pkg
	_build_map() # first: what follows keeps people out of this city's buildings, not the last one's
	# To the new city's spawn; its save, when there is one, then puts the player where they were (_restore_save).
	if on_foot():
		ped.place(city.spawn_position(), city.spawn_heading())
	else:
		car.place(city.spawn_position(), city.spawn_heading())
	_rebuild_city()
	cam.snap()
	hud.attribution = city.attribution()
	settings.set_value("city", city_id)
	settings.save()


## "high": shadows, halftone and up to 25 shop signs per chunk; "low": none of the first two, 8 signs.
func set_quality(q: String) -> void:
	settings.set_value("quality", q)
	settings.save()
	_apply_quality()
	_rebuild_streamer() # only what is drawn: the game (mission, save, police) goes on


## Another city: what is streamed, then everything that lives in it.
func _rebuild_city() -> void:
	if toy_free:
		end_remote()
	for c in toys.get_children():
		c.queue_free()
	_rebuild_streamer()
	_setup_traffic()


func _rebuild_streamer() -> void:
	remove_child(streamer) # now: its walls must not be there for one more physics step
	streamer.queue_free()
	parked.clear()
	pickups.clear()
	_add_streamer()


func _apply_quality() -> void:
	var high: bool = settings.get_value("quality") == "high"
	RenderingServer.global_shader_parameter_set("toon_halftone", 1.0 if high else 0.0)
	ChunkBuilder.set_see_through(high)
	if sun != null:
		sun.shadow_enabled = high
	if hud != null:
		hud.toast(tr("QUALITY:  %s") % tr(str(settings.get_value("quality")).to_upper()))


func _add_streamer(all_at_once := true) -> void:
	streamer = CityStreamer.new()
	streamer.labels_cap = LABELS_CAP.get(settings.get_value("quality"), 25)
	add_child(streamer)
	move_child(streamer, 0) # stream before anything moves each frame
	streamer.setup(city, player_body())
	parked.attach(streamer)
	pickups.attach(streamer)
	if all_at_once:
		streamer.update_now(true)


func _setup_traffic() -> void:
	var g := RoadGraph.from_dict(city.load_graph())
	road_graph = g
	traffic.clear()
	traffic.setup(g, vehicles, player_body, hash(city_id))
	traffic.density = traffic_density
	traffic.still_cars = _cars_in_the_way
	traffic.siren_cars = _all_cars
	if not traffic.knocked_by_player.is_connected(_on_knocked):
		traffic.knocked_by_player.connect(_on_knocked)
	lights.setup(g, city.load_graph().get("signals", []))
	traffic.lights = lights
	traffic.area = city.density_near
	if sfx != null:
		sfx.area = city.density_near
	police.clear()
	police.setup(g, vehicles, player_body, wanted)
	street_events.setup(self, g, hash(city_id) + 11)
	street_events.auto = traffic_density > 0.0 # scripted tests start their own
	resprays.setup(city)
	businesses.setup(city, g)
	wanted.clear()
	if hud != null:
		_setup_missions()


## What traffic brakes for besides itself: parked cars and the cars a mission drives.
func _cars_in_the_way() -> Array[Car]:
	var out: Array[Car] = []
	out.append_array(parked.all_cars().filter(func(c): return not parked.is_tucked_away(c)))
	if missions != null:
		out.append_array(missions.driven_cars())
	if street_events != null:
		out.append_array(street_events.cars())
	return out


func _on_knocked(person: Pedestrian) -> void:
	if missions != null:
		missions.event("knocked", person)


var _unforce := false ## the player switched packs: --missions= no longer forces one
var _active_packs: Array[String] = [] ## ids of the packs in play (what the pack menu shows as ON)


## The mission pack for this city and the saved progress with it. Forced (`mission_pack_id`, --missions=): that
## one pack and its own save. Else the packs the player switched on (settings `mission_packs`), played as one
## and sharing one save; with none switched on, the city's default pack as before.
func _setup_missions() -> void:
	if toy_free:
		end_remote() # the toy belongs to the save that is being replaced
	var forced := mission_pack_id if mission_pack_id != "" else ("" if _unforce else _arg("--missions="))
	var chosen: Array = settings.get_value("mission_packs")
	var shared := forced == "" and not chosen.is_empty()
	var packs: Array[MissionPack] = []
	if forced != "":
		var one := MissionPack.choose(city, forced)
		if one != null:
			packs.append(one)
	else:
		packs = MissionPack.choose_many(city, chosen, str(settings.get_value("mission_pack")))
	for p in packs:
		p.restrict(rules) # what the player's age does not allow is not offered
	pack = MissionPack.merged(packs) if not packs.is_empty() else null
	_active_packs.clear()
	for p in packs:
		_active_packs.append(p.id)
	if test_run: # a fresh game that is never written
		progress = Progress.new()
		progress.persist = false
	elif shared:
		progress = Progress.load_shared(city.city_id(), packs[0].id if not packs.is_empty() else "")
	else:
		progress = Progress.load_or_new(city.city_id(), pack.id if pack != null else "none")
	businesses.owned_ids = progress.safehouses
	_apply_character()
	businesses.refresh_signs()
	hud.set_money(money)
	if pack != null:
		missions.setup(self, pack, progress, road_graph)
	else:
		missions.clear_all()
	jobs.setup(self)
	_apply_vehicle_jobs()
	if ped != null and cam != null:
		_restore_save()


func active_pack_ids() -> Array[String]:
	return _active_packs


func _read_test_args() -> void:
	var at := _arg("--at=").split_floats(",", false)
	if start_at == null and at.size() == 2:
		start_at = Vector2(at[0], at[1])
	if start_mission == "":
		start_mission = _arg("--mission=")
	test_run = start_at != null or start_mission != ""


## Puts the player where the test run asks (else by the mission's giver) and starts the mission.
func _start_test_run() -> void:
	hud.toast(tr("TEST RUN: NOTHING IS SAVED"))
	var graph := road_graph
	var mission: Dictionary = pack.missions.get(start_mission, {}) if pack != null else {}
	var at: Variant = start_at
	if at == null and str(mission.get("giver", "")) == "boss" and missions.bosses.has(str(mission.get("crew", ""))):
		var boss: Vector3 = missions.bosses[str(mission["crew"])].global_position
		at = Vector2(boss.x, boss.z)
	if at != null:
		var spot := Places.snap(graph, Vector3(at.x, 0.0, at.y))
		car.place(spot + Vector3.UP * 0.6, car.model.heading)
		streamer.update_now(true)
		cam.snap()
	if start_mission == "":
		return
	if mission.is_empty():
		hud.toast(tr("NO SUCH MISSION: %s") % start_mission)
		return
	mark_required(mission)
	missions.start_mission.call_deferred(start_mission)


func mark_required(mission: Dictionary) -> void:
	for id in mission.get("requires", {}).get("done", []):
		if not progress.is_done(str(id)):
			progress.mark_done(str(id))
			mark_required(pack.missions.get(str(id), {}))


## Switches the packs in play (the pack menu); they share one save per map.
func set_packs(ids: Array) -> void:
	if missions.running() or ids.is_empty():
		return
	mission_pack_id = ""
	_unforce = true
	settings.set_value("mission_packs", ids)
	settings.save()
	_setup_missions()
	hud.toast(tr("MISSIONS: %s") % (pack.title.to_upper() if pack != null else tr("NONE")))


static func _arg(prefix: String) -> String:
	for a in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if a.begins_with(prefix):
			return a.substr(prefix.length())
	return ""


static func _city_from_args() -> String:
	for a in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if a.begins_with("--city="):
			return a.substr(7)
	return ""


## The clock moves on; light, sky and the shaders' "night" follow (lit windows, glowing lamps).
func _tick_clock(dt: float) -> void:
	clock.advance(dt)
	var n := clock.night()
	RenderingServer.global_shader_parameter_set("night", n)
	NightLights.apply(get_tree(), n, bool(settings.get_value("night_lights")))
	if sun != null: # the brightness and the sky follow in _tick_weather, which dims them
		sun.light_color = clock.sun_color()
		sun.rotation_degrees = clock.sun_rotation()
	traffic.night = n
	if sfx != null:
		sfx.night = n
	if hud != null:
		hud.set_clock(clock.clock_text())


func _apply_weather_settings() -> void:
	weather.enabled = bool(settings.get_value("weather"))
	weather.gameplay = weather.enabled and bool(settings.get_value("weather_gameplay"))


## Weather moves on; sun, sky, fog, rain, the shaders' "wet" and the gameplay multipliers follow.
func _tick_weather(dt: float) -> void:
	weather.advance(dt, _weather_rng, clock.night())
	RenderingServer.global_shader_parameter_set("wet", weather.wetness())
	var g := weather.grey()
	if sun != null:
		_flash = maxf(0.0, _flash - dt)
		if weather.is_stormy() and _flash <= 0.0 and _weather_rng.randf() < dt / 12.0:
			_flash = 0.15
		sun.light_energy = clock.sun_energy() * weather.sun_factor() + (1.5 if _flash > 0.0 else 0.0)
	if env != null:
		env.background_color = clock.sky_color().lerp(Color("#7a828c") * lerpf(1.0, 0.4, clock.night()), g)
		env.fog_enabled = weather.fog_amount() > 0.01
		env.fog_light_color = env.background_color
		env.fog_density = weather.fog_amount() * 0.02
	_update_rain()
	traffic.weather_mult = weather.traffic_mult()
	police.sight_mult = weather.sight_mult()
	Car.road_grip = weather.grip_mult()
	if hud != null:
		hud.set_weather(tr(weather.label()))


func _update_rain() -> void:
	var amount := weather.rain_amount()
	var show_rain := amount > 0.05 and str(settings.get_value("quality")) == "high"
	if rain == null:
		if not show_rain:
			return
		rain = _make_rain()
		add_child(rain)
	rain.emitting = show_rain
	rain.amount_ratio = clampf(amount, 0.05, 1.0)
	var p := player_body().global_position
	rain.global_position = Vector3(p.x, p.y + 14.0, p.z)


func _make_rain() -> GPUParticles3D:
	var r := GPUParticles3D.new()
	r.name = "Rain"
	r.amount = 1200
	r.lifetime = 0.9
	r.visibility_aabb = AABB(Vector3(-30, -20, -30), Vector3(60, 40, 60))
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	m.emission_box_extents = Vector3(25, 1, 25)
	m.direction = Vector3(0.15, -1, 0)
	m.spread = 2.0
	m.initial_velocity_min = 22.0
	m.initial_velocity_max = 28.0
	m.gravity = Vector3.ZERO
	r.process_material = m
	var q := QuadMesh.new()
	q.size = Vector2(0.03, 0.7)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.75, 0.85, 1.0, 0.55)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	q.material = mat
	r.draw_pass_1 = q
	return r


func _add_environment() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#9fc6e0")
	# No ambient light: the toon light alone sets lit (palette colour) and shadow (60 %) levels (toon.gdshaderinc).
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-55.0, 30.0, 0.0)
	sun.light_energy = 1.0
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 140.0
	add_child(sun)
	_apply_quality()
