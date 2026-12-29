class_name MenuPanel
extends CanvasLayer
## A comic menu: a title and a list of buttons (touch, mouse, or keys 1-9), used by the shop, the safehouse
## and the upgrade garage. Items: {text, color?, enabled?, action: Callable, keep_open?}.

signal closed

const INK := Color("#111111")

var title := ""
var items: Array = []
var _col: VBoxContainer


func _init(p_title: String, p_items: Array) -> void:
	title = p_title
	items = p_items
	layer = 20


func _ready() -> void:
	var panel := styled_panel(500)
	add_child(panel)
	_col = VBoxContainer.new()
	_col.add_theme_constant_override("separation", 10)
	panel.add_child(_col)
	refresh()


## The comic panel every menu sits in: dark fill, thick ink border, hard shadow, centred.
static func styled_panel(min_width: float) -> PanelContainer:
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
	panel.custom_minimum_size = Vector2(min_width, 0)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	return panel


func refresh() -> void:
	for c in _col.get_children():
		c.queue_free()
	var head := Hud.comic_label(42, Color("#ffd400"), 8)
	head.text = title
	_col.add_child(head)
	for i in items.size():
		var it: Dictionary = items[i]
		var enabled: bool = it.get("enabled", true)
		var b := ComicButton.new("%d.  %s" % [i + 1, it["text"]], it.get("color", Color("#7ed957")) if enabled else Color("#9aa3b5"))
		if enabled:
			b.pressed.connect(func(): pick(i))
		_col.add_child(b)
	var close_b := ComicButton.new("CLOSE", Color("#ff2d55"))
	close_b.text_color = Color.WHITE
	close_b.pressed.connect(close)
	_col.add_child(close_b)
	ComicButton.focus_first.call_deferred(_col)


func pick(i: int) -> void:
	if i < 0 or i >= items.size() or not items[i].get("enabled", true):
		return
	var it: Dictionary = items[i]
	it["action"].call()
	if it.get("keep_open", false):
		refresh()
	else:
		close()


func close() -> void:
	closed.emit()
	queue_free()


func _unhandled_input(e: InputEvent) -> void:
	if ComicButton.wake_focus(e, _col):
		get_viewport().set_input_as_handled()
	elif e is InputEventKey and e.pressed and not e.echo and e.keycode >= KEY_1 and e.keycode <= KEY_9:
		pick(e.keycode - KEY_1)
		get_viewport().set_input_as_handled()
	elif e.is_action_pressed("ui_cancel") or e.is_action_pressed("enter_exit"):
		close()
		get_viewport().set_input_as_handled()
