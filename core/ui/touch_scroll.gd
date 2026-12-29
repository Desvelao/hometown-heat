class_name TouchScroll
extends ScrollContainer
## A vertical list that scrolls with a finger drag (and mouse drags, which the project turns into touches)
## as well as the mouse wheel. Godot's ScrollContainer only drags with mouse events, which touches do not
## send here (emulate_mouse_from_touch is off). ComicButtons inside cancel their press once the finger moves.
## With arrow keys or a d-pad, up and down walk the buttons row by row, the list following the focus, and scroll
## the text where there is nothing to focus.

const KEY_STEP := 80 ## pixels a press scrolls text with nothing to focus

var navigates := true ## false while the menu wants the arrow presses itself (rebinding a control)
var _touching := false ## a touch started inside the list


func _init() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED


func _ready() -> void:
	get_viewport().gui_focus_changed.connect(_follow)


func _input(e: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if e is InputEventScreenTouch:
		_touching = e.pressed and get_global_rect().has_point(e.position)
	elif e is InputEventScreenDrag and _touching:
		scroll_vertical -= roundi(e.relative.y)
	elif navigates and e.is_action_pressed("ui_down", true):
		_navigate(e, "ui_down", 1)
	elif navigates and e.is_action_pressed("ui_up", true):
		_navigate(e, "ui_up", -1)


## Godot's own search passes over the hidden buttons (BACK is nearer on screen), so the list picks the next row.
func _navigate(e: InputEvent, action: String, dir: int) -> void:
	if e is InputEventJoypadMotion and not Input.is_action_just_pressed_by_event(action, e):
		return # a held stick sends a stream of events: one step for each push
	var buttons := _buttons()
	var from := get_viewport().gui_get_focus_owner()
	if from != null and from in buttons:
		var next: Control = null
		var best := Vector2(INF, INF) # rows first, then the closest column
		for b in buttons:
			var d: Vector2 = b.get_global_rect().get_center() - from.get_global_rect().get_center()
			var score := Vector2(roundf(d.y * dir), absf(d.x))
			if score.x > 1.0 and (score.x < best.x or (score.x == best.x and score.y < best.y)):
				next = b
				best = score
		if next != null:
			next.grab_focus()
			get_viewport().set_input_as_handled()
	elif buttons.is_empty():
		var was := scroll_vertical
		scroll_vertical += dir * KEY_STEP
		if scroll_vertical != was:
			get_viewport().set_input_as_handled()


func _buttons() -> Array[Control]:
	var out: Array[Control] = []
	for c in find_children("*", "Control", true, false):
		if c.focus_mode == Control.FOCUS_ALL and c.is_visible_in_tree() and not c.is_queued_for_deletion():
			out.append(c)
	return out


## Brings the focused button into view; on the first or last row, the text above or below it too.
func _follow(c: Control) -> void:
	if not is_ancestor_of(c):
		return
	await get_tree().process_frame # a rebuilt list is laid out by then
	if not is_instance_valid(c) or not c.has_focus():
		return
	var ys := _buttons().map(func(b): return b.global_position.y)
	if c.global_position.y <= ys.min() + 1.0:
		scroll_vertical = 0
	elif c.global_position.y >= ys.max() - 1.0:
		scroll_vertical = int(get_v_scroll_bar().max_value)
	ensure_control_visible(c)
