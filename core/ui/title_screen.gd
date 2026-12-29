extends Control
## Title screen: the game's name, PLAY, the city to play (with its map credit), SETTINGS, PACKS, CREDITS and QUIT
## on PC, with the build's version in the corner. Keys: Enter play, Left/Right city, C credits, Esc quit.

const GAME := "res://scenes/test_drive.tscn"
const CREDITS := "res://scenes/credits.tscn"
const INK := Color("#111111")

var settings := GameSettings.game()
var cities: Array[String] = []
var index := 0
var _city: ComicButton
var _credit: Label
var _version: Label
var settings_menu: SettingsMenu
var age_menu: MenuPanel
var packs_screen: PacksScreen
var _loading: LoadingScreen


func _ready() -> void:
	settings.load_file()
	GameSettings.apply_language(settings)
	Hud.apply_settings(settings)
	PropField.enabled = bool(settings.get_value("breakable_props"))
	InputSetup.ensure_actions(settings.get_value("bindings"))
	add_child(Sfx.new()) # button clicks
	Sfx.apply_settings(settings)
	Packs.rescan() # packs may have been copied in since the game was last here
	cities = Packs.city_ids()
	index = maxi(0, cities.find(str(settings.get_value("city"))))
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color("#1b2a4a")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var dots := Control.new()
	dots.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dots.draw.connect(func():
		for x in range(0, int(dots.size.x), 18):
			for y in range(0, int(dots.size.y), 18):
				dots.draw_circle(Vector2(x + (9 if (y / 18) % 2 == 1 else 0), y), 3.0, Color(0.37, 0.83, 1.0, 0.22)))
	add_child(dots)
	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	col.grow_horizontal = Control.GROW_DIRECTION_BOTH
	col.grow_vertical = Control.GROW_DIRECTION_BOTH
	col.custom_minimum_size = Vector2(560, 0)
	col.add_theme_constant_override("separation", 14)
	add_child(col)
	col.add_child(TitleLogo.new())
	col.add_child(_button("PLAY", Color("#2fb45a"), play))
	_city = _button("", Color.WHITE, next_city)
	col.add_child(_city)
	_credit = Label.new()
	_credit.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_credit.add_theme_color_override("font_color", Color("#cfe6ff"))
	col.add_child(_credit)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	col.add_child(row)
	for spec in [["SETTINGS", Color("#ff9f1a"), open_settings], ["PACKS", Color("#8f5cff"), open_packs],
			["CREDITS", Color("#1e90ff"), func(): get_tree().change_scene_to_file(CREDITS)]]:
		var b := _button(spec[0], spec[1], spec[2])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(b)
	if not OS.has_feature("mobile"):
		col.add_child(_button("QUIT", Color("#ff2d55"), func(): get_tree().quit()))
	_version = Label.new()
	_version.text = "v%s" % AppInfo.version()
	_version.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_version.add_theme_font_size_override("font_size", Hud.scaled(20))
	_version.add_theme_color_override("font_color", Color("#cfe6ff"))
	_version.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 16)
	_version.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_version.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_version)
	_show_city()
	ComicButton.focus_first.call_deferred(col)
	if not settings.get_value("content_chosen") and not ContentRules.locked():
		ask_age.call_deferred()


## First run: "who is playing?". Younger players get a gentler game (ContentRules); asked once, changed later in
## SETTINGS > PLAYER AGE (the parent PIN guards the way up).
func ask_age() -> void:
	if age_menu != null:
		return
	var items := []
	for id in ContentRules.profile_ids():
		var pid: String = id
		items.append({"text": tr(ContentRules.profile_label(pid)), "color": Color("#ffd400") if pid == "full" else Color("#7ed957"),
				"action": func(): choose_age(pid)})
	age_menu = MenuPanel.new(tr("WHO IS PLAYING?"), items)
	age_menu.closed.connect(func(): age_menu = null)
	add_child(age_menu)


## Keeps the player's age. A restricted one needs a parent PIN first, typed twice, so a child cannot choose the
## PIN later and undo it; backing out of the keypad asks the age again.
func choose_age(id: String) -> void:
	if not ParentGate.restricts(ContentRules.preset(id)) or ParentGate.from_settings(settings).has_code():
		_keep_age(id)
		return
	open_settings()
	settings_menu.gate_only = true
	settings_menu.closed.connect(func():
		if not settings.get_value("content_chosen"):
			ask_age.call_deferred())
	settings_menu.open_gate(func():
		_keep_age(id)
		settings_menu.close(), "set")


func _keep_age(id: String) -> void:
	ContentRules.apply_profile(settings, id)
	settings.set_value("content_chosen", true)
	settings.save()


func open_settings() -> void:
	if settings_menu != null:
		return
	settings_menu = SettingsMenu.new(settings)
	settings_menu.offers_preview = OS.is_debug_build()
	var resized := [false]
	settings_menu.changed.connect(func(key: String):
		if key == "language":
			_show_city() # text already translated does not follow by itself
		elif key == "text_size":
			resized[0] = true)
	settings_menu.closed.connect(func():
		settings_menu = null
		if resized[0] and get_tree().current_scene == self:
			get_tree().reload_current_scene.call_deferred()) # button sizes are fixed when made
	add_child(settings_menu)


func open_packs() -> void:
	if packs_screen != null:
		return
	packs_screen = PacksScreen.new()
	packs_screen.rescanned.connect(func():
		var was := city_id()
		cities = Packs.city_ids()
		index = maxi(0, cities.find(was))
		_show_city())
	packs_screen.closed.connect(func(): packs_screen = null)
	add_child(packs_screen)


func _button(text: String, color: Color, action: Callable) -> ComicButton:
	var b := ComicButton.new(text, color)
	b.font_size = 36
	b.custom_minimum_size.y = 70
	b.pressed.connect(action)
	return b


func city_id() -> String:
	return cities[index] if not cities.is_empty() else Packs.DEFAULT_CITY


func next_city(step: int = 1) -> void:
	if cities.is_empty():
		return
	index = (index + step + cities.size()) % cities.size()
	_show_city()


func _show_city() -> void:
	var pkg := Packs.load_city(city_id())
	_city.text = tr("CITY:  %s   ▶") % pkg.city_name().to_upper()
	_city.queue_redraw()
	_credit.text = pkg.attribution()


func play() -> void:
	if _loading != null:
		return
	settings.set_value("city", city_id())
	settings.save()
	_loading = LoadingScreen.new()
	get_tree().root.add_child(_loading)
	_loading.change_scene(GAME)


func _unhandled_input(e: InputEvent) -> void:
	if settings_menu != null or packs_screen != null or _loading != null or age_menu != null:
		return
	if e.is_action_pressed("ui_accept"):
		play()
	elif e.is_action_pressed("ui_right"):
		next_city(1)
	elif e.is_action_pressed("ui_left"):
		next_city(-1)
	elif e is InputEventKey and e.pressed and e.keycode == KEY_C:
		get_tree().change_scene_to_file(CREDITS)
	elif e.is_action_pressed("ui_cancel") and not OS.has_feature("mobile"):
		get_tree().quit()
