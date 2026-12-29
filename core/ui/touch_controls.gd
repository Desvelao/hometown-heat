class_name TouchControls
extends CanvasLayer
## On-screen controls for phones: a floating joystick on the left half (steering, or walking direction on
## foot); on the right GAS, BRAKE and DRIFT in a car, RUN on foot, and EXIT / ENTER. Read `steer`, `stick`,
## `gas`, `brake`, `drift`; `enter_pressed` fires on EXIT / ENTER.

signal enter_pressed
signal phone_pressed
signal weapon_pressed
signal radio_pressed
signal siren_pressed
signal pause_pressed

var steer: float:
	get:
		return _stick.vector.x if _stick != null else 0.0
var gas: bool:
	get:
		return not _on_foot and _gas != null and _gas.held
var brake: bool:
	get:
		return not _on_foot and _brake != null and _brake.held
var armed := true ## false (age profile: nothing to fire): on foot, FIRE and WEAPON are hidden
var fire: bool: ## on foot: the FIRE button (GAS's place) is held
	get:
		return _on_foot and _gas != null and _gas.held
var drift: bool:
	get:
		return _drift != null and _drift.held
## The whole stick deflection (x east, y south), for walking.
var stick: Vector2:
	get:
		return _stick.vector if _stick != null else Vector2.ZERO

var _stick: FloatingJoystick
var _gas: TouchButton
var _brake: TouchButton
var _drift: TouchButton
var _enter: TouchButton
var _phone: TouchButton
var _radio: TouchButton
var _siren: TouchButton
var _has_siren := false ## the car being driven has one
var _fire: TouchButton ## the toy gun
var _payload: TouchButton ## the toy's bomb or charge
var _pause: TouchButton
var _on_foot := false
var _remote := false ## steering a toy: the real body's on-foot state is kept in `_foot_before_remote`
var _foot_before_remote := false
var scale_k := 1.0 ## touch size setting (GameSettings.TOUCH_SCALE)
var left_handed := false ## action buttons on the left, the stick on the right


## mode: "auto" (shown on touch screens), "on" or "off".
func _init(mode: String = "auto") -> void:
	layer = 10
	_set_mode(mode)


func _set_mode(mode: String) -> void:
	visible = mode == "on" or (mode == "auto" and DisplayServer.is_touchscreen_available())


## Applies the touch settings: mode (auto / on / off), size (small / medium / large), side (right / left).
func configure(mode: String, p_size: String, side: String) -> void:
	_set_mode(mode)
	scale_k = float(GameSettings.TOUCH_SCALE.get(p_size, 1.0))
	left_handed = side == "left"
	if _stick != null:
		_layout()


func _ready() -> void:
	_stick = FloatingJoystick.new()
	_stick.name = "Steer"
	add_child(_stick)
	_gas = _button("GAS", Color("#2fb45a"))
	_brake = _button("BRAKE", Color("#ff2d55"))
	_drift = _button("DRIFT", Color("#ff9f1a"))
	_enter = _button("EXIT", Color("#ffd400"))
	_enter.pressed.connect(func(): enter_pressed.emit())
	_phone = _button("PHONE", Color("#1e90ff"))
	_phone.pressed.connect(func(): phone_pressed.emit())
	_radio = _button("RADIO", Color("#8f5cff"))
	_radio.pressed.connect(func(): radio_pressed.emit())
	_siren = _button("SIREN", Color("#00b8c4"))
	_siren.pressed.connect(func(): siren_pressed.emit())
	_fire = _button("FIRE", Color("#ff7a3d"))
	_payload = _button("BOOM", Color("#ff2d55"))
	_fire.visible = false
	_payload.visible = false
	_pause = _button("II", Color("#2d3039"))
	_pause.pressed.connect(func(): pause_pressed.emit())
	_brake.pressed.connect(func():
		if _on_foot:
			weapon_pressed.emit())
	get_viewport().size_changed.connect(_layout)
	_layout()
	set_on_foot(_on_foot)


## Holding the toy's FIRE button.
var toy_fire: bool:
	get:
		return _fire != null and _fire.visible and _fire.held


## Holding the toy's BOOM / DROP button.
var toy_payload: bool:
	get:
		return _payload != null and _payload.visible and _payload.held


## The extra buttons of a free-roam toy, after set_remote: a gun, and a bomb ("DROP") or charge ("BOOM").
func set_toy_weapons(gun: bool, payload: String) -> void:
	if _gas == null:
		return
	_fire.visible = gun
	_payload.visible = payload != ""
	_payload.text = payload
	_payload.queue_redraw()


## Whether the player has anything to fire (ContentRules): else the on-foot FIRE and WEAPON buttons go away.
func set_armed(p_armed: bool) -> void:
	armed = p_armed
	if _gas != null:
		set_on_foot(_on_foot)


## Whether the car being driven has a siren (shows its button).
func set_siren(has_siren: bool) -> void:
	_has_siren = has_siren
	if _siren != null:
		_siren.visible = has_siren and not _on_foot and not _remote


## Car buttons or on-foot buttons (RUN reuses the DRIFT button; ENTER replaces EXIT).
func set_on_foot(on_foot: bool) -> void:
	_on_foot = on_foot
	if _gas == null:
		return
	_radio.visible = not on_foot
	_siren.visible = _has_siren and not on_foot
	_fire.visible = false
	_payload.visible = false
	_gas.text = "FIRE" if on_foot else "GAS"
	_brake.text = "WEAPON" if on_foot else "BRAKE"
	_gas.visible = armed or not on_foot
	_brake.visible = armed or not on_foot
	_gas.queue_redraw()
	_brake.queue_redraw()
	_drift.visible = true
	_drift.text = "RUN" if on_foot else "DRIFT"
	_enter.text = "ENTER" if on_foot else "EXIT"
	_drift.queue_redraw()
	_enter.queue_redraw()


## Remote control of a toy: kind "rc" or "drone" ("" back to normal). DRIFT is UP for the drone and BOOM for an
## armed RC car; EXIT lets go of the toy.
func set_remote(kind: String, armed: bool) -> void:
	if _gas == null:
		return
	var was := _remote
	_remote = kind != ""
	if kind == "":
		_on_foot = _foot_before_remote
		set_on_foot(_on_foot)
		return
	if not was:
		_foot_before_remote = _on_foot
	_on_foot = false # GAS and BRAKE steer the toy
	_brake.text = "BRAKE"
	_gas.text = "GAS"
	_gas.visible = true
	_brake.visible = true
	_drift.text = "UP" if kind == "drone" else ("BOOM" if armed else "")
	_drift.visible = kind == "drone" or armed
	_enter.text = "LEAVE"
	_radio.visible = false
	_siren.visible = false
	for b in [_gas, _brake, _drift, _enter, _radio]:
		b.queue_redraw()


func _button(label: String, c: Color) -> TouchButton:
	var b := TouchButton.new()
	b.name = label.capitalize()
	b.text = label
	b.color = c
	add_child(b)
	return b


func _layout() -> void:
	var vs := get_viewport().get_visible_rect().size
	var safe := _safe_rect(vs)
	var u := clampf(vs.y / 720.0, 0.6, 2.0) * scale_k # scale with screen height and the size setting
	_stick.position = safe.position + (Vector2(safe.size.x * 0.5, 0) if left_handed else Vector2.ZERO)
	_stick.size = Vector2(safe.size.x * 0.5, safe.size.y)
	_stick.radius = 70.0 * u
	var big := 150.0 * u
	var small := 110.0 * u
	var margin := 28.0 * u
	var br := safe.end
	_gas.size = Vector2(big, big)
	_gas.position = br - Vector2(big + margin, big + margin)
	_brake.size = Vector2(small, small)
	_brake.position = _gas.position + Vector2(-small - margin, big - small)
	_drift.size = Vector2(small, small)
	_drift.position = _gas.position + Vector2(big - small, -small - margin)
	_enter.size = Vector2(small, small)
	_enter.position = _drift.position + Vector2(-small - margin, 0)
	_phone.size = Vector2(small * 0.8, small * 0.8)
	_phone.position = Vector2(safe.end.x - small * 0.8 - margin, safe.position.y + 130.0 * u)
	_radio.size = _phone.size
	_radio.position = _phone.position + Vector2(0, small * 0.9)
	_siren.size = _phone.size
	_siren.position = _radio.position + Vector2(0, small * 0.9)
	_fire.size = Vector2(small, small)
	_fire.position = _enter.position + Vector2(-small - margin, 0)
	_payload.size = Vector2(small, small)
	_payload.position = _brake.position + Vector2(-small - margin, 0)
	_pause.size = Vector2(small * 0.6, small * 0.6)
	# Top right, just left of the stars and money (the HUD's top-left corner holds the car's name and speed).
	_pause.position = Vector2(safe.end.x - 5 * 46 - 40 - _pause.size.x, safe.position.y + 14)
	if left_handed:
		# Mirror the driving buttons inside the safe area (PHONE and RADIO stay under the stars and money).
		for b in [_gas, _brake, _drift, _enter, _fire, _payload]:
			b.position.x = safe.position.x + safe.end.x - b.position.x - b.size.x


## The part of the screen not under a notch or rounded corner, in canvas coordinates.
func _safe_rect(vs: Vector2) -> Rect2:
	var win := Vector2(DisplayServer.window_get_size())
	var safe := Rect2(DisplayServer.get_display_safe_area())
	if win.x <= 0.0 or win.y <= 0.0 or safe.size.x <= 0.0:
		return Rect2(Vector2.ZERO, vs)
	var k := vs / win
	var r := Rect2(safe.position * k, safe.size * k).intersection(Rect2(Vector2.ZERO, vs))
	return r if r.size.x >= vs.x * 0.5 and r.size.y >= vs.y * 0.5 else Rect2(Vector2.ZERO, vs)
