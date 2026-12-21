@tool
class_name KoharuNotebookLocator
extends RefCounted

## 小本子点击记录后的编辑器重定位（编辑器 API 胶水，纯只读几何 + 用户主动导航）：
## 按重定位目标把编辑器带到对应位置并返回高亮矩形（base control 本地坐标）：
## - `property`：编辑所属节点 / 资源，再在检查器里找 `EditorProperty` 行（找不到行时退回检查器区域）；
## - `script` / `error`：切到脚本主屏、`edit_script(..., grab_focus=false)` 打开对应行并取行矩形；
## - `scene_node` / `scene`：打开场景、选中并在场景树里取节点行矩形（退回场景树区域）；
## - `resource`：在文件系统面板里选中资源并取行矩形（退回文件系统区域）；
## - `region`：按控件路径 / 记录矩形 / 区域名取区域矩形。
## 返回 `{ "found": bool, "rect": Rect2 }`；只定位到所在区域 dock 时仍返回该区域矩形（近似）。
## 不抢键盘焦点（脚本编辑传 `grab_focus = false`），不改记录、不弹窗；不在编辑器运行时一律返回未找到。

const SETTLE_FRAMES := 8
const SCENE_SETTLE_FRAMES := 12
const SCRIPT_SETTLE_FRAMES := 18
const SYNC_SETTLE_FRAMES := 4
const MIN_ROW_HEIGHT := 8.0


## 重定位并返回高亮矩形（base control 本地坐标）；不在编辑器里 / 目标为空 / 找不到时
## 返回 `{ "found": false, "rect": Rect2() }`。
static func locate(anchor: Dictionary, target: Dictionary, base_control: Control) -> Dictionary:
	if not Engine.is_editor_hint() or base_control == null or not base_control.is_inside_tree():
		return _not_found()
	var field := str(target.get("field", ""))
	match field:
		"property":
			return await _locate_property(anchor, target, base_control)
		"script":
			return await _locate_script_line(target, base_control)
		"error":
			var error_value: Variant = anchor.get("error")
			var error: Dictionary = error_value if error_value is Dictionary else {}
			var error_file := _localize_file(str(error.get("file", "")))
			var error_line := int(error.get("line", 0))
			if error_file.is_empty() or error_line < 1:
				return _not_found()
			return await _locate_script_line({"file": error_file, "line": error_line}, base_control)
		"scene_node":
			return await _locate_scene_node(target, base_control)
		"resource":
			return await _locate_resource(target, base_control)
		"region":
			return _locate_region(target, base_control)
		"scene":
			var scene_file := str(target.get("scene_file", ""))
			if scene_file.is_empty():
				return _not_found()
			return await _locate_scene_node({"scene_file": scene_file, "node_path": "."}, base_control)
	return _not_found()


# ---------------------------------------------------------------- targets

static func _locate_property(anchor: Dictionary, property: Dictionary, base_control: Control) -> Dictionary:
	var property_path := str(property.get("property_path", ""))
	var object_ref := str(property.get("object_ref", ""))
	if property_path.is_empty() or object_ref.is_empty():
		return _not_found()
	var inspector := _inspector_control()
	if inspector == null or not inspector.is_inside_tree():
		return _not_found()
	var fallback_rect := _rect_in_base(inspector, base_control)
	var object_kind := str(property.get("object_kind", ""))
	if object_kind == "node":
		var scene_file := _anchor_scene_file(anchor)
		var node_path := _anchor_node_path(anchor, object_ref)
		var node := await _open_and_get_node(scene_file, node_path, base_control)
		if node == null:
			return _as_fallback(base_control, fallback_rect)
		EditorInterface.edit_node(node)
		await _wait(base_control, SETTLE_FRAMES)
	elif object_kind == "resource":
		if not _file_exists(object_ref):
			return _as_fallback(base_control, fallback_rect)
		var resource := ResourceLoader.load(object_ref)
		if resource == null:
			return _as_fallback(base_control, fallback_rect)
		EditorInterface.edit_resource(resource)
		await _wait(base_control, SETTLE_FRAMES)
	else:
		return _as_fallback(base_control, fallback_rect)
	var row_rect := _find_property_row_rect(inspector, property_path, base_control)
	if row_rect.size.x > 0.0 and row_rect.size.y > 0.0:
		return _result(base_control, row_rect)
	return _as_fallback(base_control, _rect_in_base(inspector, base_control))


static func _locate_script_line(target: Dictionary, base_control: Control) -> Dictionary:
	var file := _localize_file(str(target.get("file", "")))
	var line := int(target.get("line", 0))
	var column := maxi(int(target.get("column", 0)), 0)
	if file.is_empty() or line < 1 or not _file_exists(file):
		return _not_found()
	EditorInterface.set_main_screen_editor("Script")
	await _wait(base_control, SCENE_SETTLE_FRAMES)
	var loaded := ResourceLoader.load(file)
	if not loaded is Script:
		return _not_found()
	EditorInterface.edit_script(loaded as Script, line - 1, column, false)
	await _wait(base_control, SCRIPT_SETTLE_FRAMES)
	var script_editor: Variant = EditorInterface.get_script_editor()
	if script_editor == null:
		return _not_found()
	var current_script: Variant = script_editor.get_current_script()
	if not current_script is Resource or not _same_path(str((current_script as Resource).resource_path), file):
		return _not_found()
	var code_edit := _visible_code_edit(script_editor)
	if code_edit == null:
		return _not_found()
	var line_index := line - 1
	if line_index < 0 or line_index >= code_edit.get_line_count():
		return _not_found()
	var editor_rect := _rect_in_base(code_edit, base_control)
	await _ensure_line_visible(code_edit, line_index, base_control)
	var local_rect := _line_rect(code_edit, line_index)
	if local_rect.size.x <= 0.0 or local_rect.size.y <= 0.0:
		return _as_fallback(base_control, editor_rect)
	var rect_in_base: Rect2 = base_control.get_global_transform().affine_inverse() * (code_edit.get_global_transform() * local_rect)
	var result := _result(base_control, rect_in_base)
	if result["found"]:
		return result
	return _as_fallback(base_control, editor_rect)


static func _locate_scene_node(target: Dictionary, base_control: Control) -> Dictionary:
	var scene_file := str(target.get("scene_file", ""))
	var node_path := str(target.get("node_path", ""))
	if scene_file.is_empty() or node_path.is_empty() or not _file_exists(scene_file):
		return _not_found()
	var root := await _open_scene_root(scene_file, base_control)
	if root == null:
		return _not_found()
	var node: Node = root if node_path == "." else root.get_node_or_null(NodePath(node_path))
	if node == null:
		return _not_found()
	var selection: Variant = EditorInterface.get_selection()
	if selection != null:
		if selection.has_method("clear"):
			selection.call("clear")
		selection.add_node(node)
	EditorInterface.edit_node(node)
	await _wait(base_control, SETTLE_FRAMES)
	var tree_dock := _find_first_control(base_control, "SceneTreeDock")
	if tree_dock == null:
		return _not_found()
	var dock_rect := _rect_in_base(tree_dock, base_control)
	var tree := _find_visible_tree(tree_dock)
	if tree != null:
		var item := _find_tree_item_for_node(tree, node_path)
		if item != null:
			tree.scroll_to_item(item, true)
			await _wait(base_control, 2)
			var area := tree.get_item_area_rect(item, 0, -1)
			if area.size.x > 0.0 and area.size.y > 0.0:
				var rect: Rect2 = base_control.get_global_transform().affine_inverse() * (tree.get_global_transform() * area)
				var result := _result(base_control, rect)
				if result["found"]:
					return result
	return _as_fallback(base_control, dock_rect)


static func _locate_resource(target: Dictionary, base_control: Control) -> Dictionary:
	var resource_path := str(target.get("resource_path", ""))
	if resource_path.is_empty() or not _file_exists(resource_path):
		return _not_found()
	EditorInterface.select_file(resource_path)
	await _wait(base_control, SYNC_SETTLE_FRAMES)
	var dock := _file_system_dock_control(base_control)
	if dock == null:
		return _not_found()
	var dock_rect := _rect_in_base(dock, base_control)
	var tree := _find_visible_tree(dock)
	if tree != null:
		var item := _find_tree_item_by_text(tree.get_root(), resource_path.get_file())
		if item != null:
			tree.scroll_to_item(item, true)
			await _wait(base_control, 2)
			var area := tree.get_item_area_rect(item, 0, -1)
			if area.size.x > 0.0 and area.size.y > 0.0:
				var rect: Rect2 = base_control.get_global_transform().affine_inverse() * (tree.get_global_transform() * area)
				var result := _result(base_control, rect)
				if result["found"]:
					return result
	return _as_fallback(base_control, dock_rect)


static func _locate_region(target: Dictionary, base_control: Control) -> Dictionary:
	var region_name := KoharuQuestionAnchor.normalize_region_name(str(target.get("name", "")))
	var control_path := str(target.get("control_path", ""))
	var rect := Rect2()
	var resolved := _resolve_control_path(base_control, control_path)
	if resolved != null and resolved.is_visible_in_tree():
		rect = _rect_in_base(resolved, base_control)
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		var stored := _stored_rect(target.get("rect"))
		if stored.size.x > 0.0 and stored.size.y > 0.0:
			var clipped := stored.intersection(Rect2(Vector2.ZERO, base_control.size))
			if clipped.size.x > 0.0 and clipped.size.y > 0.0:
				rect = clipped
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		var region_control := _region_control(region_name, base_control)
		if region_control != null and region_control.is_visible_in_tree():
			rect = _rect_in_base(region_control, base_control)
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return _not_found()
	return _result(base_control, rect)


# ---------------------------------------------------------------- editor navigation helpers

static func _open_scene_root(scene_file: String, base_control: Control) -> Node:
	if scene_file.is_empty() or not _file_exists(scene_file):
		return null
	var root: Node = EditorInterface.get_edited_scene_root()
	if root == null or not _same_path(str(root.scene_file_path), scene_file):
		EditorInterface.open_scene_from_path(scene_file)
		await _wait(base_control, SCENE_SETTLE_FRAMES)
		root = EditorInterface.get_edited_scene_root()
	if root == null or not _same_path(str(root.scene_file_path), scene_file):
		return null
	return root


static func _open_and_get_node(scene_file: String, node_path: String, base_control: Control) -> Node:
	var root: Node = null
	if scene_file.is_empty():
		root = EditorInterface.get_edited_scene_root()
	else:
		root = await _open_scene_root(scene_file, base_control)
	if root == null:
		return null
	if node_path.is_empty() or node_path == ".":
		return root
	return root.get_node_or_null(NodePath(node_path))


static func _ensure_line_visible(code_edit: TextEdit, line_index: int, base_control: Control) -> void:
	var rect := code_edit.get_rect_at_line_column(line_index, 0)
	if rect.position.y >= 0.0 and rect.position.y + rect.size.y <= code_edit.size.y:
		return
	var line_height := maxf(code_edit.get_line_height(), 1.0)
	var visible_lines := maxi(int(floor(code_edit.size.y / line_height)), 1)
	var target_scroll := clampi(line_index - visible_lines / 2, 0, maxi(code_edit.get_line_count() - visible_lines, 0))
	code_edit.set("scroll_vertical", target_scroll)
	await _wait(base_control, 2)


static func _line_rect(code_edit: TextEdit, line_index: int) -> Rect2:
	var start := code_edit.get_rect_at_line_column(line_index, 0)
	if start.position.x < 0.0 or start.position.y < 0.0:
		return Rect2()
	var line_text := code_edit.get_line(line_index)
	var end := code_edit.get_rect_at_line_column(line_index, maxi(line_text.length(), 1))
	var width := maxf(end.position.x + end.size.x - start.position.x, start.size.x)
	width = minf(width, maxf(code_edit.size.x - start.position.x - 4.0, 1.0))
	var height := maxf(start.size.y, 16.0)
	return Rect2(start.position, Vector2(maxf(width, 1.0), height))


# ---------------------------------------------------------------- lookups

static func _inspector_control() -> Control:
	var inspector: Variant = EditorInterface.get_inspector()
	if inspector is Control:
		return inspector as Control
	return null


static func _visible_code_edit(script_editor: Variant) -> TextEdit:
	if script_editor == null or not script_editor.has_method("get_current_editor"):
		return null
	var current_editor: Variant = script_editor.get_current_editor()
	if current_editor == null or not current_editor.has_method("get_base_editor"):
		return null
	var base_editor: Variant = current_editor.get_base_editor()
	if not base_editor is TextEdit:
		return null
	var text_edit := base_editor as TextEdit
	if not text_edit.is_visible_in_tree() or text_edit.size.x <= 0.0 or text_edit.size.y <= 0.0:
		return null
	return text_edit


static func _find_property_row_rect(inspector: Control, property_path: String, base_control: Control) -> Rect2:
	if inspector == null or not inspector.is_inside_tree():
		return Rect2()
	var base_property := property_path.get_slice(":", 0)
	var fallback := Rect2()
	for node: Node in inspector.find_children("*", "EditorProperty", true, false):
		if not node is Control:
			continue
		var row := node as Control
		if not row.is_visible_in_tree() or row.size.y < MIN_ROW_HEIGHT:
			continue
		var edited_path := str(row.call("get_edited_property")) if row.has_method("get_edited_property") else ""
		if edited_path.is_empty():
			continue
		var rect := _rect_in_base(row, base_control)
		if rect.size.x <= 0.0 or rect.size.y <= 0.0:
			continue
		if edited_path == property_path:
			return rect
		if fallback.size.x <= 0.0 and (edited_path == base_property or edited_path.get_slice(":", 0) == base_property):
			fallback = rect
	return fallback


static func _find_first_control(base_control: Control, class_name_text: String) -> Control:
	for node: Node in base_control.find_children("*", class_name_text, true, false):
		if node is Control and (node as Control).is_visible_in_tree():
			return node as Control
	return null


static func _find_visible_tree(parent: Control) -> Tree:
	for node: Node in parent.find_children("*", "Tree", true, false):
		if node is Tree and (node as Tree).is_visible_in_tree():
			return node as Tree
	return null


static func _file_system_dock_control(base_control: Control) -> Control:
	var dock: Variant = EditorInterface.get_file_system_dock()
	if dock is Control and (dock as Control).is_visible_in_tree():
		return dock as Control
	return _find_first_control(base_control, "FileSystemDock")


static func _region_control(region_name: String, base_control: Control) -> Control:
	match region_name:
		KoharuQuestionAnchor.REGION_INSPECTOR:
			return _inspector_control()
		KoharuQuestionAnchor.REGION_SCENE_TREE:
			return _find_first_control(base_control, "SceneTreeDock")
		KoharuQuestionAnchor.REGION_SCRIPT_EDITOR:
			var script_editor: Variant = EditorInterface.get_script_editor()
			if script_editor is Control:
				return script_editor as Control
		KoharuQuestionAnchor.REGION_FILESYSTEM:
			return _file_system_dock_control(base_control)
	var main_screen: Variant = EditorInterface.get_editor_main_screen()
	if main_screen is Control:
		return main_screen as Control
	return null


static func _resolve_control_path(base_control: Control, control_path: String) -> Control:
	if control_path.is_empty():
		return null
	var node := base_control.get_node_or_null(NodePath(control_path))
	if node is Control:
		return node as Control
	return null


static func _find_tree_item_for_node(tree: Tree, node_path: String) -> TreeItem:
	var root := tree.get_root()
	if root == null:
		return null
	if node_path == "." or node_path.is_empty():
		return root
	var current := root
	for segment: String in node_path.split("/", false):
		current = _find_tree_child(current, segment)
		if current == null:
			return null
	return current


static func _find_tree_child(parent: TreeItem, segment: String) -> TreeItem:
	if parent == null:
		return null
	var child := parent.get_first_child()
	while child != null:
		if child.get_text(0) == segment:
			return child
		child = child.get_next()
	return null


static func _find_tree_item_by_text(root: TreeItem, text: String) -> TreeItem:
	if root == null:
		return null
	if root.get_text(0) == text:
		return root
	var child := root.get_first_child()
	while child != null:
		var found := _find_tree_item_by_text(child, text)
		if found != null:
			return found
		child = child.get_next()
	return null


# ---------------------------------------------------------------- geometry helpers

static func _anchor_scene_file(anchor: Dictionary) -> String:
	if KoharuAnchor.has_field(anchor, "scene_node"):
		var node: Dictionary = anchor["scene_node"]
		var node_scene := str(node.get("scene_file", ""))
		if not node_scene.is_empty():
			return node_scene
	if KoharuAnchor.has_field(anchor, "scene"):
		var scene: Dictionary = anchor["scene"]
		var scene_file := str(scene.get("scene_file", ""))
		if not scene_file.is_empty():
			return scene_file
	var root: Node = EditorInterface.get_edited_scene_root()
	return str(root.scene_file_path) if root != null else ""


static func _anchor_node_path(anchor: Dictionary, object_ref: String) -> String:
	if KoharuAnchor.has_field(anchor, "scene_node"):
		var node: Dictionary = anchor["scene_node"]
		var node_path := str(node.get("node_path", ""))
		if not node_path.is_empty():
			return node_path
	return object_ref


static func _stored_rect(value: Variant) -> Rect2:
	if value is Rect2:
		return value as Rect2
	if not value is Array or (value as Array).size() != 4:
		return Rect2()
	var parts: Array = value
	for part: Variant in parts:
		if not (part is int or part is float):
			return Rect2()
	return Rect2(float(parts[0]), float(parts[1]), float(parts[2]), float(parts[3]))


static func _rect_in_base(control: Control, base_control: Control) -> Rect2:
	if control == null or base_control == null or not control.is_inside_tree():
		return Rect2()
	return base_control.get_global_transform().affine_inverse() * control.get_global_rect()


static func _result(base_control: Control, rect: Rect2) -> Dictionary:
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return _not_found()
	var clipped := rect.intersection(Rect2(Vector2.ZERO, base_control.size))
	if clipped.size.x <= 0.0 or clipped.size.y <= 0.0:
		return _not_found()
	return {"found": true, "rect": clipped}


static func _as_fallback(base_control: Control, fallback_rect: Rect2) -> Dictionary:
	if fallback_rect.size.x <= 0.0 or fallback_rect.size.y <= 0.0:
		return _not_found()
	return _result(base_control, fallback_rect)


static func _not_found() -> Dictionary:
	return {"found": false, "rect": Rect2()}


static func _wait(base_control: Control, frames: int) -> void:
	if base_control == null or not base_control.is_inside_tree():
		return
	var tree := base_control.get_tree()
	if tree == null:
		return
	for _i in frames:
		await tree.process_frame


static func _file_exists(path: String) -> bool:
	if path.is_empty():
		return false
	return FileAccess.file_exists(path) or ResourceLoader.exists(path)


static func _localize_file(file: String) -> String:
	if file.is_empty() or file.begins_with("res://"):
		return file
	var localized := ProjectSettings.localize_path(file)
	return localized if localized.begins_with("res://") else file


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
