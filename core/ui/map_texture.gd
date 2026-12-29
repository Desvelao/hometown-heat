class_name MapTexture
extends SubViewport
## The city drawn once into a texture (comic palette: dark ground, grey blocks, white streets, yellow
## avenues, green parks, blue water) for the minimap and the phone's map, so they draw one texture a frame
## instead of thousands of shapes. Texture pixel = MARGIN + (ground - bounds.position) * px_per_m.

const MAX_PX := 2048
const PX_PER_M := 2.0
const MARGIN := 8 ## plain ground around the city: the minimap's edge clamp repeats it beyond the bounds
const INK := Color("#111111")
const GROUND := Color("#3a3f4b")
const BUILDING := Color("#5b6170")
const AREA := {"park": Color("#4f9d3a"), "water": Color("#2f7fd0"), "plaza": Color("#8a8f99")}
const ROAD := {"highway": Color("#ffd400"), "avenue": Color("#ffe066"), "street": Color("#f4f1e8"),
		"alley": Color("#d9d4c7"), "path": Color("#b9b3a5")}

var map: CityMap
var px_per_m := PX_PER_M
var _canvas: Node2D


func _init() -> void:
	disable_3d = true
	transparent_bg = false
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR
	_canvas = Node2D.new()
	_canvas.draw.connect(_draw_map)
	add_child(_canvas)


## Draws `p_map` (once, on the next frame).
func build(p_map: CityMap) -> void:
	map = p_map
	var longest := maxf(map.bounds.size.x, map.bounds.size.y)
	px_per_m = minf(PX_PER_M, float(MAX_PX - 2 * MARGIN) / maxf(longest, 1.0))
	size = Vector2i((map.bounds.size * px_per_m).ceil()) + Vector2i(2 * MARGIN, 2 * MARGIN)
	_canvas.queue_redraw()
	render_target_update_mode = SubViewport.UPDATE_ONCE


## The texture pixel of a ground point.
func pixel(ground: Vector2) -> Vector2:
	return Vector2(MARGIN, MARGIN) + (ground - map.bounds.position) * px_per_m


## The part of the texture that covers the bounds.
func city_region() -> Rect2:
	return Rect2(Vector2(MARGIN, MARGIN), map.bounds.size * px_per_m)


func _draw_map() -> void:
	if map == null:
		return
	_canvas.draw_rect(Rect2(Vector2.ZERO, Vector2(size)), GROUND)
	for a in map.areas:
		_polygon(a["points"], AREA.get(a["kind"], AREA["plaza"]))
	for b in map.buildings:
		_polygon(b, BUILDING)
	# Casings first, so crossing roads join cleanly.
	for r in map.roads:
		var pts := _px(r["points"])
		if pts.size() >= 2:
			_canvas.draw_polyline(pts, INK, (r["width"] + 2.5) * px_per_m)
	for r in map.roads:
		var pts := _px(r["points"])
		if pts.size() >= 2:
			_canvas.draw_polyline(pts, ROAD.get(r["kind"], ROAD["street"]), r["width"] * px_per_m)


func _px(pts: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		out.append(pixel(p))
	return out


## Footprints can be concave or broken: only polygons that triangulate are drawn.
func _polygon(pts: PackedVector2Array, color: Color) -> void:
	var px := _px(pts)
	if px.size() >= 4 and px[0].distance_squared_to(px[px.size() - 1]) < 0.01:
		px.remove_at(px.size() - 1)
	if px.size() < 3 or Geometry2D.triangulate_polygon(px).is_empty():
		return
	_canvas.draw_colored_polygon(px, color)
	px.append(px[0])
	_canvas.draw_polyline(px, INK, 1.0)
