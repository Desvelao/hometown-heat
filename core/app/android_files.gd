class_name AndroidFiles
extends RefCounted
## Android 11 and later: Godot reads anything on the shared storage, the app's own Android/media folder included,
## through MediaStore, which does not give the app a zip or JSON file that a file manager or a computer put there.
## Listing the folder works, and so do plain Java streams. So the packs folder is mirrored into private storage
## (only what changed is copied) and the packs are read from the mirror.

const STAMPS := ".stamps.json"
const EXTENSIONS := ["zip", "json", "md"]


static func needed() -> bool:
	return OS.get_name() == "Android" and int(OS.get_version()) >= 11


## Makes `to` hold the data files of `from`. `stamp` (path -> String, changes with the file) and `copy`
## (from, to -> bool) do the reading: Java's on Android, plain ones in tests. Returns what could not be copied.
static func mirror(from: String, to: String, stamp: Callable = _java_stamp, copy: Callable = _java_copy) -> Array[String]:
	var failed: Array[String] = []
	var before := {}
	var saved = JSON.parse_string(FileAccess.get_file_as_string(to.path_join(STAMPS))) if FileAccess.file_exists(to.path_join(STAMPS)) else null
	if typeof(saved) == TYPE_DICTIONARY:
		before = saved
	var now := {}
	for rel in _walk(from, ""):
		var target := to.path_join(rel)
		var mark := str(stamp.call(from.path_join(rel)))
		if before.get(rel) == mark and FileAccess.file_exists(target):
			now[rel] = mark
			continue
		DirAccess.make_dir_recursive_absolute(target.get_base_dir())
		if copy.call(from.path_join(rel), target):
			now[rel] = mark
		else:
			DirAccess.remove_absolute(target)
			failed.append(rel)
	for rel in _walk(to, ""):
		if not now.has(rel) and rel != STAMPS:
			DirAccess.remove_absolute(to.path_join(rel))
	_prune(to)
	DirAccess.make_dir_recursive_absolute(to)
	var f := FileAccess.open(to.path_join(STAMPS), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(now))
	return failed


## Data files under `root`, as paths relative to it.
static func _walk(root: String, rel: String) -> Array[String]:
	var out: Array[String] = []
	var dir := root.path_join(rel) if rel != "" else root
	if not DirAccess.dir_exists_absolute(dir):
		return out
	for f in DirAccess.get_files_at(dir):
		if EXTENSIONS.has(f.get_extension().to_lower()) and not f.begins_with("."):
			out.append(rel.path_join(f) if rel != "" else f)
	for d in DirAccess.get_directories_at(dir):
		if not d.begins_with("."):
			out.append_array(_walk(root, rel.path_join(d) if rel != "" else d))
	return out


## Removes the folders left empty.
static func _prune(dir: String) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		return
	for d in DirAccess.get_directories_at(dir):
		var sub := dir.path_join(d)
		_prune(sub)
		if DirAccess.get_files_at(sub).is_empty() and DirAccess.get_directories_at(sub).is_empty():
			DirAccess.remove_absolute(sub)


static func _java_stamp(path: String) -> String:
	var file = JavaClassWrapper.wrap("java.io.File").File(path)
	return "%d:%d" % [file.length(), file.lastModified()] if file != null else ""


static func _java_copy(from: String, to: String) -> bool:
	var input = JavaClassWrapper.wrap("java.io.FileInputStream").FileInputStream(from)
	if input == null:
		return false
	var output = JavaClassWrapper.wrap("java.io.FileOutputStream").FileOutputStream(ProjectSettings.globalize_path(to))
	if output == null:
		input.close()
		return false
	JavaClassWrapper.wrap("android.os.FileUtils").copy(input, output)
	var ok: bool = JavaClassWrapper.get_exception() == null
	input.close()
	output.close()
	return ok and FileAccess.file_exists(to)
