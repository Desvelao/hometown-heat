class_name ModelPack
extends RefCounted
## The models of people and vehicles (the Comic 3D pack): models/comic3d/pack.json says which file is which.

const DIR := "res://models/comic3d"

var data: Dictionary = {}

static var _current: ModelPack


static func current() -> ModelPack:
	if _current == null:
		_current = ModelPack.new()
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(DIR + "/pack.json"))
		if typeof(parsed) == TYPE_DICTIONARY:
			_current.data = parsed
		else:
			push_error("ModelPack: no readable pack.json in %s" % DIR)
	return _current


## The people's model, or a character's (data/characters.json id) when it has its own.
func person_scene(character_id: String = "") -> PackedScene:
	return _scene(str(data.get("characters", {}).get(character_id, data.get("people", ""))))


## The street events' lost pet.
func pet_scene() -> PackedScene:
	return _scene(str(data.get("pet", "")))


## The model of a vehicle class (data/vehicles.json or data/remote.json id).
func vehicle_scene(class_id: String) -> PackedScene:
	return _scene(str(data.get("vehicles", {}).get(class_id, "")))


## The second colour of a vehicle class (police doors, taxi sign).
func accent(class_id: String) -> Color:
	return Color(str(data.get("accents", {}).get(class_id, "#f4f4f4")))


## Every file the pack names, as resource paths.
func files() -> Array[String]:
	var out: Array[String] = []
	for f in [str(data.get("people", "")), str(data.get("pet", ""))] + data.get("vehicles", {}).values() + data.get("characters", {}).values():
		if str(f) != "":
			out.append("%s/%s" % [DIR, f])
	return out


func _scene(file: String) -> PackedScene:
	return null if file == "" else load("%s/%s" % [DIR, file]) as PackedScene
