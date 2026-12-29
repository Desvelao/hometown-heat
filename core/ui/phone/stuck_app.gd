extends RefCounted
## The phone's STUCK app: GET ME OUT puts the player (or their car) on the nearest street, for when they are
## trapped inside a building or a wall. The move is the scene's `unstick()`.


func build(phone: PhoneMenu, col: VBoxContainer) -> void:
	PhoneMenu.line(col, "TRAPPED INSIDE A BUILDING OR A WALL?", 24)
	var b := ComicButton.new("GET ME OUT", Color("#ff2d55"))
	b.text_color = Color.WHITE
	b.pressed.connect(func():
		phone.close()
		if phone.world != null:
			phone.world.unstick())
	col.add_child(b)
