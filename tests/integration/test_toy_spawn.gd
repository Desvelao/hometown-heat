extends SceneTree
## With real physics: the RC car does not spawn through a wall beside the player.


func _initialize() -> void:
	_run.call_deferred()


func _wall(x: float, size: Vector3) -> void:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	body.add_child(cs)
	root.add_child(body)
	body.position = Vector3(x, 2.0, 0.0)


func _run() -> void:
	var parent := Node3D.new()
	root.add_child(parent)
	_wall(1.5, Vector3(0.4, 4.0, 8.0))
	for i in 3:
		await physics_frame
	var car := ToyFactory.spawn(parent, "rc", Vector3.ZERO, true)
	if car.global_position.x >= 1.3:
		printerr("FAIL: the RC car spawned past the wall, at %s" % car.global_position)
		quit(1)
		return
	print("toy spawn: the RC car stays on the player's side of the wall")
	quit(0)
