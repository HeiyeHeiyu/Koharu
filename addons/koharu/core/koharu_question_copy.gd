@tool
class_name KoharuQuestionCopy
extends RefCounted

## 疑问模式的面向用户文案（纯数据读取，不依赖场景树）。
## 文案住在 `content/question.json`：overlay 提示、问句卡标题 / 占位 / 快捷条 / 操作提示、
## 保存成功轻提示与保存失败文案。缺文件或非法 JSON 时返回空文案并只 `push_warning`。

const CONTENT_PATH := "res://addons/koharu/content/question.json"
const SAVED_TOAST := "saved_toast"

var _copy: Dictionary = {}
var _quick_questions: PackedStringArray = PackedStringArray()


func _init(content_path: String = CONTENT_PATH) -> void:
	if not FileAccess.file_exists(content_path):
		push_warning("KoharuQuestionCopy: 文案文件缺失：%s" % content_path)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(content_path))
	if not parsed is Dictionary:
		push_warning("KoharuQuestionCopy: 文案文件不是合法 JSON 对象：%s" % content_path)
		return
	_copy = parsed
	var raw_questions: Variant = _copy.get("quick_questions", [])
	if raw_questions is Array:
		for item: Variant in raw_questions:
			var text := str(item).strip_edges()
			if not text.is_empty():
				_quick_questions.append(text)


func copy(key: String) -> String:
	return str(_copy.get(key, ""))


func quick_questions() -> PackedStringArray:
	return _quick_questions.duplicate()
