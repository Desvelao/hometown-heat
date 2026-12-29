class_name Economy
extends RefCounted
## What buying, winning and storing things does to the player's Progress. Pure: the scene shows it (money on the
## HUD, toasts, saving) and moves the cars. Prices come from the data (weapons, vehicles, toys, characters).


## A garage entry as Progress keeps it.
static func garage_entry(class_id: String, color: Color, upgrades: Array = []) -> Dictionary:
	return {"class": class_id, "color": color.to_html(false), "upgrades": upgrades}


static func garage_full(progress: Progress, slots: int) -> bool:
	return progress.garage.size() >= slots


## Whether a weapon shop item can be bought: it is sold, affordable, and (weapons only) allowed to the player.
## Armour and health are not weapons: the arsenal would take them for fists.
static func can_buy_item(id: String, money: int, arsenal: Arsenal) -> bool:
	var price := Businesses.item_price(id)
	return price > 0 and money >= price and (not WeaponDef.ids().has(id) or arsenal.allowed(id))


## Buys a car class into the garage. "" when done, else why not: "not_for_sale", "money" or "full".
static func buy_car(progress: Progress, def: VehicleDef, slots: int) -> String:
	if def == null or def.price <= 0:
		return "not_for_sale"
	if progress.money < def.price:
		return "money"
	if garage_full(progress, slots):
		return "full"
	progress.add_money(-def.price)
	progress.garage.append(garage_entry(def.id, def.color))
	return ""


## A won car is never lost: it goes in even when the garage is full or there is no safehouse yet.
static func win_car(progress: Progress, def: VehicleDef) -> void:
	progress.garage.append(garage_entry(def.id, def.color))


## Puts a car away. False when there is no room.
static func store_car(progress: Progress, class_id: String, color: Color, upgrades: Array, slots: int) -> bool:
	if garage_full(progress, slots):
		return false
	progress.garage.append(garage_entry(class_id, color, upgrades))
	return true


## Takes car `i` out of the garage: its entry, or {} when there is none.
static func take_car(progress: Progress, i: int) -> Dictionary:
	if i < 0 or i >= progress.garage.size():
		return {}
	var entry: Dictionary = progress.garage[i]
	progress.garage.remove_at(i)
	return entry


## Buys a toy or a part for good. False when unknown, owned already or too dear.
static func buy_toy(progress: Progress, id: String) -> bool:
	if not ToyLoadout.can_buy(id, progress.toys, progress.money):
		return false
	progress.toys.append(id)
	progress.add_money(-ToyLoadout.price_of(id))
	return true


## Wears character `id`, buying it first when it is not the player's yet. False when unknown or too dear.
static func choose_character(progress: Progress, id: String) -> bool:
	var c := CharacterDef.find(id)
	if c.id != id:
		return false
	if not c.owned_by(progress.characters):
		if progress.money < c.price:
			return false
		progress.characters.append(id)
		progress.add_money(-c.price)
	progress.character = id
	return true
