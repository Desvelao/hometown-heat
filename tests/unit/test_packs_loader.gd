extends "res://tests/test_case.gd"
## Content packs (core/app/packs.gd) and the folders they are found in (core/app/data_dirs.gd).

const ROOT := "user://test_packs"
const DIR := ROOT + "/packs"
const CACHE := ROOT + "/cache"

const CITY := {"format": 1, "id": "isle", "name": "The Isle", "attribution": "Invented",
		"bounds": {"min": [-50, -50], "max": [50, 50]}, "chunk_size": 100,
		"chunks": [{"id": "0_0", "file": "chunks/0_0.json"}], "spawn": {"position": [0, 1, 0]}, "anchors": []}


func _manifest(id: String, format := 1) -> String:
	return JSON.stringify({"format": format, "id": id, "title": id.capitalize(), "version": "1.0"})


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _zip(path: String, files: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var z := ZIPPacker.new()
	z.open(path)
	for name in files:
		z.start_file(name)
		z.write_file(str(files[name]).to_utf8_buffer())
		z.close_file()
	z.close()


func _pack(file: String) -> Dictionary:
	for p in Packs.list():
		if p["file"] == file:
			return p
	return {}


## An empty packs folder, so what a test adds is all there is.
func _fresh() -> void:
	Packs._remove_tree(ROOT)
	DirAccess.make_dir_recursive_absolute(DIR)


## Back to what the player's folders hold, for the tests that run after.
func _done() -> void:
	Packs._remove_tree(ROOT)
	Packs.rescan()


func test_a_folder_and_a_zip_add_a_city_and_missions() -> void:
	_fresh()
	_write(DIR + "/isle/package.json", _manifest("isle"))
	_write(DIR + "/isle/cities/isle/city.json", JSON.stringify(CITY))
	_zip(DIR + "/jobs.zip", {"package.json": _manifest("jobs"), "missions/extra/pack.json": "{}", "evil.gd": "extends Node"})
	Packs.rescan(DIR, CACHE)
	eq(_pack("isle").get("error"), "", "the folder loads")
	eq(_pack("jobs.zip").get("error"), "", "the zip loads")
	check(Packs.city_ids().has("isle") and Packs.city_ids()[0] == Packs.DEFAULT_CITY, "the city joins, after the default")
	eq(Packs.load_city("isle").city_name(), "The Isle", "and loads")
	check(Packs.mission_dirs().has(CACHE + "/jobs/missions/extra"), "the missions join")
	check(not FileAccess.file_exists(CACHE + "/jobs/evil.gd"), "only data is unpacked")
	DirAccess.remove_absolute(DIR + "/jobs.zip")
	Packs.rescan(DIR, CACHE)
	check(not DirAccess.dir_exists_absolute(CACHE + "/jobs"), "a removed zip leaves nothing behind")
	_done()


func test_a_zipped_folder_loads() -> void:
	_fresh()
	_zip(DIR + "/wrapped.zip", {"wrapped/package.json": _manifest("wrapped"), "wrapped/missions/more/pack.json": "{}"})
	Packs.rescan(DIR, CACHE)
	eq(_pack("wrapped.zip").get("error"), "", "one folder deep is fine")
	eq(_pack("wrapped.zip").get("missions"), ["more"], "its missions")
	_done()


func test_broken_packs_say_why() -> void:
	_fresh()
	_write(DIR + "/nomanifest/missions/a/pack.json", "{}")
	_write(DIR + "/future/package.json", _manifest("future", 2))
	_write(DIR + "/empty/package.json", _manifest("empty"))
	_write(DIR + "/badcity/package.json", _manifest("badcity"))
	_write(DIR + "/badcity/cities/x/city.json", "{}")
	_write(DIR + "/notzip.zip", "not a zip")
	_write(DIR + "/clash/package.json", _manifest("clash"))
	_write(DIR + "/clash/cities/bruma/city.json", JSON.stringify(CITY))
	_write(DIR + "/clash/missions/streets/pack.json", "{}")
	Packs.rescan(DIR, CACHE)
	for file in ["nomanifest", "future", "empty", "badcity", "notzip.zip", "clash"]:
		check(str(_pack(file).get("error", "")) != "", "%s is reported" % file)
	eq(Packs.city_dir("bruma"), "res://cities/bruma", "the game's own city wins")
	check(Packs.mission_dirs().has("res://missions/streets"), "and its own missions")
	check(not Packs.city_ids().has("x"), "a broken city is not offered")
	_done()


func test_pack_ids_cannot_leave_the_save_folder() -> void:
	check(MissionPack.is_safe_id("harbour_lights"), "a plain id")
	for bad in ["", "a/../b", "..", "A", "a b", "a.json"]:
		check(not MissionPack.is_safe_id(bad), "%s is refused" % bad)


func test_zip_entries_stay_inside() -> void:
	for bad in ["../x.json", "a/../../x.json", "/etc/x.json", "a\\b.json", "c:/x.json", "cities/", "run.gd", "a.tscn"]:
		check(not Packs.safe_entry(bad), "%s is refused" % bad)
	check(Packs.safe_entry("cities/a/chunks/0_0.json") and Packs.safe_entry("docs/readme.md"), "data is taken")
	eq(Packs.root_of(PackedStringArray(["a/package.json", "a/x.json"])), "a/", "the folder in a zip")
	eq(Packs.root_of(PackedStringArray(["package.json", "a/package.json"])), "", "the top wins")


func test_a_zip_too_big_is_refused_before_it_is_read() -> void:
	_fresh()
	var zip := ROOT + "/sizes.zip"
	_zip(zip, {"a.json": "12345", "b.json": "123"})
	var sizes := Packs.declared_sizes(zip)
	eq(sizes, {"a.json": 5, "b.json": 3}, "sizes from the directory")
	check(Packs.fits(sizes, ["a.json", "b.json"], 5, 8), "just fits")
	check(not Packs.fits(sizes, ["a.json"], 4, 8), "one file too big")
	check(not Packs.fits(sizes, ["a.json", "b.json"], 5, 7), "too much together")
	check(not Packs.fits(sizes, ["c.json"], 5, 8), "no declared size")
	_done()


func test_the_android_mirror_follows_the_folder() -> void:
	_fresh()
	var to := ROOT + "/mirror"
	_write(DIR + "/a/package.json", "1")
	_write(DIR + "/a/cities/x/city.json", "2")
	_write(DIR + "/b.zip", "3")
	_write(DIR + "/run.gd", "4")
	var copied: Array[String] = []
	var stamp := func(path): return FileAccess.get_file_as_string(path)
	var copy := func(from, dest):
		copied.append(from.get_file())
		return DirAccess.copy_absolute(from, dest) == OK
	eq(AndroidFiles.mirror(DIR, to, stamp, copy), [] as Array[String], "all copied")
	eq(FileAccess.get_file_as_string(to + "/a/cities/x/city.json"), "2", "with its folders")
	check(not FileAccess.file_exists(to + "/run.gd"), "data only")
	copied.clear()
	_write(DIR + "/b.zip", "33")
	AndroidFiles.mirror(DIR, to, stamp, copy)
	eq(copied, ["b.zip"] as Array[String], "only what changed")
	Packs._remove_tree(DIR + "/a")
	AndroidFiles.mirror(DIR, to, stamp, copy)
	check(not DirAccess.dir_exists_absolute(to + "/a"), "what was removed goes")
	eq(AndroidFiles.mirror(DIR, to, func(_p): return "new", func(_f, _t): return false), ["b.zip"] as Array[String], "a failed copy is told")
	_done()


func test_folders_can_be_moved() -> void:
	eq(DataDirs.pick(PackedStringArray(["--city=x", "--data-dir=/a"]), "--data-dir=", "/b"), "/a", "the command line wins")
	eq(DataDirs.pick(PackedStringArray(), "--data-dir=", "/b"), "/b", "else the environment")
	eq(DataDirs.pick(PackedStringArray(["--data-dir="]), "--data-dir=", ""), "", "else the default")
	eq(DataDirs.absolute("games/data", "/home/x"), "/home/x/games/data", "relative to where it was started")
	eq(DataDirs.absolute("/srv/d/../e", "/home/x"), "/srv/e", "absolute stays")
	eq(DataDirs.absolute("res://packs", "/home/x"), "res://packs", "so does a Godot path")

	var before := OS.get_environment(DataDirs.DATA_ENV)
	OS.set_environment(DataDirs.DATA_ENV, ProjectSettings.globalize_path(ROOT + "/moved"))
	DataDirs.reset()
	eq(DataDirs.path("settings.json"), ProjectSettings.globalize_path(ROOT + "/moved/settings.json"), "everything moves")
	eq(GameSettings.game().path, DataDirs.path("settings.json"), "the settings with it")
	check(Progress.path_for("c", "p").begins_with(DataDirs.data_dir()), "and the saves")
	_write(ROOT + "/afile", "")
	OS.set_environment(DataDirs.DATA_ENV, ProjectSettings.globalize_path(ROOT + "/afile/sub"))
	DataDirs.reset()
	eq(DataDirs.data_dir(), "user://", "a folder that cannot be made falls back")
	eq(DataDirs.warnings.size(), 1, "and says so")
	OS.set_environment(DataDirs.DATA_ENV, before)
	DataDirs.reset()
	Packs._remove_tree(ROOT)
