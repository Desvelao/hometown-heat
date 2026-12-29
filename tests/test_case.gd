extends RefCounted
## Base of every unit test file: `extends "res://tests/test_case.gd"`, then methods named test_*.
## tests/run_tests.gd runs them all.

var checks := 0
var failures := 0
var current := ""


func check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		printerr("FAIL [%s] %s" % [current, msg])


func eq(actual: Variant, expected: Variant, msg: String) -> void:
	check(actual == expected, "%s (got %s, expected %s)" % [msg, str(actual), str(expected)])


func near(actual: float, expected: float, tolerance: float, msg: String) -> void:
	check(absf(actual - expected) <= tolerance, "%s (got %f, expected %f ± %f)" % [msg, actual, expected, tolerance])
