@tool
class_name KoharuErrorClassifier
extends RefCounted

## 报错分类器（纯逻辑）：把 Logger 收到的编辑器进程内 error 文本归到 5 类 + 通用兜底。
##
## 规则、类别中文名与第一拍文案都放在可读数据 [constant CONTENT_PATH] 里
## （取材自 docs/content/v1-error-copy.md），匹配不区分大小写、按规则顺序命中即停。

const CONTENT_PATH := "res://addons/koharu/content/error_rules.json"

const CATEGORY_PARSE_SYNTAX := "parse_syntax"
const CATEGORY_UNDECLARED_MISSING_MEMBER := "undeclared_missing_member"
const CATEGORY_TYPE_MISMATCH := "type_mismatch"
const CATEGORY_CALL_ARGUMENT := "call_argument"
const CATEGORY_RESOURCE_ENGINE := "resource_engine"
const CATEGORY_FALLBACK := "fallback"

const ERROR_TYPE_WARNING := "warning"

const _DEFAULT_FIRST_BEAT_DURATION := 1.25

var _categories: Array[Dictionary] = []
var _fallback_id: String = CATEGORY_FALLBACK
var _first_beat_text: String = ""
var _first_beat_duration: float = _DEFAULT_FIRST_BEAT_DURATION
var _first_beat_font_names: PackedStringArray = PackedStringArray()
var _collapsed_message: String = ""
var _collapsed_noted_format: String = ""
var _new_error_marker: String = ""


func _init(content_path: String = CONTENT_PATH) -> void:
	_load(content_path)


func _load(content_path: String) -> void:
	if not FileAccess.file_exists(content_path):
		push_error("KoharuErrorClassifier: 规则文件缺失：%s" % content_path)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(content_path))
	if not parsed is Dictionary:
		push_error("KoharuErrorClassifier: 规则文件不是合法 JSON 对象：%s" % content_path)
		return
	var content: Dictionary = parsed
	_collapsed_message = str(content.get("collapsed_message", ""))
	_collapsed_noted_format = str(content.get("collapsed_noted_format", ""))
	_new_error_marker = str(content.get("new_error_marker", ""))
	var first_beat: Variant = content.get("first_beat")
	if first_beat is Dictionary:
		_first_beat_text = str((first_beat as Dictionary).get("text", ""))
		_first_beat_duration = float((first_beat as Dictionary).get("duration_seconds", _DEFAULT_FIRST_BEAT_DURATION))
		for font_name: Variant in (first_beat as Dictionary).get("font_names", []):
			if not str(font_name).is_empty():
				_first_beat_font_names.append(str(font_name))
	var raw_categories: Variant = content.get("categories")
	if not raw_categories is Array:
		push_error("KoharuErrorClassifier: 规则文件缺少 categories：%s" % content_path)
		return
	for raw_category: Variant in raw_categories:
		if not raw_category is Dictionary:
			continue
		var category: Dictionary = raw_category
		var id := str(category.get("id", ""))
		if id.is_empty():
			continue
		var regexes: Array[RegEx] = []
		for pattern: Variant in category.get("patterns", []):
			var regex := RegEx.new()
			if regex.compile("(?i)" + str(pattern)) != OK:
				push_error("KoharuErrorClassifier: 无效匹配规则 %s: %s" % [id, str(pattern)])
				continue
			regexes.append(regex)
		_categories.append({
			"id": id,
			"label": str(category.get("label", id)),
			"regexes": regexes,
		})
		if id == CATEGORY_FALLBACK:
			_fallback_id = id
		elif regexes.is_empty():
			push_error("KoharuErrorClassifier: 类别 %s 没有可用匹配规则" % id)


func category_ids() -> PackedStringArray:
	var ids := PackedStringArray()
	for category: Dictionary in _categories:
		ids.append(str(category["id"]))
	return ids


func category_label(category_id: String) -> String:
	for category: Dictionary in _categories:
		if category["id"] == category_id:
			return str(category["label"])
	return ""


func first_beat_text() -> String:
	return _first_beat_text


func first_beat_duration() -> float:
	return _first_beat_duration


func first_beat_font_names() -> PackedStringArray:
	return _first_beat_font_names


func collapsed_message() -> String:
	return _collapsed_message


## 收起时若本地已有记录：按内容数据模板把收起句与「已记下 {count} 条」拼起来。
func collapsed_noted_message(count: int) -> String:
	if _collapsed_noted_format.is_empty():
		return _collapsed_message
	return _collapsed_noted_format.replace("{message}", _collapsed_message).replace("{count}", str(count))


## 图示展开期间来了新报错时角落小标记的文案（来自内容数据 `new_error_marker`）。
func new_error_marker_text() -> String:
	return _new_error_marker


## 分类纯文本（不区分大小写）。未命中任何规则返回 fallback。
func classify_text(text: String) -> String:
	if text.is_empty():
		return _fallback_id
	for category: Dictionary in _categories:
		for regex: RegEx in category["regexes"]:
			if regex.search(text) != null:
				return str(category["id"])
	return _fallback_id


## 分类协议里的 error 对象（code / rationale / message）；warning 不进分类，返回空串。
func classify_error(error: Dictionary) -> String:
	if str(error.get("error_type", "")) == ERROR_TYPE_WARNING:
		return ""
	return classify_text(match_text_for_error(error))


static func match_text_for_error(error: Dictionary) -> String:
	var parts := PackedStringArray()
	for key: String in ["code", "rationale", "message"]:
		var value := str(error.get(key, ""))
		if not value.is_empty() and not parts.has(value):
			parts.append(value)
	return "\n".join(parts)
