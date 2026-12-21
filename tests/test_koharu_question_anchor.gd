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
