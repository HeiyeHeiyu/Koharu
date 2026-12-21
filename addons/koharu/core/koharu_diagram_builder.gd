@tool
class_name KoharuDiagramBuilder
extends RefCounted

## 把报错锚点按图示主题模板生成 v1 协议输出（纯逻辑，不依赖场景树）：
## `{ "kind": "diagram", "anchor_ref": ..., "payload": { "theme": "note", "beats": [...] } }`。
## 文案与模板都在可读数据 [constant CONTENT_PATH] 里；占位符 `{name}` / `{expected}` /
## `{actual}` 从报错文本提取，拿不到就用「这个」。预留字段（`undoable_actions`、`hint`、
## `steps`、`explain`）只在 schema 里声明，不写入 v1 输出。

const CONTENT_PATH := "res://addons/koharu/content/diagram_templates.json"
const DEFAULT_THEME := "note"
const FALLBACK_CATEGORY := "fallback"
const PLACEHOLDER_FALLBACK := "这个"

const _NAME_PATTERNS := [
	"Identifier\\s+[\"']([^\"']+)[\"']",
	"Could not find type\\s+[\"']?([A-Za-z_][A-Za-z0-9_]*)",
	"Nonexistent function\\s+[\"']([^\"']+)[\"']",
	"property or key\\s+[\"']?([^\"'\\s]+)",
]
const _TYPE_PATTERNS := [
	["Cannot assign a value of type\\s+[\"']([^\"']+)[\"']\\s+to variable of type\\s+[\"']([^\"']+)[\"']", 0, 1],
	["Cannot pass a value of type\\s+[\"']([^\"']+)[\"']\\s+as\\s+[\"']([^\"']+)[\"']", 0, 1],
	["Cannot convert argument\\s+\\d+\\s+from\\s+[\"']?([A-Za-z0-9_]+)[\"']?\\s+to\\s+[\"']?([A-Za-z0-9_]+)", 0, 1],
]

var _themes: Dictionary = {}
var _shortcut_labels: Dictionary = {}
var _overlay_size_labels: Dictionary = {}
var _default_theme: String = DEFAULT_THEME


func _init(content_path: String = CONTENT_PATH) -> void:
	_load(content_path)


func _load(content_path: String) -> void:
	if not FileAccess.file_exists(content_path):
		push_error("KoharuDiagramBuilder: 模板文件缺失：%s" % content_path)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(content_path))
	if not parsed is Dictionary:
		push_error("KoharuDiagramBuilder: 模板文件不是合法 JSON 对象：%s" % content_path)
		return
	var raw_themes: Variant = (parsed as Dictionary).get("themes")
	if not raw_themes is Dictionary:
		push_error("KoharuDiagramBuilder: 模板文件缺少 themes：%s" % content_path)
		return
	_themes = raw_themes
	var raw_shortcuts: Variant = (parsed as Dictionary).get("shortcuts")
	if raw_shortcuts is Dictionary:
		for key: Variant in raw_shortcuts:
			_shortcut_labels[str(key)] = str((raw_shortcuts as Dictionary)[key])
	var raw_overlay_sizes: Variant = (parsed as Dictionary).get("overlay_sizes")
	if raw_overlay_sizes is Dictionary:
		for key: Variant in raw_overlay_sizes:
			_overlay_size_labels[str(key)] = str((raw_overlay_sizes as Dictionary)[key])
	if _themes.has(DEFAULT_THEME):
		_default_theme = DEFAULT_THEME
	elif not _themes.is_empty():
		_default_theme = str(_themes.keys()[0])


func has_theme(theme_id: String) -> bool:
	return _themes.has(theme_id)


func theme_ids() -> PackedStringArray:
	var ids := PackedStringArray()
	for id: Variant in _themes:
		ids.append(str(id))
	return ids


func theme_label(theme_id: String) -> String:
	return str(_theme(theme_id).get("label", theme_id))


## 快捷键在编辑器设置里的显示名（动作 → 中文名，来自内容数据 `shortcuts`）。
func shortcut_labels() -> Dictionary:
	return _shortcut_labels.duplicate()


## 浮层大小档位的显示名（档位 id → 中文名，来自内容数据 `overlay_sizes`）。
func overlay_size_labels() -> Dictionary:
	return _overlay_size_labels.duplicate()


func beat_count(theme_id: String) -> int:
	return int(_theme(theme_id).get("beat_count", 0))


func kickers(theme_id: String) -> PackedStringArray:
	var names := PackedStringArray()
	for kicker: Variant in _theme(theme_id).get("kickers", []):
		names.append(str(kicker))
	return names


## 控制条文案（上一拍 / 下一拍 / 重播 / 自动 / 暂停 / 收起），来自内容数据。
## 主题未单独声明时沿用默认（便签）主题的文案（三档共享同一条控制条）。
func controls(theme_id: String) -> Dictionary:
	var result := {}
	var raw: Variant = _theme(theme_id).get("controls")
	if not raw is Dictionary:
		raw = _theme(_default_theme).get("controls")
	if raw is Dictionary:
		for key: Variant in raw:
			result[str(key)] = str((raw as Dictionary)[key])
	return result


const _LABEL_FIELDS := {
	"panels": "panel",
	"gaps": "gap",
	"codes": "code",
	"marks": "mark",
}


## 主题版面小字（不进协议输出），按错误类别取：
## - 漫画：`{ "panels": [三格标题...], "gaps": [格间小字...] }`；
## - 对照：`{ "chips": {left, right, diff}, "codes": [左/右卡代码...], "marks": [左/右卡差异片段...] }`；
## - 便签等没有版面小字的主题返回空字典。
## `panels` / `gaps` / `codes` / `marks` 与对应 beat 同下标对齐（末尾空项裁掉），缺字段不串位。
func beat_labels(anchor: Dictionary, theme_id: String) -> Dictionary:
	var theme := _theme(theme_id)
	var result := {}
	var raw_chips: Variant = theme.get("chips")
	if raw_chips is Dictionary:
		var copied := {}
		for key: Variant in raw_chips:
			copied[str(key)] = str((raw_chips as Dictionary)[key])
		if not copied.is_empty():
			result["chips"] = copied
	var categories: Variant = theme.get("categories")
	if not categories is Dictionary:
		return result
	var templates: Variant = (categories as Dictionary).get(_resolved_category(categories, anchor), [])
	if templates is Array:
		for key: String in _LABEL_FIELDS:
			var field: String = _LABEL_FIELDS[key]
			var collected: Array[String] = []
			for template: Variant in templates:
				collected.append(str((template as Dictionary).get(field, "")) if template is Dictionary else "")
			while not collected.is_empty() and collected[collected.size() - 1].is_empty():
				collected.pop_back()
			if not collected.is_empty():
				result[key] = PackedStringArray(collected)
	return result


## 生成 v1 diagram 输出；缺省/未知类别走 fallback，未知主题回退默认（便签）。
func build_output(anchor: Dictionary, theme_id: String = DEFAULT_THEME) -> Dictionary:
	var resolved_theme := _resolve_theme(theme_id)
	var theme := _theme(resolved_theme)
	var categories: Dictionary = theme.get("categories", {})
	var category := _resolved_category(categories, anchor)
	var values := extract_values(anchor)
	var beats: Array[Dictionary] = []
	for template: Variant in categories.get(category, []):
		if not template is Dictionary:
			continue
		var raw_beat: Dictionary = template
		var beat := {
			"id": str(raw_beat.get("id", "")),
			"text": fill_placeholders(str(raw_beat.get("text", "")), values),
			"focus": str(raw_beat.get("focus", "")),
		}
		var code_ref := str(raw_beat.get("code_ref", ""))
		if not code_ref.is_empty():
			beat["code_ref"] = code_ref
		beats.append(beat)
	return {
		"kind": "diagram",
		"anchor_ref": anchor_ref_for(anchor),
		"payload": {
			"theme": resolved_theme,
			"beats": beats,
		},
	}


## 节拍快照里是否至少有一条可回放的节拍（有 `id` 与非空 `text`）；回放计划与回放输出共用这一口径。
static func has_replayable_beats(raw: Variant) -> bool:
	return not _saved_beats(raw).is_empty()


## 按记录里保存的节拍快照生成只读回放数据（不按锚点重算节拍、不新建图示）：
## 返回 `{output, kickers, controls, labels}`；没有可回放的节拍时返回 `{}`。
## 主题取记录的 `theme`，缺失或未知回退默认（便签）；节拍只保留协议声明的 `id` / `text` / `focus` / `code_ref`。
func build_replay_output(record: Dictionary) -> Dictionary:
	var beats := _saved_beats(record.get("beats"))
	if beats.is_empty():
		return {}
	var theme_id := _resolve_theme(str(record.get("theme", "")))
	var anchor := _record_anchor(record)
	return {
		"output": {
			"kind": "diagram",
			"anchor_ref": anchor_ref_for(anchor),
			"payload": {
				"theme": theme_id,
				"beats": beats,
			},
		},
		"kickers": kickers(theme_id),
		"controls": controls(theme_id),
		"labels": beat_labels(anchor, theme_id),
	}


## 锚点引用：`godot:error:<file>:<line>`（缺项时省略）。
static func anchor_ref_for(anchor: Dictionary) -> String:
	var error := _error_of(anchor)
	var file := str(error.get("file", ""))
	var line := int(error.get("line", 0))
	if file.is_empty() and line <= 0:
		return "godot:error"
	if file.is_empty():
		return "godot:error:line:%d" % line
	if line <= 0:
		return "godot:error:%s" % file
	return "godot:error:%s:%d" % [file, line]


## 从报错文本提取模板占位符；缺失项用「这个」。
static func extract_values(anchor: Dictionary) -> Dictionary:
	var error := _error_of(anchor)
	var parts := PackedStringArray()
	for key: String in ["message", "code"]:
		var value := str(error.get(key, ""))
		if not value.is_empty() and not parts.has(value):
			parts.append(value)
	var text := "\n".join(parts)
	var values := {
		"name": PLACEHOLDER_FALLBACK,
		"expected": PLACEHOLDER_FALLBACK,
		"actual": PLACEHOLDER_FALLBACK,
	}
	for pattern: String in _NAME_PATTERNS:
		var found := _search(text, pattern)
		if not found.is_empty():
			values["name"] = found[0]
			break
	for entry: Array in _TYPE_PATTERNS:
		var found := _search(text, str(entry[0]))
		if found.size() >= 2:
			values["actual"] = found[int(entry[1])]
			values["expected"] = found[int(entry[2])]
			break
	return values


static func fill_placeholders(text: String, values: Dictionary) -> String:
	var filled := text
	for key: String in ["name", "expected", "actual"]:
		filled = filled.replace("{%s}" % key, str(values.get(key, PLACEHOLDER_FALLBACK)))
	var leftover := RegEx.new()
	if leftover.compile("\\{[a-z_]+\\}") == OK:
		filled = leftover.sub(filled, PLACEHOLDER_FALLBACK, true)
	return filled


func _resolve_theme(theme_id: String) -> String:
	return theme_id if _themes.has(theme_id) else _default_theme


func _resolved_category(categories: Dictionary, anchor: Dictionary) -> String:
	var category := _category_of(anchor)
	if categories.has(category):
		return category
	return FALLBACK_CATEGORY if categories.has(FALLBACK_CATEGORY) else _first_category(categories)


func _theme(theme_id: String) -> Dictionary:
	var resolved := _resolve_theme(theme_id)
	var theme: Variant = _themes.get(resolved)
	return theme as Dictionary if theme is Dictionary else {}


static func _category_of(anchor: Dictionary) -> String:
	return str(_error_of(anchor).get("category", ""))


static func _error_of(anchor: Dictionary) -> Dictionary:
	var error: Variant = anchor.get("error")
	if error is Dictionary:
		return error as Dictionary
	return {}


static func _first_category(categories: Dictionary) -> String:
	if categories.is_empty():
		return FALLBACK_CATEGORY
	return str(categories.keys()[0])


static func _record_anchor(record: Dictionary) -> Dictionary:
	var anchor: Variant = record.get("anchor")
	return anchor if anchor is Dictionary else {}


## 记录里的节拍快照深拷贝并收进协议字段；缺 `id` / `text` 或非字典项跳过。
static func _saved_beats(raw: Variant) -> Array[Dictionary]:
	var beats: Array[Dictionary] = []
	if not raw is Array:
		return beats
	for item: Variant in raw:
		if not item is Dictionary:
			continue
		var source: Dictionary = item
		var beat_id := str(source.get("id", ""))
		var text := str(source.get("text", ""))
		if beat_id.is_empty() or text.is_empty():
			continue
		var beat := {"id": beat_id, "text": text}
		var focus: Variant = source.get("focus")
		if focus is String:
			beat["focus"] = focus
		var code_ref: Variant = source.get("code_ref")
		if code_ref is String:
			beat["code_ref"] = code_ref
		beats.append(beat)
	return beats


static func _search(text: String, pattern: String) -> Array[String]:
	var regex := RegEx.new()
	if regex.compile("(?i)" + pattern) != OK:
		return []
	var match_result := regex.search(text)
	if match_result == null:
		return []
	var groups: Array[String] = []
	for i in match_result.get_group_count():
		groups.append(match_result.get_string(i + 1))
	return groups
