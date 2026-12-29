class_name Captions
extends RefCounted
## Subtitles for sounds: the sounds that tell the player something (sirens, a
## ringing payphone, gunfire, explosions, police radio) show a short caption, at most once every few seconds
## each. Pure: the scene reports what was heard with the game time and shows the text it gets back.

## Sound id -> caption text (translated where shown).
const TEXT := {
	"siren": "[SIRENS]",
	"ring": "[PAYPHONE RINGING]",
	"explosion": "[EXPLOSION]",
	"shot": "[GUNSHOT]",
	"shot_pistol": "[GUNSHOT]",
	"shot_smg": "[GUNFIRE]",
	"police_radio": "[POLICE RADIO]",
	"crash": "[CRASH]",
	"horn": "[HORN]",
}
const AGAIN := 6.0 ## seconds before the same caption shows again

var enabled := true
var _last := {} ## caption text -> time shown


func _init(p_enabled: bool = true) -> void:
	enabled = p_enabled


## The caption for sound `id` heard at time `now` (seconds), or "" (no caption, shown lately, or off).
func heard(id: String, now: float) -> String:
	if not enabled or not TEXT.has(id):
		return ""
	var text: String = TEXT[id]
	if _last.has(text) and now - float(_last[text]) < AGAIN:
		return ""
	_last[text] = now
	return text
