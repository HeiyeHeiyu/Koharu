@tool
class_name KoharuAnchorCollector
extends RefCounted

## 锚点采集 / 重校验契约（纯逻辑，不依赖 EditorPlugin / 场景树）。
## - [method collect]：按「精确语义优先、区域近似兜底」把选区与编辑器状态快照采成 v2 锚点；
##   Godot 侧的实时快照采集与字段探针在 [KoharuGodotAnchorCollector]。
## - [method revalidate] / [method resolve]：按逐字段命中情况判定 located / partial / stale 并列出目标。
##
## `selection`：`{region_name, control_class, control_path, rect: Rect2}`。
## `editor_state`：Godot 采集器产出的快照字典（字段缺失即当作拿不到）：
## - `scene`: `{scene_file, root_class?}`
## - `inspector`: `{edited_object: {kind, ref?, class?, scene_file?, node_path?, resource_path?, selected?}, selected_path, hovered_property}`
## - `scene_nodes`: `[{scene_file, node_path, class?, selected?}]`（按选中顺序）
## - `script`: `{file, line, column?, line_text?, line_text_hash?}`
## - `resource`: `{resource_path, type?}`
## - `recent_actions`: `[{name, localized?, history?}]`
## - `captured_at`: UTC ISO-8601（缺省取当前时间）

const VERIFY_FIELDS := ["scene", "scene_node", "resource", "property", "script", "error"]
## 非上下文定位字段：至少有一个命中且其探针全过，才能算 located；`scene` 只是上下文校验。
const LOCATOR_FIELDS := ["scene_node", "resource", "property", "script", "error"]
const STATUS_LOCATED := "located"
const STATUS_PARTIAL := "partial"
const STATUS_STALE := "stale"


## 采集 v2 锚点并归一化。精确字段优先；检查器/场景树/脚本/文件系统拿不到精确信息时退回 `region`。
static func collect(selection: Dictionary, editor_state: Dictionary) -> Dictionary:
	var rect: Rect2 = selection.get("rect", Rect2()) if selection.get("rect", null) is Rect2 else Rect2()
	var raw := {
		"editor": KoharuAnchor.EDITOR_GODOT,
		"captured_at": _captured_at(editor_state),
	}
	_apply_context(raw, editor_state)
	var region_name := KoharuQuestionAnchor.normalize_region_name(str(selection.get("region_name", "")))
	match region_name:
		KoharuQuestionAnchor.REGION_INSPECTOR:
			_collect_inspector(raw, selection, editor_state, rect)
		KoharuQuestionAnchor.REGION_SCENE_TREE:
			_collect_scene_tree(raw, selection, editor_state, rect)
		KoharuQuestionAnchor.REGION_SCRIPT_EDITOR:
			_collect_script(raw, selection, editor_state, rect)
		KoharuQuestionAnchor.REGION_FILESYSTEM:
			_collect_resource(raw, selection, editor_state, rect)
		_:
			_append_region(raw, selection, rect)
	return KoharuAnchor.normalize(raw)


## 按 `probes`（字段 → 是否仍有效，缺省视为失效）重校验锚点。
## 返回 `{status, hits, misses, targets}`：全中 located；部分命中或仅 region 可用 partial；全失 stale。
static func revalidate(anchor: Dictionary, probes: Dictionary = {}) -> Dictionary:
	var hits: Array[String] = []
	var misses: Array[String] = []
	var targets: Array[Dictionary] = []
	var locator_hits: Array[String] = []
	var locator_total := 0
	var locator_misses := 0
	for field: String in VERIFY_FIELDS:
		if not _present(anchor, field):
			continue
		var is_locator := LOCATOR_FIELDS.has(field)
		if is_locator:
			locator_total += 1
		if bool(probes.get(field, false)):
			hits.append(field)
			targets.append(_target_for(anchor, field))
			if is_locator:
				locator_hits.append(field)
		else:
			misses.append(field)
			if is_locator:
				locator_misses += 1
	var region_present := _present(anchor, "region")
	var scene_set := _present(anchor, "scene")
	var scene_ok := not scene_set or hits.has("scene")
	var status := STATUS_STALE
	if locator_total > 0:
		if locator_misses == 0 and scene_ok:
			status = STATUS_LOCATED
		elif not locator_hits.is_empty() or hits.has("scene") or region_present:
			status = STATUS_PARTIAL
	elif region_present:
		status = STATUS_PARTIAL
	elif not hits.is_empty() and misses.is_empty():
		status = STATUS_LOCATED
	elif not hits.is_empty():
		status = STATUS_PARTIAL
	if status != STATUS_STALE and region_present and locator_hits.is_empty():
		if not hits.has("region"):
			hits.append("region")
		targets.append(_target_for(anchor, "region"))
	return {"status": status, "hits": hits, "misses": misses, "targets": targets}


## 重定位：与 [method revalidate] 同一判定，只返回 `{status, targets}`。
static func resolve(anchor: Dictionary, probes: Dictionary = {}) -> Dictionary:
	var result := revalidate(anchor, probes)
	return {"status": result["status"], "targets": result["targets"]}


static func _captured_at(editor_state: Dictionary) -> String:
	var captured := str(editor_state.get("captured_at", ""))
	if not captured.is_empty():
		return captured
	return Time.get_datetime_string_from_system(true) + "Z"


static func _apply_context(raw: Dictionary, editor_state: Dictionary) -> void:
	var scene: Variant = editor_state.get("scene")
	if scene is Dictionary:
		var scene_file := str((scene as Dictionary).get("scene_file", ""))
		if not scene_file.is_empty():
			var scene_block := {"scene_file": scene_file}
			var root_class := str((scene as Dictionary).get("root_class", ""))
			if not root_class.is_empty():
				scene_block["root_class"] = root_class
			raw["scene"] = scene_block
	var actions: Variant = editor_state.get("recent_actions")
	if actions is Array and not (actions as Array).is_empty():
		raw["recent_actions"] = (actions as Array).duplicate(true)


static func _append_region(raw: Dictionary, selection: Dictionary, rect: Rect2) -> void:
	var region := {"name": KoharuQuestionAnchor.normalize_region_name(str(selection.get("region_name", "")))}
	var control_class := str(selection.get("control_class", ""))
	if not control_class.is_empty():
		region["control_class"] = control_class
	var control_path := str(selection.get("control_path", ""))
	if not control_path.is_empty():
		region["control_path"] = control_path
	region["rect"] = [rect.position.x, rect.position.y, rect.size.x, rect.size.y]
	raw["region"] = region


static func _collect_inspector(raw: Dictionary, selection: Dictionary, editor_state: Dictionary, rect: Rect2) -> void:
	var inspector: Variant = editor_state.get("inspector")
	if not inspector is Dictionary:
		_append_region(raw, selection, rect)
		return
	var inspector_dict: Dictionary = inspector
	var selected_path := str(inspector_dict.get("selected_path", ""))
	var hovered_path := str(inspector_dict.get("hovered_property", ""))
	var property_path := ""
	var selected := false
	var hovered := false
	if not hovered_path.is_empty():
		property_path = hovered_path
		if selected_path == hovered_path:
			selected = true
		else:
			hovered = true
	elif not selected_path.is_empty():
		property_path = selected_path
		selected = true
	if property_path.is_empty():
		_append_region(raw, selection, rect)
		return
	var edited: Variant = inspector_dict.get("edited_object")
	var edited_dict: Dictionary = edited if edited is Dictionary else {}
	var kind := str(edited_dict.get("kind", ""))
	var property := {"property_path": property_path}
	if kind == "node" or kind == "resource":
		property["object_kind"] = kind
	var object_ref := str(edited_dict.get("ref", ""))
	if not object_ref.is_empty():
		property["object_ref"] = object_ref
	if selected:
		property["selected"] = true
	if hovered:
		property["hovered"] = true
	raw["property"] = property
	if kind == "node":
		var scene_file := str(edited_dict.get("scene_file", ""))
		var node_path := str(edited_dict.get("node_path", ""))
		if not scene_file.is_empty() and not node_path.is_empty():
			var scene_node := {"scene_file": scene_file, "node_path": node_path}
			var node_class := str(edited_dict.get("class", ""))
			if not node_class.is_empty():
				scene_node["class"] = node_class
			if bool(edited_dict.get("selected", false)):
				scene_node["selected"] = true
			raw["scene_node"] = scene_node
	elif kind == "resource":
		var resource_path := str(edited_dict.get("resource_path", ""))
		if not resource_path.is_empty():
			var resource := {"resource_path": resource_path}
			var resource_type := str(edited_dict.get("class", ""))
			if not resource_type.is_empty():
				resource["type"] = resource_type
			raw["resource"] = resource
	if hovered:
		_append_region(raw, selection, rect)


static func _collect_scene_tree(raw: Dictionary, selection: Dictionary, editor_state: Dictionary, rect: Rect2) -> void:
	var nodes: Variant = editor_state.get("scene_nodes")
	if nodes is Array:
		for item: Variant in (nodes as Array):
			if not item is Dictionary:
				continue
			var scene_file := str((item as Dictionary).get("scene_file", ""))
			var node_path := str((item as Dictionary).get("node_path", ""))
			if scene_file.is_empty() or node_path.is_empty():
				continue
			var scene_node := {"scene_file": scene_file, "node_path": node_path}
			var node_class := str((item as Dictionary).get("class", ""))
			if not node_class.is_empty():
				scene_node["class"] = node_class
			if bool((item as Dictionary).get("selected", false)):
				scene_node["selected"] = true
			raw["scene_node"] = scene_node
			return
	_append_region(raw, selection, rect)


static func _collect_script(raw: Dictionary, selection: Dictionary, editor_state: Dictionary, rect: Rect2) -> void:
	var script: Variant = editor_state.get("script")
	if script is Dictionary:
		var file := str((script as Dictionary).get("file", ""))
		var line := int((script as Dictionary).get("line", 0))
		if not file.is_empty() and line >= 1:
			var script_block := {"file": file, "line": line}
			if (script as Dictionary).has("column"):
				var column := int((script as Dictionary).get("column", -1))
				if column >= 0:
					script_block["column"] = column
			var hash_value := str((script as Dictionary).get("line_text_hash", ""))
			if hash_value.is_empty() and (script as Dictionary).has("line_text"):
				hash_value = KoharuAnchor.line_text_hash(str((script as Dictionary).get("line_text", "")))
			if not hash_value.is_empty():
				script_block["line_text_hash"] = hash_value
			raw["script"] = script_block
			return
	_append_region(raw, selection, rect)


static func _collect_resource(raw: Dictionary, selection: Dictionary, editor_state: Dictionary, rect: Rect2) -> void:
	var resource: Variant = editor_state.get("resource")
	if resource is Dictionary:
		var resource_path := str((resource as Dictionary).get("resource_path", ""))
		if not resource_path.is_empty():
			var resource_block := {"resource_path": resource_path}
			var resource_type := str((resource as Dictionary).get("type", ""))
			if not resource_type.is_empty():
				resource_block["type"] = resource_type
			raw["resource"] = resource_block
			return
	_append_region(raw, selection, rect)


static func _present(anchor: Dictionary, field: String) -> bool:
	var value: Variant = anchor.get(field)
	return value is Dictionary and not (value as Dictionary).is_empty()


static func _target_for(anchor: Dictionary, field: String) -> Dictionary:
	var target: Dictionary = (anchor[field] as Dictionary).duplicate(true)
	target["field"] = field
	return target
