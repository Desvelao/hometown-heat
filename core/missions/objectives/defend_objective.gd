extends ObjectiveHandler
## "defend": attackers come in waves from the surrounding streets; survive the clock with the asset whole.

var asset: Car
var waves_left := 0
var _wave_timer := 0.0


func start() -> void:
	asset = park_car("Asset", "van")
	mark_on(asset)
	waves_left = int(o.get("waves", 2))


func begin() -> String:
	var err := super()
	time_left = float(o.get("seconds", 60.0))
	return err


func on_timeout() -> void:
	pass # holding out is the point


func update(dt: float) -> void:
	if asset == null or not is_instance_valid(asset) or asset.wrecked:
		fail("THEY DESTROYED IT")
		return
	_wave_timer -= dt
	if waves_left > 0 and _wave_timer <= 0.0:
		waves_left -= 1
		_wave_timer = float(o.get("seconds", 60.0)) / float(maxi(1, int(o.get("waves", 2))))
		spawn_wave(target, int(o.get("per_wave", 3)))
	attack(asset, dt)
	if time_left <= 0.5:
		time_left = -1.0
		asset = null # it stays where it is
		done = true


func spawn_wave(around: Vector3, n: int) -> void:
	for i in n:
		var from = Places.road_point(md.graph, around, 35.0, 55.0, md.rng)
		if from != null:
			spawn_thug("Attacker%d" % md.rng.randi(), Places.roadside(md.graph, from) + Vector3.UP * 0.3)


func attack(victim: Car, dt: float) -> void:
	for t in hostiles:
		if not t.knocked:
			md.attacker_ai(t, me(), victim, dt)


func hud_text() -> String:
	return tr("%s  (%d ATTACKING)") % [super(), standing()]


func hud_target() -> Variant:
	return target if asset == null else asset.global_position


func leave() -> void:
	super()
	free_hostiles()


func cleanup(failed: bool) -> void:
	super(failed)
	if asset != null and is_instance_valid(asset):
		asset.queue_free()
	asset = null
