@tool
class_name KoharuScriptLineLocator
extends RefCounted

## 在脚本编辑器里定位报错行的屏幕矩形（编辑器 API 胶水）。
##
## 定位成功返回 `{"found": true, "rect": Rect2, "editor_rect": Rect2}`（坐标为 `editor_base`
## 本地坐标；`editor_rect` 是脚本编辑器代码区可视矩形，用来限制图示落点）。
## 当前没打开对应脚本、报错行被滚出可视区、主屏不是脚本编辑器或不在编辑器里，
## 都返回 `{"found": false, "rect": Rect2(), "editor_rect": Rect2()}`，由
## [KoharuDiagramPlacement] 退到角落小春旁。只读取几何，不改选中、不滚动、不抢焦点。

static func locate(anchor: Dictionary, editor_base: Control) -> Dictionary:
	var not_found := {"found": false, "rect": Rect2(), "editor_rect": Rect2()}
	if not Engine.is_editor_hint() or editor_base == null or not editor_base.is_inside_tree():
		return not_found
	var error: Variant = anchor.get("error")
	if not error is Dictionary:
		return not_found
	var error_dict: Dictionary = error
	var file := str(error_dict.get("file", ""))
	var line := int(error_dict.get("line", 0))
	if file.is_empty() or line < 1:
		return not_found
	var script_editor := EditorInterface.get_script_editor()
	if script_editor == null:
		return not_found
	var current_script := script_editor.get_current_script()
	if current_script == null or not _same_path(current_script.resource_path, file):
		return not_found
	var current_editor := script_editor.get_current_editor()
	if current_editor == null:
		return not_found
	var base_editor := current_editor.get_base_editor()
	if not base_editor is TextEdit:
		return not_found
	var text_edit := base_editor as TextEdit
	if not text_edit.is_visible_in_tree() or text_edit.size.x <= 0.0 or text_edit.size.y <= 0.0:
		return not_found
	var char_rect := text_edit.get_rect_at_line_column(line - 1, 0)
	if char_rect.position.x < 0 or char_rect.position.y < 0:
		return not_found
	var line_size := Vector2(
		maxf(float(char_rect.size.x), 1.0),
		maxf(float(char_rect.size.y), 16.0))
	var local_rect := Rect2(Vector2(char_rect.position), line_size)
	var remaining := maxf(text_edit.size.x - local_rect.position.x, 1.0)
	local_rect.size.x = minf(remaining, maxf(local_rect.size.x, 320.0))
	var to_base := editor_base.get_global_transform().affine_inverse()
	var rect_in_base := to_base * (text_edit.get_global_transform() * local_rect)
	var editor_rect_in_base := to_base * (text_edit.get_global_transform() * Rect2(Vector2.ZERO, text_edit.size))
	var base_bounds := Rect2(Vector2.ZERO, editor_base.size)
	if not base_bounds.intersects(rect_in_base):
		return not_found
	return {"found": true, "rect": rect_in_base, "editor_rect": editor_rect_in_base}


## Logger 的 `file` 可能是 `res://` 路径或本机绝对路径；统一成可比的规范路径。
static func _same_path(a: String, b: String) -> bool:
	if a == b:
		return true
	return _normalize_path(a) == _normalize_path(b)


static func _normalize_path(path: String) -> String:
	var normalized := path
	if normalized.begins_with("res://"):
		normalized = ProjectSettings.globalize_path(normalized)
	normalized = normalized.simplify_path().replace("\\", "/")
	if OS.get_name() == "Windows":
		normalized = normalized.to_lower()
	return normalized
