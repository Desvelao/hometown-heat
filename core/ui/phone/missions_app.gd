extends RefCounted
## The phone's MISSIONS app: the running mission (objectives, time left), giving it up, and the mission packs.

var _key := "" ## mission and step the page was built for
var _time: Label
var _confirm := false ## GIVE UP was pressed: asking to be sure


func build(phone: PhoneMenu, col: VBoxContainer) -> void:
	var now := _status(phone)
	_key = _key_of(now)
	_time = null
	if now.is_empty():
		_confirm = false
		PhoneMenu.line(col, "NO MISSION RUNNING")
		var packs := ComicButton.new(phone.tr("MISSIONS: %s") % phone.pack.title.to_upper(), Color("#ffd400"))
		packs.pressed.connect(func():
			phone.packs_requested.emit()
			phone.close())
		col.add_child(packs)
		return
	PhoneMenu.line(col, str(now["title"]).to_upper(), 30, Color("#ffd400"))
	_time = PhoneMenu.line(col, "", 24, Color("#ff4fd8"))
	_show_time(phone, float(now["time"]))
	for s in now["steps"]:
		var color := Color("#9aa3b5")
		if s["current"]:
			color = Color.WHITE
		elif s["done"]:
			color = Color("#7ed957")
		PhoneMenu.line(col, ("▶ " if s["current"] else "◉ " if s["done"] else "◆ ") + str(s["text"]), 22, color)
	if _confirm:
		PhoneMenu.line(col, "GIVE UP THIS MISSION?")
		_button(col, "YES", Color("#ff2d55"), func():
			_confirm = false
			phone.cancel_requested.emit()
			phone.busy = false
			phone.rebuild.call_deferred())
		_button(col, "NO", Color("#7ed957"), func():
			_confirm = false
			phone.rebuild.call_deferred())
		return
	_button(col, "SHOW ON MAP", Color("#1e90ff"), phone.open_map)
	_button(col, "GIVE UP MISSION", Color("#ff2d55"), func():
		_confirm = true
		phone.rebuild.call_deferred())


## Mission clocks run while the phone is open, and the mission may move on or end.
func refresh(phone: PhoneMenu) -> void:
	var now := _status(phone)
	if _key_of(now) != _key:
		_confirm = false
		phone.busy = not now.is_empty()
		phone.rebuild()
	elif not now.is_empty():
		_show_time(phone, float(now["time"]))


func _status(phone: PhoneMenu) -> Dictionary:
	return phone.status.call() if phone.status.is_valid() else {}


static func _key_of(now: Dictionary) -> String:
	return "" if now.is_empty() else "%s/%d" % [now["id"], now["step"]]


func _show_time(phone: PhoneMenu, seconds: float) -> void:
	_time.visible = seconds >= 0.0
	var s := int(ceil(maxf(seconds, 0.0)))
	_time.text = phone.tr("TIME LEFT %s") % ("%d:%02d" % [floori(s / 60.0), s % 60])


func _button(col: VBoxContainer, text: String, color: Color, action: Callable) -> void:
	var b := ComicButton.new(text, color)
	if color != Color("#7ed957"):
		b.text_color = Color.WHITE
	b.pressed.connect(action)
	col.add_child(b)
