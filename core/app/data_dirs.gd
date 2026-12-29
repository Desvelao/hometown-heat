class_name DataDirs
extends RefCounted
## Where the game keeps its data (settings, saves, radio, packs) and where it looks for content packs.
## Both can be moved: the command line beats the environment, which beats the default (docs/packs.md).
##   GAME_DATA_DIR  / --data-dir=<dir>    everything the game reads and writes; default user://
##   GAME_PACKS_DIR / --packs-dir=<dir>   content packs only; default <data dir>/packs, on Android the app's
##                                        Android/media/<app id>/packs

const DATA_ENV := "GAME_DATA_DIR"
const PACKS_ENV := "GAME_PACKS_DIR"
const DATA_ARG := "--data-dir="
const PACKS_ARG := "--packs-dir="

static var _data := ""
static var _packs := ""
static var warnings: Array[String] = [] ## folders asked for that could not be used


## A file or folder inside the data folder.
static func path(relative: String) -> String:
	return data_dir().path_join(relative)


static func data_dir() -> String:
	if _data == "":
		var wanted := pick(_args(), DATA_ARG, OS.get_environment(DATA_ENV))
		_data = "user://"
		if wanted != "":
			wanted = absolute(wanted, _working_dir())
			if _writable(wanted):
				_data = wanted
			else:
				_warn("Cannot write to %s; using the default data folder" % wanted)
	return _data


## The folder content packs are copied to. It is created so the player finds it there.
static func packs_dir() -> String:
	if _packs == "":
		var wanted := pick(_args(), PACKS_ARG, OS.get_environment(PACKS_ENV))
		if wanted != "":
			wanted = absolute(wanted, _working_dir())
			if DirAccess.dir_exists_absolute(wanted) or DirAccess.make_dir_recursive_absolute(wanted) == OK:
				_packs = wanted
			else:
				_warn("Cannot use %s; using the default packs folder" % wanted)
		if _packs == "":
			_packs = _default_packs_dir()
			DirAccess.make_dir_recursive_absolute(_packs)
	return _packs


## `path` as the player knows it: a real folder, not user://.
static func shown(p_path: String) -> String:
	return ProjectSettings.globalize_path(p_path)


## The value of `flag` in `args`, else `env_value`. Pure.
static func pick(args: PackedStringArray, flag: String, env_value: String) -> String:
	for a in args:
		if a.begins_with(flag) and a.length() > flag.length():
			return a.substr(flag.length())
	return env_value


## A relative folder is taken from `base`. Pure.
static func absolute(p_path: String, base: String) -> String:
	if p_path.begins_with("res://") or p_path.begins_with("user://"):
		return p_path
	var p := p_path.replace("\\", "/")
	return p.simplify_path() if p.is_absolute_path() else base.path_join(p).simplify_path()


## Forgets what was resolved (tests).
static func reset() -> void:
	_data = ""
	_packs = ""
	warnings.clear()


static func _args() -> PackedStringArray:
	return OS.get_cmdline_args() + OS.get_cmdline_user_args()


static func _working_dir() -> String:
	var d := DirAccess.open(".")
	return d.get_current_dir() if d != null else "."


static func _writable(dir: String) -> bool:
	if DirAccess.make_dir_recursive_absolute(dir) != OK:
		return false
	var probe := dir.path_join(".write_probe")
	var f := FileAccess.open(probe, FileAccess.WRITE)
	if f == null:
		return false
	f.close()
	DirAccess.remove_absolute(probe)
	return true


static func _default_packs_dir() -> String:
	if OS.get_name() == "Android":
		return _android_packs_dir()
	return path("packs")


## Android/media/<app id>/packs: a folder the app reads without any permission and file managers can reach.
## Asking the system for it also creates it.
static func _android_packs_dir() -> String:
	var app_id := str(ProjectSettings.get_setting("application/config/app_id", ""))
	if Engine.has_singleton("AndroidRuntime"):
		var context = Engine.get_singleton("AndroidRuntime").getApplicationContext()
		if context != null:
			var dirs = context.getExternalMediaDirs()
			if dirs != null and dirs.size() > 0 and dirs[0] != null:
				return str(dirs[0].getAbsolutePath()).path_join("packs")
	return "/storage/emulated/0/Android/media/%s/packs" % app_id


static func _warn(text: String) -> void:
	warnings.append(text)
	push_warning(text)
