class_name InputSetup
extends RefCounted
## Registers the game's input actions with keyboard and gamepad bindings, so they live in code next to
## the game rather than in project.godot. Touch controls are separate (core/ui/touch_controls.gd).
## Players can rebind one key and one gamepad button per action (settings `bindings`, the SETTINGS ›
## CONTROLS page); axes (sticks, triggers) always keep their defaults.

const DEADZONE := 0.2

## action -> default keys, gamepad buttons and axes ([axis, direction]).
const ACTIONS := {
	"accelerate": {"keys": [KEY_W, KEY_UP], "buttons": [JOY_BUTTON_A], "axes": [[JOY_AXIS_TRIGGER_RIGHT, 1.0]]},
	"brake": {"keys": [KEY_S, KEY_DOWN], "buttons": [JOY_BUTTON_X], "axes": [[JOY_AXIS_TRIGGER_LEFT, 1.0]]},
	"steer_left": {"keys": [KEY_A, KEY_LEFT], "buttons": [JOY_BUTTON_DPAD_LEFT], "axes": [[JOY_AXIS_LEFT_X, -1.0]]},
	"steer_right": {"keys": [KEY_D, KEY_RIGHT], "buttons": [JOY_BUTTON_DPAD_RIGHT], "axes": [[JOY_AXIS_LEFT_X, 1.0]]},
	"handbrake": {"keys": [KEY_SPACE], "buttons": [JOY_BUTTON_B, JOY_BUTTON_RIGHT_SHOULDER], "axes": []},
	"switch_vehicle": {"keys": [KEY_TAB], "buttons": [JOY_BUTTON_DPAD_UP], "axes": []},
	"enter_exit": {"keys": [KEY_F, KEY_ENTER], "buttons": [JOY_BUTTON_Y], "axes": []},
	# On foot, W/S and the stick's vertical axis move north/south (accelerate/brake keys work too).
	"move_up": {"keys": [], "buttons": [], "axes": [[JOY_AXIS_LEFT_Y, -1.0]]},
	"move_down": {"keys": [], "buttons": [], "axes": [[JOY_AXIS_LEFT_Y, 1.0]]},
	"reset_car": {"keys": [KEY_R], "buttons": [JOY_BUTTON_BACK], "axes": []},
	"toggle_quality": {"keys": [KEY_G], "buttons": [], "axes": []},
	"phone": {"keys": [KEY_P], "buttons": [JOY_BUTTON_RIGHT_STICK], "axes": []},
	"attack": {"keys": [KEY_CTRL, KEY_K], "buttons": [JOY_BUTTON_X], "axes": []},
	"switch_weapon": {"keys": [KEY_Q], "buttons": [JOY_BUTTON_LEFT_SHOULDER], "axes": []},
	"radio": {"keys": [KEY_T], "buttons": [JOY_BUTTON_DPAD_DOWN], "axes": []},
	# LB switches weapons on foot and sounds the horn in a car.
	"horn": {"keys": [KEY_H], "buttons": [JOY_BUTTON_LEFT_SHOULDER], "axes": []},
	"siren": {"keys": [KEY_V], "buttons": [JOY_BUTTON_LEFT_STICK], "axes": []},
	# Free-roam toys (only while one is out).
	"toy_fire": {"keys": [KEY_K, KEY_CTRL], "buttons": [JOY_BUTTON_DPAD_UP], "axes": []},
	"toy_payload": {"keys": [KEY_B], "buttons": [JOY_BUTTON_DPAD_DOWN], "axes": []},
	"pause": {"keys": [KEY_ESCAPE], "buttons": [JOY_BUTTON_START], "axes": []},
}

## What the CONTROLS page lists, in order: [action, label]. Debug actions are left out.
const REBINDABLE := [
	["accelerate", "GAS / UP"], ["brake", "BRAKE / DOWN"], ["steer_left", "LEFT"], ["steer_right", "RIGHT"],
	["handbrake", "DRIFT / RUN"], ["enter_exit", "ENTER / EXIT"], ["attack", "FIRE"], ["switch_weapon", "WEAPON"],
	["phone", "PHONE"], ["radio", "RADIO"], ["horn", "HORN"], ["siren", "SIREN"], ["toy_fire", "TOY GUN"], ["toy_payload", "TOY BOMB"], ["reset_car", "RESET"], ["pause", "PAUSE"],
]

const BUTTON_NAMES := {
	JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y", JOY_BUTTON_BACK: "BACK",
	JOY_BUTTON_START: "START", JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3",
	JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB", JOY_BUTTON_DPAD_UP: "D-UP",
	JOY_BUTTON_DPAD_DOWN: "D-DOWN", JOY_BUTTON_DPAD_LEFT: "D-LEFT", JOY_BUTTON_DPAD_RIGHT: "D-RIGHT",
}


static var applied: Dictionary = {} ## the bindings last applied

## (Re)builds every action from its defaults, with the player's `bindings` on top (null: the ones applied
## last, so a scene that only needs the actions keeps the player's). Safe to call again.
static func ensure_actions(p_bindings: Variant = null) -> void:
	var bindings: Dictionary = applied if p_bindings == null else p_bindings
	applied = bindings.duplicate(true)
	_add_menu_accept()
	for action in ACTIONS:
		if InputMap.has_action(action):
			InputMap.action_erase_events(action)
		else:
			InputMap.add_action(action, DEADZONE)
		var d: Dictionary = ACTIONS[action]
		var b: Dictionary = bindings.get(action, {})
		for k in ([int(b["key"])] if b.has("key") else d["keys"]):
			# Bound twice: by physical position (keyboard layouts) and by key code, because Android often
			# reports no physical code (emulator keyboards, adb, some Bluetooth keyboards).
			var by_position := InputEventKey.new()
			by_position.physical_keycode = k
			InputMap.action_add_event(action, by_position)
			var by_code := InputEventKey.new()
			by_code.keycode = k
			InputMap.action_add_event(action, by_code)
		for btn in ([int(b["button"])] if b.has("button") else d["buttons"]):
			var e := InputEventJoypadButton.new()
			e.button_index = btn
			InputMap.action_add_event(action, e)
		for a in d["axes"]:
			var e := InputEventJoypadMotion.new()
			e.axis = a[0]
			e.axis_value = a[1]
			InputMap.action_add_event(action, e)


## Godot's built-in ui_accept has keys only, so menu buttons would ignore the gamepad.
static func _add_menu_accept() -> void:
	var a := InputEventJoypadButton.new()
	a.button_index = JOY_BUTTON_A
	if not InputMap.action_has_event("ui_accept", a):
		InputMap.action_add_event("ui_accept", a)


## A pressed key or gamepad button as a binding: {"key": code} or {"button": index}; {} for anything else.
static func binding_from_event(e: InputEvent) -> Dictionary:
	if e is InputEventKey and e.pressed and not e.echo:
		var code: int = e.physical_keycode if e.physical_keycode != KEY_NONE else e.keycode
		return {} if code == KEY_NONE else {"key": code}
	if e is InputEventJoypadButton and e.pressed:
		return {"button": e.button_index}
	return {}


## The key ("key") or gamepad button ("button") `action` answers to first, with `bindings` applied; -1 if none.
static func bound(action: String, bindings: Dictionary, kind: String) -> int:
	var b: Dictionary = bindings.get(action, {})
	if b.has(kind):
		return int(b[kind])
	var list: Array = ACTIONS.get(action, {}).get("keys" if kind == "key" else "buttons", [])
	return int(list[0]) if not list.is_empty() else -1


## New bindings with `action` on `value` (a key code or a button index, by `kind`). Another rebindable action
## that used it takes this action's old one instead, so nothing is left unbound. Pure.
static func rebind(bindings: Dictionary, action: String, kind: String, value: int) -> Dictionary:
	var out := bindings.duplicate(true)
	var old := bound(action, bindings, kind)
	for row in REBINDABLE:
		var other: String = row[0]
		if other != action and bound(other, bindings, kind) == value:
			var ob: Dictionary = out.get(other, {})
			ob[kind] = old
			out[other] = ob
	var ab: Dictionary = out.get(action, {})
	ab[kind] = value
	out[action] = ab
	return out


## The label of what `action` is bound to: "W", "SPACE", "A", "D-UP", or "—".
static func describe(action: String, bindings: Dictionary, kind: String) -> String:
	var v := bound(action, bindings, kind)
	if v < 0:
		return "—"
	if kind == "key":
		return OS.get_keycode_string(v).to_upper()
	return BUTTON_NAMES.get(v, TranslationServer.translate("BUTTON %d") % v)
