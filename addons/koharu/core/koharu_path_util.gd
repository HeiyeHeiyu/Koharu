@tool
class_name KoharuPathUtil
extends RefCounted

## 编辑器文件路径比较的单一来源（纯逻辑）：`res://` 转绝对路径后简化 `..`、
## 统一正斜杠；Windows 下比较忽略大小写。供脚本行定位与小本子重定位共用。


## 两个路径是否指向同一文件（`a == b` 直接相等，或归一化后相等）。
static func same_path(a: String, b: String) -> bool:
	if a == b:
		return true
	return normalize_path(a) == normalize_path(b)


## 归一化编辑器路径：`res://` 展开为项目内绝对路径、简化路径段、统一正斜杠；Windows 下转小写。
static func normalize_path(path: String) -> String:
	var normalized := path
	if normalized.begins_with("res://"):
		normalized = ProjectSettings.globalize_path(normalized)
	normalized = normalized.simplify_path().replace("\\", "/")
	if OS.get_name() == "Windows":
		normalized = normalized.to_lower()
	return normalized
