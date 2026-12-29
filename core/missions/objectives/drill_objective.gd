extends ObjectiveHandler
## "drill": a driving-school exercise. `skill` is what the player must do `amount` times (or metres, or m/s):
## reverse (metres), top_speed (m/s), brake_stop (reach `amount` m/s and stop), handbrake_turn (turns),
## horn (blasts), radio (station changes). With a `place` the arrow points there; otherwise it is free.

var count := 0.0
var _state: Array = [false, 0.0]
var _last_heading := 0.0
var _horn_was := false
var _radio: Radio = null


func start() -> void:
	var car: Car = md.world.car
	if car != null:
		_last_heading = car.model.heading
	match str(o.get("skill", "")):
		"radio":
			_radio = md.world.radio
			if _radio != null:
				_radio.tuned.connect(_tuned)
		"horn":
			# The touch screen has no horn button: the lesson passes there.
			if md.world.has_method("input_mode") and md.world.input_mode() == "touch":
				done = true
		"handbrake_turn":
			_state = [0.0, 0.0]


func _tuned(_name: String) -> void:
	count += 1.0
	if count >= amount():
		done = true


func amount() -> float:
	return float(o.get("amount", 1.0))


func update(dt: float) -> void:
	var car: Car = md.world.car
	if car == null or md.world.on_foot():
		return
	var m := car.model
	match str(o.get("skill", "")):
		"reverse":
			count += Objectives.reverse_gain(m.forward_speed(), dt)
			done = count >= amount()
		"top_speed":
			count = maxf(count, m.speed())
			done = count >= amount()
		"brake_stop":
			var r := Objectives.brake_stop_step(_state, m.speed(), amount(), dt)
			_state = [r[0], r[1]]
			count = 1.0 if r[0] else 0.0
			done = r[2]
		"handbrake_turn":
			var change := angle_difference(_last_heading, m.heading)
			var r := Objectives.turn_step(_state, change, m.is_drifting(), dt)
			_state = [r[0], r[1]]
			if r[2]:
				count += 1.0
				done = count >= amount()
		"horn":
			var on: bool = md.world.sfx != null and md.world.sfx.horn_on
			if on and not _horn_was:
				count += 1.0
				done = count >= amount()
			_horn_was = on
	_last_heading = m.heading


func hud_text() -> String:
	if md.world.car == null or md.world.on_foot():
		return "GET A CAR"
	var shown := ""
	match str(o.get("skill", "")):
		"reverse":
			shown = "%d/%d m" % [int(count), int(amount())]
		"top_speed":
			shown = "%d/%d" % [int(count * 3.6), int(amount() * 3.6)] + " km/h"
		"brake_stop":
			shown = tr("NOW STOP!") if _state[0] else tr("SPEED UP")
		_:
			shown = "%d/%d" % [int(count), int(amount())]
	return "%s  (%s)" % [super(), shown]


func hud_target() -> Variant:
	return target if o.has("place") else null


func leave() -> void:
	if _radio != null and _radio.tuned.is_connected(_tuned):
		_radio.tuned.disconnect(_tuned)
	super()
