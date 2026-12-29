class_name ComicButton
extends Control
## A comic-style button for menus and dialogue choices. Answers touches (and mouse clicks, which the
## project turns into touches) since Godot's Button ignores touches without mouse emulation. Keyboard and
## gamepad: arrows / d-pad move the focus (a yellow ring), Enter / A presses.

signal pressed

const FONT := preload("res://assets/fonts/Bangers-Regular.ttf")
const INK := Color("#111111")
const DRAG_CANCEL := 16.0 ## pixels a finger may move before the press counts as a scroll
const FOCUS := Color("#ffd400")
const NAV := ["ui_up", "ui_down", "ui_left", "ui_right", "ui_accept", "ui_focus_next"]

var text := "":
	set(v):
		text = v
		_name_for_readers()
var color := Color.WHITE
var text_color := INK
var font_size := 30
var _held := false
var _press_at := Vector2.ZERO


func _init(p_text: String = "", p_color: Color = Color.WHITE) -> void:
	text = p_text
	color = p_color
	custom_minimum_size = Vector2(0, roundf(58 * Hud.text_scale))
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)


## Focuses the first visible button under `root`, so keys and gamepads work at once. Skipped on touch screens
## with no gamepad (a ring there would only distract) unless `force`.
static func focus_first(root: Variant, force := false) -> void:
	if not is_instance_valid(root) or not (root as Node).is_inside_tree():
		return # the menu closed before this deferred call
	if not force and DisplayServer.is_touchscreen_available() and Input.get_connected_joypads().is_empty():
		return
	var b := _first(root)
	if b != null:
		b.grab_focus()


## For a menu's _unhandled_input: a navigation key with nothing focused focuses the first button. True if so.
static func wake_focus(e: InputEvent, root: Node) -> bool:
	if not root.is_inside_tree() or root.get_viewport().gui_get_focus_owner() != null:
		return false
	for a in NAV:
		if e.is_action_pressed(a):
			focus_first(root, true)
			return true
	return false


static func _first(n: Node) -> ComicButton:
	for c in n.get_children():
		if c.is_queued_for_deletion():
			continue
		if c is ComicButton and c.is_visible_in_tree():
			return c
		var deeper := _first(c)
		if deeper != null:
			return deeper
	return null


## The label is drawn by hand, so screen readers are told it here.
func _name_for_readers() -> void:
	accessibility_name = tr(text)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED or what == NOTIFICATION_ENTER_TREE:
		_name_for_readers()


func _gui_input(e: InputEvent) -> void:
	if e.is_action_pressed("ui_accept") and not e.is_echo():
		Sfx.ui(self, "click")
		pressed.emit()
		accept_event()
	elif e is InputEventScreenTouch:
		if e.pressed:
			_held = true
			_press_at = e.position
		elif _held:
			_held = false
			Sfx.ui(self, "click")
			pressed.emit()
		queue_redraw()
		accept_event()
	elif e is InputEventScreenDrag and _held and e.position.distance_to(_press_at) > DRAG_CANCEL:
		# The finger moved away: a scroll (TouchScroll), not a press.
		_held = false
		queue_redraw()


func _draw() -> void:
	var off := Vector2(3, 3) if _held else Vector2.ZERO
	draw_rect(Rect2(Vector2(6, 6), size - Vector2(6, 6)), INK)
	draw_rect(Rect2(off, size - Vector2(6, 6)), color.lightened(0.15) if _held else color)
	draw_rect(Rect2(off + Vector2(2, 2), size - Vector2(10, 10)), INK, false, 4.0)
	if has_focus():
		draw_rect(Rect2(off - Vector2(4, 4), size + Vector2(2, 2)), FOCUS, false, 5.0)
	draw_string(FONT, off + Vector2(16, (size.y - 6) / 2.0 + Hud.scaled(font_size) * 0.35), tr(text), HORIZONTAL_ALIGNMENT_LEFT, size.x - 30, Hud.scaled(font_size), text_color)
