class_name Blast
extends RefCounted
## What an explosion does, whoever sets it off: cars are damaged, people knocked over, and free-roam drones in
## range hurt.

const CAR_DAMAGE := 60.0
const DRONE_DAMAGE := 40.0

static var soft := false ## age profile (ContentRules.soft_hits): people tumble and get up instead of staying down


## Returns the people it knocked over (with `soft` they are not `knocked`: nobody is hurt). A radius of 0 does nothing.
static func hurt(tree: SceneTree, at: Vector3, radius: float, except: Object = null) -> Array[Pedestrian]:
	var knocked: Array[Pedestrian] = []
	for other in tree.get_nodes_in_group("cars"):
		if other != except and other.global_position.distance_to(at) < radius:
			other.damage(CAR_DAMAGE)
	for drone in tree.get_nodes_in_group("free_drones"):
		if drone != except and drone.global_position.distance_to(at) < radius:
			drone.damage(DRONE_DAMAGE)
	for person in tree.get_nodes_in_group("people"):
		if person.visible and not person.knocked and person.global_position.distance_to(at) < radius:
			var push: Vector3 = (person.global_position - at).normalized() * 8.0
			if soft:
				person.tumble(push)
			else:
				person.knock_down(push)
			knocked.append(person)
	return knocked


## The big "BOOM!" over `at` (local to `parent`), gone after a moment.
static func boom(parent: Node3D, at: Vector3) -> void:
	var label := Label3D.new()
	label.text = "BOOM!"
	label.font = PropBuilder.FONT
	label.font_size = 220
	label.outline_size = 70
	label.modulate = Color("#ffd400")
	label.outline_modulate = Color("#ff2d55")
	label.pixel_size = 0.02
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	parent.add_child(label)
	label.position = at
	parent.get_tree().create_timer(1.2).timeout.connect(label.queue_free)
