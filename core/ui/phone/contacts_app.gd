extends RefCounted
## The phone's CONTACTS app: the player's respect with each crew and its boss.


func build(phone: PhoneMenu, col: VBoxContainer) -> void:
	PhoneMenu.line(col, "RESPECT")
	for c in phone.pack.crews:
		PhoneMenu.line(col, "%s:  %d" % [str(c["name"]).to_upper(), phone.progress.respect_of(str(c["id"]))], 24,
				Color(str(c["color"])))
		PhoneMenu.line(col, str(c["boss"]).to_upper(), 20)
