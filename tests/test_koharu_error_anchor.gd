extends GutTest

const KoharuErrorClassifier := preload("res://addons/koharu/core/koharu_error_classifier.gd")
const KoharuErrorAnchor := preload("res://addons/koharu/core/koharu_error_anchor.gd")

const ALLOWED_ANCHOR_KEYS := ["editor", "error"]
const ALLOWED_ERROR_KEYS := ["file", "line", "function", "message", "stack", "code", "error_type", "category"]
const ALLOWED_CATEGORIES := [
	"parse_syntax",
	"undeclared_missing_member",
	"type_mismatch",
	"call_argument",
	"resource_engine",
	"fallback",
]

var _classifier: KoharuErrorClassifier


func before_each() -> void:
	_classifier = KoharuErrorClassifier.new()


func _script_parse_event() -> Dictionary:
	return {
		"function": "GDScript::reload",
		"file": "res://broken.gd",
		"line": 3,
		"code": "Parse Error: Expected parameter name.",
		"rationale": "",
		"editor_notify": false,
		"error_type": 2,
		"stack": "GDScript backtrace (most recent call first):\n  [0] _ready (res://broken.gd:3)",
	}


func test_script_parse_error_normalizes_to_v1_anchor() -> void:
	var anchor := KoharuErrorAnchor.from_logger_event(_script_parse_event(), _classifier)
	assert_eq(anchor, {
		"editor": "godot",
		"error": {
			"file": "res://broken.gd",
			"line": 3,
			"function": "GDScript::reload",
			"message": "Parse Error: Expected parameter name.",
			"code": "Parse Error: Expected parameter name.",
			"stack": "GDScript backtrace (most recent call first):\n  [0] _ready (res://broken.gd:3)",
			"error_type": "script",
			"category": "parse_syntax",
		},
	})


func test_engine_error_event_normalizes_with_error_type_error() -> void:
	var raw := {
		"function": "load",
		"file": "modules/gdscript/gdscript_resource_format.cpp",
		"line": 46,
		"code": "Failed to load script \"res://broken.gd\" with error \"Parse error\".",
		"rationale": "",
		"error_type": 0,
		"stack": "",
	}
	var anchor := KoharuErrorAnchor.from_logger_event(raw, _classifier)
	var error: Dictionary = anchor["error"]
	assert_eq(error["error_type"], "error")
	assert_eq(error["category"], "parse_syntax")
	assert_eq(error["line"], 46)
	assert_false(error.has("stack"), "empty optional fields are omitted")


func test_anchor_matches_protocol_schema_shape() -> void:
	var anchor := KoharuErrorAnchor.from_logger_event(_script_parse_event(), _classifier)
	for key: String in anchor.keys():
		assert_true(key in ALLOWED_ANCHOR_KEYS, "unexpected anchor key: %s" % key)
	var error: Dictionary = anchor["error"]
	assert_true(error.has("message"), "schema requires error.message")
	for key: String in error.keys():
		assert_true(key in ALLOWED_ERROR_KEYS, "unexpected error key: %s" % key)
	assert_true(error["category"] in ALLOWED_CATEGORIES)
	assert_true(error["error_type"] in ["error", "warning", "script", "shader"])
	assert_gte(int(error["line"]), 1)


func test_optional_fields_are_omitted_when_empty() -> void:
	var raw := {
		"function": "",
		"file": "",
		"line": 0,
		"code": "Some unknown engine failure",
		"rationale": "",
		"error_type": 0,
		"stack": "",
	}
	var error: Dictionary = KoharuErrorAnchor.from_logger_event(raw, _classifier)["error"]
	assert_false(error.has("file"))
	assert_false(error.has("line"), "line 0 is invalid in schema and must be omitted")
	assert_false(error.has("function"))
	assert_false(error.has("stack"))
	assert_eq(error["error_type"], "error")
	assert_eq(error["category"], "fallback")


func test_warning_event_has_no_category() -> void:
	var raw := _script_parse_event()
	raw["error_type"] = 1
	raw["code"] = "This is only a warning about Parse Error"
	var error: Dictionary = KoharuErrorAnchor.from_logger_event(raw, _classifier)["error"]
	assert_eq(error["error_type"], "warning")
	assert_false(error.has("category"), "warnings never get a category")


func test_message_combines_code_and_rationale_without_duplicating() -> void:
	var raw := {
		"function": "f",
		"file": "res://a.gd",
		"line": 7,
		"code": "Parse Error",
		"rationale": "Unexpected token ')'",
		"error_type": 2,
	}
	var error: Dictionary = KoharuErrorAnchor.from_logger_event(raw, _classifier)["error"]
	assert_eq(error["message"], "Parse Error: Unexpected token ')'")
	assert_eq(error["code"], "Parse Error")

	var rationale_only := raw.duplicate()
	rationale_only["code"] = ""
	rationale_only["rationale"] = "Expected at most 1 argument."
	var error2: Dictionary = KoharuErrorAnchor.from_logger_event(rationale_only, _classifier)["error"]
	assert_eq(error2["message"], "Expected at most 1 argument.")
	assert_false(error2.has("code"), "empty code omitted")
	assert_eq(error2["category"], "call_argument")

	var identical := raw.duplicate()
	identical["code"] = "same text"
	identical["rationale"] = "same text"
	var error3: Dictionary = KoharuErrorAnchor.from_logger_event(identical, _classifier)["error"]
	assert_eq(error3["message"], "same text")


func test_logger_error_type_names_map_to_schema_enum() -> void:
	assert_eq(KoharuErrorAnchor.error_type_name(0), "error")
	assert_eq(KoharuErrorAnchor.error_type_name(1), "warning")
	assert_eq(KoharuErrorAnchor.error_type_name(2), "script")
	assert_eq(KoharuErrorAnchor.error_type_name(3), "shader")
	assert_eq(KoharuErrorAnchor.error_type_name(99), "error")
