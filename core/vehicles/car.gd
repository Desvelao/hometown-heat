class_name Car
extends CharacterBody3D
## A drivable car: CarModel does the handling, this body adds gravity, ramps, jumps and collisions.
## Whoever drives sets `input` every physics frame before the car steps (the parent node runs first).

const GRAVITY := 24.0 ## m/s²; a bit above real gravity so jumps feel snappy
const SILHOUETTE_SHADER := preload("res://core/vehicles/silhouette.gdshader")
const TOON_SHADER := preload("res://core/art/toon_albedo.gdshader")
const OUTLINE_SHADER := preload("res://core/art/outline_hull.gdshader")
const TOY_OUTLINE_WIDTH := 0.025 ## the RC car is a tenth of the others
const VEHICLE_SHADER := preload("res://core/art/vehicle.gdshader")
const MODEL_OUTLINE_WIDTH := 0.13
const TOW_TILT := 8.0 ## degrees a towed car's nose is lifted (tow_hitch)
const SILHOUETTE_PAD := 0.03 ## metres around the car, so none of its own parts can trigger the silhouette
const HEAD_LIGHT := Color("#fff0b8")
const TAIL_LIGHT := Color("#ff2d3a")

signal crashed(other: Object, impact: float) ## hit something at `impact` m/s (head-on component)
signal destroyed ## burned out and exploded

const DAMAGE_FROM := 4.0 ## m/s of impact before it does any damage
const DAMAGE_PER_MS := 4.0 ## health per m/s above that
const BURN_TIME := 3.0 ## seconds on fire before the explosion
const EXPLOSION_RADIUS := 7.0

var def: VehicleDef
var model := CarModel.new()
var health := 100.0 ## starts at the class's toughness
var burning := 0.0 ## > 0: on fire, counting up to the explosion
static var road_grip := 1.0 ## weather: the tyres' grip on the roads now (1 dry), set by the scene
static var soft_wrecks := false ## age profile (ContentRules): a car at 0 health breaks down ("POOF!") instead of burning and exploding
var wrecked := false ## exploded: a burnt shell
var sunk := false ## drove into water (Water): wrecked without fire
var siren_on := false
var hold_fire := false ## a mission fire: it burns on without ever exploding until put out (FireObjective)
var blast_knocked: Array[Pedestrian] = [] ## who the explosion knocked over
var fireproof := false ## the firefighter's perk: this car never burns or explodes from damage
var crash_proof := false ## mission cars driven by the game: their own bumps (walls, traffic) do not damage them
var input := DriveInput.new()
var running := false ## someone drives it: its lights are on at night
var max_height := 0.0 ## highest point reached since the last place() (tests and stunt bonuses)

var _vy := 0.0
var _rider := {} ## {shirt, key} while someone is on a two-wheeler
var _idle := 0 ## physics frames standing still with no input: past a few, the car sleeps (parked cars)
var _visual: Node3D
var _lights: Node3D ## night light on the road (NightLights), made the first time it is needed
var _shape: CollisionShape3D
var _smoke: CPUParticles3D
var _fire: CPUParticles3D
var _fire_sound: AudioStreamPlayer3D ## crackle while on fire (made the first time)
var _siren_time := 0.0
var _siren_sound: AudioStreamPlayer3D
var _crash_quiet := 0.0 ## seconds until the next crash sound (a slide along a wall is one sound)


## Damage of one impact (pure, unit-tested): nothing below DAMAGE_FROM m/s, then linear.
static func damage_for(impact: float) -> float:
	return maxf(0.0, impact - DAMAGE_FROM) * DAMAGE_PER_MS


## Share of health left, 0..1.
func condition() -> float:
	return clampf(health / maxf(def.toughness, 1.0), 0.0, 1.0) if def != null else 1.0


func damage(amount: float) -> void:
	if wrecked or amount <= 0.0:
		return
	health -= amount
	if fireproof:
		health = maxf(health, 1.0)
	_update_effects()


const UPGRADES := {
	"engine": {"name": "ENGINE TUNE", "price": 800},
	"armour": {"name": "ARMOUR PLATING", "price": 600},
}


## Fits an upgrade to this car only (its own copy of the class): engine = +15 % speed and acceleration,
## armour = +60 % toughness. Returns false if it already has it.
func upgrade(kind: String) -> bool:
	var ups: Dictionary = get_meta("upgrades", {})
	if ups.has(kind) or not UPGRADES.has(kind):
		return false
	ups[kind] = true
	set_meta("upgrades", ups)
	var d := def.copy()
	if kind == "engine":
		d.max_speed *= 1.15
		d.accel *= 1.15
	elif kind == "armour":
		d.toughness *= 1.6
		health *= 1.6
	def = d
	model.def = d
	return true


func upgrades() -> Array:
	return get_meta("upgrades", {}).keys()


func body_color() -> Color:
	var paint := _pack_paint()
	return paint.get_shader_parameter("paint") if paint != null else def.color


## The model's one material. (get_meta with a null default still logs an error.)
func _pack_paint() -> ShaderMaterial:
	return _visual.get_meta("paint") as ShaderMaterial if _visual.has_meta("paint") else null


## Back to new (respray shop): full health, tyres fixed, fire out.
func repair() -> void:
	if wrecked:
		return
	health = def.toughness
	burning = 0.0
	model.tyres_popped = false
	_update_effects()


## Paints the body and cabin a new colour (respray shop).
func repaint(color: Color) -> void:
	var paint := _pack_paint()
	if paint != null:
		paint.set_shader_parameter("paint", color)
		paint.set_shader_parameter("cabin", color.darkened(0.25))


## Puts a visible rider on a two-wheeler (`key` picks the looks, as for a Pedestrian). Closed vehicles hide
## whoever is inside, so for them this does nothing visible.
func set_rider(shirt: Color, key: String, look: CharacterDef = null) -> void:
	_rider = {"shirt": shirt, "key": key, "look": look}
	_draw_rider()


func clear_rider() -> void:
	_rider = {}
	_draw_rider()


## {shirt, key, look} of the rider, {} when there is none.
func rider() -> Dictionary:
	return _rider


func _draw_rider() -> void:
	if _visual == null or def == null:
		return
	var old := _visual.get_node_or_null("Rider")
	if old != null:
		_visual.remove_child(old)
		old.queue_free()
	var shown := def.two_wheeler() and not _rider.is_empty()
	if shown:
		var r := Pedestrian.rider_visual(_rider["shirt"], _rider["key"], def.rider_pose, _rider["look"])
		r.position = def.rider_at
		_visual.add_child(r)
	var sil := _visual.get_node_or_null("Silhouette")
	if sil != null:
		_visual.remove_child(sil)
		sil.queue_free()
		_visual.add_child(_silhouette(def, def.rider_at.y + Pedestrian.HEIGHT if shown else def.size.y))


func _ready() -> void:
	add_to_group("cars")
	floor_snap_length = 0.3
	floor_max_angle = deg_to_rad(40.0)
	floor_constant_speed = true
	collision_layer = 2
	collision_mask = 1 | 2


func configure(p_def: VehicleDef) -> void:
	def = p_def
	model.def = p_def
	model.tyres_popped = false
	if _visual != null:
		_visual.queue_free()
	if _shape != null:
		_shape.queue_free()
	_visual = _build_visual(p_def)
	add_child(_visual)
	_draw_rider()
	_shape = CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = p_def.size
	_shape.shape = box
	_shape.position.y = p_def.size.y / 2.0
	add_child(_shape)
	health = p_def.toughness
	burning = 0.0
	wrecked = false
	sunk = false
	running = false
	if _lights != null:
		_lights.queue_free()
		_lights = null
	for old in [_smoke, _fire]:
		if old != null:
			old.queue_free()
	_smoke = _particles(Color(0.25, 0.25, 0.27, 0.9), 0.9, 1.4)
	_fire = _particles(Color("#ff7a1a"), 0.7, 0.6)
	_update_effects()


func place(pos: Vector3, heading: float) -> void:
	global_position = pos
	model.heading = heading
	model.velocity = Vector2.ZERO
	model.airborne = false
	rotation = Vector3(0.0, heading, 0.0)
	velocity = Vector3.ZERO
	_vy = 0.0
	_idle = 0
	max_height = pos.y
	reset_physics_interpolation() # a teleport, not a move: no smear


func speed_kmh() -> float:
	return model.speed() * 3.6



func _physics_process(dt: float) -> void:
	if def == null:
		return
	if def.siren and siren_on:
		_siren_time += dt
		_flash_siren()
	elif def.siren:
		_rest_siren()
	_update_siren_sound()
	_crash_quiet = maxf(0.0, _crash_quiet - dt)
	if burning > 0.0 and not wrecked and not hold_fire:
		burning += dt
		if burning >= BURN_TIME:
			_explode()
	if wrecked:
		input = DriveInput.new()
	_feel_input()
	var asked := input.throttle > 0.0 or input.brake > 0.0 or input.steer != 0.0 or input.handbrake
	if not asked and model.speed() < 0.05 and is_on_floor():
		_idle += 1
		if _idle > 10:
			return # asleep: costs nothing until someone drives it
	else:
		_idle = 0
	model.airborne = not is_on_floor()
	model.grip_scale = road_grip
	model.step(input, dt)
	if model.airborne:
		_vy -= GRAVITY * dt
	velocity = Vector3(model.velocity.x, _vy, model.velocity.y)
	var before := velocity
	move_and_slide()
	for i in get_slide_collision_count():
		var hit := get_slide_collision(i)
		var n := hit.get_normal()
		if n.y > 0.7:
			continue # the ground or a ramp
		var impact := maxf(0.0, -before.dot(n))
		if impact > 2.0:
			if not crash_proof:
				damage(damage_for(impact))
			crashed.emit(hit.get_collider(), impact)
			var snd := Sfx.impact_sound(impact)
			if snd[0] != "" and _crash_quiet <= 0.0:
				Sfx.at(self, snd[0], hit.get_position(), snd[1])
				_crash_quiet = 0.3
	var real := get_real_velocity()
	# Walls and other cars change the real motion; feed it back so a crash stops the car.
	model.velocity = Vector2(real.x, real.z)
	for field in get_tree().get_nodes_in_group("prop_fields"):
		(field as PropField).check(self)
	if not wrecked and is_on_floor() and Water.at(get_tree(), global_position):
		_sink()
	if is_on_floor():
		# Climbing a ramp gives an upward speed; keep it so leaving the top edge launches the car.
		_vy = real.y if real.y > 0.1 else -1.0
	rotation = Vector3(0.0, model.heading, 0.0)
	max_height = maxf(max_height, global_position.y)


## Driving it (not just holding it on the handbrake) starts the engine; the lights follow.
func _feel_input() -> void:
	if not wrecked and (input.throttle > 0.0 or input.brake > 0.0 or input.steer != 0.0):
		running = true
	_update_lights()


## The driver is gone: lights off.
func stop_engine() -> void:
	running = false
	_update_lights()


func _update_lights() -> void:
	var siren := def.siren and siren_on and not wrecked
	if _lights == null:
		if not running and not siren:
			return # parked cars never make any
		_lights = _build_lights(def)
		add_child(_lights)
	_lights.visible = NightLights.showing() and not wrecked and not model.airborne
	var head := _lights.get_node("Head") as MeshInstance3D
	var tail := _lights.get_node("Tail") as MeshInstance3D
	head.visible = running
	tail.visible = running
	var braking := input.brake > 0.0 and model.velocity.dot(model.forward()) > 0.5
	tail.material_override = NightLights.material(TAIL_LIGHT, 0.65 if braking else 0.3)
	var pool := _lights.get_node_or_null("SirenLight") as MeshInstance3D
	if pool != null:
		pool.visible = siren
		if siren: # in step with the light bar (_flash_siren)
			var red := int(_siren_time * 4.0) % 2 == 0
			var other := Color("#1e90ff") if def.police else Color.WHITE
			pool.material_override = NightLights.material(Color("#ff2d55") if red else other, 0.4)


static func _build_lights(d: VehicleDef) -> Node3D:
	var root := Node3D.new()
	root.name = "NightLights"
	var s := d.size
	var narrow := d.two_wheeler()
	var beam := Vector2(3.0, 7.0) if narrow else Vector2(s.x * 2.6, 9.0)
	var head := NightLights.patch(beam, Vector2(0.0, -s.z / 2.0 - beam.y / 2.0),
			NightLights.material(HEAD_LIGHT, 0.35, 1 if narrow else 2))
	head.name = "Head"
	root.add_child(head)
	var glow := Vector2(maxf(s.x * 1.4, 1.0), 1.8)
	var tail := NightLights.patch(glow, Vector2(0.0, s.z / 2.0 + 0.4), NightLights.material(TAIL_LIGHT, 0.3))
	tail.name = "Tail"
	root.add_child(tail)
	if d.siren:
		var pool := NightLights.patch(Vector2(11.0, 11.0), Vector2.ZERO, NightLights.material(Color("#ff2d55"), 0.4))
		pool.name = "SirenLight"
		root.add_child(pool)
	NightLights.register(root)
	return root


func _update_effects() -> void:
	if _smoke == null:
		return
	var c := condition()
	_smoke.emitting = (c < 0.5 or wrecked) and not sunk
	_fire.emitting = ((c < 0.2 and not soft_wrecks) or burning > 0.0) and not wrecked
	if _fire.emitting and _fire_sound == null:
		_fire_sound = Sfx.attach(self, "fire", -6.0)
	if _fire_sound != null and _fire_sound.playing != _fire.emitting:
		_fire_sound.playing = _fire.emitting
	if health <= 0.0 and soft_wrecks and not wrecked:
		_break_down()
	elif health <= 0.0 and burning <= 0.0 and not wrecked:
		burning = 0.001 # on fire: it blows up in BURN_TIME seconds


## Sets a car alight for a mission and keeps it burning (it does not explode) until extinguish().
func ignite() -> void:
	hold_fire = true
	burning = 0.001
	_update_effects()


## Puts the fire out: the shell stays, a little battered.
func extinguish() -> void:
	hold_fire = false
	burning = 0.0
	health = maxf(health, def.toughness * 0.3)
	_update_effects()


## Blows up on purpose (the RC car of a bomb run).
func detonate() -> void:
	if not wrecked:
		_explode()


## A gentle wreck: smoke and a "POOF!", the car stops for good, no fire, blast or anyone hurt.
## Into the water: it settles low, and that is the end of it.
func _sink() -> void:
	wrecked = true
	sunk = true
	health = 0.0
	burning = 0.0
	stop_engine()
	clear_rider()
	model.velocity = Vector2.ZERO
	_fire.emitting = false
	_smoke.emitting = false
	_visual.position.y = -def.size.y * 0.6
	Water.splash(self)
	destroyed.emit()


func _break_down() -> void:
	wrecked = true
	burning = 0.0
	stop_engine()
	clear_rider()
	model.velocity = Vector2.ZERO
	_fire.emitting = false
	_smoke.emitting = true
	var l := Label3D.new()
	l.text = "POOF!"
	l.font = PropBuilder.FONT
	l.font_size = 70
	l.outline_size = 22
	l.modulate = Color("#ffd400")
	l.outline_modulate = Color("#111111")
	l.pixel_size = 0.02
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.position = Vector3(0, 3.0, 0)
	add_child(l)
	get_tree().create_timer(1.2).timeout.connect(l.queue_free)
	destroyed.emit()


func _explode() -> void:
	wrecked = true
	burning = 0.0
	stop_engine()
	clear_rider()
	model.velocity = Vector2.ZERO
	_fire.emitting = false
	_smoke.emitting = true
	repaint(Color("#2a2a2e"))
	Blast.boom(self, Vector3(0, 3.5, 0))
	Sfx.at(self, "explosion", global_position)
	# The blast hurts cars and knocks people over nearby.
	var radius := def.blast if def != null else EXPLOSION_RADIUS
	blast_knocked = Blast.hurt(get_tree(), global_position, radius, self)
	destroyed.emit()


func _particles(color: Color, size: float, life: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 14
	p.lifetime = life
	p.emitting = false
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	quad.material = mat
	p.mesh = quad
	p.position = Vector3(0, def.size.y, -def.size.z * 0.3)
	p.direction = Vector3.UP
	p.spread = 25.0
	p.initial_velocity_min = 1.5
	p.initial_velocity_max = 3.0
	p.gravity = Vector3(0, 1.0, 0)
	p.scale_amount_min = 0.8
	p.scale_amount_max = 1.6
	p.color = color
	var fade := Gradient.new()
	fade.set_color(0, color)
	fade.set_color(1, Color(color, 0.0))
	p.color_ramp = fade
	add_child(p)
	return p


## Police cars wail while their siren is on (the loop is made the first time).
func _update_siren_sound() -> void:
	var want := def.siren and siren_on and not wrecked
	if want and _siren_sound == null:
		_siren_sound = Sfx.attach(self, "siren", -4.0)
	if _siren_sound != null and _siren_sound.playing != want:
		_siren_sound.playing = want


func _flash_siren() -> void:
	var bar := _visual.get_node_or_null("Siren")
	if bar == null:
		return
	var on := int(_siren_time * 4.0) % 2 == 0
	(bar.get_node("Red") as MeshInstance3D).visible = on
	(bar.get_node("Blue") as MeshInstance3D).visible = not on


## Switched off: both lights show, not the half the flashing stopped on.
func _rest_siren() -> void:
	var bar := _visual.get_node_or_null("Siren")
	if bar == null:
		return
	for n in ["Red", "Blue"]:
		(bar.get_node(n) as MeshInstance3D).visible = true


## The vehicle's model, its siren bar and the silhouette box.
static func _build_visual(d: VehicleDef) -> Node3D:
	var root := Node3D.new()
	root.name = "Visual"
	var s := d.size
	var scene := ModelPack.current().vehicle_scene(d.id)
	if scene != null:
		_add_model(root, scene, d)
	if d.siren:
		var bar_a := Color("#ff2d55")
		var bar_b := Color("#1e90ff") if d.police else Color("#ffffff")
		var bar := Node3D.new()
		bar.name = "Siren"
		root.add_child(bar)
		_box(bar, "Red", Vector3(s.x * 0.35, 0.18, 0.32), Vector3(-s.x * 0.2, s.y + 0.08, s.z * 0.08), bar_a)
		_box(bar, "Blue", Vector3(s.x * 0.35, 0.18, 0.32), Vector3(s.x * 0.2, s.y + 0.08, s.z * 0.08), bar_b)
	root.add_child(_silhouette(d, d.size.y))
	return root


static func _add_model(root: Node3D, scene: PackedScene, d: VehicleDef) -> void:
	var model := scene.instantiate() as Node3D
	model.name = "Model"
	root.add_child(model)
	var hull := ShaderMaterial.new()
	hull.shader = OUTLINE_SHADER
	hull.set_shader_parameter("width", MODEL_OUTLINE_WIDTH if d.size.x >= 0.5 else TOY_OUTLINE_WIDTH)
	hull.set_shader_parameter("from_color", true)
	hull.set_shader_parameter("grow_down", false)
	var mat := ShaderMaterial.new()
	mat.shader = VEHICLE_SHADER
	mat.next_pass = hull
	mat.set_shader_parameter("paint", d.color)
	mat.set_shader_parameter("cabin", d.color.darkened(0.25))
	mat.set_shader_parameter("accent", ModelPack.current().accent(d.id))
	for body in model.find_children("*", "MeshInstance3D", true, false):
		(body as MeshInstance3D).set_surface_override_material(0, mat)
	root.set_meta("paint", mat)


## Where a car on a tow truck's hitch sits: behind `truck`, rear wheels down, nose lifted TOW_TILT degrees
## (the street events' tow truck, the tow job).
static func tow_hitch(truck: Car, towed: Car) -> Transform3D:
	var back := truck.global_transform.basis.z # +z is the truck's rear
	var at := truck.global_position + back * (truck.def.size.z / 2.0 + towed.def.size.z / 2.0 - 0.3) + Vector3.UP * 0.35
	return Transform3D(truck.global_transform.basis * Basis(Vector3.RIGHT, deg_to_rad(TOW_TILT)), at)


## A box around the whole car, drawn only where a building covers it (silhouette.gdshader).
static func _silhouette(d: VehicleDef, height: float) -> MeshInstance3D:
	var s := d.size
	var mi := MeshInstance3D.new()
	mi.name = "Silhouette"
	var mesh := BoxMesh.new()
	# From the body's underside (y 0.1, so roads under the car never cover it) to just over the roof; the
	# lights stick out 3 cm at the front.
	var bottom := 0.095
	var top := height + SILHOUETTE_PAD + (0.2 if d.siren else 0.0) # over the light bar too
	mesh.size = Vector3(s.x + SILHOUETTE_PAD * 2.0, top - bottom, s.z + 0.06 + SILHOUETTE_PAD * 2.0)
	var mat := ShaderMaterial.new()
	mat.shader = SILHOUETTE_SHADER
	mat.render_priority = 1
	mat.set_shader_parameter("tint", Color("#ffc23d", 0.85)) # the player highlight, same for every car
	mesh.material = mat
	mi.mesh = mesh
	mi.position.y = (top + bottom) / 2.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static func _box(parent: Node3D, n: String, size: Vector3, pos: Vector3, color: Color) -> void:
	var mi := MeshInstance3D.new()
	mi.name = n
	var mesh := BoxMesh.new()
	mesh.size = size
	var mat := ShaderMaterial.new()
	mat.shader = TOON_SHADER
	mat.set_shader_parameter("albedo", color)
	mesh.material = mat
	mi.mesh = mesh
	mi.position = pos
	parent.add_child(mi)
