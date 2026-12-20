extends GutTest

const KoharuQuestionAnchor := preload("res://addons/koharu/core/koharu_question_anchor.gd")
const SCHEMA_PATH := "res://protocol/koharu.schema.json"

var _schema: Dictionary
var _anchor_def: Dictionary
var _region_def: Dictionary
var _record_def: Dictionary


func before_each() -> void:
	_schema = JSON.parse_string(FileAccess.get_file_as_string(SCHEMA_PATH))
	var defs: Dictionary = _schema["$defs"]
	_anchor_def = defs["anchor"]
	_region_def = defs["region"]
	_record_def = defs["record"]


func test_region_to_anchor_type_mapping_covers_every_schema_region() -> void:
	var expected := {
		"inspector": "inspector",
		"scene_tree": "scene_tree",
		"script_editor": "script",
		"filesystem": "resource",
		"viewport_2d": "viewport",
		"viewport_3d": "viewport",
		"unknown": "other",
	}
	var region_enum: Array = _region_def["properties"]["name"]["enum"]
	var type_enum: Array = _record_def["properties"]["anchor_type"]["enum"]
	assert_eq(region_enum.size(), expected.size(), "every schema region is covered by the mapping")
	for region_name: String in region_enum:
		assert_true(expected.has(region_name), "mapping missing region: %s" % region_name)
		var anchor_type := KoharuQuestionAnchor.anchor_type_for_region(region_name)
		assert_eq(anchor_type, expected[region_name])
		assert_true(type_enum.has(anchor_type), "anchor_type stays inside the schema enum: %s" % anchor_type)
	assert_eq(KoharuQuestionAnchor.anchor_type_for_region("bogus"), "other", "unknown region labels fall back to other")
	assert_eq(KoharuQuestionAnchor.normalize_anchor_type("script"), "script")
	assert_eq(KoharuQuestionAnchor.normalize_anchor_type("bogus"), "other")
	assert_eq(KoharuQuestionAnchor.normalize_region_name("bogus"), "unknown")


func test_build_region_anchor_is_approximate_and_stays_within_schema() -> void:
	var anchor := KoharuQuestionAnchor.build_region_anchor(
		"inspector",
		"EditorInspector",
		"Editor/Inspector",
		Rect2(10, 20, 300, 140))
	assert_eq(anchor["editor"], "godot")
	assert_eq(anchor["confidence"], "approximate")
	assert_eq(anchor["region"], {
		"name": "inspector",
		"control_class": "EditorInspector",
		"control_path": "Editor/Inspector",
		"rect": [10.0, 20.0, 300.0, 140.0],
	})
	assert_eq(anchor.keys().size(), 4, "only editor / region / confidence / captured_at are written")
	var regex := RegEx.new()
	assert_eq(regex.compile("^\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}Z$"), OK)
	assert_not_null(regex.search(str(anchor["captured_at"])), "captured_at is a UTC ISO-8601 timestamp")
	for key: Variant in anchor:
		assert_true(_anchor_def["properties"].has(key), "anchor key not declared in schema: %s" % key)
	for required: String in _anchor_def["required"]:
		assert_true(anchor.has(required))
	for key: Variant in anchor["region"]:
		assert_true(_region_def["properties"].has(key), "region key not declared in schema: %s" % key)
	for required: String in _region_def["required"]:
		assert_true(anchor["region"].has(required))
	assert_true(_region_def["properties"]["name"]["enum"].has(anchor["region"]["name"]))
	assert_true(_schema["$defs"]["confidence"]["enum"].has(anchor["confidence"]))
	assert_eq((anchor["region"]["rect"] as Array).size(), 4, "rect is [x, y, w, h]")


func test_build_region_anchor_omits_missing_control_fields_and_normalizes_region() -> void:
	var anchor := KoharuQuestionAnchor.build_region_anchor("bogus", "", "", Rect2(5, 6, 0, 0))
	assert_eq(anchor["region"], {"name": "unknown", "rect": [5.0, 6.0, 0.0, 0.0]}, "unknown control class / path are omitted; click rect stays honest")
	assert_false(anchor.has("error"))


func test_region_name_for_hints_maps_editor_controls_nearest_first() -> void:
	assert_eq(KoharuQuestionAnchor.region_name_for_hints(PackedStringArray(["Label", "EditorProperty", "EditorInspector"])), "inspector")
	assert_eq(KoharuQuestionAnchor.region_name_for_hints(PackedStringArray(["Tree", "SceneTreeEditor", "SceneTreeDock"])), "scene_tree")
	assert_eq(KoharuQuestionAnchor.region_name_for_hints(PackedStringArray(["CodeEdit", "ScriptTextEditor", "ScriptEditor"])), "script_editor")
	assert_eq(KoharuQuestionAnchor.region_name_for_hints(PackedStringArray(["Tree", "FileSystemDock"])), "filesystem")
	assert_eq(KoharuQuestionAnchor.region_name_for_hints(PackedStringArray(["SubViewportContainer", "CanvasItemEditorViewport", "CanvasItemEditor"])), "viewport_2d")
	assert_eq(KoharuQuestionAnchor.region_name_for_hints(PackedStringArray(["SubViewport", "Node3DEditorViewport", "Node3DEditor"])), "viewport_3d")
	assert_eq(KoharuQuestionAnchor.region_name_for_hints(PackedStringArray(["Label", "PanelContainer", "EditorNode"])), "unknown")
	assert_eq(KoharuQuestionAnchor.region_name_for_hints(PackedStringArray()), "unknown")
	assert_eq(KoharuQuestionAnchor.region_name_for_hints(PackedStringArray(["EDITORINSPECTOR"])), "inspector", "matching is case-insensitive")
