class_name WardrobeScreen
extends MenuPanel
## The safehouse wardrobe: one character at a time, turning, with its name and WEAR or BUY. Left and right (keys,
## d-pad or the arrow buttons) look through them; cancel closes. A MenuPanel so the game waits as for any menu.

const TURN := 1.2 ## rad/s the preview turns
const PREVIEW := Vector2(420, 260)

var progress: Progress
var choose: Callable ## (id) -> bool: wears the character, buying it first if needed
var index := 0
var _stage: Node3D
var _name: Label
var _wear: ComicButton


func _init(p_progress: Progress, p_choose: Callable) -> void:
	super("WARDROBE", [])
	progress = p_progress
	choose = p_choose
	var all := CharacterDef.all()
	index = maxi(0, all.find(CharacterDef.find(progress.character)))


func _ready() -> void:
	var panel := MenuPanel.styled_panel(500)
	add_child(panel)
	_col = VBoxContainer.new()
	_col.add_theme_constant_override("separation", 10)
	panel.add_child(_col)
	var head := Hud.comic_label(42, Color("#ffd400"), 8)
	head.text = tr(title)
	_col.add_child(head)
	_col.add_child(_build_preview())
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 10)
	_col.add_child(line)
	line.add_child(_arrow("<", -1))
	_name = Hud.comic_label(34, Color.WHITE, 6)
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	line.add_child(_name)
	line.add_child(_arrow(">", 1))
	_wear = ComicButton.new()
	_wear.pressed.connect(wear)
	_col.add_child(_wear)
	var close_b := ComicButton.new("CLOSE", Color("#ff2d55"))
	close_b.text_color = Color.WHITE
	close_b.pressed.connect(close)
	_col.add_child(close_b)
	refresh()
	ComicButton.focus_first.call_deferred(_col)


func shown() -> CharacterDef:
	return CharacterDef.all()[index]


func step(by: int) -> void:
	index = posmod(index + by, CharacterDef.all().size())
	refresh()


func wear() -> void:
	if shown().id != progress.character and choose.call(shown().id):
		refresh()


func refresh() -> void:
	if _stage == null:
		return
	var c := shown()
	_name.text = tr(c.display_name)
	var owned := c.owned_by(progress.characters)
	var worn := c.id == progress.character
	var can := not worn and (owned or progress.money >= c.price)
	_wear.text = tr("WEARING") if worn else (tr("WEAR") if owned else tr("BUY  ·  $%d") % c.price)
	_wear.color = Color("#7ed957") if can else Color("#9aa3b5")
	_wear.queue_redraw()
	for old in _stage.get_children():
		old.queue_free()
	var visual := Pedestrian._build_visual(c.colors["shirt"], c.id, c)
	visual.get_node("Silhouette").visible = false
	var anim := visual.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if anim != null:
		anim.autoplay = "idle"
	_stage.add_child(visual)


func _build_preview() -> Control:
	var box := SubViewportContainer.new()
	box.stretch = true
	box.custom_minimum_size = PREVIEW
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var view := SubViewport.new()
	view.own_world_3d = true
	view.transparent_bg = true
	view.msaa_3d = Viewport.MSAA_4X
	box.add_child(view)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 150, 0) # from the camera's side
	view.add_child(sun)
	var camera := Camera3D.new()
	camera.fov = 32.0
	camera.position = Vector3(0, 2.1, -3.7)
	view.add_child(camera)
	camera.look_at_from_position(camera.position, Vector3(0, 0.9, 0), Vector3.UP)
	_stage = Node3D.new()
	view.add_child(_stage)
	return box


func _arrow(text: String, by: int) -> ComicButton:
	var b := ComicButton.new(text, Color("#1e90ff"))
	b.custom_minimum_size.x = 70
	b.pressed.connect(func(): step(by))
	return b


func _process(dt: float) -> void:
	if _stage != null:
		_stage.rotation.y += TURN * dt


## Before the focus moves: left and right change the character.
func _input(e: InputEvent) -> void:
	for d in [["ui_left", -1], ["ui_right", 1]]:
		if e.is_action_pressed(d[0]):
			step(d[1])
			get_viewport().set_input_as_handled()
