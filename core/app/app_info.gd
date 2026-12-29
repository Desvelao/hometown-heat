class_name AppInfo
extends RefCounted
## The game's name and version at runtime. They come from project.godot, which scripts/app_props.py fills
## from app.properties and CHANGELOG.md: never write the name anywhere else.


static func app_name() -> String:
	return str(ProjectSettings.get_setting("application/config/name", ""))


static func version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "0.0.0"))


## Lowercase, hyphenated name for file names: "My Game" -> "my-game".
static func slug() -> String:
	var out := ""
	var dash := false
	for c in app_name().to_lower().replace("'", ""):
		if (c >= "a" and c <= "z") or (c >= "0" and c <= "9"):
			out += c
			dash = false
		elif not dash and out != "":
			out += "-"
			dash = true
	return out.trim_suffix("-")


static func is_debug() -> bool:
	return OS.is_debug_build()
