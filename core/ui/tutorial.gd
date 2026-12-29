class_name Tutorial
extends RefCounted
## First-time hints: the game teaches its controls in play, once each, the first time
## the player walks, runs, meets a car, drives, gets a star, ... Pure: the scene reports what happened with
## `show(id)` and displays the text it gets back. What was shown is kept in the settings (`hints_seen`), and
## `hints` turns them all off.
## Texts name the controls the player really uses: touch buttons, keys or gamepad buttons (rebinds included).

## Every hint, in the order a new player meets them.
const ORDER := ["walk", "run", "enter_car", "drive", "drift", "phone", "payphone", "star", "respray", "rc", "drone"]
## Text per hint: one template, or one per input mode ("touch", "keys", "pad"). {action} becomes the control
## for that action.
const TEXT := {
	"walk": {"touch": "THE JOYSTICK MOVES YOU", "keys": "WASD OR ARROWS TO WALK", "pad": "LEFT STICK TO WALK"},
	"run": "HOLD {handbrake} TO RUN",
	"enter_car": "{enter_exit} NEXT TO A CAR TO GET IN. ANY CAR",
	"drive": {"touch": "GAS, BRAKE AND THE JOYSTICK TO DRIVE", "keys": "{accelerate} GAS, {brake} BRAKE, {steer_left} {steer_right} STEER",
			"pad": "{accelerate} GAS, {brake} BRAKE, LEFT STICK STEERS"},
	"drift": "HOLD {handbrake} TO DRIFT ROUND CORNERS",
	"phone": "{phone}: YOUR PHONE. MAP AND SIDE JOBS",
	"payphone": "A PAYPHONE IS RINGING. WALK UP TO IT AND PRESS {enter_exit}",
	"star": "WANTED! STAY OUT OF SIGHT AND THE STARS FADE",
	"respray": "A RESPRAY SHOP CLEARS YOUR STARS, FOR A PRICE",
	"rc": {"touch": "THE RC CAR DRIVES LIKE A CAR. STAY CLOSE: THE SIGNAL FADES",
			"keys": "{accelerate} {brake} {steer_left} {steer_right} DRIVE THE RC CAR. STAY CLOSE: THE SIGNAL FADES",
			"pad": "STICK AND TRIGGERS DRIVE THE RC CAR. STAY CLOSE: THE SIGNAL FADES"},
	"drone": {"touch": "THE JOYSTICK FLIES, UP CLIMBS, LET GO TO SINK",
			"keys": "{accelerate} {brake} {steer_left} {steer_right} FLY, {handbrake} CLIMB, {horn} DESCEND",
			"pad": "STICK AND TRIGGERS FLY, {handbrake} CLIMB, {horn} DESCEND"},
}
## Wording for hints about held buttons when they are set to toggle (settings `hold_mode`).
const TOGGLE_TEXT := {
	"run": "PRESS {handbrake} TO RUN, AGAIN TO WALK",
	"drift": "PRESS {handbrake} TO DRIFT ROUND CORNERS, AGAIN TO STOP",
}
## Names of the on-screen buttons for each action (touch mode).
const TOUCH_NAMES := {
	"handbrake": "RUN", "enter_exit": "ENTER", "accelerate": "GAS", "brake": "BRAKE", "phone": "PHONE",
	"attack": "FIRE", "radio": "RADIO",
}

var enabled := true
var seen: Array = []
var toggle := false ## held buttons are toggled: hints say "press", not "hold"


func _init(p_seen: Array = [], p_enabled: bool = true, p_toggle: bool = false) -> void:
	seen = p_seen.duplicate()
	enabled = p_enabled
	toggle = p_toggle


## True when hint `id` would still be shown.
func wants(id: String) -> bool:
	return enabled and TEXT.has(id) and not seen.has(id)


## The text of hint `id` the first time it is asked for (then marks it seen); "" afterwards or when off.
func show(id: String, mode: String, bindings: Dictionary = {}) -> String:
	if not wants(id):
		return ""
	seen.append(id)
	return text(id, mode, bindings, toggle)


## The text of hint `id` for an input mode ("touch", "keys", "pad"), worded for toggled held buttons when
## `p_toggle`. Pure.
static func text(id: String, mode: String, bindings: Dictionary = {}, p_toggle: bool = false) -> String:
	var t = TOGGLE_TEXT[id] if p_toggle and TOGGLE_TEXT.has(id) else TEXT.get(id, "")
	if typeof(t) == TYPE_DICTIONARY:
		t = t.get(mode, t.get("keys", ""))
	return fill(TranslationServer.translate(str(t)), mode, bindings)


## Replaces `{action}` tokens in `template` with the control the player really uses for that action (`{drift}`
## is the handbrake as the car's DRIFT button). Text without tokens is returned as it is. Pure.
static func fill(template: String, mode: String, bindings: Dictionary = {}) -> String:
	var out := template
	if not out.contains("{"):
		return out
	if out.contains("{drift}"):
		out = out.replace("{drift}", TranslationServer.translate("DRIFT") if mode == "touch" else control_name("handbrake", mode, bindings))
	for action in InputSetup.ACTIONS:
		var token := "{%s}" % action
		if out.contains(token):
			out = out.replace(token, control_name(action, mode, bindings))
	return out


## A standing prompt such as "F: TALK" with the control the player really uses for ENTER / EXIT:
## `template` holds one %s for it ("%s: TALK"). On touch screens it is the ENTER button's own wording,
## `touch_text` ("TAP ENTER TO TALK"). Pure.
static func prompt(template: String, touch_text: String, mode: String, bindings: Dictionary = {}) -> String:
	if mode == "touch":
		return TranslationServer.translate(touch_text)
	return TranslationServer.translate(template) % control_name("enter_exit", mode, bindings)


## What the player presses for `action`: an on-screen button, a key or a gamepad button.
static func control_name(action: String, mode: String, bindings: Dictionary) -> String:
	if mode == "touch":
		return TranslationServer.translate(str(TOUCH_NAMES.get(action, action.to_upper())))
	return InputSetup.describe(action, bindings, "button" if mode == "pad" else "key")
