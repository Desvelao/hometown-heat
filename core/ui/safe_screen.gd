class_name SafeScreen
extends CanvasLayer
## The safe cracking puzzle on screen: drag around the dial (or use left/right), watch the warmth, press SET.
## Rules in SafeCrack.

signal done(success: bool)

const INK := Color("#111111")
const DIAL := 260.0

var puzzle: SafeCrack
var _dial: Control
var _bar: ProgressBar
var _warm: ProgressBar
var _info: Label
var _dragging := false
var _over := false
var _last_tick := -1


func _init(p_puzzle: SafeCrack) -> void:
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
	title.text = tr("SAFE CRACKING")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	_bar = ProgressBar.new()
	_bar.max_value = puzzle.time_limit()
	_bar.show_percentage = false
	_bar.custom_minimum_size = Vector2(0, 22)
	col.add_child(_bar)
	_info = Hud.comic_label(28, Color.WHITE, 6)
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_info)
	_dial = Control.new()
	_dial.custom_minimum_size = Vector2(DIAL, DIAL)
	_dial.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_dial.draw.connect(_draw_dial)
	_dial.gui_input.connect(_dial_input)
	col.add_child(_dial)
	_warm = ProgressBar.new()
	_warm.max_value = 1.0
	_warm.show_percentage = false
	_warm.custom_minimum_size = Vector2(0, 22)
	col.add_child(_warm)
	var set_b := ComicButton.new(tr("SET"), Color("#7ed957"))
	set_b.pressed.connect(_set_number)
	col.add_child(set_b)
	var cancel := ComicButton.new(tr("CANCEL"), Color("#ff9f1a"))
	cancel.pressed.connect(func(): _finish(false))
	col.add_child(cancel)
	# LEFT / RIGHT turn the dial (see handle_nav), so the buttons keep them for themselves.
	for b in [set_b, cancel]:
		b.focus_neighbor_left = b.get_path_to(b)
		b.focus_neighbor_right = b.get_path_to(b)
	set_b.focus_neighbor_top = set_b.get_path_to(set_b)
	cancel.focus_neighbor_bottom = cancel.get_path_to(cancel)
	ComicButton.focus_first.call_deferred(self)


func _process(dt: float) -> void:
	if _over:
		return
	puzzle.tick(dt)
	_bar.value = puzzle.time_left()
	_warm.value = puzzle.warmth()
	_info.text = "%s %d/%d   %s %s   %s %s" % [tr("NUMBER"), puzzle.entered + 1, puzzle.combo.size(),
			"↻" if puzzle.direction() > 0 else "↺", str(puzzle.value).pad_zeros(2), tr("TRIES"),
			"●".repeat(puzzle.tries_left())]
	_dial.queue_redraw()
	if puzzle.failed():
		_finish(false)


func _dial_input(e: InputEvent) -> void:
	# Touches only, as ComicButton: the mouse arrives as them too (emulate_touch_from_mouse).
	if e is InputEventScreenTouch:
		_dragging = e.pressed
		if e.pressed:
			_aim(e.position)
	elif e is InputEventScreenDrag and _dragging:
		_aim(e.position)


## Points the dial at a position inside its control.
func _aim(p: Vector2) -> void:
	var d := p - _dial.size / 2.0
	if d.length() < 8.0:
		return
	var a := fposmod(atan2(d.x, -d.y), TAU) # 0 at the top, clockwise
	puzzle.turn(roundi(a / TAU * SafeCrack.SIZE))
	_tick_sound()


func _tick_sound() -> void:
	if puzzle.value != _last_tick:
		_last_tick = puzzle.value
		if puzzle.warmth() > 0.7:
			Sfx.ui(self, "click")


func _set_number() -> void:
	if _over:
		return
	if puzzle.set_number():
		Sfx.ui(self, "click")
	if puzzle.solved():
		_finish(true)


func _draw_dial() -> void:
	var c := _dial.size / 2.0
	var r := minf(c.x, c.y) - 6.0
	_dial.draw_circle(c, r, Color("#c9ced8"))
	_dial.draw_arc(c, r, 0.0, TAU, 64, INK, 6.0)
	for n in range(0, SafeCrack.SIZE, 5):
		var a := float(n) / SafeCrack.SIZE * TAU
		var dir := Vector2(sin(a), -cos(a))
		_dial.draw_line(c + dir * (r - 14), c + dir * (r - 2), INK, 3.0 if n % 10 else 5.0)
	var a := float(puzzle.value) / SafeCrack.SIZE * TAU
	_dial.draw_line(c, c + Vector2(sin(a), -cos(a)) * (r - 18), Color("#e0453a"), 8.0)
	_dial.draw_circle(c, 12.0, INK)


func _finish(ok: bool) -> void:
	if _over:
		return
	_over = true
	done.emit(ok)
	queue_free()


## Turns the dial with LEFT / RIGHT (hold to keep turning). Done in _input, before the focus navigation takes
## those buttons for itself. True if used.
func handle_nav(e: InputEvent) -> bool:
	if _over:
		return false
	var left := e.is_action_pressed("ui_left", true)
	var right := e.is_action_pressed("ui_right", true)
	if not left and not right:
		return false
	puzzle.turn(puzzle.value + (1 if right else -1))
	_tick_sound()
	return true


func _input(e: InputEvent) -> void:
	if handle_nav(e):
		get_viewport().set_input_as_handled()


func _unhandled_input(e: InputEvent) -> void:
	if ComicButton.wake_focus(e, self):
		get_viewport().set_input_as_handled()
	elif e.is_action_pressed("ui_cancel"):
		_finish(false)
		get_viewport().set_input_as_handled()
