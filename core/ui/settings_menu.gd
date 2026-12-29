class_name SettingsMenu
extends CanvasLayer
## SETTINGS, from the title screen and the pause menu: the language, and one page per group of options (SOUND,
## GRAPHICS, GAMEPLAY, TOUCH SCREEN, ACCESSIBILITY, and CONTROLS, which rebinds one key and one gamepad
## button per action). Every change is saved at once and announced with `changed(key)` so the game can apply
## it; volumes and bindings are applied here. Works while the game is paused.

signal changed(key: String)
signal closed

const VOLUME_STEP := 0.1
const PREVIEW := "res://scenes/dialogue_preview.tscn"
const QUALITY := ["high", "low"]
const AMOUNTS := ["few", "normal", "many"]
const EVENTS := ["off", "few", "normal", "many"]
const TOUCH := ["auto", "on", "off"]
const SIZES := ["small", "medium", "large"]
const SIDES := ["right", "left"]
var languages: Array = ["auto"] + GameSettings.LANGUAGES
const HOLD_MODES := ["hold", "toggle"]
const AIM := ["off", "low", "normal", "high"]
## Each language in its own words (not translated).
const LANGUAGE_NAMES := {"en": "ENGLISH", "es": "ESPAÑOL"}
const GREEN := Color("#7ed957")
const BLUE := Color("#1e90ff")
const RED := Color("#ff2d55")
const GREY := Color("#9aa3b5")
## Every page and its title; the main page offers the others.
const TITLES := {"main": "SETTINGS", "sound": "SOUND", "graphics": "GRAPHICS", "gameplay": "GAMEPLAY",
		"touch": "TOUCH SCREEN", "controls": "CONTROLS", "access": "ACCESSIBILITY", "content": "PLAYER AGE"}
const GATE_TITLE := "PARENTS ONLY" ## the keypad in front of more mature content (not a page of the main list)

var settings: GameSettings
var offers_preview := false ## debug builds, from the title screen: the conversation preview (set before adding)
var page := "main" ## a key of TITLES
var waiting := {} ## {"action", "kind"} while a rebind waits for its key or button
var gate := {} ## the parent PIN keypad while it is open: {mode "check" / "set", then, entered, first (set: typed once)}
var notice := "" ## a line on the keypad or the PLAYER AGE page, about what just happened
var gate_only := false ## opened just for the keypad (first run): leaving it closes the menu
var clock: Callable = func() -> float: return Time.get_unix_time_from_system() ## tests move it
var _title: Label
var _version: Label ## beside the title, on the main page
var _col: VBoxContainer
var _scroll: TouchScroll
var _buttons: Array[ComicButton] = []
var _page_buttons := {} ## page id -> the button that opens it (main page)


func _init(p_settings: GameSettings) -> void:
	settings = p_settings
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	var panel := MenuPanel.styled_panel(640)
	add_child(panel)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 10)
	panel.add_child(outer)
	var head := HBoxContainer.new()
	outer.add_child(head)
	_title = Hud.comic_label(42, Color("#ffd400"), 8)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	_version = Label.new()
	_version.text = "v%s" % AppInfo.version()
	_version.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_version.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_version.add_theme_font_size_override("font_size", Hud.scaled(20))
	_version.add_theme_color_override("font_color", Color("#cfe6ff"))
	head.add_child(_version)
	_scroll = TouchScroll.new()
	_scroll.custom_minimum_size.y = maxf(200.0, get_viewport().get_visible_rect().size.y - 250.0)
	outer.add_child(_scroll)
	_col = VBoxContainer.new()
	_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_col.add_theme_constant_override("separation", 10)
	_scroll.add_child(_col)
	var back_b := ComicButton.new("BACK", RED)
	back_b.text_color = Color.WHITE
	back_b.pressed.connect(back)
	outer.add_child(back_b)
	refresh()
	ComicButton.focus_first.call_deferred(_col)


## The CONTROLS page is offered where keys or a gamepad can be used.
static func offers_controls() -> bool:
	return not OS.has_feature("mobile") or not Input.get_connected_joypads().is_empty()


func refresh() -> void:
	if _col == null:
		return # not built yet (tests drive the changes without the UI)
	var focused := -1
	for i in _buttons.size():
		if is_instance_valid(_buttons[i]) and _buttons[i].has_focus():
			focused = i
	_buttons.clear()
	_page_buttons.clear()
	_scroll.navigates = waiting.is_empty()
	for c in _col.get_children():
		c.queue_free()
	if not waiting.is_empty():
		_title.text = tr("PRESS A %s…  (ESC CANCELS)") % tr("KEY" if waiting["kind"] == "key" else "BUTTON")
	else:
		_title.text = TITLES.get(page, GATE_TITLE)
	_version.visible = page == "main" and waiting.is_empty()
	if page == "main":
		_button(tr("LANGUAGE:  %s") % language_name(str(settings.get_value("language"))), BLUE,
				func(): cycle("language", languages))
		_page_button("sound")
		_page_button("graphics")
		_page_button("gameplay")
		_page_button("touch")
		if offers_controls():
			_page_button("controls")
		_page_button("access")
		if not ContentRules.locked():
			_page_button("content")
		if offers_preview:
			_button("DEV: CONVERSATIONS", Color("#8f5cff"), func(): get_tree().change_scene_to_file(PREVIEW))
	elif page == "content":
		var rules := ContentRules.from_settings(settings)
		_button(tr("PLAYER AGE:  %s") % tr(ContentRules.profile_label(rules.profile)), Color("#ffd400"), cycle_profile)
		for t in ContentRules.toggle_ids():
			_button("%s:  %s" % [tr(ContentRules.toggle_label(t)), tr(ContentRules.value_label(rules.value(t)))], BLUE,
					func(): cycle_toggle(t))
		_add_notice()
		_button(tr("PARENT PIN:  %s") % tr("SET" if ParentGate.from_settings(settings).has_code() else "NOT SET"), Color("#ff9f1a"),
				set_parent_code)
	elif page == "gate":
		_build_gate()
	elif page == "sound":
		_stepper("MUSIC", "music_volume")
		_stepper("EFFECTS", "sfx_volume")
	elif page == "graphics":
		_button(tr("QUALITY:  %s") % _up("quality"), BLUE, func(): cycle("quality", QUALITY))
		_button(tr("VEHICLES:  %s") % _up("vehicle_amount"), BLUE, func(): cycle("vehicle_amount", AMOUNTS))
		_button(tr("NIGHT LIGHTS:  %s") % tr("ON" if settings.get_value("night_lights") else "OFF"), BLUE,
				func(): toggle("night_lights"))
	elif page == "gameplay":
		_button(tr("WEATHER:  %s") % tr("ON" if settings.get_value("weather") else "OFF"), BLUE,
				func(): toggle("weather"))
		var weather: bool = settings.get_value("weather")
		var effects := tr("NEEDS WEATHER") if not weather else tr("ON" if settings.get_value("weather_gameplay") else "OFF")
		# Greyed and idle without weather: a press would change a value the label cannot show.
		_button(tr("WEATHER EFFECTS:  %s") % effects, BLUE if weather else GREY,
				func():
					if settings.get_value("weather"):
						toggle("weather_gameplay"))
		_button(tr("BREAKABLE PROPS:  %s") % tr("ON" if settings.get_value("breakable_props") else "OFF"), BLUE,
				func(): toggle("breakable_props"))
		_button(tr("VEHICLE JOBS:  %s") % tr("ON" if settings.get_value("vehicle_jobs") else "OFF"), BLUE,
				func(): toggle("vehicle_jobs"))
		_button(tr("STREET EVENTS:  %s") % _up("street_events"), BLUE, func(): cycle("street_events", EVENTS))
		_button(tr("STREET NAMES:  %s") % tr("ON" if settings.get_value("street_names") else "OFF"), BLUE,
				func(): toggle("street_names"))
		_button(tr("HOTWIRING:  %s") % tr("ON" if settings.get_value("hotwiring") else "OFF"), BLUE,
				func(): toggle("hotwiring"))
		_button(tr("LOCKPICKING:  %s") % tr("ON" if settings.get_value("lockpicking") else "OFF"), BLUE,
				func(): toggle("lockpicking"))
	elif page == "touch":
		_button(tr("TOUCH CONTROLS:  %s") % _up("touch_controls"), BLUE, func(): cycle("touch_controls", TOUCH))
		_button(tr("TOUCH SIZE:  %s") % _up("touch_size"), BLUE, func(): cycle("touch_size", SIZES))
		_button(tr("TOUCH BUTTONS:  %s HAND") % _up("touch_side"), BLUE, func(): cycle("touch_side", SIDES))
		_button(tr("TILT STEERING:  %s") % tr("ON" if settings.get_value("tilt_steering") else "OFF"), BLUE,
				func(): toggle("tilt_steering"))
	elif page == "access":
		_button(tr("TEXT SIZE:  %s") % _up("text_size"), BLUE, func(): cycle("text_size", SIZES))
		_button(tr("SUBTITLES:  %s") % tr("ON" if settings.get_value("subtitles") else "OFF"), BLUE, func(): toggle("subtitles"))
		_button(tr("FIRE, RUN, DRIFT:  %s") % _up("hold_mode"), BLUE, func(): cycle("hold_mode", HOLD_MODES))
		_button(tr("AIM ASSIST:  %s") % _up("aim_assist"), BLUE, func(): cycle("aim_assist", AIM))
		_button(tr("HINTS:  %s") % tr("ON" if settings.get_value("hints") else "OFF"), BLUE, func(): toggle("hints"))
		_button("SHOW HINTS AGAIN", Color("#ff9f1a"), reset_hints)
	else:
		var b: Dictionary = settings.get_value("bindings")
		for row in InputSetup.REBINDABLE:
			var action: String = row[0]
			var line := HBoxContainer.new()
			line.add_theme_constant_override("separation", 10)
			var l := Hud.comic_label(26, Color.WHITE, 6)
			l.text = row[1]
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			line.add_child(l)
			var key_b := _button(tr("KEY: %s") % InputSetup.describe(action, b, "key"), Color.WHITE,
					func(): start_rebind(action, "key"), line)
			key_b.custom_minimum_size.x = 190
			key_b.font_size = 24
			var pad_b := _button(tr("PAD: %s") % InputSetup.describe(action, b, "button"), Color.WHITE,
					func(): start_rebind(action, "button"), line)
			pad_b.custom_minimum_size.x = 190
			pad_b.font_size = 24
			_col.add_child(line)
		_button("RESET DEFAULTS", Color("#ff9f1a"), reset_controls)
	if focused >= 0 and focused < _buttons.size():
		_buttons[focused].grab_focus.call_deferred()


static func language_name(id: String) -> String:
	return TranslationServer.translate("AUTO") if id == "auto" else str(LANGUAGE_NAMES.get(id, id.to_upper()))


func _up(key: String) -> String:
	return tr(str(settings.get_value(key)).to_upper())


func _button(text: String, color: Color, action: Callable, parent: Node = null) -> ComicButton:
	var b := ComicButton.new(text, color)
	b.pressed.connect(action)
	(parent if parent != null else _col).add_child(b)
	_buttons.append(b)
	return b


## A button of the main page that opens page `id`.
func _page_button(id: String) -> void:
	_page_buttons[id] = _button(TITLES[id] + "  ▶", Color("#ffd400"), func(): show_page(id))


func _stepper(label: String, key: String) -> void:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 10)
	var l := Hud.comic_label(30, Color.WHITE, 6)
	l.text = "%s:  %d %%" % [tr(label), roundi(float(settings.get_value(key)) * 100.0)]
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(l)
	for d in [-1, 1]:
		var b := _button("-" if d < 0 else "+", GREEN, func(): step(key, d * VOLUME_STEP), line)
		b.custom_minimum_size.x = 80
		b.font_size = 44
	_col.add_child(line)


# --- changes (public for tests) -----------------------------------------------------------------------

## The next player age (little, junior, teen, full, custom, little...). False when the parental gate was needed first.
func cycle_profile() -> bool:
	var ids: Array = ContentRules.profile_ids() + [ContentRules.CUSTOM]
	var i := ids.find(ContentRules.from_settings(settings).profile)
	return choose_profile(str(ids[(i + 1) % ids.size()]))


## Picks a player age. Anything more mature than now asks the parental gate first (returns false until it opens).
func choose_profile(id: String) -> bool:
	var to := ContentRules.values_of(settings) if id == ContentRules.CUSTOM else ContentRules.preset(id)
	return _content_change(func(): ContentRules.apply_profile(settings, id), to)


func cycle_toggle(toggle: String) -> bool:
	var opts := ContentRules.options(toggle)
	var i := opts.find(ContentRules.from_settings(settings).value(toggle))
	return change_toggle(toggle, str(opts[(i + 1) % opts.size()]))


## Sets one content toggle (the age becomes CUSTOM); a more mature value asks the parental gate.
func change_toggle(toggle: String, v: String) -> bool:
	var to := ContentRules.values_of(settings)
	to[toggle] = v
	return _content_change(func(): ContentRules.apply_toggle(settings, toggle, v), to)


## More mature asks the PIN. With no PIN yet, a restriction has one chosen first, so a child cannot undo it; a
## step up only chooses the PIN, and is asked for again (whoever types a new PIN has not shown they are a parent).
func _content_change(apply: Callable, to: Dictionary) -> bool:
	var has_pin := ParentGate.from_settings(settings).has_code()
	var up := ParentGate.needed(ContentRules.values_of(settings), to)
	if has_pin and up:
		open_gate(func(): _commit_content(apply))
		return false
	if not has_pin and up:
		open_gate(func(): notice = "PIN SET. CHOOSE THE AGE AGAIN.", "set")
		return false
	if not has_pin and ParentGate.restricts(to):
		open_gate(func(): _commit_content(apply), "set")
		return false
	_commit_content(apply)
	return true


func _commit_content(apply: Callable) -> void:
	apply.call()
	settings.set_value("content_chosen", true)
	settings.save()
	changed.emit("content_profile")
	refresh()


## Opens the PIN keypad: `then` runs once the PIN is typed (mode "check") or a new PIN is chosen (mode "set").
func open_gate(then: Callable, mode: String = "check") -> void:
	gate = {"mode": mode, "then": then, "entered": "", "first": ""}
	notice = ""
	show_page("gate")


## The PARENT PIN button: choose a PIN (the old one is asked first if there is one).
func set_parent_code() -> void:
	if ParentGate.from_settings(settings).has_code():
		open_gate(func(): open_gate(Callable(), "set"))
	else:
		open_gate(Callable(), "set")


func gate_press(digit: String) -> void:
	if gate.is_empty() or str(gate["entered"]).length() >= ParentGate.CODE_LENGTH:
		return
	gate["entered"] = str(gate["entered"]) + digit
	refresh()


func gate_delete() -> void:
	if not gate.is_empty() and str(gate["entered"]) != "":
		gate["entered"] = str(gate["entered"]).left(-1)
		refresh()


## OK on the keypad. True when the PIN opened it (or the new PIN was kept).
func gate_ok() -> bool:
	if gate.is_empty():
		return false
	var entered := str(gate["entered"])
	var setting: bool = gate["mode"] == "set"
	if setting:
		if not ParentGate.valid_code(entered):
			return _refuse("")
		if str(gate["first"]) == "": # typed twice: a slip would lock the parent out
			gate["first"] = entered
			return _refuse("TYPE IT AGAIN")
		if entered != str(gate["first"]):
			gate["first"] = ""
			return _refuse("THE TWO DID NOT MATCH")
		settings.set_value("parent_code", entered)
		settings.save()
	else:
		var wait := ParentGate.locked_for(settings, clock.call())
		if wait > 0.0:
			return _refuse(tr("TOO MANY TRIES. WAIT %d S") % ceili(wait))
		if not ParentGate.from_settings(settings).opens(entered):
			ParentGate.note_wrong(settings, clock.call())
			return _refuse("WRONG PIN")
		ParentGate.note_right(settings)
	var then: Callable = gate["then"]
	gate = {}
	notice = ""
	show_page("content")
	if then.is_valid():
		then.call()
		refresh()
	return true


## The keypad starts again, saying why.
func _refuse(why: String) -> bool:
	gate["entered"] = ""
	notice = why
	refresh()
	return false


func _add_notice() -> void:
	if notice == "":
		return
	var l := Hud.comic_label(26, Color("#ff9f1a"), 6)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.text = tr(notice)
	_col.add_child(l)


func _gate_key(key: String, line: HBoxContainer) -> void:
	var b := _button(key, GREEN if key == "OK" else (RED if key == "DEL" else Color.WHITE), func(): _gate_pressed(key), line)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.font_size = 40


func _gate_pressed(key: String) -> void:
	if key == "OK":
		gate_ok()
	elif key == "DEL":
		gate_delete()
	else:
		gate_press(key)


func _build_gate() -> void:
	var l := Hud.comic_label(30, Color.WHITE, 6)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.text = tr("CHOOSE A 4-DIGIT PARENT PIN") if gate.get("mode", "") == "set" else tr("ENTER THE PARENT PIN")
	_col.add_child(l)
	var shown := Hud.comic_label(48, Color("#ffd400"), 8)
	shown.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	shown.text = "•".repeat(str(gate.get("entered", "")).length())
	if shown.text == "":
		shown.text = "_"
	_col.add_child(shown)
	_add_notice()
	var rows := [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["DEL", "0", "OK"]]
	for r in rows:
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 10)
		for k in r:
			_gate_key(str(k), line)
		_col.add_child(line)

## Raises or lowers a 0..1 setting by `delta`.
func step(key: String, delta: float) -> void:
	var v := clampf(snappedf(float(settings.get_value(key)) + delta, 0.01), 0.0, 1.0)
	_apply(key, v)


func cycle(key: String, options: Array) -> void:
	settings.cycle(key, options)
	_apply(key, settings.get_value(key))


func toggle(key: String) -> void:
	_apply(key, not bool(settings.get_value(key)))


func show_page(p: String) -> void:
	var had_focus := _has_focus()
	page = p
	waiting = {}
	refresh()
	ComicButton.focus_first.call_deferred(_col, had_focus)


## The next key ("key") or gamepad button ("button") pressed becomes `action`'s.
func start_rebind(action: String, kind: String) -> void:
	waiting = {"action": action, "kind": kind}
	refresh()


## Takes a press while a rebind waits. True when the event was used (bound or cancelled).
func capture(e: InputEvent) -> bool:
	if waiting.is_empty():
		return false
	if e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
		waiting = {}
		refresh()
		return true
	var b := InputSetup.binding_from_event(e)
	if not b.has(waiting["kind"]):
		return false
	var bindings := InputSetup.rebind(settings.get_value("bindings"), waiting["action"], waiting["kind"], int(b[waiting["kind"]]))
	waiting = {}
	_apply("bindings", bindings)
	return true


## Every first-time hint shows again.
func reset_hints() -> void:
	_apply("hints_seen", [])


func reset_controls() -> void:
	_apply("bindings", {})


func _apply(key: String, v: Variant) -> void:
	settings.set_value(key, v)
	settings.save()
	if key in ["music_volume", "sfx_volume"]:
		Sfx.apply_settings(settings)
	elif key == "bindings":
		InputSetup.ensure_actions(settings.get_value("bindings"))
	elif key == "breakable_props":
		PropField.enabled = bool(v)
	elif key == "night_lights":
		NightLights.apply(get_tree() if is_inside_tree() else null, NightLights.night, bool(v))
	elif key == "language":
		GameSettings.apply_language(settings)
	elif key == "text_size":
		Hud.apply_settings(settings)
	changed.emit(key)
	refresh()


func close() -> void:
	closed.emit()
	queue_free()


func back() -> void:
	if page == "gate" and not gate_only:
		gate = {}
		notice = ""
		show_page("content")
		return
	if page != "main" and not gate_only:
		var from := page
		var had_focus := _has_focus()
		show_page("main")
		if had_focus: # keys and gamepads stay on the button of the page just left
			_focus_page_button.call_deferred(from)
		return
	close()


func _has_focus() -> bool:
	return is_inside_tree() and get_viewport().gui_get_focus_owner() != null


func _focus_page_button(id: String) -> void:
	if _page_buttons.has(id):
		(_page_buttons[id] as ComicButton).grab_focus()


func _input(e: InputEvent) -> void:
	if is_queued_for_deletion():
		return
	if capture(e):
		get_viewport().set_input_as_handled()
	elif not waiting.is_empty() and (e is InputEventKey or e is InputEventJoypadButton):
		get_viewport().set_input_as_handled() # nothing else reacts while waiting for the press


func _unhandled_input(e: InputEvent) -> void:
	if is_queued_for_deletion():
		return # closed this frame
	if ComicButton.wake_focus(e, _col):
		get_viewport().set_input_as_handled()
	elif e.is_action_pressed("ui_cancel"):
		back()
		get_viewport().set_input_as_handled()
