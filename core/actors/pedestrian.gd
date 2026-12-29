class_name Pedestrian
extends CharacterBody3D
## The player on foot (and, later, the city's people). Walks or runs where it is told, in screen terms:
## the camera looks north, so `move` is (x east, y south) with length 0..1. Turns to face where it goes.

const WALK := 4.0 ## m/s
const RUN := 7.5 ## m/s
const ACCEL := 30.0 ## m/s², to and from the target speed: snappy, arcade
const TURN := 15.0 ## how fast the body turns to face the way it walks
const GRAVITY := 24.0
const RADIUS := 0.35
const HEIGHT := 1.7

## The model packs' people are tools/modelkit/models/people (make models).
const SHADER := preload("res://core/art/character.gdshader")
const SKINS: Array[Color] = [Color("#f1c27d"), Color("#e0ac69"), Color("#c68642"), Color("#8d5524"), Color("#ffdbac")]
const HAIRS: Array[Color] = [Color("#3b2417"), Color("#151515"), Color("#8a5a2b"), Color("#d8b05a"), Color("#9a9a9a")]
const TROUSERS: Array[Color] = [Color("#2b3a67"), Color("#3f3f46"), Color("#6b5b45"), Color("#24524a")]
## The ground speed (m/s) at which each gait plays at its own pace.
const WALK_ANIM_SPEED := 2.8
const RUN_ANIM_SPEED := 5.0
const BLEND := 0.15 ## seconds to cross-fade between animations
const TUMBLE_TIME := 1.5 ## seconds on the ground after being thrown off a two-wheeler
const HAND_BONE := "forearm_r"
const HAND := Vector3(0.51, 0.55, 0.0) ## the right hand at rest, as the model is built (people/params.json)
const HAND_CLASSIC := Vector3(0.44, 0.75, -0.1)

var move := Vector2.ZERO
var running := false
var speed_scale := 1.0 ## officers are a touch slower than the player, so a sprint can get away
var shirt := Color("#ff2d55")
var look: CharacterDef ## the chosen character (the player); null: looks picked from the name
var heading := 0.0
var knocked := false ## hit by a car, or out of health: lying on the ground, no longer walking or blocking
var health := 100.0
var armour := 0.0 ## soaks damage before health
var arsenal := Arsenal.new() ## what this person carries (the player, officers, thugs)
var last_hit_from := Vector3.ZERO
var stun := 0.0 ## > 0: thrown off and getting up: down for a moment, not dead (that is `knocked`)
var _anim: AnimationPlayer
var _held: Node3D ## the weapon in the hand, null with bare hands
var _held_id := "fist"

signal hurt_by(damage: float, from: Vector3)

var is_player := false ## the scene deals with the player falling in the water; others look after themselves
var _dry := Vector3.INF ## the last place out of the water


## Punched or shot from `from`: loses health; at 0 goes down for good.
func hurt(damage: float, from: Vector3) -> void:
	if knocked:
		return
	var soaked := minf(armour, damage)
	armour -= soaked
	health -= damage - soaked
	last_hit_from = from
	hurt_by.emit(damage, from)
	if health <= 0.0:
		knock_down((global_position - from).normalized() * 4.0)


## Hit by a car going `push` (m/s): thrown a little, then lying flat.
func knock_down(push: Vector3) -> void:
	if knocked:
		return
	knocked = true
	stun = 0.0
	health = 0.0
	collision_layer = 0
	velocity = Vector3(push.x * 0.6, 3.0, push.z * 0.6)
	move = Vector2.ZERO
	_update_held()
	_animate()
	_lie_down()


## Thrown off going `push` (m/s): down for a moment, then up again.
func tumble(push: Vector3) -> void:
	if knocked:
		return
	stun = TUMBLE_TIME
	velocity = Vector3(push.x, 3.0, push.z)
	move = Vector2.ZERO
	_update_held()
	_animate()
	_lie_down()


## Jumps `push` (m/s) out of the way without falling (kid profiles: a car does not hit anyone).
func hop(push: Vector3) -> void:
	if knocked or stun > 0.0 or not is_on_floor():
		return
	velocity = Vector3(push.x, 3.5, push.z)


func _get_up() -> void:
	stun = 0.0
	var visual := get_node_or_null("Visual") as Node3D
	if visual != null:
		var sil := visual.get_node("Silhouette") as Node3D
		sil.rotation.x = 0.0
		sil.position = Vector3(0.0, (HEIGHT + 0.1) / 2.0, 0.0)
	_update_held()
	_animate()


## The model's "down" animation lays the body flat; the silhouette box is laid over it.
func _lie_down() -> void:
	var visual := get_node_or_null("Visual") as Node3D
	if visual == null:
		return
	var sil := visual.get_node("Silhouette") as Node3D
	sil.rotation.x = PI / 2.0
	sil.position = Vector3(0.0, 0.35, 0.1)


## Becomes character `c`: its model and colours.
func set_look(c: CharacterDef) -> void:
	look = c
	shirt = c.colors["shirt"]
	refresh_model()


## Redraws this person.
func refresh_model() -> void:
	var old := get_node_or_null("Visual")
	if old == null:
		return
	remove_child(old)
	old.queue_free()
	_add_visual()
	if knocked or stun > 0.0:
		if _anim != null:
			_anim.seek(_anim.current_animation_length, true)
		_lie_down()


## Pure: the next ground velocity (x, z) for a wish `move` (length 0..1), so it can be unit-tested.
static func step_velocity(v: Vector2, wish: Vector2, run: bool, dt: float) -> Vector2:
	var target := wish.limit_length(1.0) * (RUN if run else WALK)
	return v.move_toward(target, ACCEL * dt)


## Pure: the animation for a ground speed (m/s).
static func anim_for(p_speed: float, p_knocked: bool) -> StringName:
	if p_knocked:
		return &"down"
	if p_speed < 0.3:
		return &"idle"
	return &"walk" if p_speed < (WALK + RUN) / 2.0 else &"run"


## Pure: the playback rate, so the feet keep up with the ground.
static func anim_rate(anim: StringName, p_speed: float) -> float:
	match anim:
		&"walk":
			return p_speed / WALK_ANIM_SPEED
		&"run":
			return p_speed / RUN_ANIM_SPEED
	return 1.0


func _animate() -> void:
	if _anim == null:
		return
	var want := anim_for(speed(), knocked or stun > 0.0)
	if _anim.assigned_animation != want:
		_anim.play(want, BLEND)
	_anim.speed_scale = anim_rate(want, speed())


func _ready() -> void:
	add_to_group("people")
	collision_layer = 4
	collision_mask = 1 | 2
	floor_snap_length = 0.3
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = RADIUS
	cap.height = HEIGHT
	cs.shape = cap
	cs.position.y = HEIGHT / 2.0
	add_child(cs)
	_add_visual()


func _add_visual() -> void:
	var visual := _build_visual(shirt, str(name), look)
	add_child(visual)
	_anim = visual.find_child("AnimationPlayer", true, false) as AnimationPlayer
	_held = null
	_held_id = "fist"
	_update_held()
	_animate()


## Puts the arsenal's current weapon in the right hand (nothing for fists, or lying on the ground).
func _update_held() -> void:
	var visual := get_node_or_null("Visual") as Node3D
	if visual == null:
		return
	var down := knocked or stun > 0.0
	if arsenal.current != _held_id:
		_held_id = arsenal.current
		if _held != null:
			_held.get_parent().remove_child(_held)
			_held.queue_free()
			_held = null
		var boxes := arsenal.weapon().held
		if not boxes.is_empty():
			_held = _build_held(boxes)
			_attach_to_hand(visual, _held)
	if _held != null:
		_held.visible = not down


static func _build_held(boxes: Array) -> Node3D:
	var root := Node3D.new()
	root.name = "Held"
	for i in boxes.size():
		var b: Dictionary = boxes[i]
		var mesh := BoxMesh.new()
		mesh.size = _vec(b["size"])
		_part(root, "Part%d" % i, mesh, _vec(b["at"]), Color(str(b["color"])), true, 0.03)
	return root


static func _vec(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


## On a model the weapon follows the forearm bone; it is set up so that at rest it points the way the body faces.
func _attach_to_hand(visual: Node3D, held: Node3D) -> void:
	var model := visual.get_node_or_null("Model") as Node3D
	if model == null:
		held.position = HAND_CLASSIC
		visual.add_child(held)
		return
	var skeleton := model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var to_root := Transform3D.IDENTITY
	var n: Node3D = skeleton
	while n != visual:
		to_root = n.transform * to_root
		n = n.get_parent() as Node3D
	var socket := BoneAttachment3D.new()
	socket.name = "Hand"
	socket.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF # follows the animated bone
	socket.bone_name = HAND_BONE
	skeleton.add_child(socket)
	var rest := skeleton.get_bone_global_rest(skeleton.find_bone(HAND_BONE))
	held.transform = rest.affine_inverse() * to_root.affine_inverse() * Transform3D(Basis.IDENTITY, HAND)
	socket.add_child(held)


func _process(_dt: float) -> void:
	if arsenal.current != _held_id:
		_update_held()


## A person on a two-wheeler: the same looks as on foot, holding the pose "sit" or "stand".
static func rider_visual(color: Color, key: String, pose: String, p_look: CharacterDef = null) -> Node3D:
	var root := _build_visual(color, key, p_look)
	root.name = "Rider"
	var sil := root.get_node("Silhouette")
	root.remove_child(sil)
	sil.free()
	var anim := root.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var want := "ride" if pose == "sit" else "stand"
	anim.autoplay = want
	anim.play(want)
	return root


func place(pos: Vector3, p_heading: float = 0.0) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	heading = p_heading
	rotation = Vector3(0.0, heading, 0.0)
	reset_physics_interpolation() # a teleport, not a move: no smear


func speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


## Where nobody is hurt, the edge stops them; otherwise in they go, and under.
func _mind_the_water() -> void:
	if knocked or not is_on_floor():
		return
	if not Water.at(get_tree(), global_position):
		_dry = global_position
	elif Water.soft and _dry != Vector3.INF:
		global_position = _dry
		velocity = Vector3.ZERO
	else:
		drown()


## Under water: down for good and out of sight.
func drown() -> void:
	knock_down(Vector3.ZERO)
	var visual := get_node_or_null("Visual") as Node3D
	if visual != null:
		visual.visible = false
	Water.splash(self)


func _physics_process(dt: float) -> void:
	if knocked:
		velocity.x = move_toward(velocity.x, 0.0, 12.0 * dt)
		velocity.z = move_toward(velocity.z, 0.0, 12.0 * dt)
		velocity.y = -1.0 if is_on_floor() else velocity.y - GRAVITY * dt
		move_and_slide()
		return
	if stun > 0.0:
		velocity.x = move_toward(velocity.x, 0.0, 12.0 * dt)
		velocity.z = move_toward(velocity.z, 0.0, 12.0 * dt)
		velocity.y = -1.0 if is_on_floor() else velocity.y - GRAVITY * dt
		move_and_slide()
		if not is_player:
			_mind_the_water()
		stun -= dt
		if stun <= 0.0:
			_get_up()
		return
	var v := step_velocity(Vector2(velocity.x, velocity.z), move * speed_scale, running, dt)
	var vy := -1.0 if is_on_floor() else velocity.y - GRAVITY * dt
	velocity = Vector3(v.x, vy, v.y)
	move_and_slide()
	if not is_player and v.length() > 0.1:
		_mind_the_water()
	if v.length() > 0.3:
		heading = atan2(-v.x, -v.y) # 0 faces -z (north), as cars
	rotation.y = lerp_angle(rotation.y, heading, 1.0 - exp(-TURN * dt))
	_animate()


## The rigged person in this person's colours. `key` picks skin,
## hair and trousers: the same key, the same looks. A character (`p_look`) sets every colour and its own model
## instead. The silhouette box shows through buildings.
static func _build_visual(color: Color, key: String, p_look: CharacterDef = null) -> Node3D:
	var root := Node3D.new()
	root.name = "Visual"
	var scene := ModelPack.current().person_scene(p_look.id if p_look != null else "")
	_add_model(root, scene, color, key, p_look)
	var sil := MeshInstance3D.new()
	sil.name = "Silhouette"
	var box := BoxMesh.new()
	box.size = Vector3(RADIUS * 2.0 + 0.3, HEIGHT + 0.1, RADIUS * 2.0 + 0.3)
	var mat := ShaderMaterial.new()
	mat.shader = Car.SILHOUETTE_SHADER
	mat.render_priority = 1
	mat.set_shader_parameter("tint", Color("#ffc23d", 0.85))
	box.material = mat
	sil.mesh = box
	sil.position.y = (HEIGHT + 0.1) / 2.0
	sil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(sil)
	return root


static func _add_model(root: Node3D, scene: PackedScene, color: Color, key: String, p_look: CharacterDef = null) -> void:
	var model := scene.instantiate() as Node3D
	model.name = "Model"
	root.add_child(model)

	var hull := ShaderMaterial.new()
	hull.shader = Car.OUTLINE_SHADER
	hull.set_shader_parameter("width", 0.045)
	hull.set_shader_parameter("along_normal", true)
	var skinned := ShaderMaterial.new()
	skinned.shader = SHADER
	skinned.next_pass = hull
	skinned.set_shader_parameter("shirt", color)
	skinned.set_shader_parameter("skin", _pick(SKINS, key + ":skin"))
	skinned.set_shader_parameter("hair", _pick(HAIRS, key + ":hair"))
	skinned.set_shader_parameter("trousers", _pick(TROUSERS, key + ":trousers"))
	if p_look != null:
		for slot in p_look.colors:
			skinned.set_shader_parameter(slot, p_look.colors[slot])
	var body := model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	body.set_surface_override_material(0, skinned)

	var anim := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	for loop in [&"idle", &"walk", &"run", &"ride", &"stand"]:
		anim.get_animation(loop).loop_mode = Animation.LOOP_LINEAR


## One box of a held weapon (data/weapons.json), toon-shaded and outlined like the models.
static func _part(parent: Node3D, n: String, mesh: PrimitiveMesh, pos: Vector3, color: Color, outline := true,
		width := 0.06) -> void:
	var mi := MeshInstance3D.new()
	mi.name = n
	var mat := ShaderMaterial.new()
	mat.shader = Car.TOON_SHADER
	mat.set_shader_parameter("albedo", color)
	if outline:
		var hull := ShaderMaterial.new()
		hull.shader = Car.OUTLINE_SHADER
		hull.set_shader_parameter("width", width)
		hull.set_shader_parameter("along_normal", true)
		mat.next_pass = hull
	mesh.material = mat
	mi.mesh = mesh
	mi.position = pos
	parent.add_child(mi)


static func _pick(palette: Array[Color], key: String) -> Color:
	return palette[rand_from_seed(hash(key))[0] % palette.size()]
