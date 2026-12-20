extends GutTest

const KoharuScriptLineLocator := preload("res://addons/koharu/ui/koharu_script_line_locator.gd")


func _anchor() -> Dictionary:
	return {
		"editor": "godot",
		"error": {"file": "res://scripts/pot.gd", "line": 42, "message": "m", "error_type": "script", "category": "parse_syntax"},
	}


func test_locator_returns_not_found_without_editor_base() -> void:
	var result := KoharuScriptLineLocator.locate(_anchor(), null)
	assert_false(result["found"])
	assert_eq(result["rect"], Rect2())


func test_locator_returns_not_found_for_empty_or_warning_anchor() -> void:
	var base := Control.new()
	add_child_autofree(base)
	assert_false(KoharuScriptLineLocator.locate({}, base)["found"])
	assert_false(KoharuScriptLineLocator.locate({"editor": "godot", "error": {}}, base)["found"])
	assert_false(KoharuScriptLineLocator.locate({"editor": "godot", "error": {"file": "res://a.gd", "line": 0}}, base)["found"])


func test_locator_returns_not_found_outside_editor_runtime() -> void:
	if Engine.is_editor_hint():
		return
	var base := Control.new()
	add_child_autofree(base)
	var result := KoharuScriptLineLocator.locate(_anchor(), base)
	assert_false(result["found"], "GUT runs outside the editor, so the diagram falls back beside the corner character")
	assert_eq(result["rect"], Rect2())
