class_name ResprayShops
extends Node3D
## Respray shops at the city's "respray" and "garage" anchors. Drive in and stop: if no police unit can see you and you can pay, the car is repaired,
## repainted and the stars are gone.

signal resprayed(car: Car)
signal refused(reason: String)
signal upgrade_offer(car: Car) ## stopped at the shop with nothing to respray: the upgrade garage

const PRICE := 100
const RADIUS := 6.0
const COLORS := ["#ff2d55", "#2ec4b6", "#ffd400", "#8f5cff", "#1e90ff", "#7ed957", "#f4f4f4", "#ff7a3d"]

var spots: Array[Vector3] = []
var price := PRICE: ## what a respray costs now: nothing with the tow operator's perk (the scene sets it)
	set(value):
		price = value
		for m in get_children():
			(m.get_node("Sign") as Label3D).text = tr("RESPRAY $%d") % price
var _cooldown := 0.0
var _rng := RandomNumberGenerator.new()


func setup(pkg: CityPackage) -> void:
	for c in get_children():
		c.queue_free()
	spots.clear()
	for t in ["respray", "garage"]:
		for a in pkg.anchors_of(t):
			spots.append(a["position"])
			add_child(_marker(a["position"]))


## Called every physics frame by the scene. Returns true when the car was resprayed.
func check(car: Car, wanted: Wanted, police_sees: bool, money: int, dt: float, asked: bool = false) -> bool:
	_cooldown = maxf(0.0, _cooldown - dt)
	if car == null or _cooldown > 0.0 or car.model.speed() > 2.0 or car.wrecked:
		return false
	for s in spots:
		if Vector2(car.global_position.x - s.x, car.global_position.z - s.z).length() > RADIUS:
			continue
		_cooldown = 6.0
		if wanted.stars == 0 and car.condition() >= 1.0 and not asked: # `asked`: a job wants it resprayed
			upgrade_offer.emit(car)
			return false
		if police_sees:
			refused.emit("NOT WHILE THEY'RE WATCHING!")
			return false
		if money < price:
			refused.emit(tr("NEED $%d") % price)
			return false
		car.repair()
		car.repaint(Color(COLORS[_rng.randi() % COLORS.size()]))
		wanted.clear()
		resprayed.emit(car)
		return true
	return false


func _marker(at: Vector3) -> Node3D:
	var m := Node3D.new()
	m.name = "Respray"
	m.position = at
	var pad := MeshInstance3D.new()
	var disk := CylinderMesh.new()
	disk.top_radius = RADIUS
	disk.bottom_radius = RADIUS
	disk.height = 0.04
	disk.radial_segments = 24
	pad.mesh = disk
	pad.position.y = 0.05
	pad.material_override = PropBuilder._material(Color("#8f5cff"))
	m.add_child(pad)
	var sign := PropBuilder._label(tr("RESPRAY $%d") % price, 90, Color("#ffd400"))
	sign.name = "Sign"
	sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sign.position = Vector3(0, 4.0, 0)
	m.add_child(sign)
	return m
