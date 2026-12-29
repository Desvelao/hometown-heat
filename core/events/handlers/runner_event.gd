extends EventHandler
## "runner": a thief grabs something from a passer-by (or a shop) and runs off along the sidewalks: the mugging,
## and the kids' snatch and shoplifter, where touching or splashing him is enough (`tag`). Stop him, then take what
## he drops back to its owner for a reward; or keep it (`join` events): the loot, and it is theft.

const ESCAPE := 110.0 ## metres between the player and the thief: he got away
const PACE := 0.85 ## of the running speed: someone running after him on foot catches up

var victim: Pedestrian
var thief: Pedestrian
var caught := false
var _walker: PedWalker


func start() -> String:
	var spot := Places.roadside(se.graph, at)
	var along := road_dir(spot)
	victim = person("Victim", spot, Color("#1e90ff"))
	label(victim, "HELP!", Color("#ffd400"))
	thief = person("Thief", spot + Vector3(along.x, 0.0, along.y) * 1.5, BAD)
	hostiles.append(thief)
	if d.get("victim_falls", false) and rules().value("people_harm") != "dodge":
		victim.tumble(Vector3(along.x, 0.0, along.y) * -2.0)
	_walker = _runner_walker()
	at = spot
	return ""


func _runner_walker() -> PedWalker:
	var w := walker_for(thief, true)
	w.pace = PACE
	return w


func update(dt: float) -> void:
	if is_instance_valid(victim):
		victim.move = Vector2.ZERO
		if victim.knocked:
			finish("missed")
			return
	if caught:
		if is_instance_valid(thief) and not thief.knocked:
			thief.move = Vector2.ZERO # gives up
		return
	if down(thief) or hits.has(thief): # one punch, shot or bump and he drops it
		caught = true
		if is_instance_valid(thief):
			thief.move = Vector2.ZERO
			at = thief.global_position
		drop(str(d.get("item", "BAG")), at + Vector3(0.8, 0.0, 0.0), victim, EventRules.money(id, "loot"))
		se.world.hud.toast(tr("GOT HIM! PICK UP THE %s") % tr(str(d.get("item", "BAG"))), 3.0)
		return
	_walker.update(thief, dt)
	if _walker.done:
		_walker = _runner_walker()
	if flat(me().global_position, thief.global_position) > ESCAPE:
		finish("missed")


func focus() -> Vector3:
	if not caught and is_instance_valid(thief):
		return thief.global_position
	return super()


func hud_text() -> String:
	if not caught:
		return tr("CATCH THE THIEF!") if d.get("tag", false) else tr("STOP THE THIEF!")
	if carrying.is_empty():
		return tr("PICK UP THE %s") % tr(str(d.get("item", "BAG")))
	return super()
