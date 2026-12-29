class_name MissionDirector
extends Node3D
## Runs a mission pack in the world: the givers (a ringing payphone, crew bosses, the phone's side jobs),
## the conversations, one mission at a time with its objectives, markers and targets, and the rewards.
## The world is the game scene (scenes/test_drive.gd): player_body(), car, on_foot(), wanted, hud, city.

signal mission_started(id: String)
signal mission_passed(id: String)
signal mission_failed(id: String, reason: String)
signal job_round_passed(job_id: String) ## a vehicle job round was done: the scene starts the next one
signal job_level_up(job_id: String, level: int)

const TALK_RANGE := 3.0
const MEET_RANGE := 4.5 ## metres: a "talk" objective's person
const TARGET_ESCAPE := 400.0 ## metres: a target farther than this got away
const SPOTTED_TIME := 3.0
const LOST_TIME := 5.0
const THUG_RANGE := 24.0 ## hostiles open fire this close
const THUG_ACCURACY := 0.35

const HANDLERS := {
	"goto": preload("res://core/missions/objectives/goto_objective.gd"),
	"get_car": preload("res://core/missions/objectives/get_car_objective.gd"),
	"deliver": preload("res://core/missions/objectives/deliver_objective.gd"),
	"race": preload("res://core/missions/objectives/race_objective.gd"),
	"wreck": preload("res://core/missions/objectives/wreck_objective.gd"),
	"tail": preload("res://core/missions/objectives/tail_objective.gd"),
	"escape": preload("res://core/missions/objectives/escape_objective.gd"),
	"clear": preload("res://core/missions/objectives/clear_objective.gd"),
	"defend": preload("res://core/missions/objectives/defend_objective.gd"),
	"talk": preload("res://core/missions/objectives/talk_objective.gd"),
	"survive": preload("res://core/missions/objectives/survive_objective.gd"),
	"collect": preload("res://core/missions/objectives/collect_objective.gd"),
	"multi_drop": preload("res://core/missions/objectives/multi_drop_objective.gd"),
	"wait": preload("res://core/missions/objectives/wait_objective.gd"),
	"hit": preload("res://core/missions/objectives/hit_objective.gd"),
	"rampage": preload("res://core/missions/objectives/rampage_objective.gd"),
	"stunt": preload("res://core/missions/objectives/stunt_objective.gd"),
	"service": preload("res://core/missions/objectives/service_objective.gd"),
	"passenger": preload("res://core/missions/objectives/passenger_objective.gd"),
	"escort": preload("res://core/missions/objectives/escort_objective.gd"),
	"chase": preload("res://core/missions/objectives/chase_objective.gd"),
	"rivals": preload("res://core/missions/objectives/rivals_objective.gd"),
	"shake": preload("res://core/missions/objectives/shake_objective.gd"),
	"ambush": preload("res://core/missions/objectives/ambush_objective.gd"),
	"rescue": preload("res://core/missions/objectives/rescue_objective.gd"),
	"tow": preload("res://core/missions/objectives/tow_objective.gd"),
	"rc_race": preload("res://core/missions/objectives/rc_race_objective.gd"),
	"rc_deliver": preload("res://core/missions/objectives/rc_deliver_objective.gd"),
	"rc_bomb": preload("res://core/missions/objectives/rc_bomb_objective.gd"),
	"drone_recon": preload("res://core/missions/objectives/drone_recon_objective.gd"),
	"fire": preload("res://core/missions/objectives/fire_objective.gd"),
	"crack": preload("res://core/missions/objectives/crack_objective.gd"),
	"drill": preload("res://core/missions/objectives/drill_objective.gd"),
	"any_of": preload("res://core/missions/objectives/group_objective.gd"),
	"all_of": preload("res://core/missions/objectives/group_objective.gd"),
}

var world: Node
var pack: MissionPack
var progress: Progress
var graph: RoadGraph
var homes := {} ## crew id -> Vector3 (on the road)
var _home_raw := {} ## crew id -> its home anchor's own position
var bosses := {} ## crew id -> Pedestrian
var payphones: Array[Vector3] = []
var ringing := false ## a payphone rings: its conversation has something to offer
var active := {} ## the running mission, {} when none
var _hud_owned := false ## the HUD objective line and arrow show the mission's (cleared once it ends)
var step := -1
var mission_car: Car ## the car the mission is about (got, delivered)
var dialogue_box: DialogueBox
var phone: PhoneMenu
var pack_menu: PackMenu
var rng := RandomNumberGenerator.new()
var checkpoint := {} ## where a failed mission resumes: {id, step, car}; kept until it is passed or the game closes
var elapsed := 0.0 ## seconds the running mission has taken
var _got_wanted := false ## a star was gained during it
var _stars_seen := 0
var _boarded := false ## the player has been in the mission car
var _extra := 0 ## money from optional objectives
var _jobs := 0 ## generated jobs started
var _rounds := 0 ## vehicle job rounds started
var _job_rng := RandomNumberGenerator.new() ## unseeded: a new job every time

var handler: ObjectiveHandler ## the running objective, null when none
var _past: Array[ObjectiveHandler] = [] ## passed objectives of this mission: what they left goes with it
var _talking := false ## the open conversation is the objective's
var _phone_booths: Array[Node3D] = []
var _kept: Array[Car] = [] ## mission cars the player kept: still enterable

## The running objective's state, for the HUD, tests and the scene.
var time_left: float:
	get:
		return handler.time_left if handler != null else -1.0
	set(v):
		if handler != null:
			handler.time_left = v
var target_car: Car: ## wreck / tail target
	get:
		return handler.get("target_car") if handler != null else null
var asset: Car: ## what a "defend" objective protects
	get:
		return handler.get("asset") if handler != null else null
var _target: Vector3:
	get:
		return handler.target if handler != null else Vector3.ZERO
var _checkpoints: Array[Vector3]:
	get:
		var out: Array[Vector3] = []
		if handler != null and handler.get("checkpoints") != null:
			out.assign(handler.get("checkpoints"))
		return out
var _waves_left: int:
	get:
		var n = handler.get("waves_left") if handler != null else null
		return 0 if n == null else int(n)


func setup(p_world: Node, p_pack: MissionPack, p_progress: Progress, p_graph: RoadGraph) -> void:
	world = p_world
	clear_all()
	pack = p_pack
	progress = p_progress
	graph = p_graph
	if pack == null:
		return
	rng.seed = hash(world.city.city_id() + pack.id)
	_home_raw.clear()
	homes = Places.crew_homes(pack.crews, world.city, graph, _home_raw)
	for c in pack.crews:
		var boss := Pedestrian.new()
		boss.name = "Boss_%s" % c["id"]
		boss.shirt = Color(str(c["color"]))
		add_child(boss)
		boss.place(Places.roadside(graph, _home_raw.get(str(c["id"]), homes[str(c["id"])])) + Vector3.UP * 0.2)
		var tag := PropBuilder._label(str(c["boss"]).to_upper(), 60, Color(str(c["color"])))
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.position.y = 2.6
		tag.name = "Tag"
		boss.add_child(tag)
		bosses[str(c["id"])] = boss
	for a in world.city.anchors_of("payphone"):
		payphones.append(Places.roadside(graph, a["position"]))
	if payphones.is_empty():
		var spawn: Vector3 = world.city.spawn_position()
		payphones.append(Places.roadside(graph, Places.snap(graph, spawn + Vector3(12, 0, 0))))
	for p in payphones:
		var booth := _booth()
		add_child(booth)
		booth.global_position = p
		booth.reset_physics_interpolation()
		_phone_booths.append(booth)
		var bell := Sfx.attach(booth, "ring", -2.0)
		if bell != null:
			bell.name = "Bell"


func clear_all() -> void:
	_cleanup(true)
	checkpoint = {}
	for b in bosses.values():
		b.queue_free()
	for b in _phone_booths:
		b.queue_free()
	bosses.clear()
	payphones.clear()
	_phone_booths.clear()
	homes.clear()
	pack = null


func thugs() -> Array[Pedestrian]:
	var out: Array[Pedestrian] = []
	if handler != null:
		out.append_array(handler.thugs())
	return out


## Something the game reports to the running objective (ObjectiveHandler.on_event).
func event(kind: String, value: Variant) -> void:
	if kind == "crime" and value == "fire_weapon" and running() and "seen_shooting" in active.get("fail_if", []):
		_fail("YOU WERE SEEN SHOOTING")
	elif handler != null:
		handler.on_event(kind, value)


func running() -> bool:
	return not active.is_empty()


## A conversation or the phone is open: the player does not drive or walk meanwhile.
func busy() -> bool:
	return dialogue_box != null or phone != null or pack_menu != null


## Cars the director owns that the player may get into (mission cars).
func cars() -> Array[Car]:
	var out: Array[Car] = []
	for c in _kept:
		if is_instance_valid(c):
			out.append(c)
	if mission_car != null and is_instance_valid(mission_car) and not out.has(mission_car):
		out.append(mission_car)
	if handler != null:
		for c in handler.cars():
			if not out.has(c):
				out.append(c)
	return out


## Cars the running objective drives (an escorted van, rivals).
func driven_cars() -> Array[Car]:
	var out: Array[Car] = []
	if handler != null:
		out.append_array(handler.driven())
	return out


# --- givers -------------------------------------------------------------------------------------------

## The person the running "talk" objective is with, null when there is none.
func meeting() -> Pedestrian:
	return handler.who() if running() and handler != null and handler.has_method("who") else null


## What the player on foot could talk to here: {"kind": "mission" | "boss" | "payphone", "crew": id} or {}.
func talk_target() -> Dictionary:
	if pack == null or not world.on_foot():
		return {}
	var pos: Vector3 = world.ped.global_position
	var meet := meeting()
	if meet != null and meet.global_position.distance_to(pos) < MEET_RANGE:
		return {"kind": "mission", "crew": handler.crew}
	for crew in bosses:
		if bosses[crew].global_position.distance_to(pos) < TALK_RANGE:
			return {"kind": "boss", "crew": crew}
	for p in payphones:
		if p.distance_to(Vector3(pos.x, 0.0, pos.z)) < TALK_RANGE + 1.0:
			return {"kind": "payphone", "crew": ""}
	return {}


func talk(t: Dictionary) -> void:
	if busy() or t.is_empty():
		return
	if t["kind"] == "mission":
		open_objective_talk(handler.o)
		return
	if running(): # a job cannot be taken now: say so rather than let the talk do nothing
		world.hud.toast(tr("FINISH YOUR JOB FIRST"))
		return
	var conv_id := "%s_boss" % t["crew"] if t["kind"] == "boss" else _payphone_call()
	if not pack.dialogue.has(conv_id):
		return
	dialogue_box = DialogueBox.new(pack.dialogue[conv_id], progress)
	dialogue_box.closed.connect(_on_dialogue_closed)
	add_child(dialogue_box)


func open_objective_talk(o: Dictionary) -> void:
	var id := str(o["dialogue"])
	dialogue_box = DialogueBox.new(pack.dialogue[id], progress)
	dialogue_box.closed.connect(_on_dialogue_closed)
	_talking = true
	add_child(dialogue_box)


func _on_dialogue_closed(start_id: String) -> void:
	dialogue_box = null
	progress.save()
	world.hud.set_money(progress.money)
	if _talking:
		_talking = false
		_next_step()
	elif start_id != "":
		start_mission(start_id)


func open_phone() -> void:
	if busy():
		return
	if pack == null:
		open_packs()
		return
	phone = PhoneMenu.new(pack, progress, world.city)
	Sfx.ui(self, "phone")
	phone.busy = running()
	phone.world = world
	phone.status = status
	phone.cancel_requested.connect(cancel_mission)
	phone.show_jobs = world.has_method("vehicle_jobs_on") and world.vehicle_jobs_on()
	phone.current_job = str(world.job_offer().get("id", "")) if phone.show_jobs else ""
	phone.job_start_requested.connect(func(_id): world.start_vehicle_job())
	phone.job_find_requested.connect(func(id):
		var at = world.jobs.where(id)
		if at != null:
			world.set_mark(at)
			world.hud.toast(tr("MARKED ON THE MAP"), 2.0))
	if world.has_method("launch_toy"):
		phone.toy_block = world.toy_block_reason
		phone.toy_launch_requested.connect(world.launch_toy)
	phone.picked.connect(start_mission)
	phone.generate_requested.connect(start_job)
	phone.packs_requested.connect(open_packs)
	if world.has_method("open_map"):
		phone.map_requested.connect(world.open_map)
	phone.closed.connect(func(): phone = null)
	add_child(phone)


## The mission pack choice for this map (from the phone).
## The payphone conversation that has something to offer now, "" when none has.
func _payphone_offer() -> String:
	for id in pack.payphone_dialogue_ids():
		if Dialogue.has_offer(pack.dialogue[str(id)], progress):
			return str(id)
	return ""


## What a payphone says: the first conversation with an offer, else the first one the pack has ("" if none).
func _payphone_call() -> String:
	var offer := _payphone_offer()
	if offer != "":
		return offer
	var ids := pack.payphone_dialogue_ids()
	return "" if ids.is_empty() else str(ids[0])


func open_packs() -> void:
	if dialogue_box != null or pack_menu != null:
		return
	var active: Array = world.active_pack_ids()
	pack_menu = PackMenu.new(MissionPack.catalogue(world.city, active, _rules()), active)
	pack_menu.changed.connect(func(ids): world.set_packs(ids))
	pack_menu.closed.connect(func(): pack_menu = null)
	add_child(pack_menu)


func _update_givers(dt: float) -> void:
	var ring := _payphone_offer() != "" and not running()
	ringing = ring
	for b in _phone_booths:
		var tag := b.get_node("Ring") as Label3D
		tag.visible = ring
		tag.position.y = 3.6 + 0.3 * sin(Time.get_ticks_msec() / 90.0)
		var bell := b.get_node_or_null("Bell") as AudioStreamPlayer3D
		if bell != null and bell.playing != ring:
			bell.playing = ring
	for crew in bosses:
		var conv: Dictionary = pack.dialogue.get("%s_boss" % crew, {})
		var tag := bosses[crew].get_node("Tag") as Label3D
		var offer := not running() and not conv.is_empty() and Dialogue.has_offer(conv, progress)
		var c := pack.crew(crew)
		tag.text = ("!  " if offer else "") + str(c["boss"]).to_upper()


# --- running a mission --------------------------------------------------------------------------------

## The player's age profile (the world's `rules`; everything allowed when it has none, as in tests).
func _rules() -> ContentRules:
	var r = world.get("rules") if world != null else null
	return r if r is ContentRules else ContentRules.full()


func start_mission(id: String) -> void:
	if pack != null and not running() and pack.missions.has(id):
		_start(pack.missions[id])


## Starts a new side job made from one of the pack's templates that this city can host.
func start_job() -> void:
	if pack == null:
		return
	var usable: Array = pack.data.get("job_templates", []).filter(func(t): return MissionPack.playable(t, world.city))
	if running() or usable.is_empty():
		return
	_jobs += 1
	_start(JobGenerator.make(usable[_job_rng.randi() % usable.size()], _job_rng, _jobs))


## Starts a round of a vehicle job (VehicleJobs) in the car the player drives. "" or why it cannot start.
func start_vehicle_job(job_id: String) -> String:
	var job := VehicleJobs.get_job(job_id)
	if job.is_empty() or running() or world.car == null or world.car.def.id != str(job["vehicle"]):
		return "NOT IN THE RIGHT VEHICLE"
	var level := VehicleJobs.level(job, progress.job_rounds(job_id))
	_rounds += 1
	var perks: Array = ["haul"] if progress.has_perk("haul") else []
	var round := VehicleJobs.make_round(job, level, _job_rng, _rounds, perks, _rules().value("police") != "full", _rules())
	if not _rules().mission_ok(round):
		return "NOT IN THE RIGHT VEHICLE"
	if not MissionPack.playable(round, world.city):
		return "NO PLACE FOR THIS JOB HERE"
	_start(round)
	return ""


## The vehicle jobs were switched off: a running round ends without failing.
func cancel_vehicle_job() -> void:
	if running() and active.has("vehicle_job"):
		_cleanup(true)
		world.hud.toast(tr("JOB CANCELLED"), 2.0)


func _start(mission: Dictionary) -> void:
	active = mission
	var id := str(active["id"])
	step = -1
	mission_car = world.car if mission.has("vehicle_job") else null # the rules of the job are about this vehicle
	elapsed = 0.0
	_got_wanted = false
	_stars_seen = world.wanted.stars
	_boarded = false
	_extra = 0
	var title := str(active.get("title", id)).to_upper()
	world.hud.toast(tr(title) if active.has("vehicle_job") else title) # pack titles come translated
	mission_started.emit(id)
	if str(checkpoint.get("id", "")) == id:
		_resume()
	_next_step()


## Back to the last checkpoint: the step to run next, and the mission car as it was there.
func _resume() -> void:
	step = int(checkpoint["step"]) - 1
	var saved: Dictionary = checkpoint["car"]
	if saved.is_empty():
		return
	var old: Variant = saved["ref"]
	if is_instance_valid(old) and old == world.car and not old.wrecked:
		mission_car = old # still sitting in it
		return
	if is_instance_valid(old) and old.get_parent() == self and old != world.car:
		_kept.erase(old)
		old.queue_free()
	var car := Car.new()
	car.name = "MissionCar"
	add_child(car)
	car.configure(world.vehicles_by_id(str(saved["class"])))
	var dir := road_dir(saved["pos"])
	car.place(free_spot(Places.snap(graph, saved["pos"]), dir) + Vector3.UP * 0.6, atan2(-dir.x, -dir.y))
	car.health = float(saved["health"])
	mission_car = car
	saved["ref"] = car


func _save_checkpoint() -> void:
	var car := {}
	if mission_car != null and is_instance_valid(mission_car):
		car = {"ref": mission_car, "class": mission_car.def.id, "pos": mission_car.global_position, "health": mission_car.health}
	checkpoint = {"id": str(active["id"]), "step": step, "car": car}


## An objective's "traffic" (a multiplier) and "hour"; {} puts the traffic back.
func _apply_modifiers(o: Dictionary) -> void:
	world.traffic.density = world.traffic_density * float(o.get("traffic", 1.0))
	if o.has("hour"):
		world.clock.hour = float(o["hour"])


func context(from: Vector3) -> Dictionary:
	return {"city": world.city, "graph": graph, "from": from, "homes": homes, "rng": rng}


func make_handler(o: Dictionary) -> ObjectiveHandler:
	return HANDLERS[str(o["type"])].new().setup(self, o)


func _next_step() -> void:
	if handler != null:
		handler.leave()
		_past.append(handler)
		handler = null
	step += 1
	var objs: Array = active["objectives"]
	if step >= objs.size():
		_pass()
		return
	var o: Dictionary = objs[step]
	if o.get("checkpoint", false) and step > 0:
		_save_checkpoint()
	_apply_modifiers(o)
	handler = make_handler(o)
	var err := handler.begin()
	if err != "":
		_fail(err)
		return
	_stars_seen = world.wanted.stars # stars the objective itself gives are not "gained"


func _physics_process(dt: float) -> void:
	if pack == null or world == null:
		return
	_update_givers(dt)
	if not running():
		if _hud_owned: # once: a street event may use the line while no mission runs
			_hud_owned = false
			world.hud.objective("")
			world.hud.target = null
		return
	if _talking:
		return # the clock waits while they talk
	elapsed += dt
	var broken := _broken_rule()
	if broken != "":
		_fail(broken)
		return
	handler.tick(dt)
	if handler.failure != "":
		if handler.timed_out and handler.o.get("optional", false):
			world.hud.toast("TOO SLOW: SKIPPED", 2.0)
			_next_step()
		else:
			_fail(handler.failure)
	elif handler.done:
		var extra := int(handler.o.get("bonus_money", 0))
		if extra > 0:
			_extra += extra
			world.hud.toast(tr("BONUS +$%d") % extra)
		_next_step()
	else:
		world.hud.objective(handler.hud_text(), _seconds_left())
		world.hud.target = handler.hud_target()
		_hud_owned = true


## The objective's clock or the mission's, whichever ends first (-1: neither).
func _seconds_left() -> float:
	var left := handler.hud_time() if handler != null else -1.0
	if active.has("time_limit"):
		var total := maxf(0.0, float(active["time_limit"]) - elapsed)
		left = total if left < 0.0 else minf(left, total)
	return left


## The running mission for the phone, {} when none: {id, title, step, time, steps: [{text, done, current}]}.
## Objectives without a text are left out.
func status() -> Dictionary:
	if not running():
		return {}
	var steps: Array[Dictionary] = []
	var objs: Array = active["objectives"]
	for i in objs.size():
		var text := str(objs[i].get("text", ""))
		if i == step and handler != null:
			text = handler.hud_text()
		elif text.contains("{") and world.has_method("fill_controls"):
			text = world.fill_controls(text)
		if text != "":
			steps.append({"text": text, "done": i < step, "current": i == step})
	return {"id": str(active["id"]), "title": str(active.get("title", active["id"])), "step": step,
			"time": _seconds_left(), "steps": steps}


## The player gives up the running mission: it goes as if failed, with its checkpoint, at no cost.
func cancel_mission() -> void:
	if not running():
		return
	if str(checkpoint.get("id", "")) == str(active["id"]):
		checkpoint = {}
	_cleanup(true)
	progress.save()
	world.hud.toast(tr("MISSION CANCELLED"), 2.0)


## Why the mission's own conditions ("fail_if", "time_limit") fail it now, "" while they hold.
func _broken_rule() -> String:
	var rules: Array = active.get("fail_if", [])
	var stars: int = world.wanted.stars
	var gained := stars > _stars_seen
	_stars_seen = stars
	_got_wanted = _got_wanted or gained
	if mission_car != null and is_instance_valid(mission_car):
		if "car_destroyed" in rules and mission_car.wrecked:
			return "THE CAR IS WRECKED"
		if world.car == mission_car:
			_boarded = true
		elif _boarded and world.on_foot() and "left_car" in rules:
			return "YOU LEFT THE CAR"
	if gained and "wanted" in rules:
		return "THE POLICE ARE ON TO YOU"
	if active.has("time_limit") and elapsed > float(active["time_limit"]):
		return "OUT OF TIME"
	return ""


func wants_service(kind: String) -> bool:
	return handler != null and handler.wants_service(kind)


## Attackers run at the asset and shoot whatever is closest: the player or the asset.
func attacker_ai(t: Pedestrian, me: CharacterBody3D, victim_car: Car, dt: float) -> void:
	t.arsenal.tick(dt)
	var victim: Node3D = me if me.global_position.distance_to(t.global_position) < victim_car.global_position.distance_to(t.global_position) else victim_car
	var to := Vector2(victim.global_position.x - t.global_position.x, victim.global_position.z - t.global_position.z)
	var to_asset := Vector2(victim_car.global_position.x - t.global_position.x, victim_car.global_position.z - t.global_position.z)
	t.move = to_asset.normalized() * 0.7 if to_asset.length() > 9.0 else Vector2.ZERO
	if to.length() < THUG_RANGE:
		t.heading = atan2(-to.x, -to.y)
		t.rotation.y = t.heading
		if t.arsenal.try_fire():
			shoot(t, t.arsenal.weapon(), victim)


## Hostiles hold their ground near the target, close in when the player is far, and shoot when close.
func thug_ai(t: Pedestrian, me: CharacterBody3D, dt: float) -> void:
	t.arsenal.tick(dt)
	var to := Vector2(me.global_position.x - t.global_position.x, me.global_position.z - t.global_position.z)
	var d := to.length()
	t.move = to.normalized() * 0.6 if d > 12.0 and d < THUG_RANGE * 2.0 else Vector2.ZERO
	if d < THUG_RANGE:
		t.heading = atan2(-to.x, -to.y)
		t.rotation.y = t.heading
		if t.arsenal.try_fire():
			shoot(t, t.arsenal.weapon(), me)


## A hostile's shot: weaker and less accurate than the player's.
func shoot(from: Node3D, w: WeaponDef, victim: Node3D) -> void:
	Combat.fire(from, WeaponDef.from_dict({"id": w.id, "damage": w.damage * 0.4, "range": w.range_m, "rate": w.rate, "accuracy": THUG_ACCURACY}), victim, rng)


func _pass() -> void:
	var m := active
	var reward: Dictionary = m.get("reward", {})
	var money := int(reward.get("money", 0)) + _extra
	var respect: Dictionary = reward.get("respect", {}).duplicate()
	var bonus: Dictionary = m.get("bonus", {})
	var condition := 1.0 if mission_car == null or not is_instance_valid(mission_car) else mission_car.condition()
	if Objectives.bonus_earned(bonus, elapsed, condition, _got_wanted):
		money += int(bonus.get("money", 0))
		for crew in bonus.get("respect", {}):
			respect[crew] = int(respect.get(crew, 0)) + int(bonus["respect"][crew])
		world.hud.toast(tr("BONUS +$%d") % int(bonus.get("money", 0)), 3.0)
	progress.add_money(money)
	for crew in respect:
		progress.add_respect(crew, int(respect[crew]))
	if reward.has("weapon"):
		world.reward_weapon(str(reward["weapon"]), int(reward.get("ammo", -1)))
	if reward.has("vehicle"):
		world.reward_vehicle(str(reward["vehicle"]))
	if not m.get("generated", false):
		progress.mark_done(str(m["id"]))
	if m.has("vehicle_job"):
		_job_round_done(str(m["vehicle_job"]))
	checkpoint = {}
	progress.save()
	world.hud.set_money(progress.money)
	world.hud.flash("MISSION PASSED!", 3.0)
	world.hud.toast("+$%d" % money, 3.0)
	_cleanup(false)
	mission_passed.emit(str(m["id"]))
	if m.has("vehicle_job"):
		job_round_passed.emit(str(m["vehicle_job"]))


## A round is done: it counts towards the level, and finishing the last level pays the job's reward once.
func _job_round_done(job_id: String) -> void:
	var job := VehicleJobs.get_job(job_id)
	var before := VehicleJobs.level(job, progress.job_rounds(job_id))
	progress.add_job_round(job_id)
	var rounds := progress.job_rounds(job_id)
	var after := VehicleJobs.level(job, rounds)
	if VehicleJobs.finished(job, rounds) and not progress.job_claimed(job_id):
		var reward: Dictionary = job["reward"]
		progress.claim_job(job_id)
		progress.add_money(int(reward.get("money", 0)))
		if reward.has("vehicle"):
			world.reward_vehicle(str(reward["vehicle"]))
		world.job_perk_gained(str(reward.get("perk", "")))
		world.hud.flash(tr("%s: LEVEL %d DONE!") % [tr(str(job["title"]).to_upper()), int(job["max_level"])], 4.0)
		world.hud.toast(tr(str(reward.get("perk_text", ""))), 4.0)
	elif after > before:
		world.hud.flash(tr("%s LEVEL %d") % [tr(str(job["title"]).to_upper()), after], 3.0)
		job_level_up.emit(job_id, after)


func _fail(reason: String) -> void:
	if not running():
		return
	var id := str(active["id"])
	world.hud.flash("MISSION FAILED", 3.0)
	world.hud.toast(reason, 3.0)
	_cleanup(true)
	progress.save()
	mission_failed.emit(id, reason)


## Busted or wasted while on a job.
func on_game_over(kind: String) -> void:
	if running():
		_fail("BUSTED" if kind == "busted" else "WASTED")


func _cleanup(failed: bool) -> void:
	if _talking:
		_talking = false
		if dialogue_box != null:
			dialogue_box.queue_free()
			dialogue_box = null
	for h in _past:
		h.cleanup(failed)
	_past.clear()
	if handler != null:
		handler.cleanup(failed)
		handler = null
	var own_vehicle := active.has("vehicle_job") # the player's own vehicle: never freed or kept here
	if not own_vehicle and mission_car != null and is_instance_valid(mission_car) and mission_car.get_parent() == self:
		if failed and mission_car != world.car:
			mission_car.queue_free()
		elif not _kept.has(mission_car):
			_kept.append(mission_car)
	mission_car = null
	if world != null and world.traffic != null:
		world.traffic.density = world.traffic_density
	active = {}
	step = -1
	if world != null:
		world.hud.objective("")
		world.hud.target = null


# --- helpers ------------------------------------------------------------------------------------------

## `at`, or the first spot along the road (ahead, then behind) with no other car on it: a new mission car must
## not appear inside one left there earlier.
func free_spot(at: Vector3, dir: Vector2) -> Vector3:
	for d in [0.0, 7.0, -7.0, 14.0, -14.0, 21.0, -21.0]:
		var p := at + Vector3(dir.x, 0.0, dir.y) * float(d)
		if not world.car_within(p, 6.0, [mission_car, asset]):
			return p
	return at


func road_dir(at: Vector3) -> Vector2:
	var lane := lane_near(at)
	var p := graph.path(lane, 0.0)
	return RoadGraph.sample(p, RoadGraph.project(p, Vector2(at.x, at.z), 0.0))[1]


## The traffic lane (right direction on one-way roads) nearest `at`.
func lane_near(at: Vector3) -> int:
	var best := 0
	var best_d := INF
	var p := Vector2(at.x, at.z)
	for i in graph.edges.size():
		var pts: PackedVector2Array = graph.edges[i]["points"]
		for k in range(1, pts.size()):
			var d := Geometry2D.get_closest_point_to_segment(p, pts[k - 1], pts[k]).distance_squared_to(p)
			if d < best_d:
				best_d = d
				best = i * 2
	return best


func _booth() -> Node3D:
	var b := Node3D.new()
	b.name = "Payphone"
	var box := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(1.1, 2.4, 1.1)
	box.mesh = mesh
	box.position.y = 1.2
	box.material_override = PropBuilder._material(Color("#1e90ff"), 0.08)
	b.add_child(box)
	var ring := PropBuilder._label("RING!", 80, Color("#ffd400"))
	ring.name = "Ring"
	ring.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	ring.position.y = 3.6
	b.add_child(ring)
	return b
