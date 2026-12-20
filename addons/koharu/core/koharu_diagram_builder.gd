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

var _themes: Dictionary = {}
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


func beat_count(theme_id: String) -> int:
	return int(_theme(theme_id).get("beat_count", 0))


func kickers(theme_id: String) -> PackedStringArray:
	var names := PackedStringArray()
	for kicker: Variant in _theme(theme_id).get("kickers", []):
		names.append(str(kicker))
	return names


## 生成 v1 diagram 输出；缺省/未知类别走 fallback，未知主题回退默认（便签）。
func build_output(anchor: Dictionary, theme_id: String = DEFAULT_THEME) -> Dictionary:
	var resolved_theme := _resolve_theme(theme_id)
	var theme := _theme(resolved_theme)
	var categories: Dictionary = theme.get("categories", {})
	var category := _category_of(anchor)
	if not categories.has(category):
		category = FALLBACK_CATEGORY if categories.has(FALLBACK_CATEGORY) else _first_category(categories)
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
	var name_group := _search(text, "Identifier\\s+[\"']([^\"']+)[\"']")
	if name_group.is_empty():
		name_group = _search(text, "Could not find type\\s+[\"']?([A-Za-z_][A-Za-z0-9_]*)")
	if name_group.is_empty():
		name_group = _search(text, "Nonexistent function\\s+[\"']([^\"']+)[\"']")
	if name_group.is_empty():
		name_group = _search(text, "property or key\\s+[\"']?([^\"'\\s]+)")
	if not name_group.is_empty():
		values["name"] = name_group[0]
	var actual := ""
	var expected := ""
	var assign := _search(text, "Cannot assign a value of type\\s+[\"']([^\"']+)[\"']\\s+to variable of type\\s+[\"']([^\"']+)[\"']")
	if not assign.is_empty():
		actual = assign[0]
		expected = assign[1]
	else:
		var pass_check := _search(text, "Cannot pass a value of type\\s+[\"']([^\"']+)[\"']\\s+as\\s+[\"']([^\"']+)[\"']")
		if not pass_check.is_empty():
			actual = pass_check[0]
			expected = pass_check[1]
		else:
			var convert := _search(text, "Cannot convert argument\\s+\\d+\\s+from\\s+[\"']?([A-Za-z0-9_]+)[\"']?\\s+to\\s+[\"']?([A-Za-z0-9_]+)")
			if not convert.is_empty():
				actual = convert[0]
				expected = convert[1]
	if not actual.is_empty():
		values["actual"] = actual
	if not expected.is_empty():
		values["expected"] = expected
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
