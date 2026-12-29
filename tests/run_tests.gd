extends SceneTree
## Headless unit tests: every tests/unit/test_*.gd, every method named test_*.
## Run: make test (or scripts/godot_run.sh tests/run_tests.gd after an import).

const DIR := "res://tests/unit"


func _init() -> void:
	var checks := 0
	var failures := 0
	var files := Array(DirAccess.get_files_at(DIR)).filter(func(f): return f.begins_with("test_") and f.ends_with(".gd"))
	files.sort()
	for f in files:
		var script: GDScript = load("%s/%s" % [DIR, f])
		var tc = script.new()
		for m in script.get_script_method_list():
			if not String(m.name).begins_with("test_"):
				continue
			tc.current = "%s:%s" % [f.get_basename(), m.name]
			tc.call(m.name)
		checks += tc.checks
		failures += tc.failures
	if failures == 0:
		print("unit tests: %d checks in %d files, all passed" % [checks, files.size()])
	else:
		printerr("unit tests: %d of %d checks FAILED" % [failures, checks])
	quit(1 if failures > 0 else 0)
