extends "res://tests/test_case.gd"


func _defs() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(Sfx.PATH))


func _peak(w: AudioStreamWAV) -> int:
	var loud := 0
	for i in range(0, w.data.size(), 2):
		loud = maxi(loud, absi(w.data.decode_s16(i)))
	return loud


func test_every_recipe_sounds() -> void:
	var defs := _defs()
	for id in ["engine", "skid", "siren", "rotor", "ring", "crash", "bump", "explosion", "shot", "punch", "step",
			"pickup", "cash", "click", "phone", "passed", "failed", "busted", "wasted", "spray"]:
		check(defs.has(id), "a recipe for %s" % id)
	for id in defs:
		var w := Sfx.generate(defs[id])
		var n := int(float(defs[id]["dur"]) * Sfx.RATE)
		var pad: int = Sfx.LOOP_PAD if bool(defs[id].get("loop", false)) else 0
		eq(w.data.size(), (n + pad) * 2, "%s lasts its dur (16-bit mono, loops padded past the end)" % id)
		if pad > 0:
			eq(w.loop_end, n, "%s loops over exactly its dur" % id)
			eq(w.data.decode_s16(n * 2), w.data.decode_s16(0), "%s: the padding is the loop's start" % id)
		var peak := _peak(w)
		check(peak > 2000 and peak <= 32000, "%s is audible, not clipped (%d)" % [id, peak])
		eq(w.loop_mode == AudioStreamWAV.LOOP_FORWARD, bool(defs[id].get("loop", false)), "%s loops only if asked" % id)


func test_deterministic_and_clean_ends() -> void:
	var defs := _defs()
	var a := Sfx.generate(defs["explosion"])
	check(a.data == Sfx.generate(defs["explosion"]).data, "the same recipe always sounds the same")
	eq(a.data.decode_s16(a.data.size() - 2), 0, "a one-shot fades to silence (no click at the end)")


func test_loops_wrap_on_a_whole_cycle() -> void:
	# A plain tone whose frequency does not fit the length a whole number of times: tuned so the end meets
	# the start (the last sample is just before the first one of the next cycle).
	var w := Sfx.generate({"dur": 0.1, "loop": true, "tones": [{"wave": "sine", "from": 101.5, "gain": 0.5}]})
	var first := w.data.decode_s16(0)
	var last := w.data.decode_s16((w.loop_end - 1) * 2)
	var step := absi(w.data.decode_s16(2) - first)
	check(absi(first - last) <= step * 2 + 50, "the loop joins smoothly (%d -> %d)" % [last, first])


func test_engine_pitch() -> void:
	near(Sfx.engine_pitch(0.0, 40.0), 0.7, 0.001, "idle")
	check(Sfx.engine_pitch(40.0, 40.0) > Sfx.engine_pitch(20.0, 40.0), "higher at top speed")
	check(Sfx.engine_pitch(10.1, 40.0) < Sfx.engine_pitch(9.9, 40.0), "drops when it changes gear")
	near(Sfx.engine_pitch(-10.0, 40.0), Sfx.engine_pitch(10.0, 40.0), 0.001, "reverse sounds like forward")


func test_skid_and_impacts() -> void:
	eq(Sfx.skid_amount(1.0, false), 0.0, "no squeal for a small slide")
	eq(Sfx.skid_amount(10.0, true), 0.0, "none in the air")
	near(Sfx.skid_amount(-8.0, false), 1.0, 0.001, "full on a hard drift, either side")
	eq(Sfx.impact_sound(2.0)[0], "", "a touch is silent")
	eq(Sfx.impact_sound(5.0)[0], "bump", "a knock")
	eq(Sfx.impact_sound(15.0)[0], "crash", "a crash")
	check(Sfx.impact_sound(20.0)[1] >= Sfx.impact_sound(10.0)[1], "harder is louder")


func test_buses() -> void:
	Sfx.ensure_buses()
	Sfx.ensure_buses()
	for n in Sfx.BUSES:
		check(AudioServer.get_bus_index(n) >= 0, "bus %s" % n)
	eq(AudioServer.bus_count, 1 + Sfx.BUSES.size(), "added once")


func test_ambience_by_area_and_time() -> void:
	var centre_day := Ambience.amounts(0.9, 0.0, 0.0)
	var centre_night := Ambience.amounts(0.9, 0.0, 1.0)
	var industry_night := Ambience.amounts(0.4, 1.0, 1.0)
	var suburb_night := Ambience.amounts(0.1, 0.0, 1.0)
	check(centre_day["amb_crowd"] > 0.7, "a busy centre by day has a crowd")
	check(centre_day["amb_traffic"] > 0.8, "and traffic")
	eq(centre_day["amb_night"], 0.0, "no crickets by day")
	check(centre_night["amb_crowd"] < centre_day["amb_crowd"] * 0.3, "the crowd goes home at night")
	check(industry_night["amb_traffic"] < 0.1 and industry_night["amb_crowd"] < 0.01, "industry at night is empty")
	check(suburb_night["amb_night"] > centre_night["amb_night"], "quiet suburbs hear the night more")
	eq(Ambience.to_db(0.0), -80.0, "silent at zero")
	near(Ambience.to_db(1.0), Ambience.TOP_DB, 0.001, "top level at one")
	near(Ambience.approach(0.0, 1.0, 0.1), Ambience.FADE * 0.1, 0.001, "fades in steps")
	for id in Ambience.LOOPS:
		check(bool(_defs()[id].get("loop", false)), "%s is a loop" % id)


func test_horn_is_an_action() -> void:
	check(InputSetup.ACTIONS.has("horn"), "a horn action")
	check(bool(_defs()["horn"].get("loop", false)), "the horn holds while pressed")


func test_warmup_makes_sounds_off_the_main_thread() -> void:
	var w := Warmup.new()
	var recipe := {"dur": 0.05, "tones": [{"wave": "sine", "from": 440, "gain": 0.5}]}
	w.start({"beep": Sfx.generate.bind(recipe)})
	for i in 500:
		if not w.pending("beep"):
			break
		OS.delay_msec(10)
	check(not w.pending("beep"), "made")
	var made: AudioStreamWAV = w.take("beep")
	check(made != null and made.data == Sfx.generate(recipe).data, "the same sound")
	check(w.take("beep") == null, "handed over once")
	w.stop()
