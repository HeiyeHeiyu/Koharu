@tool
class_name KoharuNotebookCopy
extends RefCounted

## 小本子的界面与回放文案（纯逻辑，来自内容数据 [constant CONTENT_PATH]）：
## 标题 / 入口 / 收起 / 空状态 / 提示、锚点类型与区域中文名、记录类型名、
## 三态标签、无问句兜底、摘要模板与高亮标签模板。

const CONTENT_PATH := "res://addons/koharu/content/notebook.json"

var _content: Dictionary = {}


func _init() -> void:
	_load()


func _load() -> void:
	if not FileAccess.file_exists(CONTENT_PATH):
		push_warning("KoharuNotebookCopy: 文案文件缺失：%s" % CONTENT_PATH)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONTENT_PATH))
	if not parsed is Dictionary:
		push_warning("KoharuNotebookCopy: 文案文件不是合法 JSON 对象：%s" % CONTENT_PATH)
		return
	_content = parsed


## 单条界面文案（如 `title` / `empty_text`）；缺失返回空串。
func text(key: String) -> String:
	return str(_content.get(key, ""))


## 用 `values` 填充模板里的 `{name}` 占位符（如 `entry_tooltip` / 标签模板）。
func format(key: String, values: Dictionary = {}) -> String:
	return _fill(text(key), values)


## 填充摘要模板（`summary_templates` 分组里的键）里的占位符；缺失返回空串。
func summary_format(template_key: String, values: Dictionary = {}) -> String:
	var group: Variant = _content.get("summary_templates")
	if not group is Dictionary:
		return ""
	return _fill(str((group as Dictionary).get(template_key, "")), values)


static func _fill(template: String, values: Dictionary) -> String:
	var result := template
	for placeholder: Variant in values:
		result = result.replace("{%s}" % str(placeholder), str(values[placeholder]))
	return result


## 自动锚点类型的中文名（`inspector` / `script` / `scene_tree` / `resource` / `error` / `viewport` / `other`）。
func anchor_type_label(anchor_type: String) -> String:
	return _label("type_labels", anchor_type, "other")


## 记录类型的中文名（`question` / `memory_anchor`）。
func record_type_label(record_type: String) -> String:
	return _label("record_type_labels", record_type, "memory_anchor")


## 区域名的中文名（`inspector` / `viewport_2d` 等）。
func region_label(region_name: String) -> String:
	return _label("region_labels", region_name, "unknown")


## 三态标签：located / partial / stale（非法值按 stale 返回「原位置已变化」）。
func status_label(status: String) -> String:
	match status:
		KoharuAnchorCollector.STATUS_LOCATED:
			return text("status_located")
		KoharuAnchorCollector.STATUS_PARTIAL:
			return text("status_partial")
		_:
			return text("status_stale")


## 摘要与报错信息的最大字符数（超过时按 [method ellipsis] 截断）。
func summary_limit() -> int:
	var value: Variant = _content.get("summary_limit", 0)
	return int(value) if value is int or value is float else 0


func ellipsis() -> String:
	return text("ellipsis")


## 小本子入口的悬停提示；快捷键停用（空串）时省略括号部分。
func entry_tooltip(shortcut: String) -> String:
	if shortcut.is_empty():
		return text("entry_tooltip_no_shortcut")
	return format("entry_tooltip", {"shortcut": shortcut})


func _label(group_key: String, id: String, fallback_id: String) -> String:
	var group: Variant = _content.get(group_key)
	if not group is Dictionary:
		return ""
	var labels: Dictionary = group
	var value := str(labels.get(id, ""))
	if not value.is_empty():
		return value
	return str(labels.get(fallback_id, ""))
