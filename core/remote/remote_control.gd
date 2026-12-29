class_name RemoteControl
extends Node
## The toy the player steers from where they stand: a mission's RC car or drone (begin_remote, end_remote), or
## one of their own in free roam (launch_toy), with its battery, signal, gun, bombs and charge. The rules are
## RemoteSession and ToyLoadout; `scene` (scenes/test_drive.gd) has the player, the camera, the screen and the
## people around.

const WRECK_LINGER := 1.5 ## seconds the camera stays on a wrecked free toy

var scene: Node
var remote: CharacterBody3D ## the RC car or drone the player controls (a Car or a Drone), or null
var remote_session: RemoteSession
var remote_armed := false ## the RC car may be blown up with HORN (bomb runs)
var remote_lost := "" ## why the last session ended without the player leaving: "SIGNAL LOST", "BATTERY EMPTY", "RC DESTROYED"
var toy_free := false ## the toy out is the player's own (free roam), not a mission's
var toy_stats := {} ## what its loadout gives (ToyLoadout.stats)
var toy_rounds := 0
var toy_bombs := 0
var _toy_shot_wait := 0.0
var _wreck_time := 0.0 ## the camera stays on a wrecked toy this long
var _payload_was := false
var _remote_hud: RemoteHud
var _boom_was := false


func _init(p_scene: Node) -> void:
	scene = p_scene


## Puts the camera and the controls on `body` (a Car of class `rc`, or a Drone). The player's own body stays
## where it is and can still be hurt. `armed`: the RC car may be blown up with HORN.
func begin_remote(body: CharacterBody3D, kind: String, armed: bool = false) -> void:
	end_remote()
	remote = body
	remote_session = RemoteSession.new(kind)
	remote_armed = armed
	remote_lost = ""
	_boom_was = false
	scene.cam.target = body
	scene.cam.base_height = scene.CAM_HEIGHT[kind]
	_remote_hud = RemoteHud.new()
	_remote_hud.kind = kind
	_remote_hud.hint = _remote_hint(kind, armed)
	scene.add_child(_remote_hud)
	scene.touch.set_remote(kind, armed)
	scene.held.release()
	scene.tutor(kind)
	scene.cam.snap()


func _remote_hint(kind: String, armed: bool) -> String:
	var leave := Tutorial.prompt("%s: LEAVE", "TAP EXIT: LEAVE", scene._input_mode(), scene.settings.get_value("bindings"))
	if kind == "drone":
		return tr("UP: DRIFT, DOWN: HORN") + "   " + leave
	return (tr("BOOM: HORN") + "   " if armed else "") + leave


## The player lets go of the toy (or it was lost): the camera goes back to their body. The toy stays for its
## objective to remove.
func end_remote() -> void:
	if remote == null:
		return
	if remote is Car:
		(remote as Car).input = DriveInput.make(0.0, 0.0, 0.0, true)
	if toy_free:
		if is_instance_valid(remote):
			remote.queue_free()
		toy_free = false
		toy_stats = {}
	remote = null
	remote_session = null
	if _remote_hud != null:
		_remote_hud.queue_free()
		_remote_hud = null
	var body: CharacterBody3D = scene.player_body()
	scene.cam.target = body
	scene.cam.base_height = scene.CAM_HEIGHT["car" if scene.car != null else "foot"]
	scene.touch.set_remote("", false)
	scene.held.release()
	scene.cam.snap()


## The toy is out of the picture (blown up, shot down) or its Node was freed.
func _remote_gone() -> bool:
	if not is_instance_valid(remote):
		return true
	return (remote is Car and (remote as Car).wrecked) or (remote is Drone and (remote as Drone).wrecked)


func hold() -> void:
	if remote is Car:
		(remote as Car).input = DriveInput.make(0.0, 0.0, 0.0, true)
	elif remote is Drone:
		(remote as Drone).input = DriveInput.new()
		(remote as Drone).climb = 0.0


## Each frame: the player's input drives the toy, the battery drains and the signal weakens with distance.
func tick(dt: float) -> void:
	if remote == null:
		return
	if _remote_gone():
		if remote_lost == "":
			remote_lost = "RC DESTROYED"
			_wreck_time = WRECK_LINGER if toy_free and is_instance_valid(remote) else 0.0
			if toy_free:
				scene.hud.toast(tr(remote_lost))
		_wreck_time -= dt
		if _wreck_time <= 0.0:
			end_remote()
		return
	var away := Vector2(remote.global_position.x - scene.ped.global_position.x, remote.global_position.z - scene.ped.global_position.z) \
			if scene.on_foot() else Vector2(remote.global_position.x - scene.car.global_position.x, remote.global_position.z - scene.car.global_position.z)
	_remote_hud.update_levels(remote_session.battery_fraction(), remote_session.signal_strength(away.length()))
	if remote_session.signal_lost(away.length()):
		_lose_remote("SIGNAL LOST")
		return
	if not remote_session.tick(dt):
		_lose_remote("BATTERY EMPTY")
		return
	var inp := DriveInput.from_player(scene.touch, false)
	var horn: bool = Input.is_action_pressed("horn")
	var boom: bool = horn or (scene.touch != null and scene.touch.visible and scene.touch.drift)
	if remote is Drone:
		var drone := remote as Drone
		drone.input = DriveInput.make(inp.throttle, inp.steer, inp.brake)
		drone.climb = 1.0 if inp.handbrake else (-1.0 if horn else -0.25) # let go and it sinks slowly
		if toy_free:
			_tick_toy_weapons(dt, false)
	else:
		var toy := remote as Car
		toy.input = DriveInput.make(inp.throttle, inp.steer, inp.brake)
		if remote_armed and boom and not _boom_was:
			toy.detonate()
		_boom_was = boom
		if toy_free:
			_tick_toy_weapons(dt, horn)


func _lose_remote(why: String) -> void:
	remote_lost = why
	if toy_free:
		scene.hud.toast(tr(why))
	end_remote()


# --- the player's own toys (free roam) ----------------------------------------------------------------

## Why the toy of `kind` cannot go out now, "" when it can.
func toy_block_reason(kind: String) -> String:
	if scene.progress == null or not scene.progress.toys.has(kind):
		return "BUY IT AT A TOY SHOP"
	if scene.missions.running():
		return "NOT DURING A MISSION"
	if scene._respawning > 0.0 or scene.ped.knocked:
		return "NOT NOW"
	if not scene.on_foot() and scene.car.model.speed() > 3.0:
		return "STOP THE CAR FIRST"
	return ""


## Sends out the player's own toy, fitted as its profile in use says. False (and a toast) when it cannot go.
func launch_toy(kind: String) -> bool:
	var why := toy_block_reason(kind)
	if why != "":
		scene.hud.toast(tr(why))
		return false
	end_remote()
	var loadout: Array = scene.progress.toy_loadout(kind)
	# No guns, bombs or charges on the toys where the profile does not allow them.
	loadout = loadout.filter(func(id): return scene.rules.toy_part_ok(ToyLoadout.item(str(id))))
	var stats := ToyLoadout.stats(kind, loadout)
	var def: VehicleDef = null
	if kind == "rc":
		def = ToyFactory.rc_def().copy()
		def.max_speed *= float(stats["speed"])
		def.accel *= float(stats["speed"])
		def.toughness *= float(stats["health"])
		if not stats["charge"]:
			def.blast = 0.0 # nothing to blow up with: a wreck hurts nobody
	var toy := ToyFactory.spawn(scene.toys, kind, scene.player_body().global_position, scene.on_foot(), def)
	if toy is Drone:
		var drone := toy as Drone
		drone.health = float(ToyLoadout.item("drone").get("health", 30.0)) * float(stats["health"])
		drone.top_speed *= float(stats["speed"])
		drone.fragile = true
		drone.add_to_group("free_drones")
	else:
		(toy as Car).destroyed.connect(func():
			if not (toy as Car).sunk: # a sunk toy does not go off
				_on_toy_blast((toy as Car).blast_knocked))
	begin_remote(toy, kind)
	toy_free = true
	toy_stats = stats
	toy_rounds = int(stats["rounds"])
	toy_bombs = int(stats["bombs"])
	_toy_shot_wait = 0.0
	_payload_was = true # a button still held from before does nothing
	remote_session = RemoteSession.new(kind, float(stats["battery"]), float(stats["range"]))
	_remote_hud.rounds = toy_rounds if toy_rounds > 0 else -1
	_remote_hud.bombs = toy_bombs if toy_bombs > 0 else -1
	var payload := "DROP" if toy_bombs > 0 else ("BOOM" if stats["charge"] else "")
	scene.touch.set_toy_weapons(toy_rounds > 0, payload)
	_remote_hud.hint = _toy_hint(kind, payload)
	return true


func _toy_hint(kind: String, payload: String) -> String:
	var parts: Array[String] = []
	var bindings = scene.settings.get_value("bindings")
	if kind == "drone":
		parts.append(tr("UP: DRIFT, DOWN: HORN"))
	if scene._input_mode() != "touch":
		var by := "button" if scene._input_mode() == "pad" else "key"
		if toy_rounds > 0:
			parts.append(tr("FIRE: %s") % InputSetup.describe("toy_fire", bindings, by))
		if payload != "":
			parts.append(tr("BOMB: %s") % InputSetup.describe("toy_payload", bindings, by))
	parts.append(Tutorial.prompt("%s: LEAVE", "TAP EXIT: LEAVE", scene._input_mode(), bindings))
	return "   ".join(parts)


## The toy gun and the bomb or charge. `horn` also sets off the RC car's charge, as in missions.
func _tick_toy_weapons(dt: float, horn: bool) -> void:
	_toy_shot_wait = maxf(0.0, _toy_shot_wait - dt)
	if Input.is_action_pressed("toy_fire") or (scene.touch.visible and scene.touch.toy_fire):
		toy_shoot()
	var pressed: bool = horn or Input.is_action_pressed("toy_payload") or (scene.touch.visible and scene.touch.toy_payload)
	if pressed and not _payload_was:
		toy_trigger()
	_payload_was = pressed


## One shot of the toy gun, auto-aimed like the player's own.
func toy_shoot() -> bool:
	if not toy_free or toy_rounds <= 0 or _toy_shot_wait > 0.0 or _remote_gone():
		return false
	var gun := ToyLoadout.gun()
	_toy_shot_wait = gun.rate
	toy_rounds -= 1
	_remote_hud.rounds = toy_rounds
	var people: Array = scene.targets()
	# A shot from up high covers less ground: aim only at what it can reach.
	var height := maxf(0.0, remote.global_position.y - 1.0)
	var reach := sqrt(maxf(0.0, gun.range_m * gun.range_m - height * height))
	var i := Combat.pick_target(remote.global_position, remote.rotation.y, people.map(func(p): return p.global_position),
			reach, deg_to_rad(float(GameSettings.AIM_CONE.get(str(scene.settings.get_value("aim_assist")), 40.0))))
	var soft: bool = scene.rules.soft_toy_hits()
	var victim = Combat.fire(remote, gun, people[i] if i >= 0 else null, scene._rng, soft)
	scene.traffic.scare_around(remote.global_position, 25.0)
	scene._report_toy_fire(remote.global_position)
	scene._on_shot_landed(victim, soft, soft)
	return true


## Drops a bomb, or sets off the self-destruct charge.
func toy_trigger() -> bool:
	if not toy_free or _remote_gone():
		return false
	if toy_bombs > 0:
		toy_bombs -= 1
		_remote_hud.bombs = toy_bombs
		var bomb := ToyBomb.new()
		scene.toys.add_child(bomb)
		bomb.global_position = remote.global_position + Vector3.DOWN * 0.3
		bomb.reset_physics_interpolation()
		bomb.exploded.connect(_on_toy_blast.bind(bomb))
		return true
	if not toy_stats.get("charge", false):
		return false
	if remote is Car:
		(remote as Car).detonate() # reports through `destroyed`
	else:
		var drone := remote as Drone
		var at := drone.global_position
		Blast.boom(scene.toys, at + Vector3.UP * 2.0)
		Sfx.at(drone, "explosion", at)
		drone.damage(drone.health)
		_on_toy_blast(Blast.hurt(scene.get_tree(), at, ToyFactory.rc_def().blast, drone))
	return true


## Who a toy's explosion knocked over counts against the player, and so does the noise if anyone sees it.
func _on_toy_blast(knocked: Array, source: Node3D = null) -> void:
	var at: Vector3 = source.global_position if source != null else scene.player_body().global_position
	if source == null and is_instance_valid(remote):
		at = remote.global_position
	scene.traffic.scare_around(at, 30.0)
	scene._report_toy_fire(at)
	for person in knocked:
		if person != scene.ped:
			scene._on_person_hit(person, not person.knocked) # a soft blast hurts nobody
