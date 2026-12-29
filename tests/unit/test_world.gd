extends "res://tests/test_case.gd"


func test_day_and_night() -> void:
	eq(DayNight.night_at(12.0), 0.0, "noon is day")
	eq(DayNight.night_at(23.0), 1.0, "late evening is night")
	eq(DayNight.night_at(3.0), 1.0, "small hours are night")
	near(DayNight.night_at(19.5), 0.5, 0.001, "dusk is in between")
	near(DayNight.night_at(6.0), 0.5, 0.001, "and dawn")
	var c := DayNight.new()
	c.hour = 23.5
	c.advance(DayNight.DAY_SECONDS / 24.0)
	near(c.hour, 0.5, 0.001, "the clock wraps at midnight")
	eq(c.clock_text(), "00:30", "clock text")
	check(c.sun_energy() < 1.0, "the moon is dimmer than the sun")


func test_light_cycle() -> void:
	eq(TrafficLights.state(0.0, 0), "green", "main axis starts green")
	eq(TrafficLights.state(0.0, 1), "red", "cross roads wait")
	eq(TrafficLights.state(TrafficLights.GREEN + 1.0, 0), "amber", "then amber")
	eq(TrafficLights.state(TrafficLights.GREEN + TrafficLights.AMBER + 1.0, 1), "green", "then the cross roads go")
	for t in range(0, int(TrafficLights.CYCLE * 4)):
		check(not (TrafficLights.state(t * 0.25, 0) == "green" and TrafficLights.state(t * 0.25, 1) == "green"), "never both green")


func test_density_targets() -> void:
	var busy := Traffic.targets_for({"density": 1.0, "industrial": 0.0}, 0.0)
	var quiet := Traffic.targets_for({"density": 0.1, "industrial": 0.0}, 0.0)
	check(busy.x > quiet.x and busy.y > quiet.y, "a busy centre has more cars and people")
	var night := Traffic.targets_for({"density": 1.0, "industrial": 0.0}, 1.0)
	check(night.y < busy.y * 0.5, "fewer people at night")
	var works := Traffic.targets_for({"density": 0.8, "industrial": 0.9}, 1.0)
	check(works.y < 0.06 and works.x < night.x, "industrial zones empty at night")


func test_city_density() -> void:
	var town := CityPackage.load_from("res://cities/testtown")
	var d := town.density_near(Vector3.ZERO)
	check(d["density"] > 0.0 and d["density"] <= 1.0, "density read from the manifest")
	var g := town.load_graph()
	check(g.get("signals", []).size() == 8, "Testtown has traffic lights at its avenue junctions")


func test_the_light_never_jumps() -> void:
	var c := DayNight.new()
	var last := 0.0
	for i in 24 * 60 + 1:
		c.hour = fmod(float(i) / 60.0, 24.0)
		var yaw := c.sun_rotation().y
		check(i == 0 or absf(yaw - last) < 0.5, "no jump at %s (%.1f to %.1f)" % [c.clock_text(), last, yaw])
		last = yaw
	c.hour = 12.0
	eq(c.sun_rotation().y, 30.0, "noon as before")


func test_capped_signs_are_spread() -> void:
	var items := range(100)
	var picked := PropBuilder.spread_pick(items, 25)
	eq(picked.size(), 25, "the cap")
	check(picked[0] == 0 and picked[-1] >= 90, "from all through the list")
	eq(PropBuilder.spread_pick(items, -1).size(), 100, "no cap")
	eq(PropBuilder.spread_pick([1, 2], 25), [1, 2], "few: all")
