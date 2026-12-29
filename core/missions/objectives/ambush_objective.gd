extends ObjectiveHandler
## "ambush": batter the convoy's cargo car until it stops, then take it from its guards.

const STOPS_AT := 0.4 ## condition at which the cargo car gives up
const GAP := 8.0 ## metres between the convoy's cars at the start

var convoy: Array[Car] = []
var cargo: Car
var stopped := false
var _drivers: Array[AiDriver] = []


func start() -> void:
	var n := clampi(int(o.get("cars", 3)), 1, 4)
	var first := md.lane_near(target)
	for i in n:
		# One behind the other along the road ahead, so none of them starts inside a building.
		var lane := first
		var s := GAP * float(n - 1 - i)
		while s > RoadGraph.length(md.graph.path(lane, 0.0)) and not md.graph.next_lanes(lane).is_empty():
			s -= RoadGraph.length(md.graph.path(lane, 0.0))
			lane = md.graph.next_lanes(lane)[0]
		var driver := AiDriver.new(md.graph, lane, s, md.rng)
		var pose: Array = driver.pose(s)
		var is_cargo := i == n / 2
		var car := Car.new()
		car.name = "Cargo" if is_cargo else "Convoy%d" % i
		md.add_child(car)
		car.configure(md.world.vehicles_by_id(str(o.get("class", "van")) if is_cargo else "sedan"))
		car.crash_proof = true
		car.place(Vector3(pose[0].x, 0.6, pose[0].y), atan2(-pose[1].x, -pose[1].y))
		convoy.append(car)
		_drivers.append(driver)
		if is_cargo:
			cargo = car
		else:
			owned.append(car)
	mark_on(cargo)


func on_event(kind: String, value: Variant) -> void:
	if kind == "car_hit" and convoy.has(value["car"]):
		value["car"].damage(Car.damage_for(float(value["impact"])))


func cars() -> Array[Car]:
	var out: Array[Car] = []
	if stopped:
		out.append(cargo)
	return out


func _stop() -> void:
	stopped = true
	cargo.health = cargo.def.toughness * STOPS_AT
	cargo.burning = 0.0
	for car in convoy:
		car.input = DriveInput.make(0.0, 0.0, 0.0, true)
	for i in 3:
		var a := TAU * float(i) / 3.0
		spawn_thug("Guard%d" % i, Places.roadside(md.graph, cargo.global_position + Vector3(cos(a), 0, sin(a)) * 6.0) + Vector3.UP * 0.3)


func update(dt: float) -> void:
	if cargo.wrecked:
		fail("THE CARGO BLEW UP")
	elif flat_distance(cargo.global_position, me().global_position) > MissionDirector.TARGET_ESCAPE:
		fail("THE TARGET GOT AWAY")
	elif stopped:
		for t in hostiles:
			if not t.knocked:
				md.thug_ai(t, me(), dt)
		if md.world.car == cargo:
			cargo.crash_proof = false # yours now: it dents like any other
			md.mission_car = cargo
			done = true
	elif cargo.condition() <= STOPS_AT:
		_stop()
	else:
		var near: Array = convoy.map(func(c): return c.global_position)
		near.append(me().global_position)
		for i in convoy.size():
			var car := convoy[i]
			if car.wrecked:
				continue
			var own := car.global_position
			car.input = _drivers[i].update(car, near.filter(func(p): return p != own), dt)
			if _drivers[i].done:
				_drivers[i] = AiDriver.new(md.graph, md.lane_near(car.global_position), 0.0, md.rng)


func hud_target() -> Variant:
	return cargo.global_position


func leave() -> void:
	super()
	free_hostiles()


func cleanup(failed: bool) -> void:
	super(failed)
	if is_instance_valid(cargo) and md.mission_car != cargo and md.world.car != cargo:
		cargo.queue_free()
