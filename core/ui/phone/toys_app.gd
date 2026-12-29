extends RefCounted
## The phone's TOYS app: pick the RC car or the drone, one of its saved profiles and the owned parts fitted to
## it, then send it out. Changes are saved as they are made.

var kind := ""


func build(phone: PhoneMenu, col: VBoxContainer) -> void:
	var progress := phone.progress
	if kind == "": # the first one the player owns
		kind = "drone" if progress.toys.has("drone") and not progress.toys.has("rc") else "rc"
	var tabs := _row(col)
	for v in ToyLoadout.vehicles():
		var id := str(v["id"])
		_button(tabs, phone.tr(str(v["name"]).to_upper()), Color("#1e90ff") if id == kind else Color("#9aa3b5"), func():
			kind = id
			phone.rebuild.call_deferred())
	if not progress.toys.has(kind):
		PhoneMenu.line(col, "BUY IT AT A TOY SHOP")
		return
	var slot := progress.toy_slot(kind)
	var profiles := _row(col)
	for i in ToyLoadout.PROFILES:
		_button(profiles, phone.tr("PROFILE %d") % (i + 1), Color("#ffd400") if i == slot else Color("#9aa3b5"), func():
			progress.set_toy_slot(kind, i)
			progress.save()
			phone.rebuild.call_deferred())
	var loadout := progress.toy_loadout(kind)
	var any := false
	for p in ToyLoadout.parts():
		var id := str(p["id"])
		if not progress.toys.has(id) or not ToyLoadout.fits(id, kind):
			continue
		any = true
		var on := loadout.has(id)
		var text := "%s  %s" % ["◉" if on else "◆", phone.tr(str(p["name"]).to_upper())]
		_button(col, text, Color("#7ed957") if on else Color("#9aa3b5"), func():
			progress.set_toy_loadout(kind, slot, ToyLoadout.toggle(loadout, id))
			progress.save()
			phone.rebuild.call_deferred())
	if not any:
		PhoneMenu.line(col, "NO PARTS YET: TOY SHOPS SELL THEM", 22, Color("#9aa3b5"))
	PhoneMenu.line(col, summary(kind, loadout), 22)
	var why: String = phone.toy_block.call(kind) if phone.toy_block.is_valid() else ""
	_button(col, "LAUNCH", Color("#ff9f1a") if why == "" else Color("#9aa3b5"), func():
		if why != "":
			return
		phone.close() # first: the toy cannot go out while the phone is open
		phone.toy_launch_requested.emit(kind))
	if why != "":
		PhoneMenu.line(col, why, 22, Color("#ff2d55"))


## Battery, range, top speed and health the loadout gives, and what it carries.
static func summary(p_kind: String, loadout: Array) -> String:
	var s := ToyLoadout.stats(p_kind, loadout)
	var session := RemoteSession.new(p_kind, float(s["battery"]), float(s["range"]))
	var speed := ToyFactory.rc_def().max_speed if p_kind == "rc" else RemoteSession.DRONE_SPEED
	var health := ToyFactory.rc_def().toughness if p_kind == "rc" else float(ToyLoadout.item("drone").get("health", 30.0))
	var out: String = TranslationServer.translate("BATTERY %d S  ·  RANGE %d M  ·  SPEED %d KM/H  ·  HEALTH %d") % [
			roundi(session.capacity), roundi(session.signal_range), roundi(speed * float(s["speed"]) * 3.6),
			roundi(health * float(s["health"]))]
	if int(s["bombs"]) > 0:
		out += "  ·  " + TranslationServer.translate("BOMBS %d") % int(s["bombs"])
	if int(s["rounds"]) > 0:
		out += "  ·  " + TranslationServer.translate("ROUNDS %d") % int(s["rounds"])
	return out


static func _row(col: VBoxContainer) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	col.add_child(row)
	return row


static func _button(parent: Container, text: String, color: Color, action: Callable) -> void:
	var b := ComicButton.new(text, color)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(action)
	parent.add_child(b)
