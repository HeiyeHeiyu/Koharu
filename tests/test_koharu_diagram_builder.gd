extends GutTest

const KoharuDiagramBuilder := preload("res://addons/koharu/core/koharu_diagram_builder.gd")
const TEMPLATES_PATH := "res://addons/koharu/content/diagram_templates.json"
const SCHEMA_PATH := "res://protocol/koharu.schema.json"

const CATEGORIES := [
	"parse_syntax",
	"undeclared_missing_member",
	"type_mismatch",
	"call_argument",
	"resource_engine",
	"fallback",
]
const BANNED_WORDS := ["主人", "您", "让我来帮你"]
const RESERVED_OUTPUT_KEYS := ["undoable_actions"]
const RESERVED_KINDS := ["hint", "steps", "explain"]

var _builder: KoharuDiagramBuilder
var _schema: Dictionary


func before_each() -> void:
	_builder = KoharuDiagramBuilder.new()
	_schema = JSON.parse_string(FileAccess.get_file_as_string(SCHEMA_PATH))


func _anchor(category: String, message: String = "", file: String = "res://scripts/pot.gd", line: int = 42) -> Dictionary:
	var error := {
		"file": file,
		"line": line,
		"message": message,
		"error_type": "script",
	}
	if not category.is_empty():
		error["category"] = category
	return {"editor": "godot", "error": error}


func test_templates_content_is_readable_and_declares_note_theme() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(TEMPLATES_PATH))
	assert_true(parsed is Dictionary)
	assert_true(_builder.has_theme("note"))
	assert_eq(_builder.theme_ids(), PackedStringArray(["note"]))
	assert_eq(_builder.theme_label("note"), "便签")
	assert_eq(_builder.beat_count("note"), 4)
	assert_eq(_builder.kickers("note"), PackedStringArray(["先看这里", "关键线索", "所以"]))
	var controls := _builder.controls("note")
	assert_eq(controls.get("next", ""), "下一步 ›")
	assert_eq(controls.get("replay", ""), "重播 ↺")
	assert_eq(controls.get("auto", ""), "▶ 自动")
	assert_eq(controls.get("pause", ""), "⏸ 暂停")
	assert_eq(controls.get("collapse", ""), "收起")
	assert_ne(controls.get("prev", ""), "")


func test_five_categories_plus_fallback_produce_four_complete_beats_in_note_theme() -> void:
	for category: String in CATEGORIES:
		var output := _builder.build_output(_anchor(category, "some error"), "note")
		assert_eq(output["kind"], "diagram")
		var payload: Dictionary = output["payload"]
		assert_eq(payload["theme"], "note")
		var beats: Array = payload["beats"]
		assert_eq(beats.size(), 4, "%s must have 4 beats" % category)
		var ids: Array[String] = []
		for i in beats.size():
			var beat: Dictionary = beats[i]
			ids.append(str(beat["id"]))
			assert_ne(str(beat["text"]), "", "%s beat %d must have text" % [category, i])
			assert_false(str(beat["text"]).contains("！"), "%s beat %d has exclamation mark" % [category, i])
			assert_false(str(beat["text"]).contains("!"), "%s beat %d has exclamation mark" % [category, i])
			for banned: String in BANNED_WORDS:
				assert_false(str(beat["text"]).contains(banned), "%s beat %d contains banned word %s" % [category, i, banned])
			assert_false(str(beat["text"]).contains("{"), "%s beat %d leaves an unfilled placeholder" % [category, i])
			assert_false(str(beat["text"]).contains("}"), "%s beat %d leaves an unfilled placeholder" % [category, i])
		assert_eq(ids, ["beat_1", "beat_2", "beat_3", "beat_4"])
		assert_eq(beats[0]["focus"], "code_token")
		assert_eq(beats[1]["focus"], "sticky_2")
		assert_eq(beats[2]["focus"], "sticky_3")
		assert_eq(beats[3]["focus"], "freehand")
		assert_eq(beats[0].get("code_ref", ""), "error_line", "beat 1 anchors the error line")
		for beat: Dictionary in beats:
			assert_true(not str(beat["focus"]).is_empty())


func test_copy_matches_category_templates_from_docs() -> void:
	var undeclared := _builder.build_output(_anchor("undeclared_missing_member", 'Identifier "Pot" not declared in the current scope.'), "note")
	var undeclared_beats: Array = undeclared["payload"]["beats"]
	assert_eq(undeclared_beats[0]["text"], "先看这里。它不认识这个名字。")
	assert_eq(undeclared_beats[1]["text"], "它去找「Pot」，可在当前作用域里没找到。")
	assert_eq(undeclared_beats[3]["text"], "先把名字拼对，或者先声明它。")

	var parse_syntax := _builder.build_output(_anchor("parse_syntax", 'Parse Error: Expected end of statement, found ":"'), "note")
	assert_eq(parse_syntax["payload"]["beats"][0]["text"], "先看这里。解析器读到这儿，读不下去了。")
	assert_eq(parse_syntax["payload"]["beats"][2]["text"], "多半是括号或引号没配对，或者上一行漏了个符号。")
	assert_eq(parse_syntax["payload"]["beats"][3]["text"], "先回上一行，把括号和引号补齐。")


func test_placeholders_are_filled_from_the_error_message() -> void:
	var undeclared := _builder.build_output(_anchor("undeclared_missing_member", 'Identifier "Pot" not declared in the current scope.'), "note")
	assert_string_contains(undeclared["payload"]["beats"][1]["text"], "「Pot」")

	var type_error := _builder.build_output(_anchor("type_mismatch", 'Cannot assign a value of type "String" to variable of type "int".'), "note")
	var type_text: String = type_error["payload"]["beats"][1]["text"]
	assert_eq(type_text, "左边要的是「int」，右边给的是「String」。")


func test_missing_placeholders_fall_back_to_this_and_never_leak_braces() -> void:
	var undeclared := _builder.build_output(_anchor("undeclared_missing_member", "no identifier info here"), "note")
	assert_eq(undeclared["payload"]["beats"][1]["text"], "它去找「这个」，可在当前作用域里没找到。")
	var type_error := _builder.build_output(_anchor("type_mismatch", "no types here"), "note")
	assert_eq(type_error["payload"]["beats"][1]["text"], "左边要的是「这个」，右边给的是「这个」。")


func test_other_type_mismatch_samples_extract_expected_and_actual() -> void:
	var passed := _builder.build_output(_anchor("type_mismatch", 'Cannot pass a value of type "int" as "String".'), "note")
	assert_eq(passed["payload"]["beats"][1]["text"], "左边要的是「String」，右边给的是「int」。")
	var converted := _builder.build_output(_anchor("type_mismatch", "Cannot convert argument 1 from float to int."), "note")
	assert_eq(converted["payload"]["beats"][1]["text"], "左边要的是「int」，右边给的是「float」。")


func test_identifier_extraction_handles_other_member_error_wording() -> void:
	var prop := _builder.build_output(_anchor("undeclared_missing_member", "Invalid access to property or key 'hp' on a base object"), "note")
	assert_string_contains(prop["payload"]["beats"][1]["text"], "「hp」")
	var type_name := _builder.build_output(_anchor("undeclared_missing_member", "Could not find type 'Flower' in the current scope."), "note")
	assert_string_contains(type_name["payload"]["beats"][1]["text"], "「Flower」")


func test_output_contains_only_v1_protocol_fields_and_no_reserved_fields() -> void:
	var output := _builder.build_output(_anchor("type_mismatch", 'Cannot assign a value of type "String" to variable of type "int".'), "note")
	assert_eq(output.keys().size(), 3)
	assert_true(output.has("kind"))
	assert_true(output.has("anchor_ref"))
	assert_true(output.has("payload"))
	for key: String in RESERVED_OUTPUT_KEYS:
		assert_false(output.has(key), "v1 output must not contain reserved key %s" % key)
	var payload: Dictionary = output["payload"]
	assert_eq(payload.keys().size(), 2)
	assert_true(payload.has("theme"))
	assert_true(payload.has("beats"))
	var serialized := JSON.stringify(output)
	for reserved: String in ["undoable_actions", "\"hint\"", "\"steps\"", "\"explain\""]:
		assert_false(serialized.contains(reserved), "reserved field leaked into v1 output: %s" % reserved)


func test_output_conforms_to_protocol_schema_definitions() -> void:
	var defs: Dictionary = _schema["$defs"]
	var output_def: Dictionary = defs["output"]
	var output_props: Dictionary = output_def["properties"]
	var output := _builder.build_output(_anchor("parse_syntax", "parse error"), "note")
	for key: String in output.keys():
		assert_true(output_props.has(key), "output key not declared in schema: %s" % key)
	for required: String in output_def["required"]:
		assert_true(output.has(required), "output missing schema-required key: %s" % required)
	assert_true(output_props.has("undoable_actions"), "reserved key stays declared in schema only")
	assert_true(output_props["kind"]["enum"].has(output["kind"]))
	for reserved_kind: String in RESERVED_KINDS:
		assert_true(output_props["kind"]["enum"].has(reserved_kind), "reserved kind declared in schema")

	var payload_def: Dictionary = defs["diagram_payload"]
	var payload_props: Dictionary = payload_def["properties"]
	var payload: Dictionary = output["payload"]
	for key: String in payload.keys():
		assert_true(payload_props.has(key), "payload key not declared in schema: %s" % key)
	assert_true(payload_props["theme"]["enum"].has(payload["theme"]))

	var beat_def: Dictionary = defs["beat"]
	var beat_props: Dictionary = beat_def["properties"]
	var beats: Array = payload["beats"]
	assert_gte(beats.size(), int(payload_def["properties"]["beats"]["minItems"]))
	for beat: Dictionary in beats:
		for key: String in beat.keys():
			assert_true(beat_props.has(key), "beat key not declared in schema: %s" % key)
		for required: String in beat_def["required"]:
			assert_true(beat.has(required), "beat missing schema-required key: %s" % required)
		assert_true(beat["id"] is String)
		assert_true(beat["text"] is String)
		if beat.has("focus"):
			assert_true(beat["focus"] is String)
		if beat.has("code_ref"):
			assert_true(beat["code_ref"] is String)


func test_anchor_ref_is_deterministic_and_tied_to_anchor() -> void:
	var anchor_a := _anchor("parse_syntax", "x", "res://scripts/pot.gd", 42)
	var ref_a := KoharuDiagramBuilder.anchor_ref_for(anchor_a)
	assert_eq(ref_a, "godot:error:res://scripts/pot.gd:42")
	assert_eq(ref_a, KoharuDiagramBuilder.anchor_ref_for(anchor_a.duplicate(true)))
	assert_ne(ref_a, KoharuDiagramBuilder.anchor_ref_for(_anchor("parse_syntax", "x", "res://scripts/pot.gd", 43)))
	assert_ne(ref_a, KoharuDiagramBuilder.anchor_ref_for(_anchor("parse_syntax", "x", "res://scripts/other.gd", 42)))
	var output := _builder.build_output(anchor_a, "note")
	assert_eq(output["anchor_ref"], ref_a)


func test_missing_category_falls_back_and_unknown_theme_falls_back_to_note() -> void:
	var anchor := _anchor("", "some message")
	var output := _builder.build_output(anchor, "comic")
	assert_eq(output["payload"]["theme"], "note", "v1 note ticket falls back to the default theme")
	var beats: Array = output["payload"]["beats"]
	assert_eq(beats[0]["text"], "先看这里。它把这处标出来了。", "missing category uses fallback template")


func test_protocol_readme_documents_schema_and_reserved_fields() -> void:
	var readme := FileAccess.get_file_as_string("res://protocol/README.md")
	assert_true(readme.contains("reserved") or readme.contains("预留"))
	assert_true(readme.contains("anchor_ref"))
	assert_true(readme.contains("payload"))
	assert_true(FileAccess.file_exists(SCHEMA_PATH))
