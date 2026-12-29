class_name Businesses
extends Node3D
## Places to spend money: weapon shops at the city's shops, car dealers and the player's
## safehouses with their garages. The city says where: "safehouse" anchors (optional `price`, default 0 = free from
## the start, and `slots`, the cars its garage holds) and "dealer" anchors; a city with no safehouse gets one free
## spot near the spawn. Walk up on foot to use a shop, dealer or safehouse (an unowned one is for sale); drive into
## an owned safehouse garage and stop to open the garage menu.

const REACH := 3.0
const GARAGE_REACH := 6.0
const GUN_SHOPS := 2
const SUPPLIES_PATH := "res://data/shop.json" ## what a weapon shop sells besides weapons, with prices

var rules: ContentRules ## the player's age profile: the gun shop sells toys, or only health and armour (null: guns)
var gun_shops: Array[Vector3] = []
var toy_shops: Array[Vector3] = []
var safehouses: Array[Vector3] = []
var safehouse_info: Array[Dictionary] = [] ## per safehouse: {id, name, price, slots}
var car_dealers: Array[Vector3] = []
var owned_ids: Array = [] ## bought safehouse ids (Progress.safehouses)


static var _supplies := {}


static func supplies() -> Dictionary:
	if _supplies.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(SUPPLIES_PATH))
		_supplies = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	return _supplies


## The price of a shop item (a weapon of data/weapons.json or a supply); 0 when it is not sold.
static func item_price(id: String) -> int:
	if WeaponDef.ids().has(id):
		return WeaponDef.get_def(id).price
	return int(supplies().get(id, 0))


## What the gun shop sells under `r` (null: the full game): the weapons of the profile's kind (real ones, or
## toys where only those are allowed, none without weapons), then the supplies.
static func shop_stock(r: ContentRules) -> Array:
	var weapons := "real" if r == null else r.value("weapons")
	var out := WeaponDef.ids().filter(func(id):
		var w := WeaponDef.get_def(id)
		return w.price > 0 and w.rating == weapons and (r == null or r.weapon_ok(id)))
	return out + supplies().keys()


## The "walk up and use it" hint for a place (`at`): [with a key or button, on a touch screen].
const PROMPTS := {
	"gun": ["%s: WEAPON SHOP", "TAP ENTER: WEAPON SHOP"],
	"toy": ["%s: TOY SHOP", "TAP ENTER: TOY SHOP"],
	"dealer": ["%s: BUY A CAR", "TAP ENTER: BUY A CAR"],
	"forsale": ["%s: SAFEHOUSE FOR SALE", "TAP ENTER: SAFEHOUSE FOR SALE"],
	"safehouse": ["%s: SAFEHOUSE", "TAP ENTER: SAFEHOUSE"],
}


## As PROMPTS; without real weapons the weapon shop is just a shop.
static func prompt(place: String, real_weapons: bool) -> Array:
	if place == "gun" and not real_weapons:
		return ["%s: SHOP", "TAP ENTER: SHOP"]
	return PROMPTS.get(place, PROMPTS["safehouse"])


static func shop_title(r: ContentRules) -> String:
	var weapons := "real" if r == null else r.value("weapons")
	return "WEAPON SHOP" if weapons == "real" else "SHOP"


func setup(city: CityPackage, graph: RoadGraph, owned: Array = []) -> void:
	for c in get_children():
		c.queue_free()
	gun_shops.clear()
	toy_shops.clear()
	safehouses.clear()
	safehouse_info.clear()
	car_dealers.clear()
	owned_ids = owned
	var spawn := city.spawn_position()
	var shops := city.anchors_of("shop")
	shops.sort_custom(func(a, b): return a["position"].distance_to(spawn) < b["position"].distance_to(spawn))
	for i in mini(GUN_SHOPS, shops.size()):
		gun_shops.append(Places.roadside(graph, shops[i * maxi(1, shops.size() / GUN_SHOPS)]["position"]))
	if gun_shops.is_empty():
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(city.city_id()) + 5
		var p = Places.road_point(graph, spawn, 80.0, 200.0, rng)
		if p != null:
			gun_shops.append(Places.roadside(graph, p))
	_add_toy_shops(city, graph, shops)
	for a in city.anchors_of("safehouse"):
		safehouses.append(Places.roadside(graph, a["position"]))
		safehouse_info.append({"id": a["id"], "name": a["name"], "price": maxi(0, a["price"]), "slots": maxi(0, a["slots"])})
	if safehouses.is_empty():
		safehouses.append(Places.roadside(graph, Places.snap(graph, spawn + Vector3(-15, 0, 0))))
		safehouse_info.append({"id": "home", "name": "Safehouse", "price": 0, "slots": Progress.GARAGE_SLOTS})
	for a in city.anchors_of("dealer"):
		car_dealers.append(Places.roadside(graph, a["position"]))
	refresh_signs()


## The city's toy shops ("toyshop" anchors); without any, a shop that sells no weapons, else a spot near the spawn.
func _add_toy_shops(city: CityPackage, graph: RoadGraph, shops: Array) -> void:
	var spawn := city.spawn_position()
	for a in city.anchors_of("toyshop"):
		toy_shops.append(Places.roadside(graph, a["position"]))
	if toy_shops.is_empty():
		for a in shops: # nearest first
			var p := Places.roadside(graph, a["position"])
			if gun_shops.all(func(g): return _flat(g, p) > REACH * 4.0):
				toy_shops.append(p)
				break
	if toy_shops.is_empty():
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(city.city_id()) + 11
		for attempt in 20:
			var p = Places.road_point(graph, spawn, 40.0, 160.0, rng)
			if p == null:
				continue
			var spot := Places.roadside(graph, p)
			var taken: Array = gun_shops.duplicate()
			for a in city.anchors_of("safehouse") + city.anchors_of("dealer"):
				taken.append(Places.roadside(graph, a["position"]))
			if taken.all(func(g): return _flat(g, spot) > REACH * 4.0):
				toy_shops.append(spot)
				break


## Draws the signs again (after a purchase): green for owned safehouses, amber for those for sale.
func refresh_signs() -> void:
	for c in get_children():
		c.queue_free()
	for p in gun_shops:
		add_child(_sign(p, _gun_sign(), Color("#ff7a3d")))
	for p in toy_shops:
		add_child(_sign(p, "TOYS", Color("#8f5cff")))
	for p in car_dealers:
		add_child(_sign(p, "CARS", Color("#1e90ff")))
	for i in safehouses.size():
		add_child(_sign(safehouses[i], "SAFEHOUSE" if is_owned(i) else "FOR SALE", Color("#7ed957") if is_owned(i) else Color("#ffb020")))


func is_owned(i: int) -> bool:
	return int(safehouse_info[i]["price"]) == 0 or owned_ids.has(safehouse_info[i]["id"])


func price_of(i: int) -> int:
	return int(safehouse_info[i]["price"])


## Marks safehouse `i` as bought (the caller pays and saves Progress).
func mark_owned(i: int) -> void:
	if not is_owned(i):
		owned_ids.append(safehouse_info[i]["id"])
	refresh_signs()


## Cars the owned garages hold together.
func garage_slots() -> int:
	var n := 0
	for i in safehouses.size():
		if is_owned(i):
			n += int(safehouse_info[i]["slots"])
	return n


## "gun", "toy", "dealer", "safehouse" (owned) or "forsale" when the player on foot stands at one, "" otherwise.
func at(pos: Vector3) -> String:
	for p in gun_shops:
		if _flat(p, pos) < REACH:
			return "gun"
	for p in toy_shops:
		if _flat(p, pos) < REACH:
			return "toy"
	for p in car_dealers:
		if _flat(p, pos) < REACH:
			return "dealer"
	var i := safehouse_at(pos)
	if i >= 0:
		return "safehouse" if is_owned(i) else "forsale"
	return ""


## Index of the safehouse the player stands at, -1 if none.
func safehouse_at(pos: Vector3) -> int:
	for i in safehouses.size():
		if _flat(safehouses[i], pos) < REACH:
			return i
	return -1


func in_garage(pos: Vector3) -> bool:
	for i in safehouses.size():
		if is_owned(i) and _flat(safehouses[i], pos) < GARAGE_REACH:
			return true
	return false


## Where garage cars come out: the owned safehouse nearest `near`, the first owned one without it.
func garage_spot(near = null) -> Vector3:
	var best := -1
	for i in safehouses.size():
		if not is_owned(i):
			continue
		if best < 0 or (near != null and _flat(safehouses[i], near) < _flat(safehouses[best], near)):
			best = i
	return safehouses[best] if best >= 0 else Vector3.ZERO


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _gun_sign() -> String:
	var weapons := "real" if rules == null else rules.value("weapons")
	return "AMMO" if weapons == "real" else ("SPLASH" if weapons == "toy" else "SHOP")


func _sign(at_pos: Vector3, text: String, color: Color) -> Node3D:
	var root := Node3D.new()
	root.name = text.capitalize()
	root.position = at_pos
	var pad := MeshInstance3D.new()
	var disk := CylinderMesh.new()
	disk.top_radius = REACH
	disk.bottom_radius = REACH
	disk.height = 0.04
	disk.radial_segments = 20
	pad.mesh = disk
	pad.position.y = 0.06
	pad.material_override = PropBuilder._material(color)
	root.add_child(pad)
	var label := PropBuilder._label(text, 80, color)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true # a marker: longer words (other languages) must not sink into a wall
	label.position.y = 3.5
	root.add_child(label)
	return root
