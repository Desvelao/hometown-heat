class_name Packs
extends RefCounted
## Content packs: cities and mission packs that are not part of the game, copied by the player into
## DataDirs.packs_dir() (docs/packs.md). A pack is a folder, or a .zip of it, holding
##   package.json            {"format": 1, "id", "title", "version"}
##   cities/<id>/...         city packages (cities/format.md), each may hold its own missions/
##   missions/<id>/...       generic mission packs
## Packs are data only: nothing in them is ever loaded as a script or resource pack. What the game ships wins
## over a pack with the same folder name.

const FORMAT := 1
const MANIFEST := "package.json"
const BUNDLED_CITIES := "res://cities"
const BUNDLED_MISSIONS := "res://missions"
const DEFAULT_CITY := "bruma"
const EXTENSIONS := ["json", "md"] ## all a zip is unpacked for
const MAX_FILE := 32 * 1024 * 1024
const MAX_TOTAL := 512 * 1024 * 1024
const STAMP := ".stamp"

static var _list: Array[Dictionary] = []
static var _cities := {} ## id -> folder
static var _missions: Array[String] = [] ## the packs' generic mission pack folders
static var _scanned := false


## Every pack found: [{file, id, title, version, dir, cities: [ids], missions: [ids], error}]. `error` is "" for a
## pack that loaded.
static func list() -> Array[Dictionary]:
	_ensure()
	return _list


## The ids of the cities that can be played: the game's own, then the packs', the default one first.
static func city_ids() -> Array[String]:
	_ensure()
	var out := CityPackage.list_ids(BUNDLED_CITIES)
	for id in _cities:
		if not out.has(id):
			out.append(id)
	out.sort()
	if out.has(DEFAULT_CITY):
		out.erase(DEFAULT_CITY)
		out.push_front(DEFAULT_CITY)
	return out


static func city_dir(id: String) -> String:
	_ensure()
	var own := "%s/%s" % [BUNDLED_CITIES, id]
	if FileAccess.file_exists(own + "/city.json") or not _cities.has(id):
		return own
	return _cities[id]


static func load_city(id: String) -> CityPackage:
	return CityPackage.load_from(city_dir(id))


## Every generic mission pack folder: the game's own, then the packs'.
static func mission_dirs() -> Array[String]:
	_ensure()
	var out: Array[String] = []
	var names := {}
	for d in DirAccess.get_directories_at(BUNDLED_MISSIONS):
		names[d] = true
		out.append(BUNDLED_MISSIONS + "/" + d)
	for dir in _missions:
		if not names.has(dir.get_file()):
			names[dir.get_file()] = true
			out.append(dir)
	return out


## Looks again. `packs_dir` and `cache_dir` are the player's folders unless a test says otherwise.
static func rescan(packs_dir: String = "", cache_dir: String = "") -> void:
	var failed: Array[String] = []
	if packs_dir == "":
		packs_dir = DataDirs.packs_dir()
		if AndroidFiles.needed():
			var mirror := DataDirs.path("packs_mirror")
			failed = AndroidFiles.mirror(packs_dir, mirror)
			packs_dir = mirror
	if cache_dir == "":
		cache_dir = DataDirs.path("packs_cache")
	_scanned = true
	_list = []
	_cities = {}
	_missions = []
	var zips := Array(_files(packs_dir)).filter(func(f): return str(f).get_extension().to_lower() == "zip")
	var folders := Array(_dirs(packs_dir)).filter(func(d): return not str(d).begins_with("."))
	zips.sort()
	folders.sort()
	_drop_stale_cache(cache_dir, zips)
	for f in folders:
		_add(str(f), packs_dir.path_join(str(f)), "")
	for z in zips:
		var got := _unpack(packs_dir.path_join(str(z)), cache_dir.path_join(str(z).get_basename()))
		_add(str(z), got.get("dir", ""), got.get("error", ""))
	for rel in failed:
		_list.append({"file": rel, "id": rel, "title": rel, "version": "", "dir": "", "cities": [], "missions": [],
				"error": "cannot be read"})


## The subfolders of `dir`; none, quietly, when it is not there.
static func _dirs(dir: String) -> PackedStringArray:
	return DirAccess.get_directories_at(dir) if DirAccess.dir_exists_absolute(dir) else PackedStringArray()


static func _files(dir: String) -> PackedStringArray:
	return DirAccess.get_files_at(dir) if DirAccess.dir_exists_absolute(dir) else PackedStringArray()


static func _ensure() -> void:
	if not _scanned:
		rescan()


static func _add(file: String, dir: String, error: String) -> void:
	var p := {"file": file, "id": file.get_basename(), "title": file.get_basename(), "version": "", "dir": dir,
			"cities": [], "missions": [], "error": error}
	_list.append(p)
	if error != "":
		return
	var text := FileAccess.get_file_as_string(dir.path_join(MANIFEST))
	var json := JSON.new() # quiet: a broken pack is reported, not an engine error
	if text == "" or json.parse(text) != OK or typeof(json.data) != TYPE_DICTIONARY:
		p["error"] = "no readable %s" % MANIFEST
		return
	var manifest: Dictionary = json.data
	if int(manifest.get("format", 0)) != FORMAT:
		p["error"] = "made for another version of the game (format %s)" % str(manifest.get("format", "?"))
		return
	p["id"] = str(manifest.get("id", p["id"]))
	p["title"] = str(manifest.get("title", p["title"]))
	p["version"] = str(manifest.get("version", ""))
	var problems: Array[String] = []
	for c in _dirs(dir.path_join("cities")):
		var city_path := dir.path_join("cities").path_join(c)
		var city := CityPackage.load_from(city_path)
		if not city.is_valid():
			problems.append("city %s: %s" % [c, ", ".join(city.errors)])
		elif _cities.has(c) or FileAccess.file_exists("%s/%s/city.json" % [BUNDLED_CITIES, c]):
			problems.append("city %s is already installed" % c)
		else:
			_cities[c] = city_path
			p["cities"].append(c)
	for m in _dirs(dir.path_join("missions")):
		var mission_path := dir.path_join("missions").path_join(m)
		if not FileAccess.file_exists(mission_path + "/pack.json"):
			problems.append("missions %s: no pack.json" % m)
		elif DirAccess.dir_exists_absolute(BUNDLED_MISSIONS + "/" + m) or _missions.any(func(o): return o.get_file() == m):
			problems.append("missions %s are already installed" % m)
		else:
			_missions.append(mission_path)
			p["missions"].append(m)
	if problems.is_empty() and p["cities"].is_empty() and p["missions"].is_empty():
		problems.append("nothing to play in it")
	p["error"] = "; ".join(problems)


## Whether a zip entry may be written: a data file that stays inside the pack. Pure.
static func safe_entry(name: String) -> bool:
	if name.ends_with("/") or name.begins_with("/") or name.contains("\\") or name.contains(":"):
		return false
	if name.split("/").has(".."):
		return false
	return EXTENSIONS.has(name.get_extension().to_lower())


## The folder inside the zip that holds package.json: "" at the top, "name/" when a folder was zipped. Pure.
static func root_of(entries: PackedStringArray) -> String:
	if entries.has(MANIFEST):
		return ""
	for e in entries:
		if e.get_file() == MANIFEST and e.count("/") == 1:
			return e.get_base_dir() + "/"
	return ""


## Whether every entry in `names` has a declared size, none over `max_file` and all of them within `max_total`.
## Pure.
static func fits(sizes: Dictionary, names: Array, max_file: int, max_total: int) -> bool:
	var total := 0
	for n in names:
		var size: int = sizes.get(n, -1)
		total += size
		if size < 0 or size > max_file or total > max_total:
			return false
	return true


## Entry name -> unpacked size, as the zip's central directory declares it; {} when it cannot be read.
static func declared_sizes(zip: String) -> Dictionary:
	var f := FileAccess.open(zip, FileAccess.READ)
	if f == null:
		return {}
	# The end record is the last thing in the file, but for a comment of up to 64 KiB.
	var tail_at := maxi(0, f.get_length() - 22 - 65535)
	f.seek(tail_at)
	var tail := f.get_buffer(f.get_length() - tail_at)
	var end := tail.size() - 22
	while end >= 0 and tail.decode_u32(end) != 0x06054b50:
		end -= 1
	if end < 0:
		return {}
	var length := tail.decode_u32(end + 12)
	var start := tail_at + end - length
	if start < 0 or length > MAX_FILE:
		return {}
	f.seek(start)
	var dir := f.get_buffer(length)
	var out := {}
	var at := 0
	while at + 46 <= dir.size() and dir.decode_u32(at) == 0x02014b50:
		var name_length := dir.decode_u16(at + 28)
		var name := dir.slice(at + 46, at + 46 + name_length).get_string_from_utf8()
		out[name] = maxi(dir.decode_u32(at + 24), out.get(name, 0))
		at += 46 + name_length + dir.decode_u16(at + 30) + dir.decode_u16(at + 32)
	return out


## Unpacks `zip` into `to` unless it is there already: {dir} or {error}.
static func _unpack(zip: String, to: String) -> Dictionary:
	var f := FileAccess.open(zip, FileAccess.READ)
	if f == null:
		return {"error": "cannot be read"}
	var stamp := "%d:%d" % [f.get_length(), FileAccess.get_modified_time(zip)]
	f.close()
	if FileAccess.get_file_as_string(to.path_join(STAMP)) == stamp:
		return {"dir": to}
	var reader := ZIPReader.new()
	if reader.open(zip) != OK:
		return {"error": "not a zip file"}
	var entries := reader.get_files()
	var root := root_of(entries)
	var tmp := to + ".tmp"
	_remove_tree(tmp)
	var wanted := Array(entries).filter(func(e): return str(e).begins_with(root) and safe_entry(e))
	# read_file() allocates what an entry says it holds, so the sizes are checked before reading any.
	var error := "" if fits(declared_sizes(zip), wanted, MAX_FILE, MAX_TOTAL) else "too big"
	for e: String in (wanted if error == "" else []):
		var bytes := reader.read_file(e)
		var target := tmp.path_join(e.substr(root.length()))
		DirAccess.make_dir_recursive_absolute(target.get_base_dir())
		var out := FileAccess.open(target, FileAccess.WRITE)
		if out == null:
			error = "cannot be unpacked (is the device full?)"
			break
		out.store_buffer(bytes)
		out.close()
	reader.close()
	if error == "":
		DirAccess.make_dir_recursive_absolute(tmp)
		var mark := FileAccess.open(tmp.path_join(STAMP), FileAccess.WRITE)
		if mark != null:
			mark.store_string(stamp)
			mark.close()
		_remove_tree(to)
		if mark == null or DirAccess.rename_absolute(tmp, to) != OK:
			error = "cannot be unpacked"
	if error != "":
		_remove_tree(tmp)
		return {"error": error}
	return {"dir": to}


## Forgets the unpacked copies of zips that are gone.
static func _drop_stale_cache(cache_dir: String, zips: Array) -> void:
	var keep := zips.map(func(z): return str(z).get_basename())
	for d in _dirs(cache_dir):
		if not keep.has(d):
			_remove_tree(cache_dir.path_join(d))


static func _remove_tree(dir: String) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		return
	var d := DirAccess.open(dir)
	if d == null:
		return
	d.include_hidden = true
	for sub in d.get_directories():
		if d.is_link(sub):
			d.remove(sub) # never follow a link out of the cache
		else:
			_remove_tree(dir.path_join(sub))
	for f in d.get_files():
		d.remove(f)
	DirAccess.remove_absolute(dir)
