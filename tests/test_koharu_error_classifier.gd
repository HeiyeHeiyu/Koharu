extends GutTest

const KoharuErrorClassifier := preload("res://addons/koharu/core/koharu_error_classifier.gd")
const CONTENT_PATH := "res://addons/koharu/content/error_rules.json"

var _classifier: KoharuErrorClassifier


func before_each() -> void:
	_classifier = KoharuErrorClassifier.new()


func test_content_file_is_readable_and_declares_five_categories_plus_fallback() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONTENT_PATH))
	assert_true(parsed is Dictionary, "error rules content should be valid JSON")
	var data: Dictionary = parsed
	var ids: Array[String] = []
	for category: Dictionary in data["categories"]:
		ids.append(str(category["id"]))
	assert_eq(ids, [
		"parse_syntax",
		"undeclared_missing_member",
		"type_mismatch",
		"call_argument",
		"resource_engine",
		"fallback",
	], "priority order from docs/content/v1-error-copy.md")
	assert_eq(_classifier.category_ids(), PackedStringArray(ids))


func test_first_beat_copy_and_duration() -> void:
	assert_eq(_classifier.first_beat_text(), "别急，这个我见过。")
	assert_almost_eq(_classifier.first_beat_duration(), 1.25, 0.001)
	assert_false(_classifier.first_beat_text().contains("！"), "copy never uses exclamation marks")
	assert_false(_classifier.first_beat_text().contains("!"))
	for banned: String in ["主人", "您", "让我来帮你"]:
		assert_false(_classifier.first_beat_text().contains(banned))


func test_collapsed_message_is_configured_in_content_and_follows_copy_tone() -> void:
	var message := _classifier.collapsed_message()
	assert_eq(message, "我在这儿，需要再叫我。")
	assert_false(message.contains("！"))
	for banned: String in ["主人", "您", "让我来帮你"]:
		assert_false(message.contains(banned))


func test_collapsed_noted_message_appends_record_count_from_content() -> void:
	assert_eq(_classifier.collapsed_noted_message(1), "我在这儿，需要再叫我。 · 已记下 1 条")
	assert_eq(_classifier.collapsed_noted_message(12), "我在这儿，需要再叫我。 · 已记下 12 条")
	var message := _classifier.collapsed_noted_message(3)
	assert_true(message.contains(_classifier.collapsed_message()), "keeps the collapsed message")
	assert_false(message.contains("！"))
	assert_false(message.contains("!"))
	for banned: String in ["主人", "您", "让我来帮你"]:
		assert_false(message.contains(banned))
	assert_false(message.contains("{"), "placeholders are filled")


func test_new_error_marker_copy_is_configured_in_content_and_follows_copy_tone() -> void:
	var marker := _classifier.new_error_marker_text()
	assert_eq(marker, "有新报错")
	assert_false(marker.contains("！"))
	assert_false(marker.contains("!"))
	for banned: String in ["主人", "您", "让我来帮你"]:
		assert_false(marker.contains(banned))


func test_first_beat_font_names_are_configured_in_content() -> void:
	var fonts := _classifier.first_beat_font_names()
	assert_true(fonts.has("LXGW WenKai"), "prefers LXGW WenKai")
	assert_true(fonts.has("KaiTi"), "falls back to KaiTi offline")


func test_category_labels_are_readable_chinese() -> void:
	assert_eq(_classifier.category_label("parse_syntax"), "解析 / 语法错误")
	assert_eq(_classifier.category_label("undeclared_missing_member"), "未声明标识符 / 找不到成员")
	assert_eq(_classifier.category_label("type_mismatch"), "类型不匹配")
	assert_eq(_classifier.category_label("call_argument"), "参数 / 调用错误")
	assert_eq(_classifier.category_label("resource_engine"), "资源加载 / 引擎错误")
	assert_eq(_classifier.category_label("fallback"), "通用兜底")
	for category: String in _classifier.category_ids():
		assert_ne(_classifier.category_label(category), "", "every category has a label: %s" % category)


func test_parse_syntax_representative_samples() -> void:
	assert_eq(_classifier.classify_text('Parse Error: Expected end of statement, found ":"'), "parse_syntax")
	assert_eq(_classifier.classify_text("Parse Error: Expected parameter name."), "parse_syntax")
	assert_eq(_classifier.classify_text("Unexpected token '}'"), "parse_syntax")
	assert_eq(_classifier.classify_text("Unclosed string literal"), "parse_syntax")


func test_undeclared_missing_member_representative_samples() -> void:
	assert_eq(_classifier.classify_text('Identifier "Pot" not declared in the current scope.'), "undeclared_missing_member")
	assert_eq(_classifier.classify_text("Invalid call. Nonexistent function 'get_child' in base 'Node'."), "undeclared_missing_member")
	assert_eq(_classifier.classify_text("Invalid access to property or key 'hp' on a base object"), "undeclared_missing_member")
	assert_eq(_classifier.classify_text("Could not find type 'Flower' in the current scope."), "undeclared_missing_member")


func test_type_mismatch_representative_samples() -> void:
	assert_eq(_classifier.classify_text('Cannot assign a value of type "String" to variable of type "int".'), "type_mismatch")
	assert_eq(_classifier.classify_text('Cannot pass a value of type "int" as "String".'), "type_mismatch")
	assert_eq(_classifier.classify_text("Cannot convert argument 1 from float to int."), "type_mismatch")
	assert_eq(_classifier.classify_text("Type mismatch in return value."), "type_mismatch")


func test_call_argument_representative_samples() -> void:
	assert_eq(_classifier.classify_text('Too many arguments for "heal()" call. Expected at most 1 but received 2.'), "call_argument")
	assert_eq(_classifier.classify_text('Too few arguments for "_ready()" call.'), "call_argument")
	assert_eq(_classifier.classify_text("Invalid call. Cannot call non-callable value."), "call_argument")
	assert_eq(_classifier.classify_text("Invalid argument supplied to function."), "call_argument")


func test_resource_engine_representative_samples() -> void:
	assert_eq(_classifier.classify_text("Failed loading resource: res://textures/Leaf.png"), "resource_engine")
	assert_eq(_classifier.classify_text("Error opening file 'res://ui/panel.tscn'. File does not exist."), "resource_engine")
	assert_eq(_classifier.classify_text("File does not exist: res://missing/path.tres"), "resource_engine")
	assert_eq(_classifier.classify_text("Can't open file: /tmp/whatever"), "resource_engine")
	assert_eq(_classifier.classify_text("No loader found for resource: res://model.xyz"), "resource_engine")


func test_does_not_exist_without_res_path_falls_back() -> void:
	assert_eq(_classifier.classify_text("The file does not exist."), "fallback")
	assert_eq(_classifier.classify_text("Key does not exist in dictionary."), "fallback")


func test_unmatched_errors_use_fallback() -> void:
	assert_eq(_classifier.classify_text("Assertion failed in physics server."), "fallback")
	assert_eq(_classifier.classify_text(""), "fallback")
	assert_eq(_classifier.classify_text("Out of memory while allocating texture."), "fallback")


func test_matching_is_case_insensitive() -> void:
	assert_eq(_classifier.classify_text('IDENTIFIER "POT" NOT DECLARED IN THE CURRENT SCOPE.'), "undeclared_missing_member")
	assert_eq(_classifier.classify_text("PARSE ERROR: something"), "parse_syntax")
	assert_eq(_classifier.classify_text("FAILED LOADING RESOURCE: res://a.png"), "resource_engine")


func test_classify_error_combines_code_and_rationale_and_skips_warnings() -> void:
	assert_eq(
		_classifier.classify_error({"code": "Parse Error", "rationale": "Unexpected token ')'", "error_type": "script"}),
		"parse_syntax")
	assert_eq(
		_classifier.classify_error({"message": "Cannot assign a value of type \"String\" to variable of type \"int\".", "error_type": "error"}),
		"type_mismatch")
	assert_eq(
		_classifier.classify_error({"code": "Something failed", "rationale": "type mismatch on return", "error_type": "error"}),
		"type_mismatch")
	assert_eq(
		_classifier.classify_error({"code": "Parse Error: Expected parameter name.", "error_type": "warning"}),
		"", "warnings never enter classification")
	assert_eq(
		_classifier.classify_error({"message": "Failed loading resource: res://a.png", "error_type": "warning"}),
		"")
