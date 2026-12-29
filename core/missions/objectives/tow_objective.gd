extends ObjectiveHandler
## "tow": a broken-down car waits at `place`. Stop a tow truck (`with`: the classes that can, default ["tow"])
## beside it and it is winched onto the hitch; tow it to `to` and stop there to drop it off. It rides on the hitch
## (no physics of its own) and comes off where it is delivered. Wrecking the truck fails it (vehicle jobs:
## `fail_if` car_destroyed).

const HOOK_REACH := 9.0 ## metres between the truck and the car
const HOOK_TIME := 1.5 ## seconds stopped beside it: the winch pulls it up meanwhile
const STOP_SPEED := 2.0 ## m/s
const DROP_RADIUS := 8.0
const CLASSES := ["compact", "sedan", "van", "taxi"]

var towed: Car
var stage := "reach" ## reach, towing
var _to := Vector3.ZERO
var _winch := 0.0
var _from := Transform3D.IDENTITY


func start() -> void:
	var spot = Places.resolve(o["to"], md.context(target))
	if spot == null:
		fail("NOWHERE TO TOW IT")
		return
	_to = Places.roadside(md.graph, spot)
	var cls := str(o.get("class", CLASSES[md.rng.randi() % CLASSES.size()]))
	towed = spawn_car("Towed", cls)
	owned.append(towed)
	var dir := md.road_dir(target)
	target = md.free_spot(target, dir)
	target = target.lerp(Places.roadside(md.graph, target), 0.6) # pulled over at the kerb
	towed.place(target + Vector3.UP * 0.6, atan2(-dir.x, -dir.y))
	towed.damage(towed.health * 0.6) # smoking: broken down
	mark(target, 6.0)


## The car the player drives can tow.
func _can_tow() -> bool:
	var car: Car = md.world.car
	return car != null and not car.wrecked and car.def.id in o.get("with", ["tow"])


func update(dt: float) -> void:
	if not is_instance_valid(towed):
		fail("THE CAR IS GONE")
		return
	var truck: Car = md.world.car
	if stage == "reach":
		var close := _can_tow() and truck.model.speed() < STOP_SPEED \
				and flat_distance(truck.global_position, towed.global_position) < HOOK_REACH
		if not close:
			if _winch > 0.0: # moved off half way: it drops back where it was
				towed.global_transform = _from
				towed.process_mode = Node.PROCESS_MODE_INHERIT
			_winch = 0.0
			return
		if _winch == 0.0:
			_from = towed.global_transform
			towed.process_mode = Node.PROCESS_MODE_DISABLED # on the winch: no physics until dropped off
		_winch += dt
		towed.global_transform = _from.interpolate_with(Car.tow_hitch(truck, towed), minf(1.0, _winch / HOOK_TIME))
		if _winch >= HOOK_TIME:
			stage = "towing"
			md.mission_car = truck
			target = _to
			clear_markers()
			mark(target, DROP_RADIUS)
			Sfx.ui(md, "pickup")
		return
	if truck != null and truck == md.mission_car:
		towed.global_transform = Car.tow_hitch(truck, towed)
		if Objectives.reached(truck.global_position, _to, DROP_RADIUS) and truck.model.speed() < STOP_SPEED:
			_drop(truck)
			done = true


## Off the hitch, back on its wheels behind the truck.
func _drop(truck: Car) -> void:
	var at := Car.tow_hitch(truck, towed)
	towed.process_mode = Node.PROCESS_MODE_INHERIT
	towed.place(at.origin + Vector3.UP * 0.3, truck.model.heading)


func hud_text() -> String:
	if stage == "reach":
		return tr("GET IN THE TOW TRUCK") if not _can_tow() else super()
	return super()


func hud_target() -> Variant:
	return target


func cleanup(failed: bool) -> void:
	if is_instance_valid(towed):
		towed.process_mode = Node.PROCESS_MODE_INHERIT
	super(failed)
