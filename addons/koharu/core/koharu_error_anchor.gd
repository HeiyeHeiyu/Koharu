@tool
class_name KoharuErrorAnchor
extends RefCounted

## 把 Logger 原始事件归一化成 protocol/koharu.schema.json 的 v1 锚点：
## `{ "editor": "godot", "error": { file, line, function, message, code, stack, error_type, category } }`。
## 缺省字段不写；warning 不带 category（且不会触发第一拍）。

const EDITOR_GODOT := "godot"
const LOGGER_ERROR_TYPE_WARNING := 1

const _ERROR_TYPE_NAMES := {
	0: "error",
	1: "warning",
	2: "script",
	3: "shader",
}


static func error_type_name(logger_error_type: int) -> String:
	return str(_ERROR_TYPE_NAMES.get(logger_error_type, "error"))


static func from_logger_event(raw: Dictionary, classifier: KoharuErrorClassifier) -> Dictionary:
	var error: Dictionary = {}
	var file := str(raw.get("file", ""))
	if not file.is_empty():
		error["file"] = file
	var line := int(raw.get("line", 0))
	if line >= 1:
		error["line"] = line
	var function_name := str(raw.get("function", ""))
	if not function_name.is_empty():
		error["function"] = function_name
	var code := str(raw.get("code", ""))
	var rationale := str(raw.get("rationale", ""))
	error["message"] = _compose_message(code, rationale)
	if not code.is_empty():
		error["code"] = code
	var stack := str(raw.get("stack", ""))
	if not stack.is_empty():
		error["stack"] = stack
	error["error_type"] = error_type_name(int(raw.get("error_type", 0)))
	var category := classifier.classify_error(error)
	if not category.is_empty():
		error["category"] = category
	return {"editor": EDITOR_GODOT, "error": error}


static func _compose_message(code: String, rationale: String) -> String:
	if code.is_empty():
		return rationale
	if rationale.is_empty() or rationale == code:
		return code
	return "%s: %s" % [code, rationale]
