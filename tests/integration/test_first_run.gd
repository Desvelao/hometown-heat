extends SceneTree
## First run on the title screen: a younger age is only kept once a parent PIN is chosen; backing out of the
## keypad asks the age again.

var failures := 0


func check(cond: bool, msg: String) -> void:
	if not cond:
		failures += 1
		printerr("FAIL: " + msg)


func _initialize() -> void:
	_run.call_deferred()
	create_timer(60.0).timeout.connect(func():
		printerr("FAIL: timed out")
		quit(2))


func _physics(n: int) -> void:
	for i in n:
		await physics_frame


func _run() -> void:
	var file := GameSettings.game().path
	var kept := FileAccess.get_file_as_string(file) if FileAccess.file_exists(file) else ""
	DirAccess.remove_absolute(file)
	var title: Node = (load("res://scenes/title.tscn") as PackedScene).instantiate()
	root.add_child(title)
	await _physics(3)
	check(title.age_menu != null, "the age is asked")
	title.age_menu.close()
	title.choose_age("little")
	await _physics(3)
	check(title.settings_menu != null and title.settings_menu.page == "gate", "a PIN is asked for")
	check(not title.settings.get_value("content_chosen"), "nothing kept yet")
	title.settings_menu.back()
	await _physics(3)
	check(title.settings_menu == null and title.age_menu != null, "backing out asks the age again")

	title.age_menu.close()
	title.choose_age("little")
	await _physics(3)
	for twice in 2:
		for d in "1357":
			title.settings_menu.gate_press(d)
		title.settings_menu.gate_ok()
	await _physics(3)
	check(title.settings_menu == null and title.settings.get_value("content_chosen"), "kept once the PIN is set")
	check(title.settings.get_value("content_profile") == "little" and title.settings.get_value("parent_code") == "1357",
			"the age and the PIN")
	# The city button follows a language change.
	var locale := TranslationServer.get_locale()
	title.open_settings()
	await _physics(2)
	title.settings_menu._apply("language", "es")
	check(title._city.text.begins_with("CIUDAD"), "the city button is in Spanish (%s)" % title._city.text)
	title.settings_menu.close()
	TranslationServer.set_locale(locale)
	await _physics(2)
	title.queue_free()
	await _physics(2)
	DirAccess.remove_absolute(file)
	if kept != "":
		FileAccess.open(file, FileAccess.WRITE).store_string(kept)
	print("integration: first run %s" % ("passed" if failures == 0 else "FAILED"))
	quit(1 if failures > 0 else 0)
