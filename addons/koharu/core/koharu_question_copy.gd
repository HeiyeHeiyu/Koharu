@tool
class_name KoharuQuestionCopy
extends RefCounted

## 疑问模式的界面文案（纯逻辑，来自内容数据 [constant CONTENT_PATH]）：
## 三个常用问句快捷条、输入框占位、Enter / Esc 提示、保存后的轻提示与保存失败提示。

const CONTENT_PATH := "res://addons/koharu/content/question.json"

var _quick_questions: PackedStringArray = PackedStringArray()
var _input_placeholder: String = ""
var _hint_text: String = ""
var _saved_toast: String = ""
var _save_failed: String = ""


func _init(content_path: String = CONTENT_PATH) -> void:
	_load(content_path)


func _load(content_path: String) -> void:
	if not FileAccess.file_exists(content_path):
		push_warning("KoharuQuestionCopy: 文案文件缺失：%s" % content_path)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(content_path))
	if not parsed is Dictionary:
		push_warning("KoharuQuestionCopy: 文案文件不是合法 JSON 对象：%s" % content_path)
		return
	var content: Dictionary = parsed
	var raw_questions: Variant = content.get("quick_questions", [])
	if raw_questions is Array:
		for item: Variant in raw_questions:
			var text := str(item).strip_edges()
			if not text.is_empty():
				_quick_questions.append(text)
	_input_placeholder = str(content.get("input_placeholder", ""))
	_hint_text = str(content.get("shortcuts_hint", ""))
	_saved_toast = str(content.get("saved_toast", ""))
	_save_failed = str(content.get("save_failed", ""))


## 常用问句快捷条（按内容数据顺序）。
func quick_questions() -> PackedStringArray:
	return _quick_questions


func input_placeholder() -> String:
	return _input_placeholder


## 输入框下方的按键提示（Enter 保存 / Esc 取消）。
func hint_text() -> String:
	return _hint_text


## 保存成功后的轻提示。
func saved_toast() -> String:
	return _saved_toast


## 保存失败时留在问句卡里的提示。
func save_failed() -> String:
	return _save_failed
