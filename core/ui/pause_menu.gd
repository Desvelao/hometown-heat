class_name PauseMenu
extends CanvasLayer
## PAUSED: RESUME, SETTINGS, QUIT TO TITLE and a reminder of how saving works. Pauses the whole tree while
## open (traffic, police, sounds); opened by Esc, Start, Android back, the touch "II" button, or the game
## going to the background.

signal closed
signal quit
signal changed(key: String) ## a setting changed in SETTINGS

const HINT := "Money and missions save by themselves. Save your spot, weapons and garage at a safehouse."

var settings: GameSettings
var settings_menu: SettingsMenu
var _panel: PanelContainer
var _col: VBoxContainer


func _init(p_settings: GameSettings) -> void:
	settings = p_settings
	layer = 25
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	get_tree().paused = true
	_panel = MenuPanel.styled_panel(520)
	add_child(_panel)
	_col = VBoxContainer.new()
	_col.add_theme_constant_override("separation", 12)
	_panel.add_child(_col)
	var head := Hud.comic_label(56, Color("#ffd400"), 10)
	head.text = "PAUSED"
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_col.add_child(head)
	for it in [["RESUME", Color("#2fb45a"), resume], ["SETTINGS", Color("#1e90ff"), open_settings],
			["QUIT TO TITLE", Color("#ff2d55"), quit_to_title]]:
		var b := ComicButton.new(it[0], it[1])
		b.font_size = 34
		b.custom_minimum_size.y = 66
		if it[0] != "RESUME":
			b.text_color = Color.WHITE
		b.pressed.connect(it[2])
		_col.add_child(b)
	var hint := Label.new()
	hint.text = HINT
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size.x = 470
	hint.add_theme_color_override("font_color", Color("#c9d1e0"))
	_col.add_child(hint)
	ComicButton.focus_first.call_deferred(_col)


func open_settings() -> void:
	if settings_menu != null:
		return
	settings_menu = SettingsMenu.new(settings)
	settings_menu.changed.connect(func(k): changed.emit(k))
	settings_menu.closed.connect(func():
		settings_menu = null
		_panel.visible = true
		ComicButton.focus_first.call_deferred(_col))
	_panel.visible = false
	add_child(settings_menu)


func resume() -> void:
	get_tree().paused = false
	closed.emit()
	queue_free()


func quit_to_title() -> void:
	get_tree().paused = false
	quit.emit()
	queue_free()


func _unhandled_input(e: InputEvent) -> void:
	if settings_menu != null or is_queued_for_deletion():
		return # closed this frame: the next press belongs to whatever is under it
	if ComicButton.wake_focus(e, _col):
		get_viewport().set_input_as_handled()
	elif e.is_action_pressed("pause") or e.is_action_pressed("ui_cancel"):
		resume()
		get_viewport().set_input_as_handled()
