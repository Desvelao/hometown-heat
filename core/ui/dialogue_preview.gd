extends Control
## Conversation preview: plays a conversation without playing the game.
## Pick a pack and a conversation, set the progress it should see (missions done, respect, money) and play
## it in the real dialogue box. Nothing is saved. Run: make preview (or DEV on the title screen).

const TITLE := "res://scenes/title.tscn"

var packs: Array[MissionPack] = []
var pack: MissionPack
var progress := Progress.new()
var log_lines: Array[String] = []
var _left: VBoxContainer
var _right: VBoxContainer
var _log: Label
var box: DialogueBox


static func all_packs() -> Array[MissionPack]:
	var out: Array[MissionPack] = []
	for dir in Packs.mission_dirs():
		out.append(MissionPack.load_from(dir))
	for c in Packs.city_ids():
		var own := Packs.city_dir(c) + "/missions"
		if DirAccess.dir_exists_absolute(own):
			for d in DirAccess.get_directories_at(own):
				out.append(MissionPack.load_from(own + "/" + d))
	return out


func _ready() -> void:
	InputSetup.ensure_actions()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color("#e8d9b8")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 20
	row.offset_top = 20
	row.offset_right = -20
	row.offset_bottom = -330
	row.add_theme_constant_override("separation", 30)
	add_child(row)
	var ls := ScrollContainer.new()
	ls.custom_minimum_size.x = 420
	ls.follow_focus = true
	row.add_child(ls)
	_left = VBoxContainer.new()
	_left.add_theme_constant_override("separation", 6)
	ls.add_child(_left)
	var rs := ScrollContainer.new()
	rs.follow_focus = true
	rs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(rs)
	_right = VBoxContainer.new()
	_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right.add_theme_constant_override("separation", 6)
	rs.add_child(_right)
	packs = all_packs()
	use_pack(0)


func use_pack(i: int) -> void:
	pack = packs[i]
	progress = Progress.new()
	_refresh()


func _refresh() -> void:
	for c in _left.get_children() + _right.get_children():
		c.queue_free()
	var head := Hud.comic_label(36, Color("#ff2d55"), 6)
	head.text = "CONVERSATIONS"
	_left.add_child(head)
	var back := ComicButton.new("BACK", Color("#ff2d55"))
	back.font_size = 22
	back.pressed.connect(func(): get_tree().change_scene_to_file(TITLE))
	_left.add_child(back)
	for i in packs.size():
		var p := packs[i]
		var b := ComicButton.new("PACK: " + p.title.to_upper(), Color("#ffd400") if p == pack else Color.WHITE)
		b.font_size = 22
		b.pressed.connect(func(): use_pack(i))
		_left.add_child(b)
	var ids := pack.dialogue.keys()
	ids.sort()
	for id in ids:
		var b := ComicButton.new("▶  " + str(id), Color("#7ed957"))
		b.font_size = 22
		b.pressed.connect(func(): play(str(id)))
		_left.add_child(b)
	var state := Hud.comic_label(30, Color("#1e90ff"), 6)
	state.text = "STATE  ·  $%d" % progress.money
	_right.add_child(state)
	var reset := ComicButton.new("RESET", Color("#ff2d55"))
	reset.font_size = 22
	reset.pressed.connect(func():
		progress = Progress.new()
		_refresh())
	_right.add_child(reset)
	for c in pack.crews:
		var crew := str(c["id"])
		var b := ComicButton.new("%s RESPECT %d   (+10)" % [str(c["name"]).to_upper(), progress.respect_of(crew)], Color(str(c["color"])))
		b.font_size = 22
		b.pressed.connect(func():
			progress.add_respect(crew, 10)
			_refresh())
		_right.add_child(b)
	var mids := pack.missions.keys()
	mids.sort()
	for mid in mids:
		var done := progress.is_done(str(mid))
		var b := ComicButton.new(("✔ " if done else "·  ") + str(mid), Color("#7ed957") if done else Color.WHITE)
		b.font_size = 22
		b.pressed.connect(func():
			if progress.is_done(str(mid)):
				progress.done.erase(str(mid))
			else:
				progress.mark_done(str(mid))
			_refresh())
		_right.add_child(b)
	_log = Label.new()
	_log.add_theme_color_override("font_color", Color("#111111"))
	_log.text = "\n".join(log_lines.slice(-6))
	_right.add_child(_log)


func play(conv_id: String) -> void:
	if box != null:
		box.close()
	box = DialogueBox.new(pack.dialogue[conv_id], progress)
	box.closed.connect(func(start):
		box = null
		log_lines.append("%s ended%s" % [conv_id, ("  ->  starts mission " + start) if start != "" else ""])
		_refresh())
	add_child(box)


func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("ui_cancel") and box == null:
		get_tree().change_scene_to_file(TITLE)
