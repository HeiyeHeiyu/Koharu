extends GutTest

const KoharuAnchor := preload("res://addons/koharu/core/koharu_anchor.gd")
const SCHEMA_PATH := "res://protocol/koharu.schema.json"

var _defs: Dictionary


func before_each() -> void:
	var schema: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SCHEMA_PATH))
	_defs = schema["$defs"]


func _assert_anchor_schema_valid(anchor: Dictionary) -> void:
	var anchor_def: Dictionary = _defs["anchor"]
	for key: String in anchor.keys():
		assert_true(anchor_def["properties"].has(key), "anchor key not declared in schema: %s" % key)
	for required: String in anchor_def["required"]:
		assert_true(anchor.has(required), "anchor missing required key: %s" % required)
	for field: String in ["scene", "scene_node", "resource", "property", "script", "region"]:
		if not anchor.has(field):
			continue
		var def: Dictionary = _defs[field]
		var value: Dictionary = anchor[field]
		for key: String in value.keys():
			assert_true(def["properties"].has(key), "%s key not declared in schema: %s" % [field, key])
		for required: String in def["required"]:
			assert_true(value.has(required), "%s missing required key: %s" % [field, required])
		if field == "region" and value.has("rect"):
			assert_eq((value["rect"] as Array).size(), 4, "region.rect is [x, y, w, h]")
	if anchor.has("recent_actions"):
		var action_def: Dictionary = _defs["recent_actions"]
		for action: Dictionary in anchor["recent_actions"]:
			for key: String in action.keys():
				assert_true(action_def["items"]["properties"].has(key), "recent_actions key not declared: %s" % key)
			for required: String in action_def["items"]["required"]:
				assert_true(action.has(required), "recent_actions item missing required key: %s" % required)
	if anchor.has("confidence"):
		assert_true(_defs["confidence"]["enum"].has(anchor["confidence"]))
	if anchor.has("region"):
		assert_true(_defs["region"]["properties"]["name"]["enum"].has(anchor["region"]["name"]))


func test_normalize_keeps_schema_fields_drops_unknown_and_empty_optional_fields() -> void:
	var raw := {
		"editor": "godot",
		"scene": {"scene_file": "res://main.tscn", "root_class": "Node2D", "junk": 1},
		"scene_node": {"scene_file": "res://main.tscn", "node_path": "Player", "class": "CharacterBody2D", "selected": true},
		"resource": {"resource_path": "res://player.tres", "type": "Resource"},
		"property": {"object_kind": "node", "object_ref": "Player", "property_path": "position", "selected": true, "hovered": false},
		"script": {"file": "res://player.gd", "line": 12, "column": 4, "line_text_hash": "abc"},
		"region": {"name": "inspector", "control_class": "", "control_path": "Editor/Inspector", "rect": [1.0, 2.0, 3.0, 4.0]},
		"recent_actions": [
			{"name": "移动", "localized": true, "history": "scene"},
			{"name": ""},
			{"name": "全局", "history": "bogus"},
		],
		"captured_at": "2026-12-21T00:00:00Z",
		"confidence": "bogus",
		"unknown_top": 1,
	}
	var normalized := KoharuAnchor.normalize(raw)
	assert_false(normalized.has("unknown_top"), "unknown top-level keys are dropped")
	assert_false(normalized.has("error"))
	assert_false(normalized["scene"].has("junk"))
	assert_eq(normalized["scene"], {"scene_file": "res://main.tscn", "root_class": "Node2D"})
	assert_eq(normalized["scene_node"], {"scene_file": "res://main.tscn", "node_path": "Player", "class": "CharacterBody2D", "selected": true})
	assert_eq(normalized["resource"], {"resource_path": "res://player.tres", "type": "Resource"})
	assert_eq(normalized["property"], {"object_kind": "node", "object_ref": "Player", "property_path": "position", "selected": true}, "hovered:false is omitted as default")
	assert_eq(normalized["script"], {"file": "res://player.gd", "line": 12, "column": 4, "line_text_hash": "abc"})
	assert_eq(normalized["region"], {"name": "inspector", "control_path": "Editor/Inspector", "rect": [1.0, 2.0, 3.0, 4.0]}, "empty control_class is omitted")
	assert_eq(normalized["recent_actions"], [{"name": "移动", "localized": true, "history": "scene"}, {"name": "全局"}], "empty action names dropped and invalid history omitted")
	assert_eq(normalized["confidence"], "mixed", "exact fields plus approximate region / hovered defaults to mixed")
	assert_eq(normalized["captured_at"], "2026-12-21T00:00:00Z")
	_assert_anchor_schema_valid(normalized)


func test_normalize_omits_empty_stage_fields_and_normalizes_invalid_values() -> void:
	var normalized := KoharuAnchor.normalize({
		"editor": "godot",
		"scene": {"scene_file": ""},
		"scene_node": {"scene_file": "res://a.tscn", "node_path": ""},
		"resource": {"resource_path": ""},
		"property": {"property_path": "", "object_kind": "bogus", "hovered": false},
		"script": {"file": "res://a.gd", "line": 0, "column": -1},
		"region": {"name": "bogus", "rect": [1.0, 2.0, 3.0]},
		"recent_actions": [],
	})
	assert_eq(normalized.keys(), ["editor", "region", "confidence"], "empty fields are omitted; invalid region name becomes unknown")
	assert_eq(normalized["region"], {"name": "unknown"}, "malformed rect (not 4 numbers) is omitted")
	assert_eq(normalized["confidence"], "approximate")
	assert_false(normalized.has("captured_at"), "missing captured_at is not invented by normalize")
	_assert_anchor_schema_valid(normalized)


func test_normalize_preserves_v1_editor_and_error_anchor_structure() -> void:
	var legacy := {
		"editor": "godot",
		"error": {
			"file": "res://scripts/pot.gd",
			"line": 42,
			"function": "_ready",
			"message": "Parse Error: unexpected token",
			"error_type": "script",
			"category": "parse_syntax",
		},
	}
	var normalized := KoharuAnchor.normalize(legacy)
	assert_eq(normalized, legacy, "v1 editor+error anchors are preserved byte-for-byte without v2 fields or confidence")
	_assert_anchor_schema_valid(normalized)
	assert_eq(KoharuAnchor.anchor_type_for(normalized), "error")


func test_confidence_for_distinguishes_exact_mixed_and_approximate() -> void:
	var exact := {
		"editor": "godot",
		"scene": {"scene_file": "res://main.tscn"},
		"scene_node": {"scene_file": "res://main.tscn", "node_path": "Player"},
		"property": {"object_kind": "node", "object_ref": "Player", "property_path": "position", "selected": true},
	}
	assert_eq(KoharuAnchor.confidence_for(exact), "exact", "exact locator fields plus context are exact")
	assert_eq(
		KoharuAnchor.confidence_for({"editor": "godot", "property": {"object_kind": "node", "property_path": "position", "selected": true}}),
		"approximate",
		"a property without object identity cannot be exact")
	var mixed := {
		"editor": "godot",
		"scene_node": {"scene_file": "res://main.tscn", "node_path": "Player"},
		"property": {"property_path": "position", "hovered": true},
		"region": {"name": "inspector", "rect": [0.0, 0.0, 1.0, 1.0]},
	}
	assert_eq(KoharuAnchor.confidence_for(mixed), "mixed", "exact fields + hovered/region approximation are mixed")
	var hovered_with_resource := {
		"editor": "godot",
		"resource": {"resource_path": "res://player.tres"},
		"property": {"object_kind": "resource", "object_ref": "res://player.tres", "property_path": "resource_name", "hovered": true},
	}
	assert_eq(KoharuAnchor.confidence_for(hovered_with_resource), "mixed")
	assert_eq(KoharuAnchor.confidence_for({"editor": "godot", "region": {"name": "viewport_3d"}}), "approximate", "region-only is approximate")
	assert_eq(KoharuAnchor.confidence_for({"editor": "godot", "property": {"property_path": "position", "hovered": true}}), "approximate", "hovered-only property is approximate")
	assert_eq(KoharuAnchor.confidence_for({"editor": "godot", "scene": {"scene_file": "res://a.tscn"}, "recent_actions": [{"name": "移动"}]}), "approximate", "context-only fields do not claim exact confidence")
	assert_eq(KoharuAnchor.confidence_for({"editor": "godot", "error": {"message": "m"}}), "exact", "v1 error anchor is an exact locator")


func test_anchor_type_for_covers_all_record_anchor_types() -> void:
	var enum_types: Array = _defs["record"]["properties"]["anchor_type"]["enum"]
	var cases := {
		"inspector": {"editor": "godot", "property": {"property_path": "position"}},
		"inspector_property_beats_others": {
			"editor": "godot",
			"property": {"property_path": "position"},
			"scene_node": {"scene_file": "res://a.tscn", "node_path": "A"},
			"script": {"file": "res://a.gd", "line": 1},
		},
		"script": {"editor": "godot", "script": {"file": "res://a.gd", "line": 1}},
		"scene_tree": {"editor": "godot", "scene_node": {"scene_file": "res://a.tscn", "node_path": "A"}},
		"resource": {"editor": "godot", "resource": {"resource_path": "res://a.tres"}},
		"error": {"editor": "godot", "error": {"message": "m"}},
		"viewport": {"editor": "godot", "region": {"name": "viewport_3d"}},
		"region_inspector": {"editor": "godot", "region": {"name": "inspector"}},
		"region_script": {"editor": "godot", "region": {"name": "script_editor"}},
		"region_scene_tree": {"editor": "godot", "region": {"name": "scene_tree"}},
		"region_filesystem": {"editor": "godot", "region": {"name": "filesystem"}},
		"other": {"editor": "godot", "region": {"name": "unknown"}},
	}
	var expected := {
		"inspector": "inspector",
		"inspector_property_beats_others": "inspector",
		"script": "script",
		"scene_tree": "scene_tree",
		"resource": "resource",
		"error": "error",
		"viewport": "viewport",
		"region_inspector": "inspector",
		"region_script": "script",
		"region_scene_tree": "scene_tree",
		"region_filesystem": "resource",
		"other": "other",
	}
	for case_name: String in cases:
		var anchor_type := KoharuAnchor.anchor_type_for(cases[case_name])
		assert_eq(anchor_type, expected[case_name], "anchor_type for %s" % case_name)
		assert_true(enum_types.has(anchor_type), "anchor_type stays inside the schema enum: %s" % anchor_type)
	assert_eq(KoharuAnchor.anchor_type_for({"editor": "godot"}), "other", "empty anchor falls back to other")


func test_line_text_hash_is_deterministic_full_sha256_and_detects_changes() -> void:
	var line := "func _ready() -> void:"
	var hash := KoharuAnchor.line_text_hash(line)
	var regex := RegEx.new()
	assert_eq(regex.compile("^[0-9a-f]{64}$"), OK)
	assert_not_null(regex.search(hash), "line_text_hash is a hex sha256 digest: %s" % hash)
	assert_eq(KoharuAnchor.line_text_hash(line), hash, "hash is deterministic")
	assert_ne(KoharuAnchor.line_text_hash(line + " "), hash, "trailing whitespace change alters the hash")
	assert_ne(KoharuAnchor.line_text_hash("func _ready() -> void:"), KoharuAnchor.line_text_hash("func _ready()->void:"))
	assert_ne(KoharuAnchor.line_text_hash(""), hash)
	assert_eq(KoharuAnchor.line_text_hash(""), KoharuAnchor.line_text_hash(""), "empty line still hashes deterministically")


func test_normalize_accepts_json_number_types_for_script_and_rect() -> void:
	var normalized := KoharuAnchor.normalize({
		"editor": "godot",
		"script": {"file": "res://a.gd", "line": 3.0, "column": 0.0},
		"region": {"name": "script_editor", "rect": [1.0, 2.0, 0.0, 0.0]},
	})
	assert_eq(int(normalized["script"]["line"]), 3)
	assert_eq(int(normalized["script"]["column"]), 0)
	assert_eq((normalized["region"]["rect"] as Array).size(), 4)
	_assert_anchor_schema_valid(normalized)
