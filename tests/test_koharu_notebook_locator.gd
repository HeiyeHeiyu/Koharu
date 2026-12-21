extends GutTest

const KoharuNotebookLocator := preload("res://addons/koharu/core/koharu_notebook_locator.gd")


func test_locator_returns_not_found_without_editor_runtime_or_base() -> void:
	if Engine.is_editor_hint():
		return
	var base := Control.new()
	add_child_autofree(base)
	var result: Dictionary = await KoharuNotebookLocator.locate({}, {"field": "property", "property_path": "position"}, base)
	assert_false(result["found"])
	assert_false(result["exact"])
	assert_eq(result["rect"], Rect2())
	var missing_base: Dictionary = await KoharuNotebookLocator.locate({}, {"field": "property", "property_path": "position"}, null)
	assert_false(missing_base["found"], "GUT runs outside the editor, so relocation reports not found safely")


func test_locator_returns_not_found_for_empty_or_unknown_targets() -> void:
	if Engine.is_editor_hint():
		return
	var base := Control.new()
	add_child_autofree(base)
	var anchor := {"editor": "godot", "region": {"name": "inspector"}}
	var no_field: Dictionary = await KoharuNotebookLocator.locate(anchor, {}, base)
	assert_false(no_field["found"])
	var unknown_field: Dictionary = await KoharuNotebookLocator.locate(anchor, {"field": "nowhere"}, base)
	assert_false(unknown_field["found"])
	var stale_region: Dictionary = await KoharuNotebookLocator.locate(anchor, {"field": "region", "name": "inspector"}, base)
	assert_false(stale_region["found"])
