extends SceneTree
## Leaving the window pauses the game with a menu you can see; coming back on PC resumes it, unless you opened
## the menu yourself or went into its settings. The notifications are sent as the engine sends them, down the
## whole tree (adding a node while that happens fails).

var failures := 0


func check(cond: bool, msg: String) -> void:
	if not cond:
		failures += 1
		printerr("FAIL: " + msg)


func _initialize() -> void:
	_run.call_deferred()


func _frames(n: int = 3) -> void:
	for i in n:
		await process_frame


func _send(what: int) -> void:
	root.propagate_notification(what)
	await _frames()


func _run() -> void:
	var scene: Node = (load("res://scenes/test_drive.tscn") as PackedScene).instantiate()
	scene.city_id = "testtown"
	scene.traffic_density = 0.0
	root.add_child(scene)
	await _frames(10)

	await _send(MainLoop.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(scene.pause_menu != null and scene.pause_menu.is_inside_tree() and paused, "leaving shows the pause menu")
	await _send(MainLoop.NOTIFICATION_APPLICATION_FOCUS_IN)
	check(scene.pause_menu == null and not paused, "coming back resumes")

	scene.open_pause()
	await _frames()
	await _send(MainLoop.NOTIFICATION_APPLICATION_FOCUS_OUT)
	await _send(MainLoop.NOTIFICATION_APPLICATION_FOCUS_IN)
	check(scene.pause_menu != null and paused, "a menu you opened yourself stays")
	scene.pause_menu.resume()
	await _frames()

	await _send(MainLoop.NOTIFICATION_APPLICATION_FOCUS_OUT)
	scene.pause_menu.open_settings()
	await _send(MainLoop.NOTIFICATION_APPLICATION_FOCUS_IN)
	check(scene.pause_menu != null and paused, "not while you are in its settings")

	# TEXT SIZE changes the HUD that is already up.
	var small: int = scene.hud._toast.get_theme_font_size("font_size")
	scene.settings.persist = false
	scene.settings.set_value("text_size", "large")
	scene._on_setting_changed("text_size")
	check(scene.hud._toast.get_theme_font_size("font_size") > small, "the HUD text grows")
	scene.settings.set_value("text_size", "medium")
	scene._on_setting_changed("text_size")

	print("integration: focus %s" % ("passed" if failures == 0 else "FAILED"))
	quit(1 if failures > 0 else 0)
