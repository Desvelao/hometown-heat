extends "res://core/missions/objectives/passenger_objective.gd"
## "rescue": an injured person lies at `place`. Stop the car beside them (an ambulance, any car will do) and they are
## loaded; take them `to` another place (the hospital). A wrecked car fails it; the patient, already down, cannot be
## hurt further.

const LOAD_TIME := 1.2 ## seconds stopped beside the patient

var _loading := 0.0


func start() -> void:
	super()
	if failure != "":
		return
	person.knock_down(Vector3.ZERO)
	person.health = 20.0 # alive, only lying there; knock_down zeroed it
	person.name = "Patient"
	md.world.hud.toast(tr("SOMEONE IS HURT"), 2.0)


func update(dt: float) -> void:
	var car: Car = md.world.car
	if stage == "waiting":
		if car != null and car.wrecked:
			fail("THE AMBULANCE IS WRECKED")
		elif car != null and car.model.speed() < 2.0 and flat_distance(car.global_position, person.global_position) < 8.0:
			_loading += dt
			if _loading >= LOAD_TIME:
				md.mission_car = car
				_board(true)
				stage = "riding"
				target = _to
				clear_markers()
				mark(target, 6.0)
				Sfx.ui(md, "pickup")
		else:
			_loading = 0.0
		return
	super(dt)
	if done:
		_board(true) # handed over to the hospital


func hud_text() -> String:
	if stage == "waiting":
		return tr("GO TO THE INJURED PERSON") if md.world.car != null else tr("GET IN THE AMBULANCE")
	return super()
