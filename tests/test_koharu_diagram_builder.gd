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
	assert_eq(_builder.theme_ids(), PackedStringArray(["note", "comic", "contrast"]))
	assert_eq(_builder.theme_label("note"), "便签")
	assert_eq(_builder.beat_count("note"), 4)
	assert_eq(_builder.kickers("note"), PackedStringArray(["先看这里", "关键线索", "所以"]))
	var controls := _builder.controls("note")
	assert_eq(controls.get("next", ""), "下一步 ›")
	assert_eq(controls.get("replay", ""), "重播 ↺")
	assert_eq(controls.get("auto", ""), "▶ 自动")
	assert_eq(controls.get("pause", ""), "⏸ 暂停")
	assert_eq(controls.get("note", ""), "✎ 记下这个疑惑")
	assert_eq(controls.get("noted", ""), "✓ 已记下")
	assert_eq(controls.get("toast", ""), "这个我记下来了，回头一起看。")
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
	for theme_id: String in ["note", "comic", "contrast"]:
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


func test_templates_declare_contrast_theme_with_shared_controls_and_four_beats() -> void:
	assert_true(_builder.has_theme("contrast"))
	assert_eq(_builder.theme_label("contrast"), "对照")
	assert_eq(_builder.beat_count("contrast"), 4)
	assert_eq(_builder.controls("contrast"), _builder.controls("note"), "control bar copy is shared from the default theme")
	assert_eq(_builder.kickers("contrast"), PackedStringArray())


func test_five_categories_plus_fallback_produce_four_complete_contrast_beats() -> void:
	for category: String in CATEGORIES:
		var output := _builder.build_output(_anchor(category, "some error"), "contrast")
		assert_eq(output["kind"], "diagram")
		var payload: Dictionary = output["payload"]
		assert_eq(payload["theme"], "contrast")
		var beats: Array = payload["beats"]
		assert_eq(beats.size(), 4, "%s must have 4 contrast beats" % category)
		var ids: Array[String] = []
		for i in beats.size():
			var beat: Dictionary = beats[i]
			ids.append(str(beat["id"]))
			assert_ne(str(beat["text"]), "", "%s contrast beat %d must have text" % [category, i])
			assert_false(str(beat["text"]).contains("！"), "%s contrast beat %d has exclamation mark" % [category, i])
			assert_false(str(beat["text"]).contains("!"), "%s contrast beat %d has exclamation mark" % [category, i])
			for banned: String in BANNED_WORDS:
				assert_false(str(beat["text"]).contains(banned), "%s contrast beat %d contains banned word %s" % [category, i, banned])
			assert_false(str(beat["text"]).contains("{"), "%s contrast beat %d leaves an unfilled placeholder" % [category, i])
			assert_false(str(beat["text"]).contains("}"), "%s contrast beat %d leaves an unfilled placeholder" % [category, i])
			for key: String in beat.keys():
				assert_true(key in ["id", "text", "focus", "code_ref"], "template-only card field leaked into protocol beat: %s" % key)
		assert_eq(ids, ["beat_1", "beat_2", "beat_3", "beat_4"])
		assert_eq(beats[0]["focus"], "card_left")
		assert_eq(beats[1]["focus"], "card_right")
		assert_eq(beats[2]["focus"], "diff", "beat 3 focuses the diff highlights")
		assert_eq(beats[3]["focus"], "freehand", "beat 4 is the closing sentence")
		assert_eq(beats[0].get("code_ref", ""), "error_line", "beat 1 anchors the error line shown on the left card")


func test_contrast_copy_and_card_data_match_docs() -> void:
	var undeclared := _builder.build_output(_anchor("undeclared_missing_member", 'Identifier "Pot" not declared in the current scope.'), "contrast")
	var undeclared_beats: Array = undeclared["payload"]["beats"]
	assert_eq(undeclared_beats[0]["text"], "没有叫 Pot 的东西")
	assert_eq(undeclared_beats[1]["text"], "名字对上场景里的节点")
	assert_eq(undeclared_beats[2]["text"], "名字没对上")
	assert_eq(undeclared_beats[3]["text"], "先对名字，再看它在不在作用域里。")
	var undeclared_labels := _builder.beat_labels(_anchor("undeclared_missing_member"), "contrast")
	assert_eq(undeclared_labels.get("chips"), {"left": "✕ 现在这样", "right": "✓ 应该这样", "diff": "差在这"})
	assert_eq(undeclared_labels.get("codes"), PackedStringArray(["Pot.get_child(0)", "$Pot_01.get_child(0)"]))
	assert_eq(undeclared_labels.get("marks"), PackedStringArray(["Pot", "Pot_01"]))

	var parse_syntax := _builder.build_output(_anchor("parse_syntax", "parse error"), "contrast")
	var parse_beats: Array = parse_syntax["payload"]["beats"]
	assert_eq(parse_beats[0]["text"], "括号没配好")
	assert_eq(parse_beats[1]["text"], "括号成对出现")
	assert_eq(parse_beats[2]["text"], "一个括号没闭上")
	assert_eq(parse_beats[3]["text"], "先把这一行的括号数一遍。")
	var parse_labels := _builder.beat_labels(_anchor("parse_syntax"), "contrast")
	assert_eq(parse_labels.get("codes"), PackedStringArray(["func _ready(:", "func _ready():"]))
	assert_eq(parse_labels.get("marks"), PackedStringArray(["(:", "():"]))


func test_beat_labels_return_contrast_card_labels_codes_and_marks_per_category() -> void:
	for category: String in CATEGORIES:
		var labels := _builder.beat_labels(_anchor(category), "contrast")
		var chips: Dictionary = labels.get("chips", {})
		assert_eq(chips.get("left", ""), "✕ 现在这样")
		assert_eq(chips.get("right", ""), "✓ 应该这样")
		assert_eq(chips.get("diff", ""), "差在这")
		var codes: PackedStringArray = labels.get("codes", PackedStringArray())
		var marks: PackedStringArray = labels.get("marks", PackedStringArray())
		assert_eq(codes.size(), 2, "%s has left/right card code" % category)
		assert_eq(marks.size(), 2, "%s has left/right diff marks" % category)
		assert_false(labels.has("panels"), "contrast must not carry comic panels")
		for i in 2:
			assert_ne(codes[i], "", "%s card %d code must be non-empty" % [category, i])
			assert_ne(marks[i], "", "%s card %d mark must be non-empty" % [category, i])
			assert_true(codes[i].contains(marks[i]), "%s card %d mark '%s' must sit inside code '%s'" % [category, i, marks[i], codes[i]])
	var fallback_labels := _builder.beat_labels(_anchor("", "some message"), "contrast")
	assert_eq(fallback_labels.get("codes"), PackedStringArray(["报错现场", "可以先去核对的两处"]))
	assert_eq(fallback_labels.get("marks"), PackedStringArray(["现场", "两处"]))
	var fallback_output := _builder.build_output(_anchor("", "some message"), "contrast")
	var fallback_beats: Array = fallback_output["payload"]["beats"]
	assert_eq(fallback_beats[2]["text"], "哪一处对不上")
	assert_eq(fallback_beats[3]["text"], "一条一条核过去。")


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


func test_shortcut_labels_come_from_content_and_cover_all_actions() -> void:
	var labels := _builder.shortcut_labels()
	for action: String in ["toggle", "next", "replay", "collapse", "auto", "question", "notebook"]:
		var label := str(labels.get(action, ""))
		assert_ne(label, "", "shortcut label exists for %s" % action)
		assert_false(label.contains("！"), "shortcut label never uses exclamation marks")
		for banned: String in ["主人", "您", "让我来帮你"]:
			assert_false(label.contains(banned))
	assert_eq(labels.get("toggle", ""), "展开/收起图示")
	assert_eq(labels.get("question", ""), "疑问模式")
	assert_eq(labels.get("notebook", ""), "小本子")


func test_overlay_size_labels_come_from_content_and_cover_all_tiers() -> void:
	var labels := _builder.overlay_size_labels()
	for tier: String in ["follow", "small", "normal", "large"]:
		var label := str(labels.get(tier, ""))
		assert_ne(label, "", "overlay size label exists for %s" % tier)
		assert_false(label.contains("！"), "overlay size label never uses exclamation marks")
	assert_eq(labels.get("follow", ""), "跟随编辑器")


func _saved_record(theme_id: String, beats: Array = []) -> Dictionary:
	var record := {
		"id": "rec-replay",
		"type": "memory_anchor",
		"anchor": _anchor("type_mismatch", 'Cannot assign a value of type "String" to variable of type "int".'),
		"beats": beats if not beats.is_empty() else [
			{"id": "beat_1", "text": "记下的第一拍：自定义。", "focus": "code_token", "code_ref": "error_line"},
			{"id": "beat_2", "text": "记下的第二拍。", "focus": "sticky_2"},
			{"id": "beat_3", "text": "记下的第三拍。", "focus": "sticky_3"},
			{"id": "beat_4", "text": "记下的收束句。", "focus": "freehand"},
		],
		"created_at": "2026-12-22T01:02:03Z",
		"project": {"name": "Koharu 小春"},
	}
	if not theme_id.is_empty():
		record["theme"] = theme_id
	return record


func test_build_replay_output_replays_saved_beats_snapshot_in_each_theme() -> void:
	for theme_id: String in ["note", "comic", "contrast"]:
		var record := _saved_record(theme_id)
		var replay := _builder.build_replay_output(record)
		var output: Dictionary = replay["output"]
		assert_eq(output["kind"], "diagram")
		assert_eq(output.keys().size(), 3, "%s replay output carries only kind / anchor_ref / payload" % theme_id)
		var payload: Dictionary = output["payload"]
		assert_eq(payload["theme"], theme_id, "%s keeps the recorded theme" % theme_id)
		var beats: Array = payload["beats"]
		assert_eq(beats.size(), 4)
		assert_eq(beats[0]["text"], "记下的第一拍：自定义。", "%s replays the saved snapshot, not template beats" % theme_id)
		assert_ne(
			beats[0]["text"],
			_builder.build_output(_anchor("type_mismatch", "Cannot assign a value of type \"String\" to variable of type \"int\"."), theme_id)["payload"]["beats"][0]["text"],
			"%s snapshot is not regenerated from the anchor" % theme_id)
		assert_eq(replay["kickers"], _builder.kickers(theme_id))
		assert_eq(replay["controls"], _builder.controls(theme_id))
		assert_eq(replay["labels"], _builder.beat_labels(record["anchor"], theme_id))


func test_build_replay_output_defaults_theme_and_skips_invalid_beats() -> void:
	var legacy := _saved_record("")
	legacy.erase("theme")
	var replay := _builder.build_replay_output(legacy)
	assert_eq(replay["output"]["payload"]["theme"], KoharuDiagramBuilder.DEFAULT_THEME, "a record without theme replays in the default note theme")
	var unknown := _builder.build_replay_output(_saved_record("no-such-theme"))
	assert_eq(unknown["output"]["payload"]["theme"], KoharuDiagramBuilder.DEFAULT_THEME, "an unknown theme falls back to the default note theme")
	var empty_beats := _saved_record("note")
	empty_beats["beats"] = []
	assert_eq(_builder.build_replay_output(empty_beats), {}, "empty beats cannot be replayed")

	var missing_beats := _saved_record("note")
	missing_beats.erase("beats")
	assert_eq(_builder.build_replay_output(missing_beats), {}, "a record without beats cannot be replayed")

	var mixed := _saved_record("note", [
		{"id": "b1", "text": "留下。", "focus": "code_token", "code_ref": "error_line", "extra": "drop"},
		"not-a-beat",
		{"id": "", "text": "缺 id。"},
		{"id": "b2"},
	])
	var sanitized: Array = _builder.build_replay_output(mixed)["output"]["payload"]["beats"]
	assert_eq(sanitized.size(), 1)
	assert_eq(sanitized[0], {"id": "b1", "text": "留下。", "focus": "code_token", "code_ref": "error_line"}, "only protocol beat fields are copied")
	(sanitized[0] as Dictionary)["text"] = "改坏了"
	assert_eq(mixed["beats"][0]["text"], "留下。", "the returned snapshot is decoupled from the record")
