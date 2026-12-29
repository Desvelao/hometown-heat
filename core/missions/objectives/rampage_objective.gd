extends ObjectiveHandler
## "rampage": wreck cars and knock people down; only what the player does counts.

var count := 0
var _watched: Array[Car] = []


func on_event(kind: String, value: Variant) -> void:
	var what := str(o.get("what", "any"))
	if kind == "knocked" and Objectives.rampage_counts(what, "people"):
		count += 1
	elif kind == "car_hit" and Objectives.rampage_counts(what, "cars"):
		var car: Car = value["car"]
		if not _watched.has(car) and not car.wrecked:
			_watched.append(car)
			car.destroyed.connect(_on_wreck)
		car.damage(Car.damage_for(float(value["impact"]))) # ramming hurts the car rammed, too


func _on_wreck() -> void:
	count += 1


func update(_dt: float) -> void:
	if count >= int(o.get("count", 5)):
		done = true


func hud_text() -> String:
	return "%s  (%d/%d)" % [tr(super()), count, int(o.get("count", 5))]


func hud_target() -> Variant:
	return null


func leave() -> void:
	super()
	for c in _watched:
		if is_instance_valid(c) and c.destroyed.is_connected(_on_wreck):
			c.destroyed.disconnect(_on_wreck)
	_watched.clear()
