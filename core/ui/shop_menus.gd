class_name ShopMenus
extends RefCounted
## The items of the menus of shops, the dealer, safehouses, garages and the upgrade garage (MenuPanel). Each
## takes what it lists and the actions to call; nothing is changed here.

const PLAIN := Color("#9aa3b5") ## cancel and back


static func _t(text: String) -> String:
	return TranslationServer.translate(text)


static func _cancel() -> Dictionary:
	return {"text": _t("CANCEL"), "color": PLAIN, "action": func(): pass}


static func gun(rules: ContentRules, money: int, buy: Callable) -> Array:
	var items := []
	for id in Businesses.shop_stock(rules):
		var price := Businesses.item_price(id)
		var label := _t(WeaponDef.get_def(id).display_name.to_upper() if WeaponDef.ids().has(id) else id.to_upper())
		items.append({"text": "%s  ·  $%d" % [label, price], "enabled": money >= price, "keep_open": true,
				"action": func(): buy.call(id)})
	return items


## The toy shop's groups; `open` gets (group, title).
static func toy_shop(rules: ContentRules, open: Callable) -> Array:
	var items := []
	for group in [["TOYS FOR SALE", "vehicles"], ["UPGRADES", "upgrades"], ["WEAPONS", "weapons"]]:
		var id: String = group[1]
		var title: String = group[0]
		if id == "weapons" and not rules.explosives_ok():
			continue
		# Deferred: this menu has to be gone before the next one opens.
		items.append({"text": _t(title), "action": func(): open.call_deferred(id, title)})
	items.append(_cancel())
	return items


static func toy_group(group: String, rules: ContentRules, owned: Array, money: int, buy: Callable, back: Callable) -> Array:
	var list: Array = ToyLoadout.vehicles() if group == "vehicles" \
			else ToyLoadout.parts().filter(func(p): return bool(p.get("weapon", false)) == (group == "weapons"))
	var items := []
	for d in list.filter(rules.toy_part_ok):
		var id := str(d["id"])
		var label := _t(str(d["name"]).to_upper())
		items.append({"text": "%s  ·  %s" % [label, _t("OWNED") if owned.has(id) else "$%d" % int(d["price"])],
				"enabled": ToyLoadout.can_buy(id, owned, money), "action": func(): buy.call(id)})
	items.append({"text": _t("BACK"), "color": PLAIN, "action": func(): back.call_deferred()})
	return items


static func dealer(vehicles: Array[VehicleDef], money: int, buy: Callable) -> Array:
	var items := []
	for v in vehicles:
		if v.price <= 0:
			continue
		var id := v.id
		items.append({"text": "%s  ·  $%d" % [_t(v.display_name.to_upper()), v.price], "enabled": money >= v.price,
				"keep_open": true, "action": func(): buy.call(id)})
	items.append(_cancel())
	return items


static func safehouse_sale(price: int, slots: int, money: int, buy: Callable) -> Array:
	return [{"text": _t("BUY  ·  $%d  ·  GARAGE FOR %d CARS") % [price, slots], "enabled": money >= price, "action": buy},
			_cancel()]


## A "TAKE OUT" line per car in the garage; `take` gets its index.
static func _stored(garage: Array, name_of: Callable, take: Callable) -> Array:
	var items := []
	for i in garage.size():
		var at: int = i
		items.append({"text": _t("TAKE OUT: %s") % _t(str(name_of.call(str(garage[i]["class"]))).to_upper()),
				"action": func(): take.call(at)})
	return items


static func safehouse(garage: Array, name_of: Callable, save: Callable, take: Callable, wardrobe: Callable) -> Array:
	var items := [{"text": "SAVE GAME", "color": Color("#ffd400"), "action": save}]
	items.append_array(_stored(garage, name_of, take))
	# Deferred: this menu has to be gone before the next screen opens.
	items.append({"text": _t("WARDROBE"), "color": Color("#ff4fd8"), "action": func(): wardrobe.call_deferred()})
	return items


static func garage(stored: Array, full: bool, name_of: Callable, store: Callable, take: Callable) -> Array:
	var items := [{"text": _t("GARAGE FULL") if full else _t("STORE CAR"), "enabled": not full, "action": store}]
	items.append_array(_stored(stored, name_of, take))
	items.append(_cancel())
	return items


static func upgrades(car: Car, money: int, fit: Callable) -> Array:
	var items := []
	for kind in Car.UPGRADES:
		var id: String = kind
		var u: Dictionary = Car.UPGRADES[id]
		var has := car.upgrades().has(id)
		items.append({"text": "%s  ·  %s" % [_t(u["name"]), _t("FITTED") if has else "$%d" % u["price"]],
				"enabled": not has and money >= int(u["price"]), "action": func(): fit.call(id)})
	return items
