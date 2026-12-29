class_name CharacterDef
extends RefCounted
## A character the player can be (data/characters.json): a name, a price and a colour for every slot of the person
## model. The model pack says which model each one uses (ModelPack.person_scene). Pure.

const PATH := "res://data/characters.json"
const DEFAULT := "default" ## free, worn until another is chosen
const SLOTS := ["skin", "shirt", "trousers", "hair", "shoes", "accent"] ## as core/art/character.gdshader

var id := DEFAULT
var display_name := "" ## translated (i18n/ui.csv)
var price := 0
var colors: Dictionary = {} ## slot name -> Color

static var _all: Array[CharacterDef] = []


static func all() -> Array[CharacterDef]:
	if _all.is_empty():
		for d in JSON.parse_string(FileAccess.get_file_as_string(PATH)):
			var c := CharacterDef.new()
			c.id = str(d["id"])
			c.display_name = str(d["name"])
			c.price = int(d["price"])
			for slot in SLOTS:
				c.colors[slot] = Color(str(d["colors"][slot]))
			_all.append(c)
	return _all


## The character `p_id`, the default one when there is no such character (an old or edited save).
static func find(p_id: String) -> CharacterDef:
	for c in all():
		if c.id == p_id:
			return c
	return all()[0]


func owned_by(bought: Array) -> bool:
	return price <= 0 or bought.has(id)
