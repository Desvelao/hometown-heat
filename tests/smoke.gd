extends SceneTree
## Loads the main scene headless and runs it for a few frames. Script errors in _ready/_process show up in
## the output, and scripts/godot_run.sh fails on them.

const FRAMES := 30


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var path := str(ProjectSettings.get_setting("application/run/main_scene"))
	var packed := load(path) as PackedScene
	if packed == null:
		printerr("FAIL: cannot load main scene %s" % path)
		quit(1)
		return
	root.add_child(packed.instantiate())
	for i in FRAMES:
		await process_frame
	print("smoke: %s ran %d frames" % [path, FRAMES])
	quit(0)
