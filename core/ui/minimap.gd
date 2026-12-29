class_name Minimap
extends Control
## The round map in the bottom-left corner, north up like the camera: the streets around the player
## (zooming out with speed), the player's arrow, the mission target (yellow), the marked spot (magenta) and
## the GPS route to it, and the places worth knowing (`places`, the phone map's icons) in view, with the
## nearest of each kind off the map pinned to the ring. Blips beyond the ring stay on its edge. It ignores
## touches (the joystick is under it).

const INK := Color("#111111")
const TARGET := Color("#ffd400")
const MARK := Color("#ff4fd8")
const SEGMENTS := 48
const POLICE := Color("#2f6bff")

var tex: MapTexture
var body: Node3D ## the player (car or on foot)
var target = null ## Vector3 or null
var mark = null ## Vector3 or null
var route := PackedVector2Array()
var places: Array = [] ## [{position: Vector3, color: Color, letter: String}], as the phone's map
var search_centre = null ## Vector2 (ground x/z) or null: the circle the police search
var search_radius := 0.0
var searching_seen := false ## the police can see the player: the outline flashes
var radius := 100.0
var _metres := 220.0


var right_side := false ## bottom right (left-handed touch buttons take the bottom left)


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(dt: float) -> void:
	var vs := get_viewport_rect().size
	var u := clampf(vs.y / 720.0, 0.6, 2.0)
	radius = 92.0 * u
	size = Vector2(radius, radius) * 2.0
	position = Vector2(vs.x - size.x - 24.0 * u if right_side else 24.0 * u, vs.y - size.y - 34.0 * u)
	var speed := 0.0
	if body is CharacterBody3D:
		speed = (body as CharacterBody3D).velocity.length()
	_metres = lerpf(_metres, CityMap.minimap_metres(speed), 1.0 - exp(-2.0 * dt))
	visible = tex != null and tex.map != null and body != null
	queue_redraw()


func _draw() -> void:
	if tex == null or tex.map == null or body == null:
		return
	var c := size / 2.0
	var here := body.global_position
	var centre := Vector2(here.x, here.z)
	var m_per_px := _metres / (2.0 * radius)
	var tex_size := Vector2(tex.size)
	var ring := PackedVector2Array()
	var uvs := PackedVector2Array()
	for i in SEGMENTS:
		var d := Vector2.from_angle(TAU * i / SEGMENTS) * radius
		ring.append(c + d)
		uvs.append(tex.pixel(centre + d * m_per_px) / tex_size)
	draw_circle(c + Vector2(5, 5), radius + 5.0, INK)
	draw_polygon(ring, PackedColorArray([Color.WHITE]), uvs, tex.get_texture())

	if search_centre != null and search_radius > 0.0:
		var zone := PackedVector2Array()
		var sc: Vector2 = c + (search_centre - centre) / m_per_px
		for i in SEGMENTS:
			zone.append(sc + Vector2.from_angle(TAU * i / SEGMENTS) * search_radius / m_per_px)
		var flash := searching_seen and fmod(Time.get_ticks_msec() / 1000.0, 0.5) < 0.25
		for piece in Geometry2D.intersect_polygons(zone, ring):
			draw_colored_polygon(piece, Color(POLICE, 0.28))
		for piece in Geometry2D.intersect_polyline_with_polygon(_closed(zone), ring):
			draw_polyline(piece, INK, 7.0)
			draw_polyline(piece, Color.RED if flash else POLICE, 4.0)

	if route.size() >= 2:
		var line := PackedVector2Array()
		for p in route:
			line.append(c + (p - centre) / m_per_px)
		for piece in Geometry2D.intersect_polyline_with_polygon(line, ring):
			draw_polyline(piece, INK, 7.0)
			draw_polyline(piece, MARK, 4.0)
	var shown := CityMap.minimap_places(places, here, radius - 6.0, _metres)
	var font: Font = Hud.FONT
	var spots := PackedVector2Array()
	var inner: Array[Dictionary] = []
	for s in shown:
		if not s["edge"]:
			inner.append(s)
			spots.append(c + s["offset"])
	spots = CityMap.spread(spots, 18.0)
	for i in inner.size():
		var pl: Dictionary = places[inner[i]["index"]]
		place_icon(self, spots[i], pl["color"], str(pl["letter"]), 8.0, 14, font)
	if target != null:
		diamond(self, c + CityMap.minimap_point(target, here, radius - 6.0, _metres), TARGET, 9.0)
	if mark != null:
		pin(self, c + CityMap.minimap_point(mark, here, radius - 6.0, _metres), MARK, 7.0)
	player_arrow(self, c, body, 10.0)

	var closed := ring.duplicate()
	closed.append(ring[0])
	draw_polyline(closed, INK, 5.0)
	# Nearest places of each kind off the map sit on the ring, pointing the way.
	for s in shown:
		if s["edge"]:
			var pl: Dictionary = places[s["index"]]
			var d: Vector2 = s["offset"]
			place_icon(self, c + d.normalized() * radius, pl["color"], str(pl["letter"]), 6.0, 11, font)
	var n_at := c + Vector2(0, -radius)
	draw_circle(n_at, 13.0, INK)
	draw_string(font, n_at + Vector2(-6, 8), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color.WHITE)


static func _closed(pts: PackedVector2Array) -> PackedVector2Array:
	var out := pts.duplicate()
	out.append(pts[0])
	return out


## A round blip with an ink ring.
static func blip(ci: CanvasItem, at: Vector2, color: Color, r: float) -> void:
	ci.draw_circle(at, r + 3.0, INK)
	ci.draw_circle(at, r, color)


## A place worth knowing: a coloured blip with its letter (both maps draw them alike).
static func place_icon(ci: CanvasItem, at: Vector2, color: Color, letter: String, r: float, font_size: int, font: Font) -> void:
	blip(ci, at, color, r)
	var w := font.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	ci.draw_string(font, at + Vector2(-w / 2.0, font_size * 0.35), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, INK)


## The job's blip: a diamond, so it reads by shape as well as colour.
static func diamond(ci: CanvasItem, at: Vector2, color: Color, r: float) -> void:
	var o := r + 4.0
	ci.draw_colored_polygon(PackedVector2Array([at + Vector2(0, -o), at + Vector2(o, 0), at + Vector2(0, o), at + Vector2(-o, 0)]), INK)
	ci.draw_colored_polygon(PackedVector2Array([at + Vector2(0, -r), at + Vector2(r, 0), at + Vector2(0, r), at + Vector2(-r, 0)]), color)


## The player's mark: a ring with an ink dot (a pin seen from above).
static func pin(ci: CanvasItem, at: Vector2, color: Color, r: float) -> void:
	blip(ci, at, color, r)
	ci.draw_circle(at, r * 0.4, INK)


## The player as a white arrow along its heading (north up: rotation.y 0 faces -z, up on the map).
static func player_arrow(ci: CanvasItem, at: Vector2, who: Node3D, s: float) -> void:
	var fwd := -who.global_transform.basis.z
	var dir := Vector2(fwd.x, fwd.z).normalized()
	if dir == Vector2.ZERO:
		dir = Vector2.UP
	var side := dir.orthogonal()
	var pts := PackedVector2Array([at + dir * s * 1.4, at - dir * s + side * s, at - dir * s * 0.4, at - dir * s - side * s])
	var outline := pts.duplicate()
	outline.append(pts[0])
	ci.draw_colored_polygon(pts, Color.WHITE)
	ci.draw_polyline(outline, INK, 3.0)
