class_name LoadingScreen
extends CanvasLayer
## Covers the screen while the game is built, with a turning wheel and a progress bar. It lives on the root, so
## it outlasts the title. The game calls `step` between its stages, which lets a frame be drawn.

const INK := Color("#111111")

var fraction := 0.0
var _art: Control
var _angle := 0.0


func _init() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	var bg := ColorRect.new()
	bg.color = Color("#1b2a4a")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg) # it also swallows clicks and touches
	_art = Control.new()
	_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_art.draw.connect(_draw_art)
	add_child(_art)
	var label := Hud.comic_label(48, Color("#ffd400"), 8)
	label.text = "LOADING"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	label.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(label)


func _process(dt: float) -> void:
	_angle = fmod(_angle + dt * 6.0, TAU)
	_art.queue_redraw()


func _draw_art() -> void:
	var c := _art.size / 2.0
	var wheel := c + Vector2(0.0, -100.0)
	_art.draw_arc(wheel, 36.0, 0.0, TAU, 32, INK, 20.0)
	_art.draw_arc(wheel, 36.0, _angle, _angle + TAU * 0.7, 32, Color("#2fb45a"), 10.0)
	var bar := Rect2(c + Vector2(-200.0, 60.0), Vector2(400.0, 26.0))
	_art.draw_rect(bar.grow(6.0), INK)
	_art.draw_rect(Rect2(bar.position, Vector2(bar.size.x * fraction, bar.size.y)), Color("#ff9f1a"))


## Shows how far the loading is (0..1, never backwards) and waits for that to be on screen.
func step(p_fraction: float) -> void:
	fraction = clampf(maxf(fraction, p_fraction), 0.0, 1.0)
	await get_tree().process_frame


## Loads the scene at `path` behind this screen and makes it the current one. The scene must have a `loading`
## property, call `step` while it builds itself and `queue_free` this screen when it is done.
func change_scene(path: String) -> void:
	await step(0.0)
	await step(0.0) # the first frame is only drawn once this one has ended
	ResourceLoader.load_threaded_request(path)
	var progress := []
	while ResourceLoader.load_threaded_get_status(path, progress) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		await step(0.1 * float(progress[0]))
	var packed: PackedScene = null
	if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_LOADED:
		packed = ResourceLoader.load_threaded_get(path) as PackedScene
	if packed == null:
		push_warning("loading screen: could not load %s" % path)
		queue_free() # back to the screen underneath rather than covering it for good
		return
	await step(0.1)
	var tree := get_tree()
	var scene := packed.instantiate()
	scene.set("loading", self)
	tree.current_scene.queue_free()
	tree.root.add_child(scene)
	tree.current_scene = scene
