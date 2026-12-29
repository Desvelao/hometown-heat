class_name HotwireScreen
extends CanvasLayer
## The hotwiring puzzle on screen: tap a wire on the left, then its terminal on the right. Rules in Hotwire.

signal done(success: bool)

const INK := Color("#111111")
const COLORS := [Color("#e0453a"), Color("#ffd400"), Color("#4d8fd6"), Color("#7ed957"), Color("#ff9f1a"), Color("#c77dff")]

var puzzle: Hotwire
var _left: Array[ComicButton] = []
var _right: Array[ComicButton] = []
var _picked := -1
var _bar: ProgressBar
var _links: Control
var _over := false
var _cancel: ComicButton
var _on_terminals := false ## the cursor was last in the terminal column


func _init(p_puzzle: Hotwire) -> void:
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
	title.text = tr("HOTWIRING")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	_bar = ProgressBar.new()
	_bar.max_value = puzzle.time_limit()
	_bar.show_percentage = false
	_bar.custom_minimum_size = Vector2(0, 22)
	col.add_child(_bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 120)
	col.add_child(row)
	var lc := VBoxContainer.new()
	var rc := VBoxContainer.new()
	for c in [lc, rc]:
		c.add_theme_constant_override("separation", 8)
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(c)
	for i in puzzle.wires():
		var b := ComicButton.new("", COLORS[i])
		b.pressed.connect(_pick.bind(i))
		lc.add_child(b)
		_left.append(b)
	for slot in puzzle.wires():
		var b := ComicButton.new("", COLORS[puzzle.order[slot]].darkened(0.55))
		b.text = "●"
		b.pressed.connect(_drop.bind(slot))
		rc.add_child(b)
		_right.append(b)
	var cancel := ComicButton.new(tr("CANCEL"), Color("#ff9f1a"))
	cancel.pressed.connect(func(): _finish(false))
	col.add_child(cancel)
	_cancel = cancel
	_nav()
	_links = Control.new()
	_links.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_links.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_links.draw.connect(_draw_links)
	add_child(_links)
	ComicButton.focus_first.call_deferred(self)


func _process(dt: float) -> void:
	if _over:
		return
	puzzle.tick(dt)
	_bar.value = puzzle.time_left()
	_links.queue_redraw()
	if puzzle.failed():
		_finish(false)


func _pick(wire: int) -> void:
	if not puzzle.linked[wire]:
		_picked = wire
		_nav()
		_focus(_first_free_terminal())


func _drop(slot: int) -> void:
	if _picked < 0 or _over:
		return
	var used := _picked
	var ok := puzzle.link(_picked, slot)
	_picked = -1
	if ok and puzzle.solved():
		_finish(true)
		return
	_nav()
	_focus(_next_free_wire(used))


func _free_wires() -> Array[int]:
	var out: Array[int] = []
	for i in puzzle.wires():
		if not puzzle.linked[i]:
			out.append(i)
	return out


## Terminal slots whose wire is not linked yet.
func _free_slots() -> Array[int]:
	var out: Array[int] = []
	for slot in puzzle.wires():
		if not puzzle.linked[puzzle.order[slot]]:
			out.append(slot)
	return out


func _first_free_terminal() -> int:
	var f := _free_slots()
	return f[0] if not f.is_empty() else -1


## The free wire after `after` (the first one when there is none after it); -1 if all are linked.
func _next_free_wire(after: int) -> int:
	var f := _free_wires()
	for w in f:
		if w > after:
			return w
	return f[0] if not f.is_empty() else -1


func _focus(slot_or_wire: int) -> void:
	if slot_or_wire < 0 or _over or not is_inside_tree():
		return
	var terminals := _picked >= 0
	_on_terminals = terminals
	(_right[slot_or_wire] if terminals else _left[slot_or_wire]).grab_focus.call_deferred()


## Explicit gamepad navigation (Godot's guess sent LEFT from the wires to CANCEL): each column moves up and down
## over the buttons still free and stays put at its edges and sideways; LEFT/RIGHT cross over between the columns.
## Linked wires and terminals are skipped.
func _nav() -> void:
	var wires := _free_wires()
	var slots := _free_slots()
	for i in puzzle.wires():
		var w_free := wires.has(i)
		_left[i].focus_mode = Control.FOCUS_ALL if w_free else Control.FOCUS_NONE
		var slot_free := slots.has(i)
		_right[i].focus_mode = Control.FOCUS_ALL if slot_free else Control.FOCUS_NONE
	_column(_left, wires, slots, _right)
	_column(_right, slots, wires, _left)
	var last_left := _left[wires.back()] if not wires.is_empty() else _cancel
	var last_right := _right[slots.back()] if not slots.is_empty() else _cancel
	var up := last_right if _on_terminals else last_left
	_cancel.focus_neighbor_top = _cancel.get_path_to(up)
	for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_BOTTOM]:
		_cancel.set_focus_neighbor(side, _cancel.get_path_to(_cancel))


## `column` buttons in order, `free` the indices still free, `other_free` the free ones of the opposite column.
func _column(column: Array[ComicButton], free: Array[int], other_free: Array[int], other: Array[ComicButton]) -> void:
	var is_left := column == _left
	for i in column.size():
		var b := column[i]
		var at := free.find(i)
		var above := b if at <= 0 else column[free[at - 1]]
		var below := _cancel if at < 0 or at == free.size() - 1 else column[free[at + 1]]
		if at < 0:
			continue
		b.focus_neighbor_top = b.get_path_to(above)
		b.focus_neighbor_bottom = b.get_path_to(below)
		var across := b if other_free.is_empty() else other[_nearest(other_free, i)]
		b.focus_neighbor_left = b.get_path_to(b if is_left else across)
		b.focus_neighbor_right = b.get_path_to(across if is_left else b)


func _nearest(free: Array[int], i: int) -> int:
	var best := free[0]
	for f in free:
		if absi(f - i) < absi(best - i):
			best = f
	return best


func _finish(ok: bool) -> void:
	if _over:
		return
	_over = true
	done.emit(ok)
	queue_free()


func _draw_links() -> void:
	for slot in puzzle.wires():
		var w: int = puzzle.order[slot]
		if puzzle.linked[w]:
			_line(_left[w], _right[slot], COLORS[w])
	if _picked >= 0:
		_ring(_left[_picked])


func _line(a: Control, b: Control, c: Color) -> void:
	var p := a.get_global_rect().get_center() + Vector2(a.size.x / 2.0, 0)
	var q := b.get_global_rect().get_center() - Vector2(b.size.x / 2.0, 0)
	_links.draw_line(p, q, INK, 12.0)
	_links.draw_line(p, q, c, 7.0)


func _ring(b: Control) -> void:
	_links.draw_rect(b.get_global_rect().grow(4), Color("#ffffff"), false, 5.0)


func _unhandled_input(e: InputEvent) -> void:
	if ComicButton.wake_focus(e, self):
		get_viewport().set_input_as_handled()
	elif e.is_action_pressed("ui_cancel"):
		_finish(false)
		get_viewport().set_input_as_handled()
