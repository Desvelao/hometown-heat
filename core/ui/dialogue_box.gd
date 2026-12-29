class_name DialogueBox
extends CanvasLayer
## A conversation on screen, comic style: portrait circle with initials, speaker name, one line at a time
## (tap / Enter / Space for the next), then the choices (tap, or keys 1-4). Logic lives in Dialogue.

signal closed(start_mission: String)

const INK := Color("#111111")

var conv := {}
var progress: Progress
var _node := "start"
var _line := 0
var _start := ""
var _panel: PanelContainer
var _name: Label
var _text: Label
var _choices: VBoxContainer
var _portrait: Control


func _init(p_conv: Dictionary, p_progress: Progress) -> void:
	conv = p_conv
	progress = p_progress
	layer = 20


func _ready() -> void:
	_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color.WHITE
	sb.border_color = INK
	sb.set_border_width_all(6)
	sb.shadow_color = INK
	sb.shadow_offset = Vector2(8, 8)
	sb.content_margin_left = 20
	sb.content_margin_right = 20
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	_panel.add_theme_stylebox_override("panel", sb)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_panel.offset_left = 30
	_panel.offset_right = -30
	_panel.offset_top = -300
	_panel.offset_bottom = -24
	add_child(_panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	_panel.add_child(row)
	_portrait = Control.new()
	_portrait.custom_minimum_size = Vector2(130, 130)
	_portrait.draw.connect(_draw_portrait)
	row.add_child(_portrait)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)
	_name = Hud.comic_label(36, Color("#ffd400"), 8)
	col.add_child(_name)
	_text = Label.new()
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.add_theme_font_size_override("font_size", Hud.scaled(26))
	_text.add_theme_color_override("font_color", INK)
	_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(_text)
	_choices = VBoxContainer.new()
	_choices.add_theme_constant_override("separation", 8)
	col.add_child(_choices)
	_show()


## The current line's mood ("neutral", "happy", "smug", "serious", "angry").
func mood() -> String:
	var lines := _lines()
	return str(lines[mini(_line, lines.size() - 1)].get("mood", "neutral")) if not lines.is_empty() else "neutral"


## Who says the current line: its own "speaker", else the conversation's.
func speaker() -> Dictionary:
	var lines := _lines()
	var own = lines[mini(_line, lines.size() - 1)].get("speaker") if not lines.is_empty() else null
	return own if typeof(own) == TYPE_DICTIONARY else conv.get("speaker", {})


func _draw_portrait() -> void:
	var p: Dictionary = speaker().get("portrait", {})
	var c := _portrait.size / 2.0
	_portrait.draw_circle(c + Vector2(6, 6), 60, INK)
	_portrait.draw_circle(c, 60, Color(str(p.get("color", "#2b2f3a"))))
	_portrait.draw_arc(c, 58, 0, TAU, 40, INK, 6.0)
	_draw_face(c, mood())
	var font := Hud.FONT
	var ini := str(p.get("initials", "?"))
	_portrait.draw_string_outline(font, Vector2(0, c.y + 50), ini, HORIZONTAL_ALIGNMENT_CENTER, _portrait.size.x, 26, 6, INK)
	_portrait.draw_string(font, Vector2(0, c.y + 50), ini, HORIZONTAL_ALIGNMENT_CENTER, _portrait.size.x, 26, Color.WHITE)


## Comic face: eyes, brows and mouth set by the mood.
func _draw_face(c: Vector2, m: String) -> void:
	for side in [-1.0, 1.0]:
		var eye := c + Vector2(side * 19, -10)
		_portrait.draw_circle(eye, 10, Color.WHITE)
		_portrait.draw_arc(eye, 10, 0, TAU, 20, INK, 3.0)
		_portrait.draw_circle(eye + Vector2(side * -2, 1), 4, INK)
		var inner := eye + Vector2(-side * 10, -14)
		var outer := eye + Vector2(side * 10, -14)
		match m:
			"angry":
				inner.y += 7
			"serious":
				inner.y += 3
				outer.y += 3
			"happy":
				inner.y -= 3
				outer.y -= 3
			"smug":
				if side > 0:
					inner.y -= 5
					outer.y -= 8
		_portrait.draw_line(inner, outer, INK, 5.0)
	var mouth := c + Vector2(0, 18)
	match m:
		"happy":
			_portrait.draw_arc(mouth + Vector2(0, -6), 16, 0.3, PI - 0.3, 16, INK, 5.0)
		"angry":
			_portrait.draw_arc(mouth + Vector2(0, 12), 14, PI + 0.4, TAU - 0.4, 16, INK, 5.0)
		"smug":
			_portrait.draw_line(mouth + Vector2(-14, 2), mouth + Vector2(8, 2), INK, 5.0)
			_portrait.draw_arc(mouth + Vector2(8, -6), 8, 0.2, PI / 2.0, 8, INK, 5.0)
		"serious":
			_portrait.draw_line(mouth + Vector2(-10, 2), mouth + Vector2(10, 2), INK, 5.0)
		_:
			_portrait.draw_line(mouth + Vector2(-14, 0), mouth + Vector2(14, 2), INK, 5.0)


func _lines() -> Array:
	return conv["nodes"][_node].get("lines", [])


func _show() -> void:
	if _portrait != null:
		_portrait.queue_redraw()
	_name.text = str(speaker().get("name", "")).to_upper()
	for c in _choices.get_children():
		c.queue_free()
	var lines := _lines()
	if _line < lines.size():
		_text.text = str(lines[_line]["text"])
	if _line < lines.size() - 1:
		var more := ComicButton.new("▶  TAP TO CONTINUE", Color("#f2f2f2"))
		more.font_size = 22
		more.pressed.connect(advance)
		_choices.add_child(more)
		ComicButton.focus_first.call_deferred(_choices)
		return
	var opts := Dialogue.choices(conv, _node, progress)
	for i in opts.size():
		var b := ComicButton.new("%d.  %s" % [i + 1, opts[i]["text"]], Color("#ffd400") if i == 0 else Color.WHITE)
		var idx: int = opts[i]["index"]
		b.pressed.connect(func(): choose(idx))
		_choices.add_child(b)
	ComicButton.focus_first.call_deferred(_choices)


## Next line (when lines are left).
func advance() -> void:
	if _line < _lines().size() - 1:
		_line += 1
		_show()


## Picks choice `index` of the current node (its index in the file).
func choose(index: int) -> void:
	var r := Dialogue.pick(conv, _node, index, progress)
	if r["start_mission"] != "":
		_start = r["start_mission"]
	if r["end"]:
		close()
		return
	_node = r["next"]
	_line = 0
	_show()


## Picks the n-th visible choice (keys 1-4, tests).
func choose_visible(n: int) -> void:
	var opts := Dialogue.choices(conv, _node, progress)
	if _line >= _lines().size() - 1 and n < opts.size():
		choose(opts[n]["index"])


func close() -> void:
	closed.emit(_start)
	queue_free()


func _unhandled_input(e: InputEvent) -> void:
	if not e is InputEventKey and ComicButton.wake_focus(e, _choices):
		get_viewport().set_input_as_handled()
		return
	if not e is InputEventKey or not e.pressed or e.echo:
		return
	if e.keycode in [KEY_ENTER, KEY_SPACE, KEY_KP_ENTER] and _line < _lines().size() - 1:
		advance()
	elif e.keycode >= KEY_1 and e.keycode <= KEY_4:
		choose_visible(e.keycode - KEY_1)
	elif e.keycode == KEY_ENTER:
		choose_visible(0)
	get_viewport().set_input_as_handled()
