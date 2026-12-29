extends RefCounted
## The phone's DEVELOPER app (debug builds only, English only): start missions, jobs and street events, spawn cars and
## set up the player and the world. Its first page is a menu of groups; each opens a page of its own (MISSIONS one
## per storyline), and BACK goes up a page (PhoneMenu calls back()). The actions are in core/dev/dev_tools.gd.

const COLOR := Color("#8f5cff")
const SMALL := 17 ## font of the narrow buttons (six to a row, vehicle names)
const SHORT := 46.0 ## height of PLAYER's buttons (58 elsewhere): its six rows fit without scrolling


## Where the app is: [] the menu of groups, [group] a group's page, ["missions", storyline index] a storyline.
var path: Array[String] = []


func build(phone: PhoneMenu, col: VBoxContainer) -> void:
	var w := phone.world
	if w == null:
		return
	if path.is_empty():
		_build_menu(phone, col, w)
		return
	PhoneMenu.line(col, _group_title(path[0]), 30, Color("#ffd400"))
	match path[0]:
		"player":
			_build_player(phone, col, w)
		"vehicles":
			_build_vehicles(phone, col, w)
		"world":
			_build_world(phone, col, w)
		"jobs":
			_build_jobs(phone, col, w)
		"events":
			_build_events(phone, col, w)
		"missions":
			_build_missions(phone, col, w)


## Goes to a group's page (or, in MISSIONS, a storyline's).
func open_group(phone: PhoneMenu, id: String) -> void:
	path.append(id)
	phone.go_to_top()


## BACK and ESC: up one page inside the app; false on the menu (the phone goes home).
func back(phone: PhoneMenu) -> bool:
	if path.is_empty():
		return false
	path.pop_back()
	phone.go_to_top()
	return true


const GROUPS := [["player", "PLAYER"], ["vehicles", "VEHICLES"], ["world", "WORLD"], ["jobs", "VEHICLE JOBS"],
		["events", "STREET EVENTS"], ["missions", "MISSIONS"]]


static func _group_title(id: String) -> String:
	for g in GROUPS:
		if g[0] == id:
			return g[1]
	return id.to_upper()


## The groups, each button with a short status of what it changes.
func _build_menu(phone: PhoneMenu, col: VBoxContainer, w: Node) -> void:
	var grid := _grid(col, 1)
	var status := {
		"player": "$%d · %d★" % [w.money, w.wanted.stars],
		"vehicles": w.car.def.display_name.to_upper() if w.car != null else "ON FOOT",
		"world": "%s %s" % [w.weather.kind.to_upper(), w.clock.clock_text()],
		"jobs": str(VehicleJobs.all().size()),
		"events": w.street_events.current().to_upper().replace("_", " ") if w.street_events.running() else "NONE",
		"missions": str(DevTools.missions(w).size()),
	}
	for g in GROUPS:
		var id: String = g[0]
		_button(grid, "%s  ·  %s" % [g[1], status.get(id, "")], func(): open_group(phone, id))


## One status line and no headings, so the page fits without scrolling: health and shield, stars, money, weapons.
func _build_player(phone: PhoneMenu, col: VBoxContainer, w: Node) -> void:
	PhoneMenu.line(col, "HP %d  ·  SHIELD %d  ·  %d★  ·  $%d" % [roundi(w.ped.health), roundi(w.ped.armour), w.wanted.stars, w.money])
	var health := _grid(col, 3)
	for v in [100, 50, 10]:
		_action(phone, health, "HP %d" % v, func(): DevTools.set_health(w, v))
	for v in [100, 50, 0]:
		_action(phone, health, "SHIELD %d" % v, func(): DevTools.set_armour(w, v))

	var stars := _grid(col, 6)
	for n in 6:
		_action(phone, stars, "%d★" % n, func(): DevTools.set_stars(w, n), SMALL)

	var money := _grid(col, 3)
	_action(phone, money, "+$1000", func(): DevTools.add_money(w, 1000))
	_action(phone, money, "+$10000", func(): DevTools.add_money(w, 10000))
	_action(phone, money, "$0", func(): DevTools.add_money(w, -w.money))

	var weapons := _grid(col, 3)
	for id in WeaponDef.ids():
		if id != "fist":
			_action(phone, weapons, str(id).to_upper(), func(): DevTools.give_weapon(w, id))
	_action(phone, weapons, "NO WEAPONS", func(): DevTools.remove_weapons(w))
	for grid in [health, stars, money, weapons]:
		for b: Control in grid.get_children():
			b.custom_minimum_size.y = roundf(SHORT * Hud.text_scale)


func _build_vehicles(phone: PhoneMenu, col: VBoxContainer, w: Node) -> void:
	var cars := _grid(col, 3)
	for def in w.vehicles:
		var id: String = def.id
		_button(cars, def.display_name.to_upper(), func():
			phone.close()
			DevTools.spawn_car(w, id), SMALL)
	_action(phone, cars, "REPAIR MINE", func(): DevTools.repair_car(w), SMALL)


func _build_world(phone: PhoneMenu, col: VBoxContainer, w: Node) -> void:
	PhoneMenu.line(col, "CITY: %s" % w.city.city_name().to_upper())
	if Packs.city_ids().size() > 1:
		_button(_grid(col, 1), "NEXT CITY", func():
			phone.close()
			w.next_city())
	PhoneMenu.line(col, "WEATHER: %s" % w.weather.kind.to_upper())
	if not w.settings.get_value("weather"):
		PhoneMenu.line(col, "WEATHER IS OFF IN SETTINGS", 20, Color("#ff9f1a"))
	var weather := _grid(col, 3)
	for kind in Weather.KINDS:
		_action(phone, weather, str(kind).to_upper(), func(): DevTools.set_weather(w, kind))

	PhoneMenu.line(col, "TIME: %s" % w.clock.clock_text())
	var time := _grid(col, 3)
	for h in [6, 12, 19, 0]:
		_action(phone, time, "%02d:00" % h, func(): DevTools.set_hour(w, h))
	_action(phone, time, "+1 H", func(): DevTools.set_hour(w, w.clock.hour + 1.0))


func _build_jobs(phone: PhoneMenu, col: VBoxContainer, w: Node) -> void:
	var jobs := _grid(col, 2)
	for job in VehicleJobs.all():
		var id := str(job["id"])
		var lv := VehicleJobs.level(job, w.progress.job_rounds(id))
		_button(jobs, "%s · LV %d" % [str(job["title"]).to_upper(), lv], func():
			phone.close()
			var err := DevTools.start_job(w, id)
			if err != "":
				w.hud.toast(err, 2.0))


func _build_events(phone: PhoneMenu, col: VBoxContainer, w: Node) -> void:
	PhoneMenu.line(col, "RUNNING: %s" % (w.street_events.current().to_upper() if w.street_events.running() else "NONE"))
	var events := _grid(col, 2)
	for id in EventRules.ids():
		if not EventRules.def(id).get("replacement", false):
			_button(events, str(id).to_upper().replace("_", " "), func():
				phone.close()
				DevTools.start_event(w, id))
	_action(phone, events, "END EVENT", func(): w.street_events.stop())


## MISSIONS: a button per storyline; a storyline's page lists its missions in unlock order.
func _build_missions(phone: PhoneMenu, col: VBoxContainer, w: Node) -> void:
	var stories := DevTools.storylines(w)
	if path.size() < 2:
		var grid := _grid(col, 1)
		for i in stories.size():
			var story: Dictionary = stories[i]
			var key := str(i)
			var b := _button(grid, "%s  ·  %d" % [str(story["title"]).to_upper(), story["missions"].size()],
					func(): open_group(phone, key))
			b.color = story["color"]
		if stories.is_empty():
			PhoneMenu.line(col, "NO MISSIONS HERE")
		return
	var story: Dictionary = stories[int(path[1])] if int(path[1]) < stories.size() else {"title": "?", "missions": []}
	PhoneMenu.line(col, str(story["title"]).to_upper(), 24, story.get("color", Color.WHITE))
	var n := 0
	for m in story["missions"]:
		n += 1
		var id := str(m["id"])
		_button(col, "%d · %s" % [n, str(m.get("title", id)).to_upper()], func():
			phone.close()
			DevTools.start_mission(w, id))


func _grid(col: VBoxContainer, columns: int) -> GridContainer:
	var g := GridContainer.new()
	g.columns = columns
	g.add_theme_constant_override("h_separation", 8)
	g.add_theme_constant_override("v_separation", 8)
	col.add_child(g)
	return g


func _button(to: Container, text: String, action: Callable, font := 22) -> ComicButton:
	var b := ComicButton.new(text, COLOR)
	b.text_color = Color.WHITE
	b.font_size = font
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(action)
	to.add_child(b)
	return b


## A button that leaves the page open, showing the new values.
func _action(phone: PhoneMenu, to: Container, text: String, action: Callable, font := 22) -> void:
	_button(to, text, func():
		action.call()
		phone.rebuild.call_deferred(), font)
