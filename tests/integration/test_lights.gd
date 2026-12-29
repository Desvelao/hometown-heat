extends SceneTree
## A traffic car waits at a red light before the junction and drives on when it turns green.

var failures := 0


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
	scene.city_id = "testtown"
	scene.traffic_density = 0.0
	root.add_child(scene)
	await _physics(10)
	var lights: TrafficLights = scene.lights
	var g: RoadGraph = lights.graph
	# A lane of the avenue arriving at a lit junction from far enough away.
	var lane := -1
	for l in range(g.edges.size() * 2):
		if g.edge_of(l)["oneway"] and not g.forward(l):
			continue
		var near_player := g.nodes[g.end_node(l)].distance_to(Vector2(scene.city.spawn_position().x, scene.city.spawn_position().z)) < 150.0
		if near_player and lights.has_light(g.end_node(l)) and RoadGraph.length(g.path(l, 0.0)) > 80.0:
			lane = l
			break
	check(lane >= 0, "a lane leading to a traffic light")
	var node_pos := g.nodes[g.end_node(lane)]
	var car := Car.new()
	scene.traffic.add_child(car)
	car.configure(scene.vehicles_by_id("sedan"))
	var driver := AiDriver.new(g, lane, 0.0, RandomNumberGenerator.new())
	driver.lights = lights
	var p := g.path(lane, g.drive_offset(lane))
	var start: Array = RoadGraph.sample(p, RoadGraph.length(p) - 60.0)
	car.place(Vector3(start[0].x, 0.6, start[0].y), atan2(-start[1].x, -start[1].y))
	driver.s = RoadGraph.length(p) - 60.0
	scene.traffic.cars.append({"car": car, "driver": driver})
	# Make its light red for a good while.
	var t := 0.0
	while lights.light_for_lane(lane) != "red" or TrafficLights.state(t + 9.0 + lights._offset[g.end_node(lane)], lights.group_for(g.end_node(lane), start[1])) != "red":
		t += 0.5
		lights.time = t
	await _physics(480)
	var d := Vector2(car.global_position.x, car.global_position.z).distance_to(node_pos)
	if lights.light_for_lane(lane) == "red":
		check(car.model.speed() < 0.5, "stopped at the red light (%.1f m/s)" % car.model.speed())
		check(d > AiDriver.STOP_BACK - 3.0 and d < 25.0, "at the stop line, %.1f m from the junction" % d)
	# Green: it goes.
	while lights.light_for_lane(lane) != "green":
		lights.time += 0.5
	await _physics(180)
	var after := Vector2(car.global_position.x, car.global_position.z).distance_to(node_pos)
	check(after > d + 5.0 or car.model.speed() > 3.0, "drives on at green")
	print("integration: lights %s" % ("passed" if failures == 0 else "FAILED"))
	quit(1 if failures > 0 else 0)
