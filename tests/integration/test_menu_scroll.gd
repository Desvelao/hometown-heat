extends SceneTree
## Lists longer than the screen, driven by arrow keys and a d-pad: every option is reached and shown.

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


func _frames(n: int = 3) -> void:
	for i in n:
		await process_frame


func _press(e: InputEvent) -> void:
	e.pressed = true
	Input.parse_input_event(e)
	await _frames()
	var up := e.duplicate()
	up.pressed = false
	Input.parse_input_event(up)
	await _frames()


func _key(code: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	await _press(e)


func _pad(button: JoyButton) -> void:
	var e := InputEventJoypadButton.new()
	e.button_index = button
	await _press(e)


func _shown(scroll: ScrollContainer, c: Control) -> bool:
	return scroll.get_global_rect().grow(1.0).encloses(c.get_global_rect())


## Presses down to the end of the list and up again, checking the focus is always on screen.
func _walk(name: String, scroll: ScrollContainer, pad: bool) -> void:
	var all := scroll.find_children("*", "ComicButton", true, false).filter(func(b): return not b.is_queued_for_deletion())
	var seen := {}
	for dir in [1, -1]:
		for i in all.size() + 2:
			var f := root.gui_get_focus_owner()
			if f != null and scroll.is_ancestor_of(f):
				seen[f] = true
				check(_shown(scroll, f), "%s: '%s' has the focus but is hidden" % [name, f.text])
			elif dir == 1:
				break # past the last one: BACK
			if pad:
				await _pad(JOY_BUTTON_DPAD_DOWN if dir == 1 else JOY_BUTTON_DPAD_UP)
			else:
				await _key(KEY_DOWN if dir == 1 else KEY_UP)
	var rows := {}
	for b in all:
		var y := roundi(b.global_position.y)
		rows[y] = rows.get(y, false) or seen.has(b)
	check(not rows.values().has(false), "%s: %d rows never reached" % [name, rows.values().count(false)])
	check(scroll.scroll_vertical == 0, "%s: back at the top (%d)" % [name, scroll.scroll_vertical])


func _run() -> void:
	InputSetup.ensure_actions({})
	var settings := GameSettings.game()
	settings.persist = false
	for page in SettingsMenu.TITLES:
		for pad in [false, true]:
			var menu := SettingsMenu.new(settings)
			root.add_child(menu)
			await _frames()
			menu.show_page(page)
			await _frames(5)
			var scroll: ScrollContainer = menu.find_children("*", "ScrollContainer", true, false)[0]
			var first := menu._buttons[0] as ComicButton
			first.grab_focus()
			await _frames()
			await _walk("settings %s %s" % [page, "pad" if pad else "keys"], scroll, pad)
			menu.queue_free()
			await _frames()

	# Leaving a page puts the focus back on the button that opened it.
	var menu := SettingsMenu.new(settings)
	root.add_child(menu)
	await _frames()
	for page in SettingsMenu.TITLES:
		if page == "main" or (page == "controls" and not SettingsMenu.offers_controls()):
			continue
		menu._page_buttons[page].grab_focus()
		await _key(KEY_ENTER)
		check(menu.page == page, "Enter opens %s" % page)
		await _key(KEY_ESCAPE)
		var f := root.gui_get_focus_owner() as ComicButton
		check(menu.page == "main" and f != null and f.text == SettingsMenu.TITLES[page] + "  ▶",
				"back from %s focuses its button" % page)
	menu.queue_free()
	await _frames()

	# A page with nothing to press still scrolls.
	var list := TouchScroll.new()
	list.size = Vector2(300, 100)
	var text := Control.new()
	text.custom_minimum_size = Vector2(200, 600)
	list.add_child(text)
	root.add_child(list)
	await _frames(5)
	await _key(KEY_DOWN)
	check(list.scroll_vertical > 0, "text scrolls down")
	await _pad(JOY_BUTTON_DPAD_UP)
	check(list.scroll_vertical == 0, "and up")

	if failures == 0:
		print("integration: menu scroll passed")
	quit(1 if failures > 0 else 0)
