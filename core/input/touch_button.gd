class_name TouchButton
extends Control
## Multi-touch-safe round button: `held` is true while a finger is on it, so it works together with the
## joystick (Godot's Button only follows the emulated mouse). (From Hollowmoor, trimmed.)

signal pressed

const FONT := preload("res://assets/fonts/Bangers-Regular.ttf")

var text := "":
	set(v):
		text = v
		_name_for_readers()
var color := Color("#2d3039")
var held := false
var _touch := -1


## The label is drawn by hand, so screen readers are told it here.
func _name_for_readers() -> void:
	accessibility_name = tr("PAUSE" if text == "II" else text)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED or what == NOTIFICATION_ENTER_TREE:
		_name_for_readers()


func _gui_input(e: InputEvent) -> void:
	if e is InputEventScreenTouch:
		if e.pressed and _touch == -1:
			_touch = e.index
			held = true
			pressed.emit()
		elif not e.pressed and e.index == _touch:
			_touch = -1
			held = false
		queue_redraw()
		accept_event()


## Comic style: flat fill, thick black ring with a hard drop shadow, Bangers label.
func _draw() -> void:
	var r := minf(size.x, size.y) / 2.0 - 6.0
	var c := size / 2.0
	var press := Vector2(4, 4) if held else Vector2.ZERO
	draw_circle(c + Vector2(6, 6), r, Color(0.067, 0.067, 0.067, 0.75))
	draw_circle(c + press, r, color.lightened(0.2) if held else color)
	draw_arc(c + press, r - 2.5, 0.0, TAU, 48, Color("#111111"), 5.0)
	var fs := int(r * 0.5)
	draw_string_outline(FONT, Vector2(0, c.y + fs * 0.35) + press, tr(text), HORIZONTAL_ALIGNMENT_CENTER, size.x, fs, 6, Color("#111111"))
	draw_string(FONT, Vector2(0, c.y + fs * 0.35) + press, tr(text), HORIZONTAL_ALIGNMENT_CENTER, size.x, fs, Color.WHITE)
