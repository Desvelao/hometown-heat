class_name PacksScreen
extends CanvasLayer
## PACKS, from the title screen: where this device expects content packs, what was found there and why a pack
## did not load. RESCAN looks again, so a pack copied while the game is open shows up.

signal rescanned
signal closed

const BLUE := Color("#1e90ff")
const RED := Color("#ff2d55")
const YELLOW := Color("#ffd400")
const WRONG := Color("#ff9b8f")

var _col: VBoxContainer


func _init() -> void:
	layer = 30


func _ready() -> void:
	var panel := MenuPanel.styled_panel(900)
	add_child(panel)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 10)
	panel.add_child(outer)
	var title := Hud.comic_label(42, YELLOW, 8)
	title.text = "PACKS"
	outer.add_child(title)
	var scroll := TouchScroll.new()
	scroll.custom_minimum_size.y = maxf(200.0, get_viewport().get_visible_rect().size.y - 260.0)
	outer.add_child(scroll)
	_col = VBoxContainer.new()
	_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_col.add_theme_constant_override("separation", 10)
	scroll.add_child(_col)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	outer.add_child(row)
	for spec in [["RESCAN", BLUE, rescan], ["COPY FOLDER PATH", BLUE, copy_path], ["BACK", RED, close]]:
		var b := ComicButton.new(spec[0], spec[1])
		b.text_color = Color.WHITE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(spec[2])
		row.add_child(b)
	refresh()
	ComicButton.focus_first.call_deferred(row)


## The text of the screen, top to bottom: [{text, color}]. Pure but for the folders (tests read it).
static func lines() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var add := func(text: String, color: Color = Color.WHITE): out.append({"text": text, "color": color})
	var list := Packs.list() # resolves the folders, so the warnings below are complete
	add.call(TranslationServer.translate("Copy packs (a .zip or a folder) here:"))
	add.call(DataDirs.shown(DataDirs.packs_dir()), YELLOW)
	if not OS.has_feature("mobile"):
		add.call(TranslationServer.translate("To use another folder, set %s. %s moves all the game's data.")
				% [DataDirs.PACKS_ENV, DataDirs.DATA_ENV])
	for w in DataDirs.warnings:
		add.call(w, WRONG)
	if list.is_empty():
		add.call(TranslationServer.translate("No packs installed."))
	for p in list:
		var head := "%s  %s" % [p["title"], p["version"]]
		add.call("%s  ·  %s" % [head.strip_edges(), p["file"]], Color("#7ed957") if p["error"] == "" else WRONG)
		if not p["cities"].is_empty():
			add.call("    %s %s" % [TranslationServer.translate("Cities:"), ", ".join(p["cities"])])
		if not p["missions"].is_empty():
			add.call("    %s %s" % [TranslationServer.translate("Missions:"), ", ".join(p["missions"])])
		if p["error"] != "":
			add.call("    " + p["error"], WRONG)
	return out


func refresh() -> void:
	for c in _col.get_children():
		c.queue_free()
	for line in lines():
		var l := Label.new()
		l.text = line["text"]
		l.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		l.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY if line["color"] == YELLOW else TextServer.AUTOWRAP_WORD_SMART
		l.add_theme_font_size_override("font_size", Hud.scaled(24))
		l.add_theme_color_override("font_color", line["color"])
		_col.add_child(l)


func rescan() -> void:
	Packs.rescan()
	refresh()
	rescanned.emit()


func copy_path() -> void:
	DisplayServer.clipboard_set(DataDirs.shown(DataDirs.packs_dir()))


func close() -> void:
	closed.emit()
	queue_free()


func _unhandled_input(e: InputEvent) -> void:
	if ComicButton.wake_focus(e, self):
		get_viewport().set_input_as_handled()
	elif e.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()
