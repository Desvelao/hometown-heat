class_name PackMenu
extends CanvasLayer
## Choose the mission pack for this map: every pack the game knows for it (the map's own first, then the
## generic ones), each an ON / OFF switch: several packs can be played together (they share one save). A pack
## that does not fit, or clashes with one that is on, says why. One pack always stays on.

signal changed(pack_ids: Array)
signal closed

const INK := Color("#111111")

var catalogue: Array[Dictionary] = []
var active: Array = [] ## ids that are ON
var _col: VBoxContainer


func _init(p_catalogue: Array[Dictionary], p_active: Array) -> void:
	catalogue = p_catalogue
	active = p_active.duplicate()
	layer = 21


func _ready() -> void:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#2b2f3a")
	sb.border_color = INK
	sb.set_border_width_all(6)
	sb.shadow_color = INK
	sb.shadow_offset = Vector2(8, 8)
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 18
	sb.content_margin_bottom = 18
	panel.add_theme_stylebox_override("panel", sb)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(560, 0)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)
	var title := Hud.comic_label(42, Color("#ffd400"), 8)
	title.text = "MISSION PACKS"
	col.add_child(title)
	_col = col
	_rows()
	var close_b := ComicButton.new("BACK", Color("#ff2d55"))
	close_b.text_color = Color.WHITE
	close_b.pressed.connect(close)
	col.add_child(close_b)
	_back = close_b
	ComicButton.focus_first.call_deferred(self)


var _back: ComicButton
var _rows_nodes: Array[Node] = []


## Whether `id` may be switched: not when it is the last one on.
func can_toggle(id: String) -> bool:
	var row := _find(id)
	if row.is_empty() or not row["reasons"].is_empty() and not active.has(id):
		return false
	return not (active.has(id) and active.size() == 1)


func _find(id: String) -> Dictionary:
	for p in catalogue:
		if p["id"] == id:
			return p
	return {}


## Switches pack `id` on or off (when `can_toggle`) and tells the game.
func toggle(id: String) -> void:
	if not can_toggle(id):
		return
	if active.has(id):
		active.erase(id)
	else:
		active.append(id)
	changed.emit(active.duplicate())
	_rows()


func _rows() -> void:
	for n in _rows_nodes:
		n.queue_free()
	_rows_nodes.clear()
	var at := _back.get_index() if _back != null else _col.get_child_count()
	for p in catalogue:
		var id := str(p["id"])
		var on := active.has(id)
		var fits: bool = p["reasons"].is_empty() or on
		var where := tr("THIS MAP") if str(p["kind"]).begins_with("city:") else tr("ANY MAP")
		var b := ComicButton.new("%s  ·  %s  ·  %s" % [tr("ON") if on else tr("OFF"), str(p["title"]).to_upper(), where],
				Color("#7ed957") if on else (Color("#d9dde6") if fits else Color("#9aa3b5")))
		if can_toggle(id):
			b.pressed.connect(toggle.bind(id))
		_col.add_child(b)
		_col.move_child(b, at)
		at += 1
		_rows_nodes.append(b)
		if not fits:
			var why := Label.new()
			var reasons: Array = p["reasons"]
			why.text = tr("Doesn't fit: ") + "; ".join(reasons.slice(0, 3).map(func(r): return tr(str(r))))
			why.add_theme_color_override("font_color", Color("#ff9b8f"))
			why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_col.add_child(why)
			_col.move_child(why, at)
			at += 1
			_rows_nodes.append(why)


func close() -> void:
	closed.emit()
	queue_free()


func _unhandled_input(e: InputEvent) -> void:
	if ComicButton.wake_focus(e, self):
		get_viewport().set_input_as_handled()
	elif e.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()
