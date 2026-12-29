class_name FloatingJoystick
extends Control
## Appears wherever the thumb lands inside this control's rect. `vector` is the stick deflection
## (length 0..1). Put it behind other controls so buttons win. (From Hollowmoor.)

var vector := Vector2.ZERO
var radius := 70.0
var _touch := -1
var _origin: Vector2
var _pos: Vector2


func _gui_input(e: InputEvent) -> void:
	if e is InputEventScreenTouch:
		if e.pressed and _touch == -1:
			_touch = e.index
			_origin = e.position
			_pos = e.position
			vector = Vector2.ZERO
		elif not e.pressed and e.index == _touch:
			_touch = -1
			vector = Vector2.ZERO
		queue_redraw()
		accept_event()
	elif e is InputEventScreenDrag and e.index == _touch:
		_pos = _origin + (e.position - _origin).limit_length(radius)
		vector = (_pos - _origin) / radius
		queue_redraw()
		accept_event()


func _draw() -> void:
	if _touch == -1:
		return
	draw_circle(_origin, radius, Color(1, 1, 1, 0.10))
	draw_arc(_origin, radius, 0.0, TAU, 40, Color(1, 1, 1, 0.4), 2.0)
	draw_circle(_pos, 26.0, Color(1, 1, 1, 0.4))
