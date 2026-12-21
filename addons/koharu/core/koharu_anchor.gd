@tool
class_name KoharuAnchor
extends RefCounted

## 锚点的归一化、置信度、`anchor_type` 分类与行文本指纹（纯逻辑，不依赖 EditorPlugin / 场景树）。
## 字段集合严格收在 `protocol/koharu.schema.json` 的 `anchor` 子集内：缺省 / 空 / 非法的可选字段
## 一律不写；v1 只有 `editor` + `error` 的锚点原样保留（不补 v2 字段与 `confidence`）。
## `confidence` 按定位字段的精确性推导：exact / mixed / approximate（`scene` 与 `recent_actions` 只算上下文）。

const EDITOR_GODOT := "godot"
const CONFIDENCE_EXACT := "exact"
const CONFIDENCE_MIXED := "mixed"
const CONFIDENCE_APPROXIMATE := "approximate"
const CONFIDENCES := [CONFIDENCE_EXACT, CONFIDENCE_MIXED, CONFIDENCE_APPROXIMATE]

const ANCHOR_TYPE_INSPECTOR := "inspector"
const ANCHOR_TYPE_SCRIPT := "script"
const ANCHOR_TYPE_SCENE_TREE := "scene_tree"
const ANCHOR_TYPE_RESOURCE := "resource"
const ANCHOR_TYPE_ERROR := "error"
const ANCHOR_TYPE_VIEWPORT := "viewport"
const ANCHOR_TYPE_OTHER := "other"

const OBJECT_KINDS := ["node", "resource", "unknown"]
const HISTORY_KINDS := ["scene", "global"]


## 规范化锚点：只保留 schema 声明的字段，丢弃空 / 非法可选字段并计算 `confidence`。
## v1 `{editor, error}` 锚点保持原结构返回。
static func normalize(raw: Dictionary) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var result := {"editor": EDITOR_GODOT}
	var raw_editor := str(raw.get("editor", ""))
	if raw_editor == EDITOR_GODOT:
		result["editor"] = raw_editor
	var error_value: Variant = raw.get("error")
	if error_value is Dictionary and not (error_value as Dictionary).is_empty():
		result["error"] = (error_value as Dictionary).duplicate(true)
	_merge_optional(result, "scene", _normalize_scene(raw.get("scene")))
	_merge_optional(result, "scene_node", _normalize_scene_node(raw.get("scene_node")))
	_merge_optional(result, "resource", _normalize_resource(raw.get("resource")))
	_merge_optional(result, "property", _normalize_property(raw.get("property")))
	_merge_optional(result, "script", _normalize_script(raw.get("script")))
	_merge_optional(result, "region", _normalize_region(raw.get("region")))
	var actions := _normalize_recent_actions(raw.get("recent_actions"))
	if not actions.is_empty():
		result["recent_actions"] = actions
	var captured_at := str(raw.get("captured_at", ""))
	if not captured_at.is_empty():
		result["captured_at"] = captured_at
	if _is_legacy_v1(result):
		return result
	if not result.has("error"):
		result["confidence"] = confidence_for(result)
	else:
		result["confidence"] = confidence_for(result)
	return result


## 按定位字段的精确性推导置信度：
## - 精确字段（非悬停 property / script / scene_node / resource / error）且无近似字段 → exact；
## - 精确字段 + 近似字段（region / 悬停 property）→ mixed；
## - 只有近似字段（或只有场景 / 最近操作等上下文）→ approximate。
static func confidence_for(anchor: Dictionary) -> String:
	var exact := false
	var approximate := false
	var property_value: Variant = anchor.get("property")
	if property_value is Dictionary and not (property_value as Dictionary).is_empty():
		if bool((property_value as Dictionary).get("hovered", false)):
			approximate = true
		else:
			exact = true
	for field: String in ["script", "scene_node", "resource", "error"]:
		var value: Variant = anchor.get(field)
		if value is Dictionary and not (value as Dictionary).is_empty():
			exact = true
	var region_value: Variant = anchor.get("region")
	if region_value is Dictionary and not (region_value as Dictionary).is_empty():
		approximate = true
	if exact and approximate:
		return CONFIDENCE_MIXED
	if exact:
		return CONFIDENCE_EXACT
	return CONFIDENCE_APPROXIMATE


## 自动分类记录用的 `anchor_type`：检查器 / 脚本 / 场景树 / 资源 / 报错 / 视口 / other。
## 优先级：property → inspector，script → script，scene_node → scene_tree，resource → resource，
## error → error，最后按 region.name 映射（未知 → other）。
static func anchor_type_for(anchor: Dictionary) -> String:
	if _has_nonempty_dict(anchor, "property"):
		return ANCHOR_TYPE_INSPECTOR
	if _has_nonempty_dict(anchor, "script"):
		return ANCHOR_TYPE_SCRIPT
	if _has_nonempty_dict(anchor, "scene_node"):
		return ANCHOR_TYPE_SCENE_TREE
	if _has_nonempty_dict(anchor, "resource"):
		return ANCHOR_TYPE_RESOURCE
	if _has_nonempty_dict(anchor, "error"):
		return ANCHOR_TYPE_ERROR
	var region_value: Variant = anchor.get("region")
	if region_value is Dictionary and not (region_value as Dictionary).is_empty():
		var region_name := str((region_value as Dictionary).get("name", ""))
		return KoharuQuestionAnchor.anchor_type_for_region(region_name)
	return ANCHOR_TYPE_OTHER


## 脚本行文本指纹：整行文本的 SHA-256 十六进制（不含换行符；任何字符变化都会改变指纹）。
static func line_text_hash(line_text: String) -> String:
	return line_text.sha256_text()


static func _merge_optional(result: Dictionary, key: String, value: Variant) -> void:
	if value is Dictionary and not (value as Dictionary).is_empty():
		result[key] = value


static func _is_legacy_v1(anchor: Dictionary) -> bool:
	if not anchor.has("error"):
		return false
	for key: String in anchor:
		if key != "editor" and key != "error":
			return false
	return true


static func _has_nonempty_dict(anchor: Dictionary, key: String) -> bool:
	var value: Variant = anchor.get(key)
	return value is Dictionary and not (value as Dictionary).is_empty()


static func _normalize_scene(value: Variant) -> Dictionary:
	if not value is Dictionary:
		return {}
	var scene_file := str((value as Dictionary).get("scene_file", ""))
	if scene_file.is_empty():
		return {}
	var result := {"scene_file": scene_file}
	var root_class := str((value as Dictionary).get("root_class", ""))
	if not root_class.is_empty():
		result["root_class"] = root_class
	return result


static func _normalize_scene_node(value: Variant) -> Dictionary:
	if not value is Dictionary:
		return {}
	var scene_file := str((value as Dictionary).get("scene_file", ""))
	var node_path := str((value as Dictionary).get("node_path", ""))
	if scene_file.is_empty() or node_path.is_empty():
		return {}
	var result := {"scene_file": scene_file, "node_path": node_path}
	var node_class := str((value as Dictionary).get("class", ""))
	if not node_class.is_empty():
		result["class"] = node_class
	if bool((value as Dictionary).get("selected", false)):
		result["selected"] = true
	return result


static func _normalize_resource(value: Variant) -> Dictionary:
	if not value is Dictionary:
		return {}
	var resource_path := str((value as Dictionary).get("resource_path", ""))
	if resource_path.is_empty():
		return {}
	var result := {"resource_path": resource_path}
	var type_name := str((value as Dictionary).get("type", ""))
	if not type_name.is_empty():
		result["type"] = type_name
	return result


static func _normalize_property(value: Variant) -> Dictionary:
	if not value is Dictionary:
		return {}
	var property_path := str((value as Dictionary).get("property_path", ""))
	if property_path.is_empty():
		return {}
	var result := {"property_path": property_path}
	var object_kind := str((value as Dictionary).get("object_kind", ""))
	if OBJECT_KINDS.has(object_kind):
		result["object_kind"] = object_kind
	var object_ref := str((value as Dictionary).get("object_ref", ""))
	if not object_ref.is_empty():
		result["object_ref"] = object_ref
	if bool((value as Dictionary).get("selected", false)):
		result["selected"] = true
	if bool((value as Dictionary).get("hovered", false)):
		result["hovered"] = true
	return result


static func _normalize_script(value: Variant) -> Dictionary:
	if not value is Dictionary:
		return {}
	var file := str((value as Dictionary).get("file", ""))
	var line_value: Variant = _to_int((value as Dictionary).get("line"))
	if file.is_empty() or line_value == null or int(line_value) < 1:
		return {}
	var result := {"file": file, "line": int(line_value)}
	if (value as Dictionary).has("column"):
		var column_value: Variant = _to_int((value as Dictionary).get("column"))
		if column_value != null and int(column_value) >= 0:
			result["column"] = int(column_value)
	var hash_value := str((value as Dictionary).get("line_text_hash", ""))
	if not hash_value.is_empty():
		result["line_text_hash"] = hash_value
	return result


static func _normalize_region(value: Variant) -> Dictionary:
	if not value is Dictionary:
		return {}
	if not (value as Dictionary).has("name"):
		return {}
	var result := {"name": KoharuQuestionAnchor.normalize_region_name(str((value as Dictionary).get("name", "")))}
	var control_class := str((value as Dictionary).get("control_class", ""))
	if not control_class.is_empty():
		result["control_class"] = control_class
	var control_path := str((value as Dictionary).get("control_path", ""))
	if not control_path.is_empty():
		result["control_path"] = control_path
	var rect_value: Variant = (value as Dictionary).get("rect")
	if rect_value is Array and (rect_value as Array).size() == 4:
		var rect := []
		var valid := true
		for item: Variant in (rect_value as Array):
			if not (item is int or item is float) or not is_finite(float(item)):
				valid = false
				break
			rect.append(float(item) if item is float else int(item))
		if valid:
			result["rect"] = rect
	return result


static func _normalize_recent_actions(value: Variant) -> Array:
	var result := []
	if not value is Array:
		return result
	for item: Variant in (value as Array):
		if not item is Dictionary:
			continue
		var action_name := str((item as Dictionary).get("name", ""))
		if action_name.is_empty():
			continue
		var action := {"name": action_name}
		if bool((item as Dictionary).get("localized", false)):
			action["localized"] = true
		var history := str((item as Dictionary).get("history", ""))
		if HISTORY_KINDS.has(history):
			action["history"] = history
		result.append(action)
	return result


static func _to_int(value: Variant) -> Variant:
	if value is int:
		return value
	if value is float:
		var number := float(value)
		if is_finite(number) and number == floorf(number):
			return int(number)
	return null
