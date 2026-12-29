class_name TitleLogo
extends Control
## The title logo: a comic burst with the game's name (last word big and red, the rest small and white), a car
## with speed lines, five stars and a tagline. Drawn on a 960x540 design canvas, scaled to fit the control.

const FONT := preload("res://assets/fonts/Bangers-Regular.ttf")
const INK := Color("#111111")
const DESIGN := Vector2(960, 540)
const BURST_XY: Array[float] = [0.50, 0.00, 0.58, 0.14, 0.74, 0.03, 0.75, 0.20, 0.95, 0.14, 0.87, 0.32, 1.00, 0.44, 0.87, 0.54, 0.98, 0.72, 0.79, 0.72, 0.82, 0.92, 0.64, 0.82, 0.56, 1.00, 0.46, 0.84, 0.30, 0.97, 0.29, 0.78, 0.08, 0.84, 0.15, 0.64, 0.00, 0.52, 0.14, 0.42, 0.03, 0.24, 0.23, 0.25, 0.22, 0.06, 0.38, 0.16]
const TAGLINE := "YOUR CITY. YOUR RULES."


static func burst_points() -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(0, BURST_XY.size(), 2):
		pts.append(Vector2(BURST_XY[i], BURST_XY[i + 1]))
	return pts


func _init() -> void:
	custom_minimum_size = Vector2(560, 315)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## ["HOMETOWN", "HEAT"]: the small top line (may be empty) and the big line. A one-word name has only the big line.
static func split_name(full: String) -> PackedStringArray:
	var words := full.strip_edges().to_upper().split(" ", false)
	if words.is_empty():
		return PackedStringArray(["", ""])
	var big: String = words[words.size() - 1]
	words.remove_at(words.size() - 1)
	return PackedStringArray([" ".join(words), big])


func _draw() -> void:
	var k := minf(size.x / DESIGN.x, size.y / DESIGN.y)
	var origin := (size - DESIGN * k) / 2.0
	draw_set_transform(origin, 0.0, Vector2(k, k))
	_burst(Rect2(130, 70, 700, 400), INK)
	_burst(Rect2(142, 82, 676, 376), Color("#ffd400"))
	var inner := Rect2(142, 82, 676, 376)
	var shape := burst_points()
	for x in range(int(inner.position.x), int(inner.end.x), 10):
		for y in range(int(inner.position.y), int(inner.end.y), 10):
			var p := Vector2(x, y)
			if Geometry2D.is_point_in_polygon((p - inner.position) / inner.size, shape):
				draw_circle(p, 2.0, Color(1, 0.48, 0.24, 0.55))
	var lines := split_name(AppInfo.app_name())
	draw_set_transform(origin + Vector2(480, 0) * k, deg_to_rad(-4.0), Vector2(k, k))
	if lines[0] != "":
		_text(lines[0], Vector2(0, 205), 92, Color.WHITE, 7, 6)
	_text(lines[1], Vector2(0, 345), 196, Color("#ff2d55"), 9, 9)
	draw_set_transform(origin + Vector2(700, 318) * k, deg_to_rad(-14.0), Vector2(k, k))
	_car()
	draw_set_transform(origin, 0.0, Vector2(k, k))
	_text("★★★★★", Vector2(480, 478), 40, Color("#ffd400"), 3, 3, 8.0)
	draw_set_transform(origin + Vector2(480, 505) * k, deg_to_rad(-1.5), Vector2(k, k))
	var plate := Rect2(-170, -22, 340, 44)
	draw_rect(Rect2(plate.position + Vector2(5, 5), plate.size), INK)
	draw_rect(plate, INK)
	draw_rect(plate.grow(-4), Color.WHITE)
	draw_string(FONT, Vector2(-170, 10), tr(TAGLINE), HORIZONTAL_ALIGNMENT_CENTER, 340, 24, INK)


func _burst(box: Rect2, color: Color) -> void:
	var pts := PackedVector2Array()
	for p in burst_points():
		pts.append(box.position + p * box.size)
	draw_colored_polygon(pts, color)


## Centred text with an outline and a hard shadow; `pos` is the baseline at the centre.
func _text(text: String, pos: Vector2, font_size: int, color: Color, outline: int, shadow: int, spacing: float = 0.0) -> void:
	var w := 900.0
	var at := Vector2(pos.x - w / 2.0, pos.y)
	draw_string_outline(FONT, at + Vector2(shadow, shadow), text, HORIZONTAL_ALIGNMENT_CENTER, w, font_size, outline, INK)
	draw_string(FONT, at + Vector2(shadow, shadow), text, HORIZONTAL_ALIGNMENT_CENTER, w, font_size, INK)
	draw_string_outline(FONT, at, text, HORIZONTAL_ALIGNMENT_CENTER, w, font_size, outline, INK)
	draw_string(FONT, at, text, HORIZONTAL_ALIGNMENT_CENTER, w, font_size, color)


func _car() -> void:
	for l in [Rect2(-70, 10, 56, 7), Rect2(-54, 26, 40, 7), Rect2(-78, 42, 64, 7)]:
		draw_rect(l, INK)
		draw_rect(l.grow(-3), Color.WHITE)
	_box(Rect2(0, 0, 120, 56), Color("#ff2d55"), 5)
	_box(Rect2(64, 9, 26, 38), Color("#5fd3ff"), 4)
	_box(Rect2(18, 11, 18, 34), Color("#2b7fa3"), 4)
	_box(Rect2(106, 6, 10, 10), Color("#fff6c0"), 2)
	_box(Rect2(106, 40, 10, 10), Color("#fff6c0"), 2)


func _box(r: Rect2, fill: Color, border: int) -> void:
	draw_rect(r, INK)
	draw_rect(r.grow(-border), fill)
