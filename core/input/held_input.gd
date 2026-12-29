class_name HeldInput
extends RefCounted
## Hold or toggle: buttons that are normally held down (fire, run, drift) can
## instead be pressed once to switch on and again to switch off. Pure: the scene passes whether each
## button is down this frame and gets back whether it counts as held.

var toggle := false
var _on := {} ## id -> latched state (toggle mode)
var _was := {} ## id -> down last frame


func _init(p_toggle: bool = false) -> void:
	toggle = p_toggle


## Whether `id` counts as held, given whether its button is `down` this frame.
func held(id: String, down: bool) -> bool:
	if not toggle:
		_was[id] = down
		return down
	if down and not _was.get(id, false):
		_on[id] = not _on.get(id, false)
	_was[id] = down
	return _on.get(id, false)


## Everything off (getting in or out of a car, a menu, a game over).
func release() -> void:
	_on.clear()
