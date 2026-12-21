extends GutTest

const KoharuAnchor := preload("res://addons/koharu/core/koharu_anchor.gd")
const KoharuAnchorCollector := preload("res://addons/koharu/core/koharu_anchor_collector.gd")
const SCHEMA_PATH := "res://protocol/koharu.schema.json"

const CAPTURED := "2026-12-21T03:00:00Z"

var _defs: Dictionary


func before_each() -> void:
	var schema: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SCHEMA_PATH))
	_defs = schema["$defs"]


func _selection(region_name: String, rect: Rect2 = Rect2(10.0, 20.0, 120.0, 40.0), control_class: String = "Control", control_path: String = "Editor/Region") -> Dictionary:
	return {
		"region_name": region_name,
		"control_class": control_class,
		"control_path": control_path,
		"rect": rect,
	}


func _scene_state() -> Dictionary:
	return {
		"captured_at": CAPTURED,
		"scene": {"scene_file": "res://main.tscn", "root_class": "Node2D"},
		"recent_actions": [{"name": "移动", "localized": true, "history": "scene"}],
	}


func _state_with(extra: Dictionary) -> Dictionary:
	var state := _scene_state()
	state.merge(extra, true)
	return state


func _assert_schema_valid(anchor: Dictionary) -> void:
	var anchor_def: Dictionary = _defs["anchor"]
	for key: String in anchor.keys():
		assert_true(anchor_def["properties"].has(key), "anchor key not in schema: %s" % key)
	for required: String in anchor_def["required"]:
		assert_true(anchor.has(required))
	for field: String in ["scene", "scene_node", "resource", "property", "script", "region"]:
		if anchor.has(field):
			var def: Dictionary = _defs[field]
			for key: String in (anchor[field] as Dictionary).keys():
				assert_true(def["properties"].has(key), "%s key not in schema: %s" % [field, key])
	if anchor.has("confidence"):
		assert_true(_defs["confidence"]["enum"].has(anchor["confidence"]))
	if anchor.has("region"):
		assert_true(_defs["region"]["properties"]["name"]["enum"].has(anchor["region"]["name"]))
		if anchor["region"].has("rect"):
			assert_eq((anchor["region"]["rect"] as Array).size(), 4)
	if anchor.has("property"):
		var prop: Dictionary = anchor["property"]
		if prop.has("object_kind"):
			assert_true(_defs["property"]["properties"]["object_kind"]["enum"].has(prop["object_kind"]))
	if anchor.has("recent_actions"):
		for action: Dictionary in anchor["recent_actions"]:
			for key: String in action.keys():
				assert_true(_defs["recent_actions"]["items"]["properties"].has(key))
			if action.has("history"):
				assert_true(_defs["recent_actions"]["items"]["properties"]["history"]["enum"].has(action["history"]))


func _node_edited_object(selected_path: String = "", hovered_property: String = "") -> Dictionary:
	return {
		"inspector": {
			"edited_object": {
				"kind": "node",
				"ref": "Player",
				"class": "Node2D",
				"scene_file": "res://main.tscn",
				"node_path": "Player",
				"selected": true,
			},
			"selected_path": selected_path,
			"hovered_property": hovered_property,
		},
	}


func test_collect_inspector_selected_property_is_exact_object_plus_property_path() -> void:
	var state := _state_with(_node_edited_object("position", "position"))
	state["scene_nodes"] = [{"scene_file": "res://main.tscn", "node_path": "Other", "class": "Node2D", "selected": true}]
	var anchor := KoharuAnchorCollector.collect(_selection("inspector"), state)
	assert_eq(anchor["editor"], "godot")
	assert_eq(anchor["scene"], {"scene_file": "res://main.tscn", "root_class": "Node2D"})
	assert_eq(anchor["scene_node"], {"scene_file": "res://main.tscn", "node_path": "Player", "class": "Node2D", "selected": true})
	assert_eq(anchor["property"], {"object_kind": "node", "object_ref": "Player", "property_path": "position", "selected": true})
	assert_eq(anchor["recent_actions"], [{"name": "移动", "localized": true, "history": "scene"}])
	assert_eq(anchor["confidence"], "exact")
	assert_eq(anchor["captured_at"], CAPTURED)
	assert_false(anchor.has("region"), "exact property anchor does not need a region fallback")
	assert_false(anchor.has("script") or anchor.has("resource") or anchor.has("error"))
	assert_eq(KoharuAnchor.anchor_type_for(anchor), "inspector")
	_assert_schema_valid(anchor)


func test_collect_inspector_hovered_row_is_approximate_property_mixed_with_exact_object() -> void:
	var hovered_only := KoharuAnchorCollector.collect(_selection("inspector"), _state_with(_node_edited_object("", "position")))
	assert_eq(hovered_only["property"], {"object_kind": "node", "object_ref": "Player", "property_path": "position", "hovered": true})
	assert_eq(hovered_only["scene_node"]["node_path"], "Player")
	assert_eq(hovered_only["region"], {
		"name": "inspector",
		"control_class": "Control",
		"control_path": "Editor/Region",
		"rect": [10.0, 20.0, 120.0, 40.0],
	})
	assert_eq(hovered_only["confidence"], "mixed", "exact edited node + approximate hovered property / region")
	assert_eq(KoharuAnchor.anchor_type_for(hovered_only), "inspector")
	_assert_schema_valid(hovered_only)

	var different_row := KoharuAnchorCollector.collect(_selection("inspector"), _state_with(_node_edited_object("rotation", "position")))
	assert_eq(different_row["property"]["property_path"], "position", "the row under the selection wins over an older selected property")
	assert_eq(different_row["property"].get("hovered", false), true)
	assert_false(different_row["property"].has("selected"), "a different hovered row is not marked selected")
	assert_eq(different_row["confidence"], "mixed")


func test_collect_inspector_without_selected_property_falls_back_to_region() -> void:
	var state := _state_with(_node_edited_object("", ""))
	var anchor := KoharuAnchorCollector.collect(_selection("inspector"), state)
	assert_false(anchor.has("property"))
	assert_false(anchor.has("scene_node"), "region fallback does not invent an exact node anchor")
	assert_eq(anchor["region"]["name"], "inspector")
	assert_eq(anchor["confidence"], "approximate")
	assert_eq(KoharuAnchor.anchor_type_for(anchor), "inspector")
	assert_eq(anchor["scene"], {"scene_file": "res://main.tscn", "root_class": "Node2D"})
	_assert_schema_valid(anchor)


func test_collect_inspector_resource_property_carries_resource_anchor() -> void:
	var state := _state_with({
		"inspector": {
			"edited_object": {
				"kind": "resource",
				"ref": "res://materials/grass.tres",
				"class": "Resource",
				"resource_path": "res://materials/grass.tres",
			},
			"selected_path": "resource_name",
			"hovered_property": "",
		},
	})
	var anchor := KoharuAnchorCollector.collect(_selection("inspector"), state)
	assert_eq(anchor["property"], {"object_kind": "resource", "object_ref": "res://materials/grass.tres", "property_path": "resource_name", "selected": true})
	assert_eq(anchor["resource"], {"resource_path": "res://materials/grass.tres", "type": "Resource"})
	assert_false(anchor.has("scene_node"))
	assert_eq(anchor["confidence"], "exact")
	assert_eq(KoharuAnchor.anchor_type_for(anchor), "inspector")
	_assert_schema_valid(anchor)


func test_collect_inspector_hovered_resource_property_is_mixed() -> void:
	var state := _state_with({
		"inspector": {
			"edited_object": {
				"kind": "resource",
				"ref": "res://materials/grass.tres",
				"class": "Resource",
				"resource_path": "res://materials/grass.tres",
			},
			"selected_path": "",
			"hovered_property": "resource_name",
		},
	})
	var anchor := KoharuAnchorCollector.collect(_selection("inspector"), state)
	assert_eq(anchor["property"], {"object_kind": "resource", "object_ref": "res://materials/grass.tres", "property_path": "resource_name", "hovered": true})
	assert_eq(anchor["resource"], {"resource_path": "res://materials/grass.tres", "type": "Resource"})
	assert_eq(anchor["region"]["name"], "inspector")
	assert_eq(anchor["confidence"], "mixed")
	_assert_schema_valid(anchor)


func test_collect_inspector_unknown_edited_object_keeps_property_without_fake_refs() -> void:
	var state := _state_with({
		"inspector": {
			"edited_object": {"kind": "unknown", "class": "MultiNodeEdit"},
			"selected_path": "position",
			"hovered_property": "",
		},
	})
	var anchor := KoharuAnchorCollector.collect(_selection("inspector"), state)
	assert_eq(anchor["property"], {"property_path": "position", "selected": true})
	assert_eq(anchor["region"]["name"], "inspector", "missing object identity keeps a region fallback")
	assert_eq(anchor["confidence"], "approximate", "a property without object identity is not exact")
	assert_eq(KoharuAnchor.anchor_type_for(anchor), "inspector")
	_assert_schema_valid(anchor)


func test_collect_scene_tree_selected_node_is_exact() -> void:
	var state := _state_with({
		"scene_nodes": [
			{"scene_file": "res://main.tscn", "node_path": "Player/Sprite", "class": "Sprite2D", "selected": true},
			{"scene_file": "res://main.tscn", "node_path": "Player", "class": "Node2D", "selected": true},
		],
	})
	var anchor := KoharuAnchorCollector.collect(_selection("scene_tree"), state)
	assert_eq(anchor["scene_node"], {"scene_file": "res://main.tscn", "node_path": "Player/Sprite", "class": "Sprite2D", "selected": true})
	assert_false(anchor.has("region"))
	assert_false(anchor.has("property") or anchor.has("script") or anchor.has("resource"))
	assert_eq(anchor["confidence"], "exact")
	assert_eq(anchor["captured_at"], CAPTURED)
	assert_eq(KoharuAnchor.anchor_type_for(anchor), "scene_tree")
	_assert_schema_valid(anchor)


func test_collect_scene_tree_without_selected_node_falls_back_to_region() -> void:
	var anchor := KoharuAnchorCollector.collect(_selection("scene_tree"), _state_with({"scene_nodes": []}))
	assert_eq(anchor["region"]["name"], "scene_tree")
	assert_false(anchor.has("scene_node"))
	assert_eq(anchor["confidence"], "approximate")
	assert_eq(KoharuAnchor.anchor_type_for(anchor), "scene_tree")
	_assert_schema_valid(anchor)


func test_collect_script_line_is_exact_with_file_line_column_and_line_text_hash() -> void:
	var line_text := "var speed := 300.0"
	var state := _state_with({
		"script": {"file": "res://player.gd", "line": 12, "column": 4, "line_text": line_text},
	})
	var anchor := KoharuAnchorCollector.collect(_selection("script_editor"), state)
	assert_eq(anchor["script"], {
		"file": "res://player.gd",
		"line": 12,
		"column": 4,
		"line_text_hash": KoharuAnchor.line_text_hash(line_text),
	})
	assert_false(anchor.has("region"), "exact script anchor does not need a region fallback")
	assert_eq(anchor["confidence"], "exact")
	assert_eq(KoharuAnchor.anchor_type_for(anchor), "script")
	_assert_schema_valid(anchor)

	var line_changed := _state_with({
		"script": {"file": "res://player.gd", "line": 12, "column": 4, "line_text": line_text + "  # edited"},
	})
	var changed_anchor := KoharuAnchorCollector.collect(_selection("script_editor"), line_changed)
	assert_ne(changed_anchor["script"]["line_text_hash"], anchor["script"]["line_text_hash"], "line text fingerprint exposes edited lines")


func test_collect_script_editor_without_script_info_falls_back_to_region() -> void:
	var anchor := KoharuAnchorCollector.collect(_selection("script_editor"), _state_with({"script": {"file": ""}}))
	assert_eq(anchor["region"]["name"], "script_editor")
	assert_false(anchor.has("script"))
	assert_eq(anchor["confidence"], "approximate")
	assert_eq(KoharuAnchor.anchor_type_for(anchor), "script")
	_assert_schema_valid(anchor)


func test_collect_filesystem_resource_and_fallback() -> void:
	var state := _state_with({"resource": {"resource_path": "res://player.tres", "type": "Resource"}})
	var anchor := KoharuAnchorCollector.collect(_selection("filesystem"), state)
	assert_eq(anchor["resource"], {"resource_path": "res://player.tres", "type": "Resource"})
	assert_false(anchor.has("region"))
	assert_eq(anchor["confidence"], "exact")
	assert_eq(KoharuAnchor.anchor_type_for(anchor), "resource")
	_assert_schema_valid(anchor)

	var fallback := KoharuAnchorCollector.collect(_selection("filesystem"), _state_with({"resource": {}}))
	assert_eq(fallback["region"]["name"], "filesystem")
	assert_false(fallback.has("resource"))
	assert_eq(fallback["confidence"], "approximate")
	assert_eq(KoharuAnchor.anchor_type_for(fallback), "resource")


func test_collect_viewports_are_approximate_region_only_plus_context() -> void:
	for region_name: String in ["viewport_2d", "viewport_3d"]:
		var state := _state_with({
			"scene_nodes": [{"scene_file": "res://main.tscn", "node_path": "Player", "class": "Node2D", "selected": true}],
			"inspector": {"edited_object": {"kind": "node", "ref": "Player", "scene_file": "res://main.tscn", "node_path": "Player"}, "selected_path": "position", "hovered_property": ""},
			"script": {"file": "res://player.gd", "line": 3, "column": 0, "line_text": "x"},
		})
		var anchor := KoharuAnchorCollector.collect(_selection(region_name), state)
		assert_eq(anchor["region"]["name"], region_name)
		assert_false(anchor.has("scene_node"), "viewport selection does not pretend to know the node under the cursor")
		assert_false(anchor.has("property") or anchor.has("script") or anchor.has("resource"))
		assert_eq(anchor["confidence"], "approximate")
		assert_eq(anchor["scene"], {"scene_file": "res://main.tscn", "root_class": "Node2D"})
		assert_eq(anchor["recent_actions"].size(), 1)
		assert_eq(anchor["captured_at"], CAPTURED)
		assert_eq(KoharuAnchor.anchor_type_for(anchor), "viewport")
		_assert_schema_valid(anchor)

	var unknown := KoharuAnchorCollector.collect(_selection("unknown", Rect2(0, 0, 5, 5), "", ""), {"captured_at": CAPTURED})
	assert_eq(unknown["region"], {"name": "unknown", "rect": [0.0, 0.0, 5.0, 5.0]}, "empty control fields are omitted")
	assert_false(unknown.has("scene") or unknown.has("recent_actions"))
	assert_eq(unknown["confidence"], "approximate")
	assert_eq(KoharuAnchor.anchor_type_for(unknown), "other")
	_assert_schema_valid(unknown)


func test_collect_sets_utc_captured_at_when_state_omits_it() -> void:
	var anchor := KoharuAnchorCollector.collect(_selection("viewport_3d"), {})
	var regex := RegEx.new()
	assert_eq(regex.compile("^\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}Z$"), OK)
	assert_not_null(regex.search(str(anchor["captured_at"])), "captured_at defaults to UTC ISO-8601: %s" % str(anchor["captured_at"]))
	assert_eq(anchor["confidence"], "approximate")


func test_revalidate_and_resolve_statuses_from_field_probes() -> void:
	var exact_anchor := {
		"editor": "godot",
		"scene": {"scene_file": "res://main.tscn"},
		"scene_node": {"scene_file": "res://main.tscn", "node_path": "Player"},
		"property": {"property_path": "position"},
	}
	var all_hit := {"scene": true, "scene_node": true, "property": true}
	var located := KoharuAnchorCollector.revalidate(exact_anchor, all_hit)
	assert_eq(located["status"], "located")
	assert_eq(located["hits"], ["scene", "scene_node", "property"])
	assert_eq(located["misses"], [])
	var located_targets: Array = located["targets"]
	assert_eq(located_targets.size(), 3)
	assert_eq(located_targets[2]["field"], "property")
	assert_eq(located_targets[2]["property_path"], "position")
	var resolved := KoharuAnchorCollector.resolve(exact_anchor, all_hit)
	assert_eq(resolved["status"], "located")
	assert_eq(resolved["targets"].size(), 3)

	var partial := KoharuAnchorCollector.revalidate(exact_anchor, {"scene": true, "scene_node": false, "property": true})
	assert_eq(partial["status"], "partial")
	assert_eq(partial["misses"], ["scene_node"])
	assert_eq(KoharuAnchorCollector.resolve(exact_anchor, {"scene": true, "scene_node": false, "property": false})["status"], "partial")

	var stale := KoharuAnchorCollector.revalidate(exact_anchor, {"scene": false, "scene_node": false, "property": false})
	assert_eq(stale["status"], "stale")
	assert_eq(stale["hits"], [])
	assert_eq(KoharuAnchorCollector.resolve(exact_anchor, {})["status"], "stale")

	var region_only := {"editor": "godot", "region": {"name": "viewport_3d", "rect": [0.0, 0.0, 1.0, 1.0]}}
	var region_result := KoharuAnchorCollector.revalidate(region_only, {})
	assert_eq(region_result["status"], "partial", "region-only anchors are always partial")
	assert_eq(region_result["targets"][0]["field"], "region")
	assert_eq(KoharuAnchorCollector.resolve(region_only, {})["status"], "partial")
	var region_with_scene := {
		"editor": "godot",
		"scene": {"scene_file": "res://main.tscn"},
		"region": {"name": "viewport_3d", "rect": [0.0, 0.0, 1.0, 1.0]},
	}
	var region_context := KoharuAnchorCollector.revalidate(region_with_scene, {"scene": true})
	assert_eq(region_context["status"], "partial", "scene context alone never upgrades a region anchor to located")
	var region_targets: Array = region_context["targets"]
	assert_eq(region_targets[region_targets.size() - 1]["field"], "region")
	var ordered_exact := {
		"editor": "godot",
		"scene": {"scene_file": "res://main.tscn"},
		"scene_node": {"scene_file": "res://main.tscn", "node_path": "Player"},
		"property": {"property_path": "position"},
	}
	assert_eq(KoharuAnchorCollector.revalidate(ordered_exact, {"scene": false, "scene_node": true, "property": true})["status"], "partial", "stale scene file prevents a located verdict")
	var scene_only := {"editor": "godot", "scene": {"scene_file": "res://main.tscn"}}
	assert_eq(KoharuAnchorCollector.revalidate(scene_only, {"scene": true})["status"], "partial", "context-only anchor is never located")
	assert_eq(KoharuAnchorCollector.revalidate(scene_only, {"scene": false})["status"], "stale")

	var with_region := {"editor": "godot", "property": {"property_path": "position", "hovered": true}, "region": {"name": "inspector"}}
	assert_eq(KoharuAnchorCollector.revalidate(with_region, {"property": false})["status"], "partial", "failed exact fields plus region still locate approximately")
	assert_eq(KoharuAnchorCollector.revalidate({"editor": "godot"}, {})["status"], "stale")
	var legacy_error := {"editor": "godot", "error": {"file": "res://a.gd", "line": 1, "message": "m"}}
	assert_eq(KoharuAnchorCollector.revalidate(legacy_error, {"error": true})["status"], "located")
	assert_eq(KoharuAnchorCollector.revalidate(legacy_error, {"error": false})["status"], "stale")
	var script_anchor := {"editor": "godot", "scene": {"scene_file": "res://main.tscn"}, "script": {"file": "res://a.gd", "line": 4, "line_text_hash": "h"}}
	assert_eq(KoharuAnchorCollector.revalidate(script_anchor, {"scene": true, "script": false})["status"], "partial", "changed line hash marks only the script field as missed")
	assert_eq(KoharuAnchorCollector.revalidate(script_anchor, {"scene": false, "script": false})["status"], "stale")
