extends ObjectiveHandler
## "stunt": drift for `amount` metres or seconds in all.

var total := 0.0


func update(dt: float) -> void:
	var car: Car = md.world.car
	if car != null:
		total += Objectives.stunt_gain(str(o.get("unit", "metres")), car.model.is_drifting(), car.model.speed(), dt)
	if total >= float(o.get("amount", 100.0)):
		done = true


func hud_text() -> String:
	if md.world.car == null:
		return "GET A CAR"
	return "%s  (%d/%d)" % [tr(super()), int(total), int(o.get("amount", 100.0))]


func hud_target() -> Variant:
	return null
