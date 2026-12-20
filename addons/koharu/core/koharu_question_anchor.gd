@tool
class_name KoharuQuestionAnchor
extends RefCounted

## 疑问的 `region` 近似锚点与 `anchor_type` 分类（纯逻辑，不依赖场景树）。
## 锚点字段按 `protocol/koharu.schema.json` 的 `anchor.region` 输出：
## `{ "editor": "godot", "region": { name, control_class?, control_path?, rect }, confidence: "approximate", captured_at }`。
## 疑问模式只做区域命中（不假装精确）；控件类 / 区域判定由调用方沿控件祖先链给出。

const EDITOR_GODOT := "godot"
const CONFIDENCE_APPROXIMATE := "approximate"
const REGION_UNKNOWN := "unknown"

const REGION_NAMES := ["inspector", "scene_tree", "script_editor", "filesystem", "viewport_2d", "viewport_3d", REGION_UNKNOWN]

## 区域名 → 记录里的 `anchor_type` 标签。
const ANCHOR_TYPE_BY_REGION := {
	"inspector": "inspector",
	"scene_tree": "scene_tree",
	"script_editor": "script",
	"filesystem": "resource",
	"viewport_2d": "viewport",
	"viewport_3d": "viewport",
	REGION_UNKNOWN: "other",
}

## 编辑器控件类名 → 区域名（沿控件祖先链由内向外找第一个命中的类）。
const REGION_BY_CONTROL_CLASS := {
	"EditorInspector": "inspector",
	"SceneTreeDock": "scene_tree",
	"SceneTreeEditor": "scene_tree",
	"ScriptEditor": "script_editor",
	"FileSystemDock": "filesystem",
	"EditorFileSystem": "filesystem",
	"CanvasItemEditorViewport": "viewport_2d",
	"CanvasItemEditor": "viewport_2d",
	"Node3DEditorViewport": "viewport_3d",
	"Node3DEditorViewportContainer": "viewport_3d",
	"Node3DEditor": "viewport_3d",
}


## 由选区矩形与控件信息组成 `region` 锚点；`name` 非法时归 `unknown`，空的可选字段不写。
static func build_anchor(region_name: String, control_class: String, control_path: String, rect: Rect2) -> Dictionary:
	var normalized_name := region_name if REGION_NAMES.has(region_name) else REGION_UNKNOWN
	var region := {"name": normalized_name}
	if not control_class.is_empty():
		region["control_class"] = control_class
	if not control_path.is_empty():
		region["control_path"] = control_path
	region["rect"] = [
		_round(rect.position.x),
		_round(rect.position.y),
		_round(rect.size.x),
		_round(rect.size.y),
	]
	return {
		"editor": EDITOR_GODOT,
		"region": region,
		"confidence": CONFIDENCE_APPROXIMATE,
		"captured_at": _now_iso8601_utc(),
	}


## 沿控件祖先链（由内向外）的类名列表 → 区域名；都不命中归 `unknown`。
static func region_for_classes(classes: PackedStringArray) -> String:
	for class_name_item: String in classes:
		var region: Variant = REGION_BY_CONTROL_CLASS.get(class_name_item)
		if region is String:
			return region
	return REGION_UNKNOWN


## 区域名 → 记录 `anchor_type`；未知区域归 `other`。
static func anchor_type_for_region(region_name: String) -> String:
	return str(ANCHOR_TYPE_BY_REGION.get(region_name, "other"))


static func _round(value: float) -> float:
	return snappedf(value, 0.01)


static func _now_iso8601_utc() -> String:
	return Time.get_datetime_string_from_system(true) + "Z"
