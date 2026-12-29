class_name LockpickScreen
extends CanvasLayer
## The lock picking puzzle on screen: one column per pin, tap it while the marker is in the green zone. Rules in Lockpick.
## Keys and gamepad: LEFT / RIGHT choose a pin, ACCEPT picks it, DOWN reaches CANCEL (UP comes back).

signal done(success: bool)

const INK := Color("#111111")
const COLUMN := Vector2(70, 260)

var puzzle: Lockpick
var _cols: Array[Control] = []
var _bar: ProgressBar
var _picks: Label
var _over := false
var _sel := 0 ## the pin the keys or gamepad aim at
var _sel_shown := false ## shown after the first key or button press (not on touch screens)
var _cancel: ComicButton


func _init(p_puzzle: Lockpick) -> void:
	puzzle = p_puzzle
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
	sb.set_corner_radius_all(28)
	sb.shadow_color = INK
	sb.shadow_offset = Vector2(8, 8)
	sb.set_content_margin_all(16)
	panel.add_theme_stylebox_override("panel", sb)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(620, 0)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)
	var title := Hud.comic_label(40, Color("#ffd400"), 8)
	title.text = tr("LOCK PICKING")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	_bar = ProgressBar.new()
	_bar.max_value = puzzle.time_limit()
	_bar.show_percentage = false
	_bar.custom_minimum_size = Vector2(0, 22)
	col.add_child(_bar)
	_picks = Hud.comic_label(28, Color.WHITE, 6)
	_picks.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_picks)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 14)
	col.add_child(row)
	for i in puzzle.pins():
		var c := Control.new()
		c.custom_minimum_size = COLUMN
		c.mouse_filter = Control.MOUSE_FILTER_STOP
		c.draw.connect(_draw_pin.bind(c, i))
		c.gui_input.connect(_pin_input.bind(i))
		row.add_child(c)
		_cols.append(c)
	var cancel := ComicButton.new(tr("CANCEL"), Color("#ff9f1a"))
	cancel.pressed.connect(func(): _finish(false))
	col.add_child(cancel)
	_cancel = cancel
	for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_BOTTOM]:
		cancel.set_focus_neighbor(side, cancel.get_path_to(cancel))
	cancel.focus_neighbor_top = cancel.get_path_to(cancel)


func _process(dt: float) -> void:
	if _over:
		return
	puzzle.tick(dt)
	_bar.value = puzzle.time_left()
	_picks.text = "%s  %s" % [tr("PICKS"), "●".repeat(puzzle.picks_left())]
	for c in _cols:
		c.queue_redraw()
	if puzzle.failed():
		_finish(false)


func _pin_input(e: InputEvent, i: int) -> void:
	# Touches only, as ComicButton: a mouse click arrives as one too (emulate_touch_from_mouse).
	if e is InputEventScreenTouch and e.pressed:
		_tap(i)


func _tap(i: int) -> void:
	if _over:
		return
	puzzle.tap(i)
	if puzzle.solved():
		_finish(true)


func _draw_pin(c: Control, i: int) -> void:
	var r := Rect2(Vector2.ZERO, c.size)
	c.draw_rect(r, Color("#14161c"))
	var zone_h := puzzle.sizes[i] * 2.0 * r.size.y
	var zone_y := (1.0 - puzzle.zones[i]) * r.size.y - zone_h / 2.0
	c.draw_rect(Rect2(0, zone_y, r.size.x, zone_h), Color("#7ed957", 0.85))
	var my := (1.0 - puzzle.marker(i)) * r.size.y
	var color := Color("#ffd400") if puzzle.set_pins[i] else Color.WHITE
	c.draw_rect(Rect2(0, my - 8, r.size.x, 16), color)
	c.draw_rect(r, INK, false, 5.0)
	if _sel_shown and i == _sel and not _cancel.has_focus():
		c.draw_rect(r.grow(5), Color("#ffffff"), false, 5.0)


func _finish(ok: bool) -> void:
	if _over:
		return
	_over = true
	done.emit(ok)
	queue_free()


## Keys and gamepad. Done in _input, before the focus navigation takes LEFT and RIGHT for itself. True if used.
func handle_nav(e: InputEvent) -> bool:
	if _over:
		return false
	if _cancel.has_focus():
		if e.is_action_pressed("ui_up"):
			_cancel.release_focus()
			_sel_shown = true
			return true
		return false # ACCEPT presses CANCEL
	if e.is_action_pressed("ui_left", true):
		_sel = maxi(_sel - 1, 0)
	elif e.is_action_pressed("ui_right", true):
		_sel = mini(_sel + 1, puzzle.pins() - 1)
	elif e.is_action_pressed("ui_accept"):
		_tap(_sel)
	elif e.is_action_pressed("ui_down"):
		_cancel.grab_focus()
	else:
		return false
	_sel_shown = true
	return true


func _input(e: InputEvent) -> void:
	if handle_nav(e):
		get_viewport().set_input_as_handled()


func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("ui_cancel"):
		_finish(false)
		get_viewport().set_input_as_handled()
