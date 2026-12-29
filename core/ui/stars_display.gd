class_name StarsDisplay
extends Control
## Five comic stars, top right: wanted ones solid yellow, the rest hollow white outlines (the shape tells them
## apart, not only the colour), all with a thick black outline and a hard shadow. Pulses when the level goes up.

const INK := Color("#111111")

var stars := 0:
	set(v):
		if v > stars:
			_pulse = 0.6
		stars = v
		queue_redraw()
var _pulse := 0.0


func _ready() -> void:
	custom_minimum_size = Vector2(5 * 46, 48)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(dt: float) -> void:
	if _pulse > 0.0:
		_pulse = maxf(0.0, _pulse - dt)
		queue_redraw()


func _star(c: Vector2, r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 10:
		var a := -PI / 2.0 + i * PI / 5.0
		pts.append(c + Vector2(cos(a), sin(a)) * (r if i % 2 == 0 else r * 0.45))
	return pts


func _draw() -> void:
	var grow := 1.0 + 0.25 * sin(_pulse / 0.6 * PI) if _pulse > 0.0 else 1.0
	for i in 5:
		var c := Vector2(23 + i * 46, 24)
		var r := 20.0 * (grow if i < stars else 1.0)
		draw_colored_polygon(_star(c + Vector2(3, 3), r + 3.0), INK)
		draw_colored_polygon(_star(c, r + 3.0), INK)
		draw_colored_polygon(_star(c, r), Color("#ffd400") if i < stars else Color(1, 1, 1, 0.9))
		if i >= stars:
			draw_colored_polygon(_star(c, r * 0.5), INK) # hollow: not wanted
