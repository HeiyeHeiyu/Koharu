@tool
class_name KoharuQuestionAnchor
extends RefCounted

## 疑问模式的近似区域锚点（纯逻辑，不依赖 EditorPlugin / 场景树）。
## 第一条疑问的锚点只落 `region`（区域名 + 控件类 / 路径 + 选区矩形）与
## `confidence: approximate`，并给出自动 `anchor_type` 标签；缺省字段不写。
## 精确语义采集（检查器 / 脚本 / 场景节点等）留给后续票。

const EDITOR_ID := "godot"
const CONFIDENCE_APPROXIMATE := "approximate"

const REGION_INSPECTOR := "inspector"
const REGION_SCENE_TREE := "scene_tree"
const REGION_SCRIPT_EDITOR := "script_editor"
const REGION_FILESYSTEM := "filesystem"
const REGION_VIEWPORT_2D := "viewport_2d"
const REGION_VIEWPORT_3D := "viewport_3d"
const REGION_UNKNOWN := "unknown"

const ANCHOR_TYPE_OTHER := "other"
const ANCHOR_TYPE_INSPECTOR := "inspector"
const ANCHOR_TYPE_SCRIPT := "script"
const ANCHOR_TYPE_SCENE_TREE := "scene_tree"
const ANCHOR_TYPE_RESOURCE := "resource"
const ANCHOR_TYPE_VIEWPORT := "viewport"

## 与 `protocol/koharu.schema.json` 的 `region.name` / `record.anchor_type` 枚举一致。
const REGION_NAMES := [
	REGION_INSPECTOR,
	REGION_SCENE_TREE,
	REGION_SCRIPT_EDITOR,
	REGION_FILESYSTEM,
	REGION_VIEWPORT_2D,
	REGION_VIEWPORT_3D,
	REGION_UNKNOWN,
]
const ANCHOR_TYPES := [
	ANCHOR_TYPE_INSPECTOR,
	ANCHOR_TYPE_SCRIPT,
	ANCHOR_TYPE_SCENE_TREE,
	ANCHOR_TYPE_RESOURCE,
	"error",
	ANCHOR_TYPE_VIEWPORT,
	ANCHOR_TYPE_OTHER,
]

const REGION_ANCHOR_TYPES := {
	REGION_INSPECTOR: ANCHOR_TYPE_INSPECTOR,
	REGION_SCENE_TREE: ANCHOR_TYPE_SCENE_TREE,
	REGION_SCRIPT_EDITOR: ANCHOR_TYPE_SCRIPT,
	REGION_FILESYSTEM: ANCHOR_TYPE_RESOURCE,
	REGION_VIEWPORT_2D: ANCHOR_TYPE_VIEWPORT,
	REGION_VIEWPORT_3D: ANCHOR_TYPE_VIEWPORT,
	REGION_UNKNOWN: ANCHOR_TYPE_OTHER,
}

## 编辑器节点线索（原生类 / 脚本全局名 / 节点名，小写、忽略大小写）→ 区域名。
## 按「最近祖先优先」逐条匹配；只认编辑器功能区的大类名，悬停类近似不进精确层。
const REGION_HINTS := [
	[REGION_INSPECTOR, ["editorinspector", "editorproperty", "inspector"]],
	[REGION_SCENE_TREE, ["scenetreeeditor", "scenetreedock", "scenetree"]],
	[REGION_SCRIPT_EDITOR, ["scripteditor", "scripttexteditor", "codeedit"]],
	[REGION_FILESYSTEM, ["filesystemdock", "editorfilesystem"]],
	[REGION_VIEWPORT_2D, ["canvasitemeditor", "node2deditor"]],
	[REGION_VIEWPORT_3D, ["node3deditorviewport", "node3deditor"]],
]


## 区域名 → 自动锚点类型标签（schema `record.anchor_type` 枚举内）。
static func anchor_type_for_region(region_name: String) -> String:
	return str(REGION_ANCHOR_TYPES.get(region_name, ANCHOR_TYPE_OTHER))


## 把任意输入收进 schema 的 `anchor_type` 枚举（非法值落 `other`）。
static func normalize_anchor_type(anchor_type: String) -> String:
	return anchor_type if ANCHOR_TYPES.has(anchor_type) else ANCHOR_TYPE_OTHER


## 把任意输入收进 schema 的 `region.name` 枚举（非法值落 `unknown`）。
static func normalize_region_name(region_name: String) -> String:
	return region_name if REGION_NAMES.has(region_name) else REGION_UNKNOWN


## 从祖先线索（最近的控件在前：类名 / 脚本名 / 节点名）判断区域名。
static func region_name_for_hints(hints: PackedStringArray) -> String:
	for hint: String in hints:
		var lowered := hint.to_lower()
		if lowered.is_empty():
			continue
		for entry: Array in REGION_HINTS:
			for token: String in entry[1]:
				if lowered.contains(token):
					return str(entry[0])
	return REGION_UNKNOWN


## 构造近似区域锚点：`{editor, region, confidence: approximate, captured_at}`。
## `control_class` / `control_path` 为空时不写；`rect` 为选区矩形 `[x, y, w, h]`。
static func build_region_anchor(
		region_name: String,
		control_class: String,
		control_path: String,
		selection_rect: Rect2,
		captured_at: String = "") -> Dictionary:
	var region := {"name": normalize_region_name(region_name)}
	if not control_class.is_empty():
		region["control_class"] = control_class
	if not control_path.is_empty():
		region["control_path"] = control_path
	region["rect"] = [selection_rect.position.x, selection_rect.position.y, selection_rect.size.x, selection_rect.size.y]
	return {
		"editor": EDITOR_ID,
		"region": region,
		"confidence": CONFIDENCE_APPROXIMATE,
		"captured_at": captured_at if not captured_at.is_empty() else _now_iso8601_utc(),
	}


static func _now_iso8601_utc() -> String:
	return Time.get_datetime_string_from_system(true) + "Z"
