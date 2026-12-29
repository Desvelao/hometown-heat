extends "res://tests/test_case.gd"


func _m(id: String, crew: String, needs: Array = []) -> Dictionary:
	return {"id": id, "crew": crew, "requires": {"done": needs}}


func test_missions_grouped_by_crew_in_unlock_order() -> void:
	var crews := [{"id": "a", "name": "Alpha"}, {"id": "b", "name": "Beta"}]
	var list := [_m("b_1", "b"), _m("a_2", "a", ["a_1"]), _m("loose", ""), _m("a_1", "a", ["intro"]), _m("intro", ""), _m("a_3", "a", ["a_2"])]
	var out := DevTools.group_by_story(list, crews)
	eq(out.size(), 3, "two crews and the rest")
	eq(out[0]["title"], "Alpha", "crews in the pack's order")
	eq(out[0]["missions"].map(func(m): return m["id"]), ["a_1", "a_2", "a_3"], "unlock order")
	eq(out[2]["title"], "Other", "the rest last")
	eq(out[2]["missions"].map(func(m): return m["id"]), ["intro", "loose"], "other by depth then id")


func test_a_cycle_does_not_hang() -> void:
	var out := DevTools.group_by_story([_m("x", "a", ["y"]), _m("y", "a", ["x"])], [{"id": "a", "name": "A"}])
	eq(out[0]["missions"].size(), 2, "both listed")
