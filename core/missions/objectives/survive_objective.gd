extends ObjectiveHandler
## "survive": stay free for `seconds` with `stars` that do not go away.


func start() -> void:
	md.world.wanted.force(int(o.get("stars", 2)))
	md.world.wanted.hold = true


func begin() -> String:
	var err := super()
	time_left = float(o.get("seconds", 60.0))
	return err


func on_timeout() -> void:
	done = true


func update(_dt: float) -> void:
	md.world.wanted.force(int(o.get("stars", 2))) # a bribe or a respray does not get you out of it


func hud_target() -> Variant:
	return null


func leave() -> void:
	super()
	md.world.wanted.hold = false
