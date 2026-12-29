class_name MapScreen
extends CanvasLayer
## The phone's map: the whole city with the player, the mission target, the places worth knowing and the
## marked spot. Tap (or click) the map to mark a spot for the GPS; tap the mark again or CLEAR MARK to
## remove it. The scene snaps the mark to a road and keeps it (`marked`, `cleared`).

signal marked(at: Vector3)
signal cleared
signal closed

const INK := Color("#111111")
const TAP_CLEAR_PX := 26.0

var map: CityMap
var tex: MapTexture
var body: Node3D
var target = null ## Vector3 or null
var mark = null ## Vector3 or null
var route := PackedVector2Array()
var show_names := false ## street names along the roads (setting `street_names`)
var places: Array = [] ## [{position: Vector3, color: Color, letter: String}]
var view: Control
var _clear: ComicButton


func _init(p_map: CityMap, p_tex: MapTexture) -> void:
	map = p_map
	tex = p_tex
	layer = 20


func _ready() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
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
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 12
	sb.content_margin_bottom = 14
	panel.add_theme_stylebox_override("panel", sb)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.offset_left = 40
	panel.offset_top = 24
	panel.offset_right = -40
	panel.offset_bottom = -24
	add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	panel.add_child(col)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)
	col.add_child(head)
	var title := Hud.comic_label(40, Color("#ffd400"), 8)
	title.text = "MAP"
	head.add_child(title)
	var tip := Hud.comic_label(24, Color.WHITE, 5)
	tip.text = "TAP TO MARK A SPOT"
	tip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(tip)
	_clear = ComicButton.new("CLEAR MARK", Color("#ff4fd8"))
	_clear.custom_minimum_size.x = 230
	_clear.pressed.connect(clear_mark)
	head.add_child(_clear)
	var close_b := ComicButton.new("CLOSE", Color("#ff2d55"))
	close_b.text_color = Color.WHITE
	close_b.custom_minimum_size.x = 150
	close_b.pressed.connect(close)
	head.add_child(close_b)
	view = Control.new()
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.clip_contents = true
	view.draw.connect(_draw_view)
	view.gui_input.connect(_on_view_input)
	col.add_child(view)
	var legend := Hud.comic_label(20, Color.WHITE, 4)
	legend.text = CityMap.legend()
	legend.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	legend.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(legend)
	_clear.visible = mark != null
	ComicButton.focus_first.call_deferred(self)


func _process(_dt: float) -> void:
	if view != null:
		view.queue_redraw()


## The view's rectangle the city is fitted into (in the view's own coordinates).
func view_rect() -> Rect2:
	return Rect2(Vector2.ZERO, view.size if view != null else Vector2.ZERO)


## A tap on the map at `p` (view coordinates): on the mark clears it, elsewhere marks the spot.
func tap(p: Vector2) -> void:
	if map == null or view_rect().size.x <= 0.0:
		return
	if mark != null and map.to_map(mark, view_rect()).distance_to(p) <= TAP_CLEAR_PX:
		clear_mark()
		return
	marked.emit(map.to_world(p, view_rect()))


## Called back by the scene with the snapped spot.
func show_mark(at) -> void:
	mark = at
	if _clear != null:
		_clear.visible = mark != null


func clear_mark() -> void:
	show_mark(null)
	route = PackedVector2Array()
	cleared.emit()


func close() -> void:
	closed.emit()
	queue_free()


func _on_view_input(e: InputEvent) -> void:
	# The project turns mouse clicks into touches: one handler for both.
	if e is InputEventScreenTouch and e.pressed:
		tap(e.position)
		view.accept_event()


func _unhandled_input(e: InputEvent) -> void:
	if ComicButton.wake_focus(e, self):
		get_viewport().set_input_as_handled()
	elif e.is_action_pressed("phone") or e.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


## Names on the longest piece of each street, skipping streets too short on screen for their text and labels
## that would sit on one already drawn.
func _draw_street_names(origin: Vector2, k: float, font: Font) -> void:
	var size := 16
	var taken: Array[Rect2] = []
	var labels := map.street_labels().duplicate()
	labels.sort_custom(func(a, b): return a["length"] > b["length"])
	for l in labels:
		var text: String = l["name"]
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		if l["length"] * k < w + 10.0:
			continue
		var at: Vector2 = origin + (l["position"] - map.bounds.position) * k
		var box := Rect2(at - Vector2(w, w) / 2.0, Vector2(w, w))
		if taken.any(func(t): return t.intersects(box)):
			continue
		taken.append(box)
		view.draw_set_transform(at, l["angle"])
		view.draw_string_outline(font, Vector2(-w / 2.0, 5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 6, INK)
		view.draw_string(font, Vector2(-w / 2.0, 5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color.WHITE)
		view.draw_set_transform(Vector2.ZERO)


func _draw_view() -> void:
	if map == null:
		return
	var rect := view_rect()
	var fit := map.fit_rect(rect)
	view.draw_rect(rect, MapTexture.GROUND)
	if tex != null and tex.map != null:
		view.draw_texture_rect_region(tex.get_texture(), fit, tex.city_region())
	view.draw_rect(fit.grow(2.0), INK, false, 4.0)
	if route.size() >= 2:
		var line := PackedVector2Array()
		var k := map.fit_scale(rect)
		for p in route:
			line.append(fit.position + (p - map.bounds.position) * k)
		view.draw_polyline(line, INK, 7.0)
		view.draw_polyline(line, Minimap.MARK, 4.0)
	var font: Font = Hud.FONT
	if show_names:
		_draw_street_names(fit.position, map.fit_scale(rect), font)
	var spots := PackedVector2Array()
	for pl in places:
		spots.append(map.to_map(pl["position"], rect))
	spots = CityMap.spread(spots, 24.0)
	for i in places.size():
		var pl: Dictionary = places[i]
		var at := spots[i]
		Minimap.place_icon(view, at, pl["color"], str(pl["letter"]), 11.0, 20, font)
	if target != null:
		Minimap.diamond(view, map.to_map(target, rect), Minimap.TARGET, 11.0)
	if mark != null:
		var at := map.to_map(mark, rect)
		view.draw_line(at, at + Vector2(0, -30), INK, 5.0)
		Minimap.pin(view, at + Vector2(0, -30), Minimap.MARK, 10.0)
	if body != null:
		Minimap.player_arrow(view, map.to_map(body.global_position, rect), body, 12.0)
