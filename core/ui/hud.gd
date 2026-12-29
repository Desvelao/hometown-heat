class_name Hud
extends CanvasLayer
## Driving HUD in the comic style: speed in big Bangers yellow with a black stroke and hard shadow, the
## vehicle on a tilted white card, a toast for short messages, the minimap, GPS arrows and the map data credit.

const FONT := preload("res://assets/fonts/Bangers-Regular.ttf")
const INK := Color("#111111")
## Text size setting (GameSettings.TEXT_SCALE): every comic label and button is scaled by it.
static var text_scale := 1.0

var car: Car ## null on foot
var ped: Pedestrian ## the player on foot (health, armour, weapon)
var on_foot_label := "ON FOOT"
## Map data credit ("© OpenStreetMap contributors"), required by the ODbL wherever a generated city is shown.
var attribution := "":
	set(v):
		attribution = v
		if _credit != null:
			_credit.text = v
var _speed: Label
var _vehicle: Label
var _card: PanelContainer
var _drift: Label
var _fps: Label
var _credit: Label
var _toast: Label
var _toast_time := 0.0
var _hint: Label
var _caption: Label ## sound subtitles ([SIRENS]) and radio tracks
var _caption_time := 0.0
var _tip: PanelContainer
var _tip_label: Label
var _tip_time := 0.0
var _tips: Array[String] = [] ## waiting their turn
var _tip_seconds := 6.0
var _stars: StarsDisplay
var _money: Label
var _clock: Label
var _weather: Label ## weather under the clock (empty when clear)
var _street: Label ## current street name (setting `street_names`)
var _big: Label
var _health: ProgressBar
var _objective: Label
var _arrow: Control
var _big_time := 0.0
var camera: Camera3D ## for the objective arrow
var target = null ## Vector3 the arrow points at, or null
var mark = null ## Vector3 the player marked on the phone's map (the GPS arrow), or null
var search = null ## Vector2 centre of the police search zone, or null
var search_radius := 0.0
var search_seen := false
var route := PackedVector2Array() ## the GPS route to `mark`, for the minimap
var places: Array = [] ## places worth knowing, for the minimap (the scene refreshes them)
var minimap: Minimap
## The city texture both maps draw (built by the scene once per city).
var map_texture: MapTexture


## A font size with the text size setting applied.
static func scaled(size: int) -> int:
	return roundi(size * text_scale)


## Applies the text size setting to labels and buttons made from now on (menus rebuild at once).
static func apply_settings(s: GameSettings) -> void:
	text_scale = float(GameSettings.TEXT_SCALE.get(str(s.get_value("text_size")), 1.0))


## The text size setting changed: the labels already made follow it.
func restyle() -> void:
	for l: Label in find_children("*", "Label", true, false): # false: made in code, so without an owner
		if l.has_meta("base_size"):
			l.add_theme_font_size_override("font_size", scaled(int(l.get_meta("base_size"))))
			l.reset_size()
	if _tip_label != null:
		_tip_label.custom_minimum_size.x = 420 * text_scale


static func comic_label(size: int, color: Color, stroke: int = 8) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", FONT)
	l.add_theme_font_size_override("font_size", scaled(size))
	l.set_meta("base_size", size) # restyle() re-applies the text size setting from it
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", INK)
	l.add_theme_constant_override("outline_size", stroke)
	l.add_theme_color_override("font_shadow_color", INK)
	l.add_theme_constant_override("shadow_offset_x", 4)
	l.add_theme_constant_override("shadow_offset_y", 4)
	return l


func _ready() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	margin.position = Vector2(20, 14)
	add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	margin.add_child(box)

	_card = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color.WHITE
	sb.border_color = INK
	sb.set_border_width_all(4)
	sb.shadow_color = INK
	sb.shadow_offset = Vector2(5, 5)
	sb.shadow_size = 0
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	_card.add_theme_stylebox_override("panel", sb)
	_card.rotation_degrees = -4.0
	_vehicle = Label.new()
	_vehicle.add_theme_font_override("font", FONT)
	_vehicle.add_theme_font_size_override("font_size", scaled(30))
	_vehicle.set_meta("base_size", 30)
	_vehicle.add_theme_color_override("font_color", INK)
	_card.add_child(_vehicle)
	_card.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	box.add_child(_card)

	_health = ProgressBar.new()
	_health.custom_minimum_size = Vector2(150, 14)
	_health.show_percentage = false
	_health.max_value = 1.0
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color.WHITE
	bg.border_color = INK
	bg.set_border_width_all(3)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color("#7ed957")
	_health.add_theme_stylebox_override("background", bg)
	_health.add_theme_stylebox_override("fill", fill)
	_health.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	box.add_child(_health)

	_speed = comic_label(64, Color("#ffd400"), 10)
	box.add_child(_speed)
	_drift = comic_label(40, Color("#ff2d55"))
	_drift.text = "DRIFT!"
	_drift.rotation_degrees = -6.0
	box.add_child(_drift)
	_fps = comic_label(20, Color.WHITE, 5)
	box.add_child(_fps)
	_tip = _make_tip()
	box.add_child(_tip)

	_toast = comic_label(44, Color.WHITE, 10)
	_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_toast.position.y += 120 # under the objective line
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.visible = false
	add_child(_toast)

	_stars = StarsDisplay.new()
	_stars.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_stars.position = Vector2(-5 * 46 - 24, 18)
	add_child(_stars)

	_money = comic_label(44, Color("#7ed957"), 9)
	_money.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_money.position = Vector2(-5 * 46 - 24, 66)
	_money.custom_minimum_size.x = 5 * 46
	_money.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_money)

	_clock = comic_label(30, Color.WHITE, 7)
	_clock.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_clock.position = Vector2(-5 * 46 - 24, 116)
	_clock.custom_minimum_size.x = 5 * 46
	_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_clock)
	_weather = comic_label(22, Color("#bfe3ff"), 6)
	_weather.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_weather.position = Vector2(-5 * 46 - 24, 150)
	_weather.custom_minimum_size.x = 5 * 46
	_weather.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_weather)
	_street = comic_label(24, Color("#f4f1e8"), 6)
	_street.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_street.visible = false
	add_child(_street)

	_big = comic_label(150, Color("#ff2d55"), 22)
	_big.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_big.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_big.grow_vertical = Control.GROW_DIRECTION_BOTH
	_big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_big.rotation_degrees = -6.0
	_big.visible = false
	add_child(_big)

	_objective = comic_label(34, Color.WHITE, 8)
	_objective.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_objective.position.y += 18
	_objective.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_objective.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_objective)
	_arrow = Control.new()
	_arrow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_arrow.draw.connect(_draw_arrow)
	add_child(_arrow)

	map_texture = MapTexture.new()
	map_texture.name = "MapTexture"
	add_child(map_texture)
	minimap = Minimap.new()
	minimap.name = "Minimap"
	minimap.tex = map_texture
	add_child(minimap)

	_hint = comic_label(32, Color.WHITE, 8)
	_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_hint.position.y -= 70
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_hint)

	_caption = comic_label(26, Color("#c9f0ff"), 6)
	_caption.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_caption.position.y -= 120
	_caption.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.visible = false
	add_child(_caption)

	_credit = Label.new()
	_credit.text = attribution
	_credit.add_theme_font_size_override("font_size", 14)
	_credit.add_theme_color_override("font_outline_color", INK)
	_credit.add_theme_constant_override("outline_size", 4)
	_credit.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_credit.position += Vector2(12, -8)
	add_child(_credit)


func set_street(text: String) -> void:
	if _street != null:
		_street.text = text
		_street.visible = text != ""
		_place_street()


## Centred on top of the minimap (kept on screen), clear of the touch buttons.
func _place_street() -> void:
	if minimap == null or _street.text == "":
		return
	var vs := _street.get_viewport().get_visible_rect().size
	var s := _street.get_minimum_size()
	_street.size = s
	_street.position = Vector2(clampf(minimap.position.x + minimap.size.x / 2.0 - s.x / 2.0, 8.0, maxf(8.0, vs.x - s.x - 8.0)),
			minimap.position.y - s.y - 4.0)



func set_weather(text: String) -> void:
	if _weather != null:
		_weather.text = text


func set_clock(text: String) -> void:
	if _clock != null:
		_clock.text = text


func set_money(amount: int) -> void:
	if _money != null:
		_money.text = "$%s" % _thousands(amount)


static func _thousands(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out


## A huge comic word across the screen (BUSTED!, WASTED!); "" hides it.
func big(text: String) -> void:
	if _big != null:
		_big.text = text
		_big.visible = text != ""


## big() for `seconds`, then gone (MISSION PASSED!, MISSION FAILED).
func flash(text: String, seconds: float = 3.0) -> void:
	big(text)
	_big_time = seconds


## The current objective, with a timer when `seconds_left` >= 0; "" hides it.
func objective(text: String, seconds_left: float = -1.0) -> void:
	if _objective == null:
		return
	if text == "":
		_objective.text = ""
		return
	var t := ""
	if seconds_left >= 0.0:
		var s := int(ceil(seconds_left))
		t = "   %d:%02d" % [s / 60, s % 60]
	_objective.text = tr(text).to_upper() + t
	_objective.add_theme_color_override("font_color", Color("#ff2d55") if seconds_left >= 0.0 and seconds_left < 10.0 else Color.WHITE)


func objective_text() -> String:
	return _objective.text if _objective != null else ""


## Arrows at the screen edge pointing at the mission `target` (yellow) and the marked spot (magenta) when
## they are off screen; bouncing ones over them when on screen.
func _draw_arrow() -> void:
	if camera == null or not camera.is_inside_tree():
		return
	if mark != null:
		_draw_pointer(mark, Minimap.MARK)
	if target != null:
		_draw_pointer(target, Minimap.TARGET)


func _draw_pointer(at: Vector3, color: Color) -> void:
	var vs := _arrow.size
	var t3: Vector3 = at + Vector3.UP * 3.0
	var behind := camera.is_position_behind(t3)
	var p := camera.unproject_position(t3)
	var center := vs / 2.0
	var margin := 60.0
	var on_screen := not behind and p.x > margin and p.y > margin and p.x < vs.x - margin and p.y < vs.y - margin
	var dir := (p - center).normalized() if not behind else (center - p).normalized()
	var tip := p + Vector2(0, -20 - 8 * sin(Time.get_ticks_msec() / 150.0)) if on_screen else center + dir * (minf(vs.x, vs.y) / 2.0 - margin)
	var point_dir := Vector2.DOWN if on_screen else dir
	var side := point_dir.orthogonal()
	var pts := PackedVector2Array([tip + point_dir * 26, tip - point_dir * 18 + side * 22, tip - point_dir * 18 - side * 22])
	var shadow := PackedVector2Array()
	for q in pts:
		shadow.append(q + Vector2(5, 5))
	_arrow.draw_colored_polygon(shadow, INK)
	_arrow.draw_colored_polygon(pts, color)
	pts.append(pts[0])
	_arrow.draw_polyline(pts, INK, 5.0)


func big_text() -> String:
	return _big.text if _big != null and _big.visible else ""


func set_stars(n: int) -> void:
	if _stars != null:
		_stars.stars = n


func stars() -> int:
	return _stars.stars if _stars != null else 0


## A first-time hint (Tutorial) on a white card under the speed for `seconds`; others wait their turn.
func tip(text: String, seconds: float = 6.0) -> void:
	if text == "":
		return
	_tips.append(text)
	_tip_seconds = seconds
	if _tip_time <= 0.0:
		_next_tip()


func tip_text() -> String:
	return _tip_label.text if _tip != null and _tip.visible else ""


func _next_tip() -> void:
	if _tip == null:
		return
	if _tips.is_empty():
		_tip.visible = false
		return
	_tip_label.text = _tips.pop_front()
	_tip.visible = true
	_tip_time = _tip_seconds


func _make_tip() -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#fff6d0")
	sb.border_color = INK
	sb.set_border_width_all(4)
	sb.shadow_color = INK
	sb.shadow_offset = Vector2(5, 5)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size.x = 300
	p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.visible = false
	_tip_label = Label.new()
	_tip_label.add_theme_font_override("font", FONT)
	_tip_label.add_theme_font_size_override("font_size", scaled(26))
	_tip_label.set_meta("base_size", 26)
	_tip_label.add_theme_color_override("font_color", INK)
	_tip_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tip_label.custom_minimum_size.x = 420 * text_scale
	p.add_child(_tip_label)
	return p


## A subtitle above the hint line for `seconds` (sounds, radio tracks); a newer one replaces it.
func caption(text: String, seconds: float = 3.0) -> void:
	if _caption == null or text == "":
		return
	_caption.text = text
	_caption.visible = true
	_caption_time = seconds


func caption_text() -> String:
	return _caption.text if _caption != null and _caption.visible else ""


## A standing hint at the bottom ("F: ENTER CAR"); "" hides it.
func hint(text: String) -> void:
	if _hint != null:
		_hint.text = text


## A short centred message (quality changes, later mission text).
func toast(text: String, seconds: float = 1.5) -> void:
	if _toast == null:
		return
	_toast.text = text
	_toast.visible = true
	_toast_time = seconds


func _process(dt: float) -> void:
	if _big_time > 0.0:
		_big_time -= dt
		if _big_time <= 0.0:
			big("")
	if _arrow != null:
		_arrow.queue_redraw()
	if minimap != null:
		minimap.body = car if car != null else ped
		minimap.target = target
		minimap.mark = mark
		minimap.route = route
		minimap.places = places
		minimap.search_centre = search
		minimap.search_radius = search_radius
		minimap.searching_seen = search_seen
	if _caption_time > 0.0:
		_caption_time -= dt
		_caption.visible = _caption_time > 0.0
	if _tip_time > 0.0:
		_tip_time -= dt
		if _tip_time <= 0.0:
			_next_tip()
	if _toast_time > 0.0:
		_toast_time -= dt
		_toast.visible = _toast_time > 0.0
	_fps.visible = AppInfo.is_debug()
	_fps.text = "%d FPS" % Engine.get_frames_per_second()
	if car == null or car.def == null:
		_card.visible = false
		_drift.visible = false
		_speed.text = on_foot_label
		_health.visible = ped != null
		if ped != null:
			_health.value = clampf(ped.health / 100.0, 0.0, 1.0)
			var f := _health.get_theme_stylebox("fill") as StyleBoxFlat
			f.bg_color = Color("#1e90ff") if ped.armour > 0.0 else Color("#ff2d55")
			var w := ped.arsenal.weapon()
			_speed.text = tr(w.display_name.to_upper()) + ("" if w.ammo < 0 else "  %d" % ped.arsenal.rounds())
		return
	_card.visible = true
	_health.visible = true
	_health.value = car.condition()
	var fill := _health.get_theme_stylebox("fill") as StyleBoxFlat
	fill.bg_color = Color("#7ed957") if car.condition() > 0.5 else (Color("#ffd400") if car.condition() > 0.2 else Color("#ff2d55"))
	_speed.text = tr("%d KM/H") % roundi(car.speed_kmh())
	_vehicle.text = tr(car.def.display_name.to_upper())
	_drift.visible = car.model.is_drifting()
	_fps.visible = AppInfo.is_debug()
	_fps.text = "%d FPS" % Engine.get_frames_per_second()
