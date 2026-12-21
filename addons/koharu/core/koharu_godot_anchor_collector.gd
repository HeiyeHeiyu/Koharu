@tool
class_name KoharuGodotAnchorCollector
extends RefCounted

## Godot 编辑器侧的锚点采集实现（[KoharuAnchorCollector] 契约的实时快照版本）：
## `collect(selection, editor_state = {})` 从 EditorInterface 采集当前场景 / 检查器 / 场景树选中 /
## 脚本编辑器行列 / 文件系统选中 / 最近 UndoRedo 动作名，再交给纯逻辑 [KoharuAnchorCollector] 组装归一化；
## `resolve(anchor)` / `revalidate(anchor)` 逐字段向编辑器现状探针，判定 located / partial / stale。
## 只读编辑器状态，不改选中、不抢焦点、不执行 UndoRedo、不写项目文件；悬停类线索只作为近似字段
## （property.hovered + region），不进入 exact。

const RECENT_ACTION_LIMIT := 5


func collect(selection: Dictionary, editor_state: Dictionary = {}) -> Dictionary:
	var state := editor_state
	if state.is_empty():
		state = _capture_state(selection)
	return KoharuAnchorCollector.collect(selection, state)


func resolve(anchor: Dictionary) -> Dictionary:
	return KoharuAnchorCollector.resolve(anchor, _probe_fields(anchor))


func revalidate(anchor: Dictionary) -> Dictionary:
	return KoharuAnchorCollector.revalidate(anchor, _probe_fields(anchor))


# ---------------------------------------------------------------- snapshot

func _capture_state(selection: Dictionary) -> Dictionary:
	var state := {"captured_at": KoharuQuestionAnchor.now_iso8601_utc()}
	if not Engine.is_editor_hint():
		return state
	var base_control := EditorInterface.get_base_control()
	if base_control == null:
		return state
	var root: Node = EditorInterface.get_edited_scene_root()
	var region_name := KoharuQuestionAnchor.normalize_region_name(str(selection.get("region_name", "")))
	if root != null:
		var scene_file := str(root.scene_file_path)
		if not scene_file.is_empty():
			state["scene"] = {"scene_file": scene_file, "root_class": root.get_class()}
	state["recent_actions"] = _capture_recent_actions(root)
	match region_name:
		KoharuQuestionAnchor.REGION_INSPECTOR:
			state["inspector"] = _capture_inspector(root, selection)
		KoharuQuestionAnchor.REGION_SCENE_TREE:
			state["scene_nodes"] = _capture_scene_nodes(root)
		KoharuQuestionAnchor.REGION_SCRIPT_EDITOR:
			state["script"] = _capture_script(selection, base_control)
		KoharuQuestionAnchor.REGION_FILESYSTEM:
			state["resource"] = _capture_resource()
	return state


func _capture_inspector(root: Node, selection: Dictionary) -> Dictionary:
	var info := {"edited_object": {}, "selected_path": "", "hovered_property": ""}
	var inspector: Variant = EditorInterface.get_inspector()
	if inspector == null:
		return info
	if inspector.has_method("get_selected_path"):
		info["selected_path"] = str(inspector.get_selected_path())
	info["hovered_property"] = _hovered_property_from(selection.get("hit_control", null))
	var edited: Variant = inspector.get_edited_object() if inspector.has_method("get_edited_object") else null
	if edited == null:
		return info
	if edited is Node:
		var node := edited as Node
		var object_info := {"kind": "node", "class": node.get_class()}
		if root != null and (node == root or root.is_ancestor_of(node)):
			var scene_file := str(root.scene_file_path)
			var node_path := "." if node == root else str(root.get_path_to(node))
			object_info["scene_file"] = scene_file
			object_info["node_path"] = node_path
			object_info["ref"] = node_path
		else:
			object_info["ref"] = str(node.get_path())
		var editor_selection: Variant = EditorInterface.get_selection()
		if editor_selection != null and editor_selection.get_selected_nodes().has(node):
			object_info["selected"] = true
		info["edited_object"] = object_info
	elif edited is Resource:
		var resource := edited as Resource
		var object_info := {"kind": "resource", "class": resource.get_class()}
		var resource_path := str(resource.resource_path)
		if not resource_path.is_empty():
			object_info["resource_path"] = resource_path
			object_info["ref"] = resource_path
		info["edited_object"] = object_info
	else:
		var fallback_node := _first_selected_node(root)
		if fallback_node != null:
			var node_path := "." if fallback_node == root else str(root.get_path_to(fallback_node))
			info["edited_object"] = {
				"kind": "node",
				"class": fallback_node.get_class(),
				"scene_file": str(root.scene_file_path),
				"node_path": node_path,
				"ref": node_path,
				"selected": true,
			}
		else:
			var class_name_text := str(edited.get_class()) if edited.has_method("get_class") else ""
			info["edited_object"] = {"kind": "unknown", "class": class_name_text}
	return info


## 检查器编辑多选（MultiNodeEdit）等无单对象标识时，退到 EditorSelection 的第一个选中节点。
func _first_selected_node(root: Node) -> Node:
	if root == null:
		return null
	var editor_selection: Variant = EditorInterface.get_selection()
	if editor_selection == null:
		return null
	for list_value: Variant in [editor_selection.get_top_selected_nodes(), editor_selection.get_selected_nodes()]:
		if not list_value is Array:
			continue
		for node: Variant in (list_value as Array):
			if node is Node and (node == root or root.is_ancestor_of(node as Node)):
				return node as Node
	return null


func _hovered_property_from(hit_control: Variant) -> String:
	if not hit_control is Node:
		return ""
	var node := hit_control as Node
	while node != null:
		if node.has_method("get_edited_property"):
			var prop: Variant = node.get_edited_property()
			var property_path := str(prop)
			if not property_path.is_empty():
				return property_path
		node = node.get_parent()
	return ""


func _capture_scene_nodes(root: Node) -> Array:
	var result: Array = []
	if root == null:
		return result
	var root_scene_file := str(root.scene_file_path)
	if root_scene_file.is_empty():
		return result
	var editor_selection: Variant = EditorInterface.get_selection()
	if editor_selection == null:
		return result
	var candidates: Array = []
	var top_nodes: Variant = editor_selection.get_top_selected_nodes()
	if top_nodes is Array:
		candidates = top_nodes
	if candidates.is_empty():
		var selected_nodes: Variant = editor_selection.get_selected_nodes()
		if selected_nodes is Array:
			candidates = selected_nodes
	for node: Variant in candidates:
		if not node is Node:
			continue
		if node != root and not root.is_ancestor_of(node as Node):
			continue
		result.append({
			"scene_file": root_scene_file,
			"node_path": "." if node == root else str(root.get_path_to(node as Node)),
			"class": (node as Node).get_class(),
			"selected": true,
		})
	return result


func _capture_script(selection: Dictionary, base_control: Control) -> Dictionary:
	var rect_value: Variant = selection.get("rect", null)
	if not rect_value is Rect2:
		return {}
	var script_editor: Variant = EditorInterface.get_script_editor()
	if script_editor == null:
		return {}
	var current_editor: Variant = script_editor.get_current_editor()
	var current_script: Variant = script_editor.get_current_script()
	if current_editor == null or current_script == null:
		return {}
	var base_editor: Variant = current_editor.get_base_editor() if current_editor.has_method("get_base_editor") else null
	if not base_editor is TextEdit:
		return {}
	var text_edit := base_editor as TextEdit
	if not text_edit.is_visible_in_tree() or text_edit.size.x <= 0.0 or text_edit.size.y <= 0.0:
		return {}
	var file := str((current_script as Resource).resource_path)
	if file.is_empty():
		return {}
	var center_global := base_control.get_global_transform() * (rect_value as Rect2).get_center()
	if not text_edit.get_global_rect().has_point(center_global):
		return {}
	var local := text_edit.get_global_transform().affine_inverse() * center_global
	var line_column: Vector2i = text_edit.get_line_column_at_pos(Vector2i(local), true, true)
	var line_index := line_column.y
	if line_index < 0 or line_index >= text_edit.get_line_count():
		return {}
	return {
		"file": file,
		"line": line_index + 1,
		"column": maxi(line_column.x, 0),
		"line_text": text_edit.get_line(line_index),
	}


func _capture_resource() -> Dictionary:
	var paths: Variant = EditorInterface.get_selected_paths()
	if not (paths is PackedStringArray or paths is Array):
		return {}
	for item: Variant in paths:
		var resource_path := str(item)
		if resource_path.is_empty() or not _file_exists(resource_path):
			continue
		var resource := {"resource_path": resource_path}
		var loaded := ResourceLoader.load(resource_path)
		if loaded != null:
			resource["type"] = loaded.get_class()
		return resource
	return {}


func _capture_recent_actions(root: Node) -> Array:
	var result: Array = []
	var manager: Variant = EditorInterface.get_editor_undo_redo()
	if manager == null:
		return result
	var histories: Array[Dictionary] = []
	if root != null and manager.has_method("get_object_history_id"):
		var scene_id_value: Variant = manager.get_object_history_id(root)
		if scene_id_value is int and _valid_history_id(int(scene_id_value)):
			var scene_id := int(scene_id_value)
			histories.append({"id": scene_id, "history": "scene" if scene_id != 0 else "global"})
	var has_global := false
	for entry: Dictionary in histories:
		if int(entry["id"]) == 0:
			has_global = true
	if not has_global:
		histories.append({"id": 0, "history": "global"})
	for entry: Dictionary in histories:
		var history_id := int(entry["id"])
		if not _valid_history_id(history_id):
			continue
		var undo_redo: Variant = manager.get_history_undo_redo(history_id)
		if undo_redo == null:
			continue
		var count := int(undo_redo.get_history_count())
		var taken := 0
		for index in range(count - 1, -1, -1):
			if taken >= RECENT_ACTION_LIMIT:
				break
			var action_name := str(undo_redo.get_action_name(index))
			if action_name.is_empty():
				continue
			result.append({"name": action_name, "localized": true, "history": str(entry["history"])})
			taken += 1
	return result


# ---------------------------------------------------------------- revalidation probes

func _probe_fields(anchor: Dictionary) -> Dictionary:
	var probes := {}
	if KoharuAnchor.has_field(anchor, "scene"):
		probes["scene"] = _scene_open(str((anchor["scene"] as Dictionary).get("scene_file", "")))
	if KoharuAnchor.has_field(anchor, "scene_node"):
		probes["scene_node"] = _scene_node_exists(anchor["scene_node"] as Dictionary)
	if KoharuAnchor.has_field(anchor, "resource"):
		probes["resource"] = _file_exists(str((anchor["resource"] as Dictionary).get("resource_path", "")))
	if KoharuAnchor.has_field(anchor, "property"):
		probes["property"] = _property_exists(anchor["property"] as Dictionary)
	if KoharuAnchor.has_field(anchor, "script"):
		probes["script"] = _script_matches(anchor["script"] as Dictionary)
	if KoharuAnchor.has_field(anchor, "error"):
		probes["error"] = _error_exists(anchor["error"] as Dictionary)
	return probes


func _scene_open(scene_file: String) -> bool:
	if scene_file.is_empty() or not _file_exists(scene_file):
		return false
	var root: Node = EditorInterface.get_edited_scene_root()
	if root != null and str(root.scene_file_path) == scene_file:
		return true
	var open_scenes: Variant = EditorInterface.get_open_scenes()
	if open_scenes is PackedStringArray or open_scenes is Array:
		return open_scenes.has(scene_file)
	return false


func _scene_node_exists(scene_node: Dictionary) -> bool:
	var scene_file := str(scene_node.get("scene_file", ""))
	var node_path := str(scene_node.get("node_path", ""))
	if scene_file.is_empty() or node_path.is_empty() or not _scene_open(scene_file):
		return false
	var root: Node = EditorInterface.get_edited_scene_root()
	if root == null or str(root.scene_file_path) != scene_file:
		return false
	if node_path == ".":
		return true
	return root.get_node_or_null(NodePath(node_path)) != null


func _property_exists(property: Dictionary) -> bool:
	var property_path := str(property.get("property_path", ""))
	if property_path.is_empty():
		return false
	var object_kind := str(property.get("object_kind", ""))
	var object_ref := str(property.get("object_ref", ""))
	if object_ref.is_empty():
		return false
	var target: Object = null
	if object_kind == "node":
		var root: Node = EditorInterface.get_edited_scene_root()
		if root != null:
			target = root.get_node_or_null(NodePath(object_ref))
		if target == null:
			var base_control := EditorInterface.get_base_control()
			if base_control != null:
				target = base_control.get_node_or_null(NodePath(object_ref))
	elif object_kind == "resource":
		if _file_exists(object_ref):
			target = ResourceLoader.load(object_ref)
	else:
		return false
	if target == null:
		return false
	var base_property := property_path.get_slice(":", 0)
	for entry: Dictionary in target.get_property_list():
		var entry_name := str(entry.get("name", ""))
		if entry_name == property_path or entry_name == base_property:
			return true
	return false


func _script_matches(script: Dictionary) -> bool:
	var file := str(script.get("file", ""))
	var line := int(script.get("line", 0))
	if file.is_empty() or line < 1 or not _file_exists(file):
		return false
	var text := FileAccess.get_file_as_string(file)
	var lines := text.replace("\r\n", "\n").replace("\r", "\n").split("\n", true)
	if line > lines.size():
		return false
	var expected_hash := str(script.get("line_text_hash", ""))
	if expected_hash.is_empty():
		return true
	return KoharuAnchor.line_text_hash(lines[line - 1]) == expected_hash


static func _file_exists(path: String) -> bool:
	if path.is_empty():
		return false
	return FileAccess.file_exists(path) or ResourceLoader.exists(path)


static func _valid_history_id(history_id: int) -> bool:
	return history_id >= 0 and history_id != EditorUndoRedoManager.INVALID_HISTORY


## v1 error 锚点：带 message 即结构有效；res:// 用户脚本要文件仍在，引擎源码路径或空路径不判失效。
func _error_exists(error: Dictionary) -> bool:
	if str(error.get("message", "")).is_empty():
		return false
	var file := str(error.get("file", ""))
	if file.begins_with("res://"):
		return _file_exists(file)
	return true
