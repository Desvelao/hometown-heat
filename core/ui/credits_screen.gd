extends Control
## Credits (the OpenStreetMap credit is shown here): data/credits.json plus every city's own
## credit line, scrolling up. Any key or tap goes back to the title.

const TITLE := "res://scenes/title.tscn"
const FONT_LICENCE := "res://assets/fonts/Bangers-OFL.txt"

var _col: VBoxContainer
var _speed := 60.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color("#1f2430")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	_col = VBoxContainer.new()
	_col.add_theme_constant_override("separation", 8)
	_col.position = Vector2(0, get_viewport_rect().size.y)
	_col.custom_minimum_size.x = get_viewport_rect().size.x
	add_child(_col)
	_line(AppInfo.app_name().to_upper(), 90, Color("#ffd400"))
	for s in lines():
		if s.begins_with("# "):
			_line(s.substr(2), 44, Color("#ff2d55"))
		else:
			_line(s, 28, Color.WHITE)


## Every credit line ("# " starts a heading), including each city's map credit. Pure (tests read it).
static func lines() -> Array[String]:
	var out: Array[String] = []
	var parsed = JSON.parse_string(FileAccess.get_file_as_string("res://data/credits.json"))
	for sec in (parsed.get("sections", []) if typeof(parsed) == TYPE_DICTIONARY else []):
		out.append("# " + str(sec["title"]))
		for l in sec["lines"]:
			out.append(str(l))
	out.append("# CITIES")
	for id in Packs.city_ids():
		var pkg := Packs.load_city(id)
		out.append("%s: %s" % [pkg.city_name(), pkg.attribution()])
	# Both licences ask for their full text to go with every copy.
	out.append("# GODOT ENGINE LICENCE")
	out.append_array(Engine.get_license_text().strip_edges().split("\n"))
	out.append("# THIRD-PARTY COMPONENTS")
	out.append_array(engine_notices())
	out.append("# BANGERS FONT LICENCE")
	out.append_array(FileAccess.get_file_as_string(FONT_LICENCE).strip_edges().split("\n"))
	return out


## The components built into the engine (FreeType, mbed TLS, ...): who holds each one's copyright, then the
## text of every licence they use.
static func engine_notices() -> Array[String]:
	var out: Array[String] = []
	for component in Engine.get_copyright_info():
		for part in component["parts"]:
			out.append("%s (%s)" % [component["name"], part["license"]])
			for holder in part["copyright"]:
				out.append("© " + str(holder))
	var licences := Engine.get_license_info()
	for id in licences:
		out.append("- %s -" % id)
		out.append_array(str(licences[id]).strip_edges().split("\n"))
	return out


func _line(text: String, size: int, color: Color) -> void:
	var l := Hud.comic_label(size, color, 6) if size >= 40 else Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if size < 40:
		l.add_theme_font_size_override("font_size", size)
		l.add_theme_color_override("font_color", color)
	_col.add_child(l)


func _process(dt: float) -> void:
	_col.position.y -= _speed * dt
	if _col.position.y + _col.size.y < 0:
		get_tree().change_scene_to_file(TITLE)


func _unhandled_input(e: InputEvent) -> void:
	if (e is InputEventKey and e.pressed) or (e is InputEventScreenTouch and e.pressed):
		get_tree().change_scene_to_file(TITLE)
