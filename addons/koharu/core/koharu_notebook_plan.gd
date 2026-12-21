@tool
class_name KoharuNotebookPlan
extends RefCounted

## 小本子的列表视图模型与回放计划（纯逻辑，不依赖 EditorPlugin / 场景树）：
## - [method build_list]：把存档记录映射成列表行（记录类型 / 锚点类型 / 时间 / 标题 / 是否有节拍）；
##   过滤与时间倒序由存档层 [method KoharuMemoryStore.list_by_project] 负责，这里只做视图转换。
## - [method replay_plan]：按重校验结果（located / partial / stale）产出状态标签、锚点摘要、
##   问句兜底、主重定位目标（按精确字段优先）与有无节拍标记（节拍回放留给 #25）。

const RECORD_TYPE_QUESTION := "question"
const RECORD_TYPE_MEMORY_ANCHOR := "memory_anchor"
const DEFAULT_RECORD_TYPE := RECORD_TYPE_MEMORY_ANCHOR
const STATUS_LOCATED := "located"
const STATUS_PARTIAL := "partial"
const STATUS_STALE := "stale"
## 重定位优先级：属性行 → 脚本行 → 场景树节点 → 资源 → 报错 → 区域 → 场景（仅上下文兜底）。
const TARGET_PRIORITY := ["property", "script", "scene_node", "resource", "error", "region", "scene"]


## 把记录数组映射成列表行（保持传入顺序；每行带 `record` 深拷贝供点击回传）。
static func build_list(records: Array, copy: KoharuNotebookCopy) -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	for raw: Variant in records:
		if not raw is Dictionary:
			continue
		var record: Dictionary = raw
		var anchor_value: Variant = record.get("anchor", {})
		var anchor: Dictionary = anchor_value if anchor_value is Dictionary else {}
		var anchor_type := _record_anchor_type(record)
		var summary := anchor_summary(anchor, copy)
		var question := str(record.get("question", "")).strip_edges()
		var time_text := time_label(str(record.get("created_at", "")), copy)
		var record_type := str(record.get("type", ""))
		if record_type.is_empty():
			record_type = DEFAULT_RECORD_TYPE
		var type_label := copy.record_type_label(record_type)
		var anchor_type_label := copy.anchor_type_label(anchor_type)
		var title := question if not question.is_empty() else summary
		items.append({
			"id": str(record.get("id", "")),
			"meta": copy.format("meta_template", {
				"record_type": type_label,
				"anchor_type": anchor_type_label,
				"time": time_text,
			}),
			"title": title,
			"record": record.duplicate(true),
		})
	return items


## 按重校验结果（`{status, targets}`）生成回放计划：状态、文案、锚点摘要、问句与主目标。
## 全失 / 未知状态一律按 stale 降级，不给出高亮目标；targets 里只认带 `field` 的字典项。
static func replay_plan(record: Dictionary, resolution: Dictionary, copy: KoharuNotebookCopy) -> Dictionary:
	var status := _normalize_status(str(resolution.get("status", "")))
	var anchor_value: Variant = record.get("anchor", {})
	var anchor: Dictionary = anchor_value if anchor_value is Dictionary else {}
	var anchor_type := _record_anchor_type(record)
	var question := str(record.get("question", "")).strip_edges()
	var primary: Dictionary = {}
	if status != STATUS_STALE:
		var targets_value: Variant = resolution.get("targets", [])
		if targets_value is Array:
			primary = _primary_target(targets_value)
	return {
		"id": str(record.get("id", "")),
		"status": status,
		"status_label": copy.status_label(status),
		"has_beats": _has_beats(record),
		"anchor_type_label": copy.anchor_type_label(anchor_type),
		"summary": anchor_summary(anchor, copy),
		"question_text": question if not question.is_empty() else copy.text("no_question"),
		"primary": primary,
	}


## 记录自动归属的 `anchor_type`：优先记录上的 `anchor_type`，缺失或非法时按锚点字段重新推导。
static func _record_anchor_type(record: Dictionary) -> String:
	var declared := str(record.get("anchor_type", ""))
	if KoharuQuestionAnchor.ANCHOR_TYPES.has(declared):
		return declared
	var anchor_value: Variant = record.get("anchor", {})
	var anchor: Dictionary = anchor_value if anchor_value is Dictionary else {}
	return KoharuQuestionAnchor.normalize_anchor_type(KoharuAnchor.anchor_type_for(anchor))


## 把任意状态收进 located / partial / stale（未知值按 stale 降级）。
static func _normalize_status(status: String) -> String:
	if status == STATUS_LOCATED or status == STATUS_PARTIAL:
		return status
	return STATUS_STALE


## 记录是否带可回放的节拍（非空数组，节拍回放在 #25 实现）。
static func _has_beats(record: Dictionary) -> bool:
	var beats: Variant = record.get("beats", [])
	return beats is Array and not (beats as Array).is_empty()


## 从重校验目标里按 [constant TARGET_PRIORITY] 选主重定位目标；没有可定位目标返回空字典。
static func _primary_target(targets: Array) -> Dictionary:
	for field: String in TARGET_PRIORITY:
		for item: Variant in targets:
			if item is Dictionary and str((item as Dictionary).get("field", "")) == field:
				var target: Dictionary = (item as Dictionary).duplicate(true)
				target["field"] = field
				return target
	return {}


## 锚点的可读摘要（单行、面向用户）：按 属性 → 脚本 → 场景节点 → 资源 → 报错 → 区域 → 场景 的顺序取。
static func anchor_summary(anchor: Dictionary, copy: KoharuNotebookCopy) -> String:
	var summary := _property_summary(anchor, copy)
	if not summary.is_empty():
		return summary
	summary = _script_summary(anchor, copy)
	if not summary.is_empty():
		return summary
	summary = _scene_node_summary(anchor, copy)
	if not summary.is_empty():
		return summary
	summary = _resource_summary(anchor, copy)
	if not summary.is_empty():
		return summary
	summary = _error_summary(anchor, copy)
	if not summary.is_empty():
		return summary
	summary = _region_summary(anchor, copy)
	if not summary.is_empty():
		return summary
	if KoharuAnchor.has_field(anchor, "scene"):
		var scene: Dictionary = anchor["scene"]
		var scene_file := str(scene.get("scene_file", ""))
		if not scene_file.is_empty():
			return copy.summary_format("scene", {"scene_file": scene_file})
	return copy.summary_format("fallback")


## 记录时间标签：把 ISO-8601 UTC 转成 `YYYY-MM-DD HH:MM`（缺时间部分时原样保留日期）。
static func time_label(created_at: String, copy: KoharuNotebookCopy) -> String:
	var trimmed := created_at.strip_edges()
	if trimmed.is_empty():
		return ""
	var separator := trimmed.find("T")
	if separator < 0:
		return trimmed
	var date_part := trimmed.substr(0, separator)
	if date_part.length() != 10:
		return trimmed
	var time_part := trimmed.substr(separator + 1)
	if time_part.length() < 5:
		return date_part
	return copy.format("time_format", {"date": date_part, "time": time_part.substr(0, 5)})


static func _property_summary(anchor: Dictionary, copy: KoharuNotebookCopy) -> String:
	if not KoharuAnchor.has_field(anchor, "property"):
		return ""
	var prop: Dictionary = anchor["property"]
	var property_path := str(prop.get("property_path", ""))
	if property_path.is_empty():
		return ""
	var object_ref := str(prop.get("object_ref", ""))
	if not object_ref.is_empty():
		return copy.summary_format("inspector", {"object": object_ref, "property": property_path})
	return copy.summary_format("inspector_no_object", {"property": property_path})


static func _script_summary(anchor: Dictionary, copy: KoharuNotebookCopy) -> String:
	if not KoharuAnchor.has_field(anchor, "script"):
		return ""
	var script: Dictionary = anchor["script"]
	var file := str(script.get("file", ""))
	var line := int(script.get("line", 0))
	if file.is_empty() or line < 1:
		return ""
	return copy.summary_format("script", {"file": file, "line": line})


static func _scene_node_summary(anchor: Dictionary, copy: KoharuNotebookCopy) -> String:
	if not KoharuAnchor.has_field(anchor, "scene_node"):
		return ""
	var node: Dictionary = anchor["scene_node"]
	var scene_file := str(node.get("scene_file", ""))
	var node_path := str(node.get("node_path", ""))
	if scene_file.is_empty() or node_path.is_empty():
		return ""
	return copy.summary_format("scene_node", {"scene_file": scene_file, "node_path": node_path})


static func _resource_summary(anchor: Dictionary, copy: KoharuNotebookCopy) -> String:
	if not KoharuAnchor.has_field(anchor, "resource"):
		return ""
	var resource: Dictionary = anchor["resource"]
	var resource_path := str(resource.get("resource_path", ""))
	if resource_path.is_empty():
		return ""
	var resource_type := str(resource.get("type", ""))
	if resource_type.is_empty():
		return copy.summary_format("resource_untyped", {"resource_path": resource_path})
	return copy.summary_format("resource", {"resource_path": resource_path, "type": resource_type})


static func _error_summary(anchor: Dictionary, copy: KoharuNotebookCopy) -> String:
	if not KoharuAnchor.has_field(anchor, "error"):
		return ""
	var error: Dictionary = anchor["error"]
	var message := _clip(str(error.get("message", "")).replace("\n", " ").strip_edges(), copy)
	if message.is_empty():
		return ""
	var file := str(error.get("file", ""))
	var line := int(error.get("line", 0))
	if not file.is_empty() and line >= 1:
		return copy.summary_format("error_located", {"file": file, "line": line, "message": message})
	return copy.summary_format("error", {"message": message})


static func _region_summary(anchor: Dictionary, copy: KoharuNotebookCopy) -> String:
	if not KoharuAnchor.has_field(anchor, "region"):
		return ""
	var region: Dictionary = anchor["region"]
	var region_name := str(region.get("name", ""))
	if region_name.is_empty():
		return ""
	return copy.summary_format("region", {"region": copy.region_label(region_name)})


static func _clip(text: String, copy: KoharuNotebookCopy) -> String:
	var limit := copy.summary_limit()
	if limit <= 0 or text.length() <= limit:
		return text
	var ellipsis := copy.ellipsis()
	var keep := maxi(limit - ellipsis.length(), 0)
	return text.left(keep) + ellipsis
