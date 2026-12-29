extends RefCounted
## The phone's JOBS app: a new generated job, the pack's side jobs and the vehicle jobs.


func build(phone: PhoneMenu, col: VBoxContainer) -> void:
	var pack := phone.pack
	var city := phone.city
	var busy := phone.busy
	PhoneMenu.line(col, "SIDE JOBS" if not busy else "SIDE JOBS (FINISH YOUR JOB FIRST)")
	if pack.data.get("job_templates", []).any(func(t): return MissionPack.playable(t, city)):
		var fresh := ComicButton.new("NEW JOB", Color("#ffd400") if not busy else Color("#9aa3b5"))
		if not busy:
			fresh.pressed.connect(func():
				phone.generate_requested.emit()
				phone.close())
		col.add_child(fresh)
	for j in pack.side_jobs().filter(func(x): return MissionPack.playable(x, city)):
		var b := ComicButton.new("%s  ·  $%d" % [str(j["title"]).to_upper(), int(j.get("reward", {}).get("money", 0))],
				Color("#7ed957") if not busy else Color("#9aa3b5"))
		var id := str(j["id"])
		if not busy:
			b.pressed.connect(func():
				phone.picked.emit(id)
				phone.close())
		col.add_child(b)
	if phone.show_jobs:
		PhoneMenu.line(col, "VEHICLE JOBS")
		for job in VehicleJobs.all():
			_job_row(phone, col, job)


## One vehicle job: its level and what is left to the next one, what finishing level 10 pays (money and the perk);
## the button starts it (in its vehicle) or marks where the vehicle is.
func _job_row(phone: PhoneMenu, col: VBoxContainer, job: Dictionary) -> void:
	var id := str(job["id"])
	var rounds := phone.progress.job_rounds(id)
	var name := phone.tr(str(job["title"]).to_upper())
	if VehicleJobs.finished(job, rounds):
		PhoneMenu.line(col, phone.tr("%s  ·  LEVEL %d  ·  DONE") % [name, int(job["max_level"])], 22, Color("#ffd400"))
	else:
		PhoneMenu.line(col, phone.tr("%s  ·  LEVEL %d  ·  %d TO NEXT") % [name, VehicleJobs.level(job, rounds),
				VehicleJobs.rounds_to_next(job, rounds)], 22, Color("#ffd400"))
		var reward: Dictionary = job.get("reward", {})
		PhoneMenu.line(col, phone.tr("LEVEL %d: $%d  ·  %s") % [int(job["max_level"]), int(reward.get("money", 0)),
				phone.tr(str(reward.get("perk_text", "")))], 18, Color("#c9ced6"))
	var starts := phone.current_job == id and not phone.busy
	var b := ComicButton.new("START" if starts else "FIND THE VEHICLE", Color("#7ed957") if starts else Color("#1e90ff"))
	if not starts:
		b.text_color = Color.WHITE
	b.pressed.connect(func():
		phone.close() # first: a round cannot start while the phone is open
		if starts:
			phone.job_start_requested.emit(id)
		else:
			phone.job_find_requested.emit(id))
	col.add_child(b)
