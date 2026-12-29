extends "res://tests/test_case.gd"


func test_name_comes_from_project() -> void:
	check(AppInfo.app_name() != "", "config/name is set (scripts/app_props.py)")
	eq(AppInfo.slug(), AppInfo.slug().to_lower(), "slug is lowercase")
	check(not AppInfo.slug().contains(" "), "slug has no spaces")


func test_version_is_semver() -> void:
	check(RegEx.create_from_string("^\\d+\\.\\d+\\.\\d+").search(AppInfo.version()) != null, "version looks like x.y.z")
