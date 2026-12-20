extends GutTest

const KoharuQuestionAnchor := preload("res://addons/koharu/core/koharu_question_anchor.gd")
const SCHEMA_PATH := "res://protocol/koharu.schema.json"


func _schema() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SCHEMA_PATH))
	return parsed as Dictionary if parsed is Dictionary else {}


func test_region_anchor_is_approximate_and_only_writes_non_empty_region_fields() -> void:
	var anchor := KoharuQuestionAnchor.build_anchor("inspector", "EditorInspector", "Editor/Inspector", Rect2(10.123, 20.456, 120.0, 40.0))
	assert_eq(anchor.keys().size(), 4)
	assert_eq(anchor["editor"], "godot")
	assert_eq(anchor["confidence"], "approximate")
	assert_string_contains(str(anchor["captured_at"]), "T")
	assert_true(str(anchor["captured_at"]).ends_with("Z"))
	var region: Dictionary = anchor["region"]
	assert_eq(region["name"], "inspector")
	assert_eq(region["control_class"], "EditorInspector")
	assert_eq(region["control_path"], "Editor/Inspector")
	assert_eq((region["rect"] as Array).size(), 4)
	var expected_rect := [10.12, 20.46, 120.0, 40.0]
	for i in 4:
		assert_almost_eq(float(region["rect"][i]), float(expected_rect[i]), 0.001)
	assert_eq(region.keys().size(), 4)

	var schema := _schema()
	var defs: Dictionary = schema["$defs"]
	var anchor_def: Dictionary = defs["anchor"]
	for key: String in anchor.keys():
		assert_true(anchor_def["properties"].has(key), "anchor key not declared in schema: %s" % key)
	for required: String in anchor_def["required"]:
		assert_true(anchor.has(required))
	assert_true(defs["confidence"]["enum"].has(anchor["confidence"]))
	var region_def: Dictionary = defs["region"]
	for key: String in region.keys():
		assert_true(region_def["properties"].has(key), "region key not declared in schema: %s" % key)
	assert_true(region_def["properties"]["name"]["enum"].has(region["name"]))


func test_region_anchor_omits_empty_optional_fields_and_normalizes_unknown_region() -> void:
	var anchor := KoharuQuestionAnchor.build_anchor("bogus", "", "", Rect2(1.0, 2.0, 3.0, 4.0))
	var region: Dictionary = anchor["region"]
	assert_eq(region["name"], "unknown")
	assert_false(region.has("control_class"), "empty control_class is omitted")
	assert_false(region.has("control_path"), "empty control_path is omitted")
	var rect: Array = region["rect"]
	assert_almost_eq(float(rect[0]), 1.0, 0.001)
	assert_almost_eq(float(rect[1]), 2.0, 0.001)
	assert_almost_eq(float(rect[2]), 3.0, 0.001)
	assert_almost_eq(float(rect[3]), 4.0, 0.001)
	assert_eq(anchor["confidence"], "approximate")
	assert_eq(KoharuQuestionAnchor.build_anchor("viewport_3d", "Node3DEditorViewport", "", Rect2()).get("editor", ""), "godot")


func test_every_schema_region_name_is_supported_and_loop_back() -> void:
	var schema := _schema()
	var enum_names: Array = schema["$defs"]["region"]["properties"]["name"]["enum"]
	for name: String in enum_names:
		assert_true(KoharuQuestionAnchor.REGION_NAMES.has(name), "region name missing from REGION_NAMES: %s" % name)
		var anchor := KoharuQuestionAnchor.build_anchor(name, "", "", Rect2())
		assert_eq(anchor["region"]["name"], name)
	assert_eq(KoharuQuestionAnchor.REGION_NAMES.size(), enum_names.size())


func test_region_for_classes_walks_control_ancestor_classes_nearest_first() -> void:
	assert_eq(KoharuQuestionAnchor.region_for_classes(PackedStringArray(["Label", "VBoxContainer", "EditorInspector", "Editor"])), "inspector")
	assert_eq(KoharuQuestionAnchor.region_for_classes(PackedStringArray(["Tree", "SceneTreeDock"])), "scene_tree")
	assert_eq(KoharuQuestionAnchor.region_for_classes(PackedStringArray(["Tree", "SceneTreeEditor"])), "scene_tree")
	assert_eq(KoharuQuestionAnchor.region_for_classes(PackedStringArray(["CodeEdit", "ScriptEditor"])), "script_editor")
	assert_eq(KoharuQuestionAnchor.region_for_classes(PackedStringArray(["Tree", "FileSystemDock"])), "filesystem")
	assert_eq(KoharuQuestionAnchor.region_for_classes(PackedStringArray(["Control", "CanvasItemEditorViewport"])), "viewport_2d")
	assert_eq(KoharuQuestionAnchor.region_for_classes(PackedStringArray(["SubViewportContainer", "Node3DEditorViewport"])), "viewport_3d")
	assert_eq(KoharuQuestionAnchor.region_for_classes(PackedStringArray(["Panel", "Control"])), "unknown")
	assert_eq(KoharuQuestionAnchor.region_for_classes(PackedStringArray()), "unknown")
	assert_eq(KoharuQuestionAnchor.region_for_classes(PackedStringArray(["Label", "EditorInspector", "ScriptEditor"])), "inspector", "closest mapped ancestor wins")
	var schema_names: Array = _schema()["$defs"]["region"]["properties"]["name"]["enum"]
	for class_name_item: String in KoharuQuestionAnchor.REGION_BY_CONTROL_CLASS:
		var mapped := str(KoharuQuestionAnchor.REGION_BY_CONTROL_CLASS[class_name_item])
		assert_true(schema_names.has(mapped), "mapped region must be a schema region name: %s -> %s" % [class_name_item, mapped])


func test_anchor_type_for_region_maps_to_schema_enum() -> void:
	var schema_enum: Array = _schema()["$defs"]["record"]["properties"]["anchor_type"]["enum"]
	var expected := {
		"inspector": "inspector",
		"scene_tree": "scene_tree",
		"script_editor": "script",
		"filesystem": "resource",
		"viewport_2d": "viewport",
		"viewport_3d": "viewport",
		"unknown": "other",
		"bogus": "other",
	}
	for region_name: String in expected:
		var anchor_type := KoharuQuestionAnchor.anchor_type_for_region(region_name)
		assert_eq(anchor_type, str(expected[region_name]))
		assert_true(schema_enum.has(anchor_type), "anchor_type must be in schema enum: %s" % anchor_type)
	for region_name: String in KoharuQuestionAnchor.REGION_NAMES:
		assert_true(schema_enum.has(KoharuQuestionAnchor.anchor_type_for_region(region_name)))
