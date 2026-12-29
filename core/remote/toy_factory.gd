class_name ToyFactory
extends RefCounted
## Puts a toy (an RC car or a drone) next to the player, for the remote missions and for free roam.

const RC_DEF := "res://data/remote.json"
const ROOM := Vector3(1.2, 0.4, 1.2) ## the space an RC car needs to start and turn
const ROOM_HEIGHT := 0.7 ## above the player's origin, clear of the ground


static func rc_def() -> VehicleDef:
	return VehicleDef.load_list(RC_DEF)[0]


## A new toy of `kind` beside `from`, a child of `parent`. `def`: the RC car's class, the stock one if null.
static func spawn(parent: Node, kind: String, from: Vector3, on_foot: bool, def: VehicleDef = null) -> CharacterBody3D:
	if kind == "drone":
		var drone := Drone.new()
		drone.name = "Drone"
		parent.add_child(drone)
		drone.place(from + Vector3(0.0, 4.0, 0.0), 0.0)
		return drone
	var side := 2.5 if on_foot else 4.0
	var space := parent.get_viewport().find_world_3d().direct_space_state
	var at := car_spot(from, side, _is_free.bind(space, from))
	if at == from and not on_foot:
		at.y += 2.0 # no room anywhere: on top of the player's own car
	var car := Car.new()
	car.name = "ToyCar"
	parent.add_child(car)
	car.configure(def if def != null else rc_def())
	car.remove_from_group("cars") # it must not run the player over, nor be taken like a car
	car.place(at + Vector3(0.0, 0.5, 0.0), 0.0)
	return car


## The first free spot around `from`: `side` metres away (+X first), then nearer. `is_free` takes a position.
## With none free, `from` itself, where the player already is and so never inside a building.
static func car_spot(from: Vector3, side: float, is_free: Callable) -> Vector3:
	for distance in [side, side * 0.6]:
		for dir in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1),
				Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			var step: Vector2 = dir.normalized() * float(distance)
			var at := from + Vector3(step.x, 0.0, step.y)
			if is_free.call(at):
				return at
	return from


## No wall between the player and `at`, and no building or car in the room there. The ray is needed because a
## building is a hollow mesh: an overlap test alone finds nothing deep inside it.
static func _is_free(at: Vector3, space: PhysicsDirectSpaceState3D, from: Vector3) -> bool:
	var up := Vector3(0.0, ROOM_HEIGHT, 0.0)
	if not space.intersect_ray(PhysicsRayQueryParameters3D.create(from + up, at + up, 1)).is_empty():
		return false
	var box := BoxShape3D.new()
	box.size = ROOM
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.transform = Transform3D(Basis.IDENTITY, at + up)
	query.collision_mask = 1 | 2
	return space.intersect_shape(query, 1).is_empty()
