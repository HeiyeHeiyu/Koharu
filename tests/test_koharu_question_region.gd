extends GutTest

const KoharuQuestionRegion := preload("res://addons/koharu/ui/koharu_question_region.gd")

var _base: Control


func before_each() -> void:
	_base = Control.new()
	_base.size = Vector2(800, 600)
	add_child_autofree(_base)


func _box(parent: Control, node_name: String, rect: Rect2) -> Control:
	var control := Control.new()
	control.name = node_name
	control.position = rect.position
	control.size = rect.size
	parent.add_child(control)
	return control


func test_snapshot_at_hits_deepest_visible_control_and_maps_region() -> void:
	var scene_tree := _box(_base, "SceneTreeEditor", Rect2(0, 0, 200, 600))
	var tree := _box(scene_tree, "Tree", Rect2(10, 10, 180, 300))
	var inspector := _box(_base, "EditorInspector", Rect2(600, 0, 200, 600))
	var row := _box(inspector, "EditorProperty", Rect2(10, 50, 180, 30))
	var inspector_snapshot := KoharuQuestionRegion.snapshot_at(_base, Vector2(620, 60))
	assert_eq(inspector_snapshot["region_name"], "inspector")
	assert_eq(inspector_snapshot["control_class"], "Control")
	assert_eq(inspector_snapshot["control_path"], str(_base.get_path_to(row)), "deepest control is reported with its path relative to the base")
	var tree_snapshot := KoharuQuestionRegion.snapshot_at(_base, Vector2(20, 20))
	assert_eq(tree_snapshot["region_name"], "scene_tree")
	assert_eq(tree_snapshot["control_path"], str(_base.get_path_to(tree)))
	var empty_snapshot := KoharuQuestionRegion.snapshot_at(_base, Vector2(400, 300))
	assert_eq(empty_snapshot, {"region_name": "unknown", "control_class": "", "control_path": ""}, "empty editor area falls back to unknown")


func test_snapshot_at_skips_overlay_and_hidden_controls_and_prefers_topmost_sibling() -> void:
	var lower := _box(_base, "EditorInspector", Rect2(0, 0, 400, 400))
	var upper := _box(_base, "FileSystemDock", Rect2(0, 0, 400, 400))
	var overlay := _box(_base, "KoharuQuestionOverlay", Rect2(0, 0, 800, 600))
	var snapshot := KoharuQuestionRegion.snapshot_at(_base, Vector2(100, 100), [overlay])
	assert_eq(snapshot["region_name"], "filesystem", "later sibling (drawn on top) wins and the overlay is skipped")
	assert_eq(snapshot["control_path"], str(_base.get_path_to(upper)))
	upper.visible = false
	assert_eq(KoharuQuestionRegion.snapshot_at(_base, Vector2(100, 100), [overlay])["region_name"], "inspector", "hidden siblings are ignored")
	lower.visible = false
	assert_eq(KoharuQuestionRegion.snapshot_at(_base, Vector2(100, 100), [overlay])["region_name"], "unknown", "nothing visible under the point falls back to unknown")


func test_snapshot_at_falls_back_to_ancestor_when_point_is_outside_children() -> void:
	var inspector := _box(_base, "EditorInspector", Rect2(0, 0, 300, 300))
	var row := _box(inspector, "EditorProperty", Rect2(10, 10, 50, 20))
	var snapshot := KoharuQuestionRegion.snapshot_at(_base, Vector2(200, 200))
	assert_eq(snapshot["region_name"], "inspector", "point inside the dock but outside the row still maps to the dock region")
	assert_eq(snapshot["control_path"], str(_base.get_path_to(inspector)))
	assert_eq(str(row.name), "EditorProperty")


func test_control_at_point_returns_deepest_visible_hit_and_can_skip_overlays() -> void:
	var inspector := _box(_base, "EditorInspector", Rect2(0, 0, 300, 300))
	var row := _box(inspector, "EditorProperty", Rect2(10, 10, 80, 20))
	var overlay := _box(_base, "KoharuQuestionOverlay", Rect2(0, 0, 800, 600))
	assert_eq(KoharuQuestionRegion.control_at_point(_base, Vector2(20, 15), [overlay]), row)
	assert_eq(KoharuQuestionRegion.control_at_point(_base, Vector2(200, 200), [overlay]), inspector)
	assert_eq(KoharuQuestionRegion.control_at_point(_base, Vector2(20, 15)), overlay, "without skip the topmost overlay is hit")
	assert_eq(KoharuQuestionRegion.control_at_point(_base, Vector2(500, 500)), overlay, "overlay covers the whole base")
	overlay.visible = false
	assert_null(KoharuQuestionRegion.control_at_point(_base, Vector2(500, 500)), "nothing covers an empty point once the overlay hides")
