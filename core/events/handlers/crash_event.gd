extends EventHandler
## "crash": cars crashed in the road, smoking, and someone hurt beside them. Stop next to them in a car and they get
## in; drive them to the hospital (`to`). The kids' "breakdown": one broken-down car pulled over at the kerb, the
## driver needs a lift to a garage. In `join` events a wallet lies by the wreck: hand it back to its owner for thanks,
## or keep it (theft).
## `rescue` sends help after RESCUE_AFTER seconds unless the player has them by then: an "ambulance" drives to the
## crash with its siren on and the paramedics take them in; a "tow" truck drives past the broken-down car, stops
## ahead of it, the driver climbs in, the car is winched onto its hitch and towed away. Either way the event is
## missed.

const PICK_UP := 6.0 ## metres: stop this close in a car and they get in
const DROP_REACH := 9.0
const STOP_SPEED := 2.5 ## m/s: slower counts as stopped
const RESCUE_AFTER := 30.0 ## seconds before help is sent
const RESCUE_FROM: Array[float] = [90.0, 140.0] ## metres from the scene it sets off
const ARRIVE := 12.0 ## metres from the hurt person: the ambulance stops there
const TOW_AHEAD := 12.0 ## metres past the broken-down car: the tow truck stops there
const TOW_ARRIVE := 4.0
const KERB := 2.3 ## metres the broken-down car is pulled over, so the tow truck can pass it
const LOAD_TIME := 3.0 ## seconds to get them in (and to winch the car up)
const TOW_GONE := 70.0 ## metres from the player: the tow truck has left
const TOW_MAX := 25.0 ## seconds of towing at most
## Per rescue vehicle: class, its toast when sent, when it takes them, and the HUD line meanwhile.
const RESCUE := {
	"ambulance": ["ambulance", "AN AMBULANCE IS ON ITS WAY. BE QUICK!", "THE AMBULANCE TOOK THEM",
			"BEAT THE AMBULANCE: STOP BY THEM IN A CAR"],
	"tow": ["tow", "A TOW TRUCK IS ON ITS WAY. BE QUICK!", "THE TOW TRUCK TOOK THEM",
			"BEAT THE TOW TRUCK: STOP BY THEM IN A CAR"],
}

var hurt: Pedestrian
var aboard := false
var dest := Vector3.ZERO
var broken: Car ## the first car: the one a tow truck takes
var rescue: Car ## the ambulance or tow truck, once sent
var arrived := false
var towing := false
var _kind := ""
var _driver: RouteDriver
var _rescue_in := RESCUE_AFTER
var _loading := 0.0
var _towed := 0.0
var _stop_at := Vector3.ZERO ## where the rescue vehicle stops
var _from := Transform3D.IDENTITY ## the broken-down car before it was winched up


func start() -> String:
	var la := lane_at(at)
	var pose := RoadGraph.sample(se.graph.path(la[0], se.graph.drive_offset(la[0])), la[1])
	var dir: Vector2 = pose[1]
	var pos := Vector3(pose[0].x, 0.0, pose[0].y)
	at = pos
	var found = _destination()
	if found == null:
		return "NOWHERE TO TAKE THEM"
	dest = found
	_kind = str(d.get("rescue", ""))
	if not RESCUE.has(_kind):
		_kind = ""
	var first := car_at("sedan", pos, dir)
	broken = first
	_stop_at = at
	if _kind == "tow": # pulled over to the kerb; the truck will stop ahead of it on the lane
		first.place(pos + Vector3(-dir.y, 0.0, dir.x) * KERB + Vector3.UP * 0.6, atan2(-dir.x, -dir.y))
		var ahead := RoadGraph.sample(se.graph.path(la[0], se.graph.drive_offset(la[0])), la[1] + TOW_AHEAD)
		_stop_at = Vector3(ahead[0].x, 0.0, ahead[0].y)
	if int(d.get("cars", 1)) >= 2: # the one that ran into it, a little behind on the same lane and askew
		var back := RoadGraph.sample(se.graph.path(la[0], se.graph.drive_offset(la[0])), la[1] - 5.0 if la[1] > 5.0 else la[1] + 5.0)
		car_at("compact", Vector3(back[0].x, 0.0, back[0].y), (back[1] as Vector2).rotated(0.6))
	for c in cars:
		c.damage(c.health * 0.6) # smoking, not burning
	hurt = person("Hurt", Places.roadside(se.graph, pos), Color("#ff7a3d"))
	label(hurt, "HURT" if int(d.get("cars", 1)) >= 2 else "NEED A LIFT", Color("#ffd400"))
	if d.get("join", false):
		var side := first.global_transform.basis.x * (first.def.size.x / 2.0 + 1.0)
		drop("WALLET", pos + side, hurt, EventRules.money(id, "loot"), true)
	return ""


## The nearest place of the kind `to` asks for (hospital, or a garage: respray shops count), on the roadside.
func _destination() -> Variant:
	var spots: Array[Vector3] = []
	var kinds := ["hospital"] if str(d.get("to", "")) == "hospital" else ["garage", "respray", "fuel"]
	for k in kinds:
		for a in se.world.city.anchors_of(k):
			spots.append(a["position"])
	if spots.is_empty() and se.world.resprays != null:
		spots.append_array(se.world.resprays.spots)
	var best: Variant = null
	var best_d := INF
	for p in spots:
		var dd := flat(p, at)
		if dd > 40.0 and dd < best_d:
			best = p
			best_d = dd
	return Places.roadside(se.graph, best) if best != null else null


func update(dt: float) -> void:
	if not is_instance_valid(hurt) or hurt.knocked:
		finish("missed")
		return
	_tick_rescue(dt)
	if outcome != "":
		return
	if not aboard:
		hurt.move = Vector2.ZERO
		var c := me()
		if c is Car and flat(c.global_position, hurt.global_position) < PICK_UP and c.model.speed() < STOP_SPEED:
			aboard = true
			hurt.visible = false
			hurt.process_mode = Node.PROCESS_MODE_DISABLED
			time_left = maxf(time_left, Objectives.auto_time(se.graph, c.global_position, dest) * 1.5 + 30.0)
			mark(dest, DROP_REACH * 0.7)
			se.world.hud.toast(hud_text(), 3.0)
		return
	var c := me()
	if c is Car and flat(c.global_position, dest) < DROP_REACH and c.model.speed() < STOP_SPEED:
		hurt.process_mode = Node.PROCESS_MODE_INHERIT
		hurt.visible = true
		hurt.place(c.global_position - c.global_transform.basis.x * (c.def.size.x / 2.0 + 0.8) + Vector3.UP * 0.2)
		finish("helped", EventRules.money(id, "reward"), "THANK YOU!")


func _tick_rescue(dt: float) -> void:
	if _kind == "":
		return
	if rescue == null:
		if aboard:
			return # the player has them: nobody needs sending
		_rescue_in -= dt
		if _rescue_in <= 0.0:
			_send_rescue()
		return
	if not is_instance_valid(rescue) or rescue.wrecked:
		return
	if towing:
		_tow_away(dt)
		return
	if not arrived:
		rescue.input = _driver.update(rescue, [], dt)
		if _driver.jammed:
			se.world.traffic.clear_way(rescue)
		arrived = flat(rescue.global_position, _stop_at) < (TOW_ARRIVE if _kind == "tow" else ARRIVE)
		if not arrived:
			return
		if _kind == "tow" and not aboard and is_instance_valid(broken):
			_from = broken.global_transform
			broken.process_mode = Node.PROCESS_MODE_DISABLED # winched: no physics until it is gone
	rescue.input = DriveInput.make(0.0, 0.0, 0.0, true)
	if aboard:
		rescue.siren_on = false
		return
	_loading += dt
	if _kind == "tow" and is_instance_valid(broken):
		broken.global_transform = _from.interpolate_with(Car.tow_hitch(rescue, broken), minf(1.0, _loading / LOAD_TIME))
	if _loading >= LOAD_TIME:
		hurt.visible = false
		hurt.process_mode = Node.PROCESS_MODE_DISABLED
		se.world.hud.toast(tr(RESCUE[_kind][2]), 3.0)
		if _kind == "tow":
			_start_towing()
		else:
			finish("missed")


## The car is on the hook: the truck drives off to a road a little away, the car behind it.
func _start_towing() -> void:
	towing = true
	var to = Places.road_point(se.graph, rescue.global_position, 150.0, 250.0, se.rng)
	var pos := rescue.global_position
	var route := {} if to == null else RouteDriver.plan(se.graph, Vector2(pos.x, pos.z), [Vector2(to.x, to.z)], true)
	if route.get("lanes", []).is_empty():
		finish("missed")
		return
	var lanes: Array[int] = []
	lanes.assign(route["lanes"])
	_driver = RouteDriver.new(se.graph, lanes, float(route["s"]), se.rng)


func _tow_away(dt: float) -> void:
	_towed += dt
	rescue.input = _driver.update(rescue, [], dt)
	if _driver.jammed:
		se.world.traffic.clear_way(rescue)
	if is_instance_valid(broken):
		broken.global_transform = Car.tow_hitch(rescue, broken)
	if _towed > TOW_MAX or flat(rescue.global_position, me().global_position) > TOW_GONE:
		finish("missed")


## Help sets off from a road a little away along legal lanes: the ambulance with its siren on (traffic yields).
func _send_rescue() -> void:
	var from = Places.road_point(se.graph, at, RESCUE_FROM[0], RESCUE_FROM[1], se.rng)
	var route := {} if from == null else RouteDriver.plan(se.graph, Vector2(from.x, from.z), [Vector2(_stop_at.x, _stop_at.z)], true)
	if route.get("lanes", []).size() < 2:
		_rescue_in = 10.0 # no way from there: try another road later
		return
	rescue = car_at(str(RESCUE[_kind][0]), from, Vector2.UP)
	rescue.crash_proof = true
	rescue.siren_on = rescue.def.siren
	rescue.running = true
	_driver = on_route(rescue, route, 0.0)
	se.world.hud.toast(tr(RESCUE[_kind][1]), 3.0)


func on_returned(_it: Dictionary) -> void:
	se.give(int(EventRules.money(id, "loot") / 2.0), tr("THANK YOU!"))


func on_kept(it: Dictionary) -> void:
	se.give(int(it["value"]), "+$%d" % int(it["value"]))


func focus() -> Vector3:
	if not carrying.is_empty():
		return super()
	if towing and is_instance_valid(rescue):
		return rescue.global_position
	return dest if aboard else at


func hud_text() -> String:
	if not carrying.is_empty():
		return super()
	if aboard:
		return tr("DRIVE TO THE HOSPITAL") if str(d.get("to", "")) == "hospital" else tr("DRIVE TO THE GARAGE")
	if rescue != null:
		return tr(RESCUE[_kind][3])
	return tr("STOP BY THEM IN A CAR")
