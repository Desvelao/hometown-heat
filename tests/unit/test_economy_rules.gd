extends "res://tests/test_case.gd"
## Economy (buying, winning, storing) and the shop menus' items.


func _progress(money: int) -> Progress:
	var p := Progress.new()
	p.persist = false
	p.money = money
	return p


func _car(price: int) -> VehicleDef:
	var d := VehicleDef.new()
	d.id = "sedan"
	d.price = price
	return d


func test_buying_a_car() -> void:
	var p := _progress(1000)
	eq(Economy.buy_car(p, _car(0), 2), "not_for_sale", "no price")
	eq(Economy.buy_car(p, null, 2), "not_for_sale", "no such class")
	eq(Economy.buy_car(p, _car(2000), 2), "money", "too dear")
	eq(Economy.buy_car(p, _car(400), 1), "", "bought")
	eq([p.money, p.garage.size()], [600, 1], "paid and stored")
	eq(Economy.buy_car(p, _car(400), 1), "full", "no room")
	eq(p.money, 600, "and nothing paid")


func test_storing_taking_and_winning() -> void:
	var p := _progress(0)
	check(not Economy.store_car(p, "sedan", Color.RED, [], 0), "no safehouse, no storing")
	Economy.win_car(p, _car(0))
	eq(p.garage.size(), 1, "but a prize is kept")
	eq(Economy.take_car(p, 3), {}, "nothing there")
	eq(Economy.take_car(p, 0)["class"], "sedan", "the prize comes out")
	check(Economy.store_car(p, "sports", Color.RED, ["engine"], 1), "stored")
	eq(p.garage[0], {"class": "sports", "color": "ff0000", "upgrades": ["engine"]}, "as it was")


func test_toys_and_characters() -> void:
	var p := _progress(1000)
	check(Economy.buy_toy(p, "rc"), "a toy")
	check(not Economy.buy_toy(p, "rc"), "once")
	eq(p.money, 600, "paid once")
	check(not Economy.choose_character(p, "nobody"), "no such character")


func test_menu_items() -> void:
	var bought: Array = []
	var items := ShopMenus.gun(ContentRules.full(), 250, func(id): bought.append(id))
	eq(items.size(), Businesses.shop_stock(ContentRules.full()).size(), "one line per item")
	items[0]["action"].call()
	eq(bought, ["pistol"], "the line buys its own item")
	check(items[0]["enabled"] and not items[1]["enabled"], "greyed when too dear")
	var taken: Array = []
	var garage := ShopMenus.garage([{"class": "sedan"}, {"class": "van"}], true, func(id): return id,
			func(): pass, func(i): taken.append(i))
	check(not garage[0]["enabled"], "full: no storing")
	garage[2]["action"].call()
	eq(taken, [1], "each car's line takes that car")


func test_place_prompts() -> void:
	eq(Businesses.prompt("gun", true)[0], "%s: WEAPON SHOP", "a weapon shop")
	eq(Businesses.prompt("gun", false)[0], "%s: SHOP", "just a shop without real weapons")
	eq(Businesses.prompt("toy", true)[1], "TAP ENTER: TOY SHOP", "touch wording")
