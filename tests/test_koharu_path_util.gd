extends GutTest

const KoharuPathUtil := preload("res://addons/koharu/core/koharu_path_util.gd")


func test_same_path_treats_res_path_and_absolute_path_as_equal() -> void:
	var absolute := ProjectSettings.globalize_path("res://addons/koharu/plugin.gd")
	assert_true(KoharuPathUtil.same_path("res://addons/koharu/plugin.gd", absolute))
	assert_true(KoharuPathUtil.same_path("res://addons/koharu/./plugin.gd", "res://addons/koharu/plugin.gd"))
	assert_true(KoharuPathUtil.same_path("res://addons/koharu/plugin.gd", "res://addons/koharu/plugin.gd"))
	assert_false(KoharuPathUtil.same_path("res://addons/koharu/plugin.gd", "res://addons/koharu/other.gd"))


func test_normalize_path_unifies_slashes_and_simplifies_segments() -> void:
	var normalized := KoharuPathUtil.normalize_path("res://addons//koharu/../koharu/plugin.gd")
	assert_true(normalized.ends_with("/addons/koharu/plugin.gd"), normalized)
	assert_false(normalized.contains("\\"), "normalized paths use forward slashes")
	assert_eq(KoharuPathUtil.normalize_path("res://addons/koharu/plugin.gd"), normalized, "res:// paths normalize deterministically")
