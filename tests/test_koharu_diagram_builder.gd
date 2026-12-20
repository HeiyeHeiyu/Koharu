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
	assert_eq(_builder.theme_ids(), PackedStringArray(["note", "comic"]))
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
	var payload_def: Dictionary = defs["diagram_payload"]
	var payload_props: Dictionary = payload_def["properties"]
	var beat_def: Dictionary = defs["beat"]
	var beat_props: Dictionary = beat_def["properties"]
	for theme_id: String in ["note", "comic"]:
		var output := _builder.build_output(_anchor("parse_syntax", "parse error"), theme_id)
		for key: String in output.keys():
			assert_true(output_props.has(key), "output key not declared in schema: %s" % key)
		for required: String in output_def["required"]:
			assert_true(output.has(required), "output missing schema-required key: %s" % required)
		assert_true(output_props.has("undoable_actions"), "reserved key stays declared in schema only")
		assert_true(output_props["kind"]["enum"].has(output["kind"]))
		for reserved_kind: String in RESERVED_KINDS:
			assert_true(output_props["kind"]["enum"].has(reserved_kind), "reserved kind declared in schema")

		var payload: Dictionary = output["payload"]
		for key: String in payload.keys():
			assert_true(payload_props.has(key), "payload key not declared in schema: %s" % key)
		assert_true(payload_props["theme"]["enum"].has(payload["theme"]))
		assert_eq(payload["theme"], theme_id)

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


func test_templates_declare_comic_theme_with_shared_controls_and_four_beats() -> void:
	assert_true(_builder.has_theme("comic"))
	assert_eq(_builder.theme_label("comic"), "漫画")
	assert_eq(_builder.beat_count("comic"), 4)
	assert_eq(_builder.controls("comic"), _builder.controls("note"), "control bar copy is shared from the default theme")
	assert_eq(_builder.kickers("comic"), PackedStringArray(), "comic frames carry their own labels instead of note kickers")


func test_five_categories_plus_fallback_produce_four_complete_comic_beats() -> void:
	for category: String in CATEGORIES:
		var output := _builder.build_output(_anchor(category, "some error"), "comic")
		assert_eq(output["kind"], "diagram")
		var payload: Dictionary = output["payload"]
		assert_eq(payload["theme"], "comic")
		var beats: Array = payload["beats"]
		assert_eq(beats.size(), 4, "%s must have 4 comic beats" % category)
		var ids: Array[String] = []
		for i in beats.size():
			var beat: Dictionary = beats[i]
			ids.append(str(beat["id"]))
			assert_ne(str(beat["text"]), "", "%s comic beat %d must have text" % [category, i])
			assert_false(str(beat["text"]).contains("！"), "%s comic beat %d has exclamation mark" % [category, i])
			assert_false(str(beat["text"]).contains("!"), "%s comic beat %d has exclamation mark" % [category, i])
			for banned: String in BANNED_WORDS:
				assert_false(str(beat["text"]).contains(banned), "%s comic beat %d contains banned word %s" % [category, i, banned])
			assert_false(str(beat["text"]).contains("{"), "%s comic beat %d leaves an unfilled placeholder" % [category, i])
			assert_false(str(beat["text"]).contains("}"), "%s comic beat %d leaves an unfilled placeholder" % [category, i])
			for key: String in beat.keys():
				assert_true(key in ["id", "text", "focus", "code_ref"], "template-only label leaked into protocol beat: %s" % key)
		assert_eq(ids, ["beat_1", "beat_2", "beat_3", "beat_4"])
		assert_eq(beats[0]["focus"], "panel_1")
		assert_eq(beats[1]["focus"], "panel_2")
		assert_eq(beats[2]["focus"], "panel_3")
		assert_eq(beats[3]["focus"], "panel_1", "beat 4 brings the focus back to panel 1")
		assert_eq(beats[2].get("code_ref", ""), "error_line", "beat 3 anchors the long curve to the error line")
		for beat: Dictionary in beats:
			assert_true(not str(beat["focus"]).is_empty())


func test_comic_copy_matches_category_templates_from_docs() -> void:
	var undeclared := _builder.build_output(_anchor("undeclared_missing_member", 'Identifier "Pot" not declared in the current scope.'), "comic")
	var undeclared_beats: Array = undeclared["payload"]["beats"]
	assert_eq(undeclared_beats[0]["text"], "第 ① 格：你写下的名字。")
	assert_eq(undeclared_beats[1]["text"], "第 ② 格：它去作用域里找了一圈，没有同名的。")
	assert_eq(undeclared_beats[2]["text"], "第 ③ 格：找不到，所以停在这行。")
	assert_eq(undeclared_beats[3]["text"], "回第 ① 格：先看这个名字有没有拼对。")

	var parse_syntax := _builder.build_output(_anchor("parse_syntax", "parse error"), "comic")
	var parse_beats: Array = parse_syntax["payload"]["beats"]
	assert_eq(parse_beats[0]["text"], "第 ① 格：这行看着挺正常。")
	assert_eq(parse_beats[1]["text"], "第 ② 格：它读到一个不该出现的符号。")
	assert_eq(parse_beats[2]["text"], "第 ③ 格：配不上对，所以卡在这儿了。")
	assert_eq(parse_beats[3]["text"], "回第 ① 格：先看这一行的括号和引号。")


func test_comic_placeholders_are_filled_or_fall_back_to_this() -> void:
	var type_error := _builder.build_output(_anchor("type_mismatch", 'Cannot assign a value of type "String" to variable of type "int".'), "comic")
	var type_beats: Array = type_error["payload"]["beats"]
	assert_eq(type_beats[0]["text"], "第 ① 格：这个值是 String。")
	assert_eq(type_beats[1]["text"], "第 ② 格：这个位置要的是 int。")
	var missing := _builder.build_output(_anchor("type_mismatch", "no types here"), "comic")
	assert_eq(missing["payload"]["beats"][0]["text"], "第 ① 格：这个值是 这个。")
	assert_eq(missing["payload"]["beats"][1]["text"], "第 ② 格：这个位置要的是 这个。")


func test_beat_labels_return_comic_frame_and_gap_labels_per_category() -> void:
	var undeclared_labels := _builder.beat_labels(_anchor("undeclared_missing_member"), "comic")
	assert_eq(undeclared_labels.get("panels"), PackedStringArray(["这个名字", "去作用域里找", "没找着"]))
	assert_eq(undeclared_labels.get("gaps"), PackedStringArray(["去查查", "没对上"]))
	var parse_labels := _builder.beat_labels(_anchor("parse_syntax"), "comic")
	assert_eq(parse_labels.get("panels"), PackedStringArray(["这行代码", "读到意外符号", "配不上对"]))
	assert_eq(parse_labels.get("gaps"), PackedStringArray(["读到这儿", "对不上"]))
	var fallback_labels := _builder.beat_labels(_anchor("", "some message"), "comic")
	assert_eq(fallback_labels.get("panels"), PackedStringArray(["哪一行", "它在说什么", "先从这里查"]))
	assert_eq(fallback_labels.get("gaps"), PackedStringArray(["读一读", "查起来"]))
	for category: String in CATEGORIES:
		var labels := _builder.beat_labels(_anchor(category), "comic")
		assert_eq((labels.get("panels", PackedStringArray()) as PackedStringArray).size(), 3, "%s has three frame labels" % category)
		assert_eq((labels.get("gaps", PackedStringArray()) as PackedStringArray).size(), 2, "%s has two gap labels" % category)
		for label: String in labels.get("panels", PackedStringArray()) + labels.get("gaps", PackedStringArray()):
			assert_ne(label, "", "%s labels must be non-empty" % category)


func test_beat_labels_are_empty_for_note_and_unknown_themes() -> void:
	assert_eq(_builder.beat_labels(_anchor("parse_syntax"), "note"), {})
	assert_eq(_builder.beat_labels(_anchor("parse_syntax"), "no-such-theme"), {}, "unknown theme falls back to note which has no extra labels")


func test_unknown_theme_falls_back_to_note_and_missing_category_uses_fallback() -> void:
	var anchor := _anchor("", "some message")
	var output := _builder.build_output(anchor, "no-such-theme")
	assert_eq(output["payload"]["theme"], "note", "unknown theme falls back to the default note theme")
	var beats: Array = output["payload"]["beats"]
	assert_eq(beats[0]["text"], "先看这里。它把这处标出来了。", "missing category uses fallback template")
	var comic_fallback := _builder.build_output(anchor, "comic")
	assert_eq(comic_fallback["payload"]["theme"], "comic")
	assert_eq(comic_fallback["payload"]["beats"][0]["text"], "第 ① 格：报错指到的位置。", "missing category uses comic fallback template")


func test_protocol_readme_documents_schema_and_reserved_fields() -> void:
	var readme := FileAccess.get_file_as_string("res://protocol/README.md")
	assert_true(readme.contains("reserved") or readme.contains("预留"))
	assert_true(readme.contains("anchor_ref"))
	assert_true(readme.contains("payload"))
	assert_true(FileAccess.file_exists(SCHEMA_PATH))
