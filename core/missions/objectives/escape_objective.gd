extends ObjectiveHandler
## "escape": lose the wanted level.


func start() -> void:
	md.world.wanted.force(int(o.get("stars", 1)))


func update(_dt: float) -> void:
	if md.world.wanted.stars == 0:
		done = true


func hud_target() -> Variant:
	return null
