extends "res://tests/test_case.gd"
## Breakable street furniture: what a hit does.


func test_outcome() -> void:
	check(not PropField.outcome("lamp", 3.0, 1400.0)["breaks"], "a gentle touch breaks nothing")
	var lamp := PropField.outcome("lamp", 15.0, 1400.0)
	check(lamp["breaks"], "a lamp goes down at speed")
	near(lamp["keep"], 0.75, 0.001, "and takes a quarter of the speed")
	check(not PropField.outcome("tree", 8.0, 1400.0)["breaks"], "a tree needs more")
	check(PropField.outcome("tree", 20.0, 1400.0)["keep"] < lamp["keep"], "and slows more")
	check(PropField.outcome("tree", 20.0, 11000.0)["keep"] > 0.85, "a bus barely notices")


func test_built_from_chunk_props() -> void:
	var root := PropBuilder.build([{"type": "lamp", "position": [1, 2]}, {"type": "tree", "position": [20, 2], "size": 2.0},
			{"type": "crossing", "position": [0, 0]}], [])
	var field := root.get_node("Breakables") as PropField
	var count := 0
	for cell in field._cells.values():
		count += cell.size()
	eq(count, 2, "lamps and trees, not the crossing")
	root.free()
