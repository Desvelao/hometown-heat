extends SceneTree
## PLAY as the title does it: the game is built behind the loading screen over several frames, then runs.

var failures := 0


func check(cond: bool, msg: String) -> void:
	if not cond:
		failures += 1
		printerr("FAIL: " + msg)


func _initialize() -> void:
	_run.call_deferred()
	create_timer(120.0).timeout.connect(func():
		printerr("FAIL: timed out")
		quit(2))


func _run() -> void:
	var title: Control = (load("res://scenes/title.tscn") as PackedScene).instantiate()
	root.add_child(title)
	current_scene = title
	await process_frame
	var screen := LoadingScreen.new()
	root.add_child(screen)
	screen.change_scene("res://scenes/test_drive.tscn")
	var frames := 0
	var reached := 0.0
	while is_instance_valid(screen):
		reached = screen.fraction
		frames += 1
		await process_frame
	check(frames > 5, "built over several frames (%d)" % frames)
	check(reached >= 0.9, "the bar gets to the end (%.2f)" % reached)
	var scene := current_scene
	check(scene != null and scene.name != "Title" and scene.loading == null, "the game is the current scene")
	check(scene.process_mode == Node.PROCESS_MODE_INHERIT, "and it runs")
	check(scene.streamer.update_now(false) == 0, "every chunk in range is built")
	for i in 30:
		await physics_frame
	# A scene that cannot be loaded leaves no screen in the way.
	var broken := LoadingScreen.new()
	root.add_child(broken)
	broken.change_scene("res://scenes/no_such_scene.tscn")
	# By time, not frames: headless frames are uncapped and can all pass before the loading thread has failed.
	var deadline := Time.get_ticks_msec() + 20000
	while is_instance_valid(broken) and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not is_instance_valid(broken), "the loading screen goes away when loading fails")

	if failures == 0:
		print("integration: loading passed")
	quit(1 if failures > 0 else 0)
