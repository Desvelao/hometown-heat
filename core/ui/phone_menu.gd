class_name PhoneMenu
extends CanvasLayer
## The in-game phone: a home screen of apps (maps, jobs, missions, contacts, toys and, in debug builds, developer).
## An app is one entry in APPS plus a builder in core/ui/phone/ with `build(phone, col)` and, if its page shows
## something that moves, `refresh(phone)` (every frame). An app with pages of its own (the developer app's groups)
## has `back(phone) -> bool`: BACK and ESC ask it first, and go to the home screen only when it returns false. The
## title, BACK and CLOSE stay put; the page scrolls (TouchScroll) when it does not fit the screen. MAPS has no page:
## it opens the map.

signal picked(job_id: String)
signal packs_requested
signal generate_requested
signal map_requested
signal job_start_requested(job_id: String) ## the player is in the job's vehicle
signal job_find_requested(job_id: String) ## mark where the job's vehicle is
signal cancel_requested ## give up the running mission
signal toy_launch_requested(kind: String)
signal closed

const INK := Color("#111111")
const APPS: Array[Dictionary] = [
	{"id": "maps", "title": "MAPS", "color": Color("#1e90ff")},
	{"id": "jobs", "title": "JOBS", "color": Color("#7ed957"), "app": preload("res://core/ui/phone/jobs_app.gd")},
	{"id": "missions", "title": "MISSIONS", "color": Color("#ffd400"), "app": preload("res://core/ui/phone/missions_app.gd")},
	{"id": "contacts", "title": "CONTACTS", "color": Color("#ff9f1a"), "app": preload("res://core/ui/phone/contacts_app.gd")},
	{"id": "toys", "title": "TOYS", "color": Color("#ff4fd8"), "app": preload("res://core/ui/phone/toys_app.gd")},
	{"id": "stuck", "title": "STUCK", "color": Color("#ff2d55"), "app": preload("res://core/ui/phone/stuck_app.gd")},
	{"id": "dev", "title": "DEVELOPER", "color": Color("#8f5cff"), "app": preload("res://core/ui/phone/dev_app.gd")},
]

var pack: MissionPack
var progress: Progress
var busy := false ## a mission is running: jobs are greyed out
var city: CityPackage ## jobs it cannot host are left out
var scroll: TouchScroll
var show_jobs := false ## the vehicle jobs section (setting `vehicle_jobs`)
var current_job := "" ## the vehicle job the player's vehicle starts, "" when none
var toy_block: Callable ## (kind) -> why that toy cannot go out now, "" when it can
var status: Callable ## () -> the running mission (MissionDirector.status), {} when none
var world: Node ## the game scene, for the developer app
var developer := AppInfo.is_debug() ## the developer app is offered
var page := "" ## id of the open app, "" on the home screen
var _app: RefCounted ## the open app's builder
var _col: VBoxContainer
var _back: ComicButton
var _title: Label
var _close: ComicButton
var _margins := 0.0


func _init(p_pack: MissionPack, p_progress: Progress, p_city: CityPackage) -> void:
	city = p_city
	pack = p_pack
	progress = p_progress
	layer = 20


func _ready() -> void:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#2b2f3a")
	sb.border_color = INK
	sb.set_border_width_all(6)
	sb.corner_radius_top_left = 28
	sb.corner_radius_top_right = 28
	sb.corner_radius_bottom_left = 28
	sb.corner_radius_bottom_right = 28
	sb.shadow_color = INK
	sb.shadow_offset = Vector2(8, 8)
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 18
	sb.content_margin_bottom = 18
	_margins = sb.get_minimum_size().y
	panel.add_theme_stylebox_override("panel", sb)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(460, 0)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(panel)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 10)
	panel.add_child(outer)
	_title = Hud.comic_label(44, Color("#ffd400"), 8)
	outer.add_child(_title)
	scroll = TouchScroll.new()
	outer.add_child(scroll)
	_col = VBoxContainer.new()
	_col.add_theme_constant_override("separation", 10)
	_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_col)
	_back = ComicButton.new("BACK", Color("#9aa3b5"))
	_back.pressed.connect(func(): go_back.call_deferred())
	outer.add_child(_back)
	_close = ComicButton.new("CLOSE", Color("#ff2d55"))
	_close.text_color = Color.WHITE
	_close.pressed.connect(close)
	outer.add_child(_close)
	open_app(page)


## The apps on the home screen.
func apps() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for a in APPS:
		if a["id"] != "dev" or developer:
			out.append(a)
	return out


## Shows app `id`, "" the home screen. Buttons call it deferred: it removes the button that was pressed.
func open_app(id: String) -> void:
	if id == "maps":
		open_map()
		return
	page = id
	_app = null
	var title := "PHONE"
	for a in apps():
		if a["id"] == id:
			title = a["title"]
			_app = a["app"].new()
	if _app == null:
		page = ""
	_title.text = title
	_back.visible = page != ""
	rebuild()
	scroll.scroll_vertical = 0


## One step back: inside the app if it has pages of its own and is not on its first, else to the home screen.
func go_back() -> void:
	if _app != null and _app.has_method("back") and _app.back(self):
		return
	open_app("")


## Draws the open page again from its top (the app went to another of its pages).
func go_to_top() -> void:
	rebuild()
	scroll.scroll_vertical = 0


## Draws the open page again (something on it changed), where it was scrolled to.
func rebuild() -> void:
	for c in _col.get_children():
		_col.remove_child(c)
		c.queue_free()
	if _app == null:
		_build_home()
	else:
		_app.build(self, _col)
	_fit()
	_fit.call_deferred() # wrapped text knows its height once laid out
	ComicButton.focus_first.call_deferred(self)


func _build_home() -> void:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	_col.add_child(grid)
	for a in apps():
		var b := ComicButton.new(a["title"], a["color"])
		if a["id"] in ["maps", "dev"]:
			b.text_color = Color.WHITE
		b.custom_minimum_size.y = roundf(96 * Hud.text_scale)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var id: String = a["id"]
		b.pressed.connect(func(): open_app.call_deferred(id))
		grid.add_child(b)


## The page is as tall as its content, up to what the screen leaves after the title, buttons and margins.
func _fit() -> void:
	if not is_inside_tree():
		return
	var room := get_viewport().get_visible_rect().size.y - 48.0 - _margins \
			- _title.get_combined_minimum_size().y - _close.get_combined_minimum_size().y - 20.0
	if _back.visible:
		room -= _back.get_combined_minimum_size().y + 10.0
	scroll.custom_minimum_size.y = clampf(_col.get_combined_minimum_size().y, 120.0, maxf(room, 120.0))


func _process(_dt: float) -> void:
	if _app != null and _app.has_method("refresh"):
		_app.refresh(self)


## A heading or a line of text on a page.
static func line(col: Container, text: String, size: int = 26, color: Color = Color.WHITE) -> Label:
	var l := Hud.comic_label(size, color, 5)
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 400
	col.add_child(l)
	return l


## Closes the phone and asks for the map.
func open_map() -> void:
	close()
	map_requested.emit()


func close() -> void:
	closed.emit()
	queue_free()


func _unhandled_input(e: InputEvent) -> void:
	if is_queued_for_deletion():
		return
	if ComicButton.wake_focus(e, self):
		get_viewport().set_input_as_handled()
	elif e.is_action_pressed("phone"):
		close()
		get_viewport().set_input_as_handled()
	elif e.is_action_pressed("ui_cancel"):
		if page == "":
			close()
		else:
			go_back()
		get_viewport().set_input_as_handled()
