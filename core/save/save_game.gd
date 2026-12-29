class_name SaveGame
extends RefCounted
## Versioned JSON save, one file per slot, written atomically with a rolling backup so one bad write never
## costs a save. Layout: {version, slot, state{}}.
##
## VERSION is the envelope version. When the layout of `state` changes, bump it and handle the old layout in
## the `migrate(state, from_version)` Callable passed to read(), so saves from earlier releases keep loading.
## History:
##   1: initial layout
##   2: Progress gains position, hour, weapons, health, armour, garage (Progress.migrate adds defaults)
##   3: Progress gains jobs (vehicle job rounds and rewards; Progress.migrate adds {})
##   4: Progress gains safehouses (ids of the bought safehouses; Progress.migrate adds [])
##   5: Progress gains toys, toy_profiles and toy_active (free-roam toys; Progress.migrate adds empty ones)
##   6: Progress gains character and characters (wardrobe; Progress.migrate adds the default and [])

const VERSION := 6


static func path_for(slot: int = 0) -> String:
	return DataDirs.path("save_slot%d.json" % slot)


static func write(path: String, slot: int, state: Dictionary) -> bool:
	var data := {"version": VERSION, "slot": slot, "state": state}
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data))
	f.close()
	if FileAccess.file_exists(path):
		if FileAccess.file_exists(path + ".bak"):
			DirAccess.remove_absolute(path + ".bak")
		DirAccess.rename_absolute(path, path + ".bak")
	return DirAccess.rename_absolute(tmp, path) == OK


## Returns {} when there is no usable save. A save is usable if it parses, is not from a newer build and
## (if given) `validate(state)` accepts the migrated state. An unusable main file is kept as `.corrupt` and
## the backup is tried instead.
static func read(path: String, migrate: Callable = Callable(), validate: Callable = Callable()) -> Dictionary:
	var d := _read_one(path, migrate, validate)
	if not d.is_empty():
		return d
	if FileAccess.file_exists(path) and not _is_from_newer_build(path):
		DirAccess.rename_absolute(path, path + ".corrupt")
	return _read_one(path + ".bak", migrate, validate)


static func delete(path: String) -> void:
	for p in [path, path + ".bak", path + ".tmp", path + ".corrupt"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)


## Parses a file quietly: a corrupt save is expected now and then, not an engine error.
static func _parse(path: String) -> Variant:
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		return null
	return json.data


static func _is_from_newer_build(path: String) -> bool:
	var parsed = _parse(path)
	return typeof(parsed) == TYPE_DICTIONARY and int(parsed.get("version", 0)) > VERSION


static func _read_one(path: String, migrate: Callable, validate: Callable) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = _parse(path)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var d: Dictionary = parsed
	var v := int(d.get("version", 0))
	if v > VERSION or v < 1 or typeof(d.get("state")) != TYPE_DICTIONARY:
		return {} # newer build, or not a save: refuse rather than corrupt
	if migrate.is_valid():
		d["state"] = migrate.call(d["state"], v)
	if validate.is_valid() and not validate.call(d["state"]):
		return {}
	d["version"] = VERSION
	return d
