extends EventHandler
## "pet": a pet ran off along the sidewalk and its owner waits. Catch it on foot (it bolts when someone comes
## close), then carry it back for a tip. The pet is the model pack's dog (models/comic3d/pet.glb, built in
## tools/modelkit/models/pet) in one of a few coats.

const CATCH_REACH := 1.4
const SCARE := 7.0 ## metres: closer than this it bolts
const TROT := 1.6 ## m/s
const BOLT := 4.2 ## m/s: a running player still catches up
const LOST := 120.0
const CANDIDATES := 8 ## nearest roads tried for a start lane in the open
const OFFSET_STEP := 0.5 ## metres the pet's line steps in towards the road's middle when it runs into a building
const FURS := [["#c8893a", "#f4e3c1"], ["#f1d7a6", "#ffffff"], ["#2b2b2b", "#f4f4f4"], ["#8a8f99", "#e9e9e9"], ["#7a4a2a", "#e0b07a"]] ## fur, patches
const COLLARS := ["#ff2d55", "#1e90ff", "#ffd400", "#2ec4b6"]

var owner: Pedestrian
var pet: Node3D
var caught := false
var _lane := 0
var _s := 0.0
var _sign := 1.0
var _path: Array
var _anim: AnimationPlayer
var _near: Array = [] ## the footprints around (BuildingGuard.near): the sidewalk line it takes avoids them


func start() -> String:
	if se.world.city_map != null:
		_near = BuildingGuard.near(se.world.city_map.buildings, at, LOST + 60.0, se.world.city_map.boxes)
	var lane := clear_lane_near(se.graph, at, _near)
	if lane < 0:
		return "NO STREET IN THE OPEN HERE"
	_use_lane(lane)
	var on_line := RoadGraph.project(_path, Vector2(at.x, at.z), 0.0)
	var stand: Vector2 = RoadGraph.sample(_path, on_line)[0] # the owner waits on the same line, in the open
	at = Vector3(stand.x, 0.0, stand.y)
	owner = person("Owner", at, Color("#8f5cff"))
	label(owner, "MY PET!", Color("#ffd400"))
	_s = on_line + 12.0
	if _s > RoadGraph.length(_path):
		_s = maxf(0.0, RoadGraph.length(_path) - 1.0)
		_sign = -1.0
	pet = make_pet(se.rng)
	se.add_child(pet)
	_anim = pet.find_child("AnimationPlayer", true, false) as AnimationPlayer
	nodes.append(pet)
	_place_pet()
	return ""


## The pet, tinted with a fur from FURS by `rng`, or with coat `coat` of FURS.
static func make_pet(rng: RandomNumberGenerator, coat := -1) -> Node3D:
	var root := Node3D.new()
	root.name = "Pet"
	var scene := ModelPack.current().pet_scene()
	var fur: Array = FURS[coat if coat >= 0 and coat < FURS.size() else rng.randi() % FURS.size()]
	var model := scene.instantiate() as Node3D
	model.name = "Model"
	root.add_child(model)
	var hull := ShaderMaterial.new()
	hull.shader = Car.OUTLINE_SHADER
	hull.set_shader_parameter("width", 0.03)
	hull.set_shader_parameter("along_normal", true)
	var mat := ShaderMaterial.new()
	mat.shader = Pedestrian.SHADER # its slots: fur on skin, collar on shirt, patches on hair, nose and paws on shoes
	mat.next_pass = hull
	mat.set_shader_parameter("skin", Color(fur[0]))
	mat.set_shader_parameter("hair", Color(fur[1]))
	mat.set_shader_parameter("shirt", Color(COLLARS[rng.randi() % COLLARS.size()]))
	mat.set_shader_parameter("shoes", Color("#1c1c1c"))
	(model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).set_surface_override_material(0, mat)
	var anim := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	for loop in [&"idle", &"trot", &"run"]:
		anim.get_animation(loop).loop_mode = Animation.LOOP_LINEAR
	return root # the event plays its gait once it is in the tree


## The animation for a pet moving at `speed` m/s. Pure.
static func gait(speed: float) -> StringName:
	if speed < 0.2:
		return &"idle"
	return &"trot" if speed < 3.0 else &"run"


func update(dt: float) -> void:
	if is_instance_valid(owner):
		owner.move = Vector2.ZERO
	if caught:
		return
	var dist := flat(me().global_position, pet.global_position)
	if on_foot() and dist < CATCH_REACH:
		caught = true
		pet.visible = false
		carrying = {"node": pet, "owner": owner, "value": 0}
		se.world.hud.toast(tr("GOT IT! TAKE IT BACK TO ITS OWNER"), 3.0)
		return
	if dist > LOST:
		finish("missed")
		return
	var speed := BOLT if dist < SCARE else TROT
	if _anim != null and _anim.current_animation != gait(speed):
		_anim.play(gait(speed), 0.2)
	if dist < SCARE: # run away from the player along the sidewalk
		var ahead: Vector2 = RoadGraph.sample(_path, _s + _sign)[0]
		var away := Vector2(pet.global_position.x - me().global_position.x, pet.global_position.z - me().global_position.z)
		if (ahead - Vector2(pet.global_position.x, pet.global_position.z)).dot(away) < 0.0:
			_sign = -_sign
	_s += _sign * speed * dt
	if _s >= RoadGraph.length(_path):
		var options := se.graph.next_walk_lanes(_lane).filter(func(l): return pick_offset(se.graph, l, _near) >= 0.0)
		if options.is_empty(): # a dead end, or only passages under buildings: back the way it came
			_sign = -1.0
			_s = RoadGraph.length(_path)
		else:
			_use_lane(options[se.rng.randi() % options.size()])
			_s = 0.0
	elif _s <= 0.0:
		_s = 0.0
		_sign = 1.0
	_place_pet()


func _use_lane(lane: int) -> void:
	_lane = lane
	_path = se.graph.path(lane, maxf(0.0, pick_offset(se.graph, lane, _near)))


## The lane nearest `pos` that has a line in the open (pick_offset), among the CANDIDATES closest roads; -1 for none.
static func clear_lane_near(graph: RoadGraph, pos: Vector3, buildings: Array) -> int:
	var p := Vector2(pos.x, pos.z)
	var by_distance := []
	for i in graph.edges.size():
		var pts: PackedVector2Array = graph.edges[i]["points"]
		var best := INF
		for k in range(1, pts.size()):
			best = minf(best, Geometry2D.get_closest_point_to_segment(p, pts[k - 1], pts[k]).distance_to(p))
		by_distance.append([best, i])
	by_distance.sort_custom(func(a, b): return a[0] < b[0])
	for entry in by_distance.slice(0, CANDIDATES):
		for lane in [entry[1] * 2, entry[1] * 2 + 1]:
			if pick_offset(graph, lane, buildings) >= 0.0:
				return lane
	return -1


## How far right of `lane` the pet runs: on the sidewalk if that line is clear of `buildings`, else the first clear
## line stepping in towards the middle of the road (footprints can reach over the mapped road width). -1 when no line
## along it is in the open (a passage under a building): the pet does not take that lane. Pure.
static func pick_offset(graph: RoadGraph, lane: int, buildings: Array) -> float:
	var half: float = graph.edge_of(lane)["width"] / 2.0
	var close := BuildingGuard.near_path(buildings, graph.path(lane, 0.0), graph.walk_offset(lane) + 1.0)
	var options := [graph.walk_offset(lane)]
	var off := half + 0.8
	while off > 0.0:
		options.append(off)
		off -= OFFSET_STEP
	for o in options:
		if BuildingGuard.path_clear(close, graph.path(lane, o)):
			return o
	return -1.0 if not BuildingGuard.path_clear(close, graph.path(lane, 0.0)) else 0.0


func _place_pet() -> void:
	var pose := RoadGraph.sample(_path, _s)
	pet.global_position = Vector3(pose[0].x, 0.0, pose[0].y)
	var dir: Vector2 = pose[1] * _sign
	pet.rotation.y = atan2(-dir.x, -dir.y)


func focus() -> Vector3:
	if caught or not is_instance_valid(pet):
		return super()
	return pet.global_position


func hud_text() -> String:
	if not caught:
		return tr("CATCH THE PET ON FOOT")
	return super()
