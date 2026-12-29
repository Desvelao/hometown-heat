class_name StreetEvents
extends Node3D
## Random street events (data/events.json): now and then, while no mission runs and the police are not after the
## player, something happens 60-140 m away: a mugging, a police chase, a shop robbery, a street race, a crash, a gang
## fight, a lost pet. EventRules picks it (and its kids' replacement); one EventHandler at a time runs it. The scene
## calls tick() every unpaused physics frame and listens to `paid` and `crime`.

signal started(id: String, text: String)
signal ended(id: String, outcome: String)
signal paid(amount: int, text: String)
signal crime(kind: String)
signal respected(crew: String, amount: int)

const HANDLERS := {
	"runner": preload("res://core/events/handlers/runner_event.gd"),
	"chase": preload("res://core/events/handlers/chase_event.gd"),
	"robbery": preload("res://core/events/handlers/robbery_event.gd"),
	"race": preload("res://core/events/handlers/race_event.gd"),
	"crash": preload("res://core/events/handlers/crash_event.gd"),
	"fight": preload("res://core/events/handlers/fight_event.gd"),
	"pet": preload("res://core/events/handlers/pet_event.gd"),
}
const SPAWN_MIN := 60.0
const SPAWN_MAX := 140.0
const SHOP_MAX := 200.0
const GIVE_UP := 250.0 ## metres from the event: the player left it
const RETRY := 20.0 ## seconds before trying again when nothing could start

var world: Node ## scenes/test_drive.gd
var graph: RoadGraph
var rules: ContentRules
var amount := "normal" ## setting `street_events`: off, few, normal, many
var auto := true ## false: only start() starts one (scripted tests)
var rng := RandomNumberGenerator.new()
var handler: EventHandler
var cooldowns := {} ## event id -> seconds before it may come again
var wait := -1.0 ## seconds until the next try, -1 when off


func setup(p_world: Node, p_graph: RoadGraph, seed: int = 1) -> void:
	clear()
	world = p_world
	graph = p_graph
	rng.seed = seed
	cooldowns.clear()
	schedule()


func clear() -> void:
	if handler != null:
		handler.cleanup()
		handler = null
		_clear_hud()


func schedule() -> void:
	wait = EventRules.next_delay(amount, rng)


func set_amount(a: String) -> void:
	amount = a
	if amount == "off":
		stop()
	schedule()


func running() -> bool:
	return handler != null


func current() -> String:
	return handler.id if handler != null else ""


func context() -> Dictionary:
	var pos: Vector3 = world.player_body().global_position
	return {
		"mission_running": world.missions != null and world.missions.running(),
		"stars": world.wanted.stars,
		"remote": world.is_remote(),
		"night": world.clock.night(),
		"density": float(world.city.density_near(pos).get("density", 0.6)),
		"has_shop": not _shops(pos).is_empty(),
		"cooldowns": cooldowns,
	}


func tick(dt: float) -> void:
	if world == null or graph == null or graph.is_empty():
		return
	for k in cooldowns.keys():
		cooldowns[k] = float(cooldowns[k]) - dt
	if handler != null:
		_tick_handler(dt)
		return
	if not auto or wait < 0.0:
		return
	wait -= dt
	if wait > 0.0:
		return
	var id := EventRules.pick(rules, context(), rng)
	if id == "" or not start(id):
		wait = RETRY


func _tick_handler(dt: float) -> void:
	if world.missions != null and world.missions.running():
		handler.outcome = "missed" # a mission takes over
	else:
		handler.tick(dt)
	if handler.outcome == "" and EventHandler.flat(world.player_body().global_position, handler.focus()) > GIVE_UP:
		handler.outcome = "missed"
	if handler.outcome != "":
		_end()
		return
	world.hud.objective(handler.hud_text())
	world.hud.target = handler.focus()


## Starts `event_id` (or what the age profile has instead) at `spot`, or at a fitting place near the player.
func start(event_id: String, spot: Variant = null) -> bool:
	var id := EventRules.resolve(event_id, rules)
	if id == "" or world == null:
		return false
	var d := EventRules.def(id)
	if not HANDLERS.has(str(d.get("handler", ""))):
		return false
	var at: Variant = spot if spot != null else _spot(id)
	if at == null:
		return false
	clear()
	var h: EventHandler = HANDLERS[str(d["handler"])].new().setup(self, id, at)
	var err := h.start()
	if err != "":
		h.cleanup()
		return false
	handler = h
	world.hud.toast(tr(EventRules.text(id)), 4.0)
	started.emit(id, EventRules.text(id))
	return true


## Ends the running event at once (it counts as missed).
func stop() -> void:
	if handler != null:
		handler.outcome = "missed"
		_end()


func _end() -> void:
	var id := handler.id
	var how := handler.outcome
	cooldowns[id] = float(EventRules.def(id).get("cooldown", 0.0))
	handler.cleanup()
	handler = null
	_clear_hud()
	schedule()
	ended.emit(id, how)


func _clear_hud() -> void:
	if world != null and world.hud != null and not (world.missions != null and world.missions.running()):
		world.hud.objective("")
		world.hud.target = null


func _spot(id: String) -> Variant:
	var from: Vector3 = world.player_body().global_position
	if str(EventRules.def(id).get("at", "")) == "shop":
		var shops := _shops(from)
		return shops[rng.randi() % shops.size()] if not shops.is_empty() else null
	return Places.road_point(graph, from, SPAWN_MIN, SPAWN_MAX, rng)


## Shops (the city's "shop" anchors, else the game's own shops) a little away from `from`.
func _shops(from: Vector3) -> Array[Vector3]:
	var all: Array[Vector3] = []
	for a in world.city.anchors_of("shop"):
		all.append(a["position"])
	if all.is_empty() and world.businesses != null:
		all.append_array(world.businesses.gun_shops)
		all.append_array(world.businesses.toy_shops)
	var out: Array[Vector3] = []
	for p in all:
		var dd := EventHandler.flat(p, from)
		if dd >= SPAWN_MIN * 0.7 and dd <= SHOP_MAX:
			out.append(p)
	return out


# --- what the scene asks and forwards -----------------------------------------------------------------

func give(money: int, text: String = "") -> void:
	paid.emit(money, text)


func give_respect(crew: String, amount: int) -> void:
	if crew != "" and amount != 0:
		respected.emit(crew, amount)


func report(kind: String) -> void:
	crime.emit(kind)


## Everyone of the event the player may aim at.
func people() -> Array[Pedestrian]:
	var out: Array[Pedestrian] = []
	if handler != null:
		for p in handler.people:
			if is_instance_valid(p) and not p.knocked and p.visible:
				out.append(p)
	return out


## Hurting these is no crime (thieves, robbers, fighters).
func hostiles() -> Array[Pedestrian]:
	var out: Array[Pedestrian] = []
	if handler != null:
		out.append_array(handler.hostiles)
	return out


func cars() -> Array[Car]:
	var out: Array[Car] = []
	if handler != null:
		for c in handler.cars:
			if is_instance_valid(c):
				out.append(c)
	return out


## The minimap blip: where the event is (or what to go to next), or null.
func blip() -> Variant:
	return handler.focus() if handler != null else null


func on_hit(p: Object) -> void:
	if handler != null and p is Pedestrian and handler.people.has(p):
		handler.on_hit(p)


func on_car_hit(c: Object, impact: float) -> void:
	if handler != null and c is Car and handler.cars.has(c):
		handler.on_car_hit(c, impact)


func on_car_shot(c: Object) -> void:
	if handler != null and c is Car and handler.cars.has(c):
		handler.on_car_shot(c)
