@tool
class_name KoharuFinderCatalog
extends RefCounted

## 找功能本地目录（纯逻辑）：目录加载与校验、本地匹配、版本覆盖与带路前降级规划。
## 不碰编辑器 API、不联网；界面文案模板读 `content/finder.json`，不硬编码在代码里。

const CATALOG_PATH := "res://addons/koharu/content/finder_catalog.json"
const COPY_PATH := "res://addons/koharu/content/finder.json"

const CATEGORIES := [
	"menu",
	"main_screen",
	"panel",
	"editor_settings",
	"project_settings",
	"context",
]
const NAVIGATION_BRING := "bring"
const NAVIGATION_GUIDE_ONLY := "guide_only"
const NAVIGATIONS := [NAVIGATION_BRING, NAVIGATION_GUIDE_ONLY]
const GUIDE_REASONS := ["execute", "context", "unsupported"]
const VERIFICATIONS := ["source", "runtime", "inferred"]
const MIN_VERSIONS := ["4.5", "4.6", "4.7"]
const DEFAULT_MIN_VERSION := "4.5"
const CATALOG_VERSION := 1

const ID_PATTERN := "^[a-z][a-z0-9_]*(\\.[a-z0-9_]+)*$"
const SOURCE_CODE_PATTERN := "^4\\.7-stable:[A-Za-z0-9_./-]+:[1-9][0-9]*$"
const SOURCE_DOC_PREFIX := "https://docs.godotengine.org/en/4.7/"

const REQUIRED_FIELDS := [
	"id", "category", "name_zh", "name_en", "purpose", "how_to",
	"aliases", "navigation", "entry", "sources", "verification",
]
const OPTIONAL_FIELDS := [
	"notes", "shortcuts", "min_version", "version_overrides", "guide_reason",
	"actions", "setting_key", "derived_from_docs",
]
const ENTRY_DISPLAY_KEYS := ["menu_path", "panel_name", "settings_group", "shortcut_text"]

const ACTION_MAIN_SCREEN := "main_screen"
const ACTION_OPEN_DOCK := "open_dock"
const ACTION_OPEN_EDITOR_SETTINGS := "open_editor_settings"
const ACTION_OPEN_PROJECT_SETTINGS := "open_project_settings"
const ACTION_TYPES := [
	ACTION_MAIN_SCREEN,
	ACTION_OPEN_DOCK,
	ACTION_OPEN_EDITOR_SETTINGS,
	ACTION_OPEN_PROJECT_SETTINGS,
]

const MAIN_SCREEN_NAMES := ["2D", "3D", "Script", "Game", "Asset Store"]
const DOCK_CLASSES := [
	"SceneTreeDock",
	"FileSystemDock",
	"InspectorDock",
	"EditorLog",
	"EditorDebuggerNode",
	"EditorAudioBuses",
	"FindInFilesContainer",
]
const EDITOR_SETTINGS_TABS := ["General", "Shortcuts"]
const EDITOR_SETTINGS_SECTIONS := ["interface/editor", "interface/theme"]
const PROJECT_SETTINGS_TABS := [
	"General", "Input Map", "Localization", "Globals",
	"Plugins", "GDExtension", "Import Defaults",
]
const PROJECT_SETTINGS_GENERAL_SECTIONS := [
	"application/run", "display/window", "rendering/renderer",
	"physics/2d", "physics/common",
]
const PROJECT_SETTINGS_GLOBALS_SECTIONS := ["Autoload", "Shader Globals", "Groups"]

const VERSION_OVERRIDE_VERSIONS := ["4.5", "4.6"]
const VERSION_OVERRIDE_FIELDS := ["name_zh", "name_en", "setting_key", "shortcut_text"]

## NFKC 常见兼容字符映射（全角 ASCII、兼容数字 / 序号 / 连字等由码点规则处理，其余查表）。
const COMPAT_CHARS := {
	0x00A0: " ",
	0x202F: " ",
	0x3000: " ",
	0x00B2: "2",
	0x00B3: "3",
	0x00B9: "1",
	0xFB00: "ff",
	0xFB01: "fi",
	0xFB02: "fl",
	0xFB03: "ffi",
	0xFB04: "ffl",
	0x24EA: "0",
}

const ROMAN_UPPER := ["I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X", "XI", "XII"]
const ROMAN_LOWER := ["i", "ii", "iii", "iv", "v", "vi", "vii", "viii", "ix", "x", "xi", "xii"]

## 匹配权重与分数线（#66：集中常量、不进目录数据）。
## 精确 > 前缀 > 子串，同档名称略高于别名；分类标签兜底高于正文低权重命中。
const SCORE_NAME_EXACT := 120
const SCORE_ALIAS_EXACT := 110
const SCORE_NAME_PREFIX := 100
const SCORE_ALIAS_PREFIX := 90
const SCORE_NAME_SUBSTRING := 80
const SCORE_ALIAS_SUBSTRING := 70
const SCORE_CATEGORY := 50
const SCORE_NAME_PARTIAL := 40
const SCORE_ALIAS_PARTIAL := 35
const SCORE_BODY := 30
const MIN_SCORE := 25
const SCORE_BODY_PARTIAL := 15
const MAX_RESULTS := 5


## 读取目录文件并跑结构校验；返回 `{data, entries, errors}`，失败不崩、不联网。
static func load_catalog(path: String = CATALOG_PATH) -> Dictionary:
	var data := {}
	var errors := PackedStringArray()
	if not FileAccess.file_exists(path):
		errors.append("catalog file missing: %s" % path)
		return {"data": data, "entries": [], "errors": errors}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		errors.append("catalog root is not a JSON object: %s" % path)
		return {"data": data, "entries": [], "errors": errors}
	data = parsed
	var raw_entries: Variant = data.get("entries", [])
	var entries: Array = raw_entries if raw_entries is Array else []
	errors = validate_catalog(data)
	return {"data": data, "entries": entries, "errors": errors}


## 读取 `content/finder.json`（文案字典）；缺失或非法返回空字典。
static func load_copy(path: String = COPY_PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_warning("KoharuFinderCatalog: 文案文件缺失：%s" % path)
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		return parsed
	push_warning("KoharuFinderCatalog: 文案文件不是合法 JSON 对象：%s" % path)
	return {}


## 归一化：NFKC 常见兼容映射 + 小写 + 去中英文标点（转为空格分隔）+ 合并空白 + 去首尾空白。
static func normalize_text(text: String) -> String:
	var mapped := ""
	for i: int in range(text.length()):
		var code := text.unicode_at(i)
		if code >= 0xFF01 and code <= 0xFF5E:
			mapped += String.chr(code - 0xFEE0)
		elif code >= 0x2070 and code <= 0x2079:
			mapped += str(code - 0x2070)
		elif code >= 0x2080 and code <= 0x2089:
			mapped += str(code - 0x2080)
		elif code >= 0x2460 and code <= 0x2473:
			mapped += str(code - 0x2460 + 1)
		elif code >= 0x2160 and code <= 0x216B:
			mapped += str(ROMAN_UPPER[code - 0x2160])
		elif code >= 0x2170 and code <= 0x217B:
			mapped += str(ROMAN_LOWER[code - 0x2170])
		elif COMPAT_CHARS.has(code):
			mapped += str(COMPAT_CHARS[code])
		else:
			mapped += text.substr(i, 1)
	var lowered := mapped.to_lower()
	var cleaned := ""
	var last_space := true
	for i: int in range(lowered.length()):
		var code := lowered.unicode_at(i)
		if _is_separator_char(code):
			if not last_space:
				cleaned += " "
				last_space = true
		else:
			cleaned += lowered.substr(i, 1)
			last_space = false
	return cleaned.strip_edges()


static func _is_separator_char(code: int) -> bool:
	if code <= 0x20 or code == 0x85 or code == 0x2028 or code == 0x2029 or code == 0x200B:
		return true
	if (code >= 0x21 and code <= 0x2F) or (code >= 0x3A and code <= 0x40):
		return true
	if (code >= 0x5B and code <= 0x60) or (code >= 0x7B and code <= 0x7E):
		return true
	if code >= 0x3000 and code <= 0x303F:
		return true
	if (code >= 0x2013 and code <= 0x201F) or code == 0x2025 or code == 0x2026:
		return true
	return code == 0x00B7 or code == 0x30FB


static func _category_labels() -> Dictionary:
	var raw_cats: Variant = load_copy().get("categories", {})
	return raw_cats if raw_cats is Dictionary else {}


## #66 目录校验：返回错误列表（空数组 = 通过）；别名不得与 `finder.json` 分类标签或英文分类名重复。
static func validate_catalog(data: Dictionary) -> PackedStringArray:
	var errors := PackedStringArray()
	var version_value: Variant = data.get("version")
	if not (version_value is int or version_value is float) or float(version_value) != float(CATALOG_VERSION):
		errors.append("root.version must be %d" % CATALOG_VERSION)
	var raw_entries: Variant = data.get("entries")
	if not raw_entries is Array or (raw_entries as Array).is_empty():
		errors.append("root.entries must be a non-empty array")
		return errors
	var label_norms: Array[String] = []
	for cat_name: String in CATEGORIES:
		label_norms.append(normalize_text(cat_name))
	var category_labels := _category_labels()
	for key: Variant in category_labels.keys():
		var label_norm := normalize_text(str(category_labels[key]))
		if not label_norm.is_empty():
			label_norms.append(label_norm)

	var entries: Array = raw_entries
	var id_regex := RegEx.create_from_string(ID_PATTERN)
	var source_regex := RegEx.create_from_string(SOURCE_CODE_PATTERN)
	var seen_ids := {}
	var token_owners := {}

	for i: int in range(entries.size()):
		var label := "entries[%d]" % i
		var item: Variant = entries[i]
		if not item is Dictionary:
			errors.append("%s must be an object" % label)
			continue
		var entry: Dictionary = item
		for field: String in REQUIRED_FIELDS:
			if not entry.has(field):
				errors.append("%s missing required field %s" % [label, field])
		for key: Variant in entry.keys():
			var k := str(key)
			if not REQUIRED_FIELDS.has(k) and not OPTIONAL_FIELDS.has(k):
				errors.append("%s has unsupported field %s" % [label, k])

		var id_value := str(entry.get("id", "")) if entry.get("id") is String else ""
		var entry_label := label if id_value.is_empty() else "%s(%s)" % [label, id_value]
		if id_value.is_empty() or id_regex.search(id_value) == null:
			errors.append("%s has invalid id '%s'" % [label, id_value])
		elif seen_ids.has(id_value):
			errors.append("%s duplicate id '%s'" % [label, id_value])
		else:
			seen_ids[id_value] = true

		if not CATEGORIES.has(entry.get("category")):
			errors.append("%s invalid category '%s'" % [entry_label, str(entry.get("category", ""))])
		if not NAVIGATIONS.has(entry.get("navigation")):
			errors.append("%s invalid navigation '%s'" % [entry_label, str(entry.get("navigation", ""))])
		if not VERIFICATIONS.has(entry.get("verification")):
			errors.append("%s invalid verification '%s'" % [entry_label, str(entry.get("verification", ""))])

		for field: String in ["name_zh", "name_en", "purpose"]:
			if not (entry.get(field) is String and not str(entry[field]).strip_edges().is_empty()):
				errors.append("%s field %s must be non-empty string" % [entry_label, field])

		var how_to_value: Variant = entry.get("how_to")
		if not how_to_value is Array or (how_to_value as Array).is_empty() or (how_to_value as Array).size() > 3:
			errors.append("%s how_to must have 1..3 items" % entry_label)
		elif how_to_value is Array:
			for step: Variant in (how_to_value as Array):
				if not (step is String and not (step as String).strip_edges().is_empty()):
					errors.append("%s how_to items must be non-empty strings" % entry_label)

		var alias_list := PackedStringArray()
		var alias_values: Variant = entry.get("aliases")
		if not alias_values is Array or (alias_values as Array).is_empty():
			errors.append("%s aliases must be a non-empty array" % entry_label)
		elif alias_values is Array:
			var local_alias_seen := {}
			for a: Variant in (alias_values as Array):
				if not a is String:
					errors.append("%s alias must be string" % entry_label)
					continue
				var norm := normalize_text(str(a))
				if norm.length() < 2:
					errors.append("%s alias '%s' normalized shorter than 2 chars" % [entry_label, str(a)])
					continue
				if local_alias_seen.has(norm):
					errors.append("%s duplicate normalized alias '%s'" % [entry_label, norm])
				local_alias_seen[norm] = true
				alias_list.append(norm)
				if label_norms.has(norm):
					errors.append("%s alias '%s' equals a category label" % [entry_label, str(a)])

		_validate_navigation_fields(entry, entry_label, errors)
		_validate_entry_display(entry.get("entry"), entry_label, errors)
		_validate_sources(entry.get("sources"), source_regex, entry_label, errors)

		if entry.has("min_version"):
			if not MIN_VERSIONS.has(entry.get("min_version")):
				errors.append("%s invalid min_version '%s'" % [entry_label, str(entry.get("min_version"))])
		if entry.has("notes"):
			if not (entry.get("notes") is String and not str(entry["notes"]).strip_edges().is_empty()):
				errors.append("%s notes must be non-empty string" % entry_label)
		if entry.has("setting_key"):
			if not (entry.get("setting_key") is String and not str(entry["setting_key"]).strip_edges().is_empty()):
				errors.append("%s setting_key must be non-empty string" % entry_label)
		if entry.has("derived_from_docs") and not entry.get("derived_from_docs") is bool:
			errors.append("%s derived_from_docs must be bool" % entry_label)
		_validate_shortcuts(entry.get("shortcuts"), entry.has("shortcuts"), entry_label, errors)
		_validate_version_overrides(entry.get("version_overrides"), entry.has("version_overrides"), entry_label, errors)

		# 跨条目唯一：名称与别名归一化值全局只能属于一个条目（同一条目内 name_zh 可与 name_en 相同）。
		var own_tokens := {}
		for name_field: String in ["name_zh", "name_en"]:
			if entry.get(name_field) is String:
				var n := normalize_text(str(entry[name_field]))
				if not n.is_empty():
					own_tokens[n] = true
		for a_norm: String in alias_list:
			own_tokens[a_norm] = true
		for tok: Variant in own_tokens.keys():
			var token := str(tok)
			if token_owners.has(token) and str(token_owners[token]) != str(entry.get("id", "")):
				errors.append("%s normalized name/alias '%s' already used by '%s'" % [entry_label, token, str(token_owners[token])])
			token_owners[token] = str(entry.get("id", ""))
	return errors


static func _validate_navigation_fields(entry: Dictionary, label: String, errors: PackedStringArray) -> void:
	var nav := str(entry.get("navigation", ""))
	if nav == NAVIGATION_GUIDE_ONLY:
		if not GUIDE_REASONS.has(entry.get("guide_reason")):
			errors.append("%s guide_only requires valid guide_reason" % label)
		if entry.has("actions"):
			errors.append("%s guide_only must not carry actions" % label)
	elif nav == NAVIGATION_BRING:
		if entry.has("guide_reason"):
			errors.append("%s bring must not carry guide_reason" % label)
		var raw_actions: Variant = entry.get("actions")
		if not raw_actions is Array or (raw_actions as Array).is_empty():
			errors.append("%s bring requires non-empty actions" % label)
			return
		for a: Variant in (raw_actions as Array):
			_validate_action(a, label, errors)


static func _validate_action(raw_action: Variant, label: String, errors: PackedStringArray) -> void:
	if not raw_action is Dictionary:
		errors.append("%s action must be object" % label)
		return
	var action: Dictionary = raw_action
	var type_name := str(action.get("type", "")) if action.get("type") is String else ""
	if not ACTION_TYPES.has(type_name):
		errors.append("%s unsupported action type '%s'" % [label, type_name])
		return
	var expected_keys: Array = ["type"]
	match type_name:
		ACTION_MAIN_SCREEN:
			expected_keys.append("name")
		ACTION_OPEN_DOCK:
			expected_keys.append("dock_class")
		ACTION_OPEN_EDITOR_SETTINGS, ACTION_OPEN_PROJECT_SETTINGS:
			expected_keys.append("tab")
			expected_keys.append("section")
	if action.size() != expected_keys.size():
		errors.append("%s action '%s' has wrong parameter keys" % [label, type_name])
		return
	for k: String in expected_keys:
		if not action.has(k):
			errors.append("%s action '%s' missing parameter %s" % [label, type_name, k])
			return
	match type_name:
		ACTION_MAIN_SCREEN:
			if not MAIN_SCREEN_NAMES.has(action.get("name")):
				errors.append("%s invalid main_screen name '%s'" % [label, str(action.get("name"))])
		ACTION_OPEN_DOCK:
			if not DOCK_CLASSES.has(action.get("dock_class")):
				errors.append("%s invalid dock_class '%s'" % [label, str(action.get("dock_class"))])
		ACTION_OPEN_EDITOR_SETTINGS:
			var tab := str(action.get("tab", ""))
			var section_str: Variant = action.get("section")
			var section := str(section_str) if section_str is String else ""
			if not EDITOR_SETTINGS_TABS.has(tab) or not section_str is String:
				errors.append("%s invalid editor settings tab or section type" % [label])
			elif tab == "General":
				if not section.is_empty() and not EDITOR_SETTINGS_SECTIONS.has(section):
					errors.append("%s invalid editor settings section '%s'" % [label, section])
			elif not section.is_empty():
				errors.append("%s editor settings tab '%s' expects empty section" % [label, tab])
		ACTION_OPEN_PROJECT_SETTINGS:
			var ptab := str(action.get("tab", ""))
			var psection_str: Variant = action.get("section")
			var psection := str(psection_str) if psection_str is String else ""
			if not PROJECT_SETTINGS_TABS.has(ptab) or not psection_str is String:
				errors.append("%s invalid project settings tab or section type" % [label, ptab])
			elif ptab == "General":
				if not psection.is_empty() and not PROJECT_SETTINGS_GENERAL_SECTIONS.has(psection):
					errors.append("%s invalid project settings section '%s'" % [label, psection])
			elif ptab == "Globals":
				if not psection.is_empty() and not PROJECT_SETTINGS_GLOBALS_SECTIONS.has(psection):
					errors.append("%s invalid Globals inner tab '%s'" % [label, psection])
			elif not psection.is_empty():
				errors.append("%s project settings tab '%s' expects empty section" % [label, ptab])


static func _validate_entry_display(raw_entry: Variant, label: String, errors: PackedStringArray) -> void:
	if not raw_entry is Dictionary or (raw_entry as Dictionary).is_empty():
		errors.append("%s entry must be a non-empty object" % label)
		return
	var entry: Dictionary = raw_entry
	var any_value := false
	for k: Variant in entry.keys():
		var key := str(k)
		if not ENTRY_DISPLAY_KEYS.has(key):
			errors.append("%s entry has unsupported field %s" % [label, key])
	if entry.has("menu_path"):
		var mp: Variant = entry["menu_path"]
		if not mp is Array or (mp as Array).is_empty():
			errors.append("%s entry.menu_path must be a non-empty array" % label)
		else:
			for seg: Variant in (mp as Array):
				if seg is String and not (seg as String).strip_edges().is_empty():
					any_value = true
				else:
					errors.append("%s entry.menu_path items must be non-empty strings" % label)
	for k: String in ["panel_name", "settings_group", "shortcut_text"]:
		if entry.has(k):
			if entry[k] is String and not str(entry[k]).strip_edges().is_empty():
				any_value = true
			else:
				errors.append("%s entry.%s must be non-empty string" % [label, k])
	if not any_value:
		errors.append("%s entry needs at least one non-empty display field" % label)


static func _validate_sources(raw_sources: Variant, source_regex: RegEx, label: String, errors: PackedStringArray) -> void:
	if not raw_sources is Array or (raw_sources as Array).is_empty():
		errors.append("%s sources must be a non-empty array" % label)
		return
	for s: Variant in (raw_sources as Array):
		if not s is String:
			errors.append("%s source must be string" % label)
			continue
		var text := str(s)
		if source_regex.search(text) != null:
			continue
		if text.begins_with(SOURCE_DOC_PREFIX) and text.length() > SOURCE_DOC_PREFIX.length() and not text.contains(" ") and not text.contains("?") and not text.contains("#"):
			continue
		errors.append("%s invalid source '%s' (expect 4.7-stable path:line or /en/4.7/ URL)" % [label, text])


static func _validate_shortcuts(value: Variant, present: bool, label: String, errors: PackedStringArray) -> void:
	if not present:
		return
	if not value is Dictionary:
		errors.append("%s shortcuts must be an object" % label)
		return
	var sc: Dictionary = value
	for k: Variant in sc.keys():
		if not ["default", "macos"].has(str(k)):
			errors.append("%s shortcuts has unsupported field %s" % [label, str(k)])
	if not (sc.get("default") is String and not str(sc["default"]).strip_edges().is_empty()):
		errors.append("%s shortcuts.default must be non-empty string" % label)
	if sc.has("macos") and not (sc.get("macos") is String and not str(sc["macos"]).strip_edges().is_empty()):
		errors.append("%s shortcuts.macos must be non-empty string" % label)


static func _validate_version_overrides(value: Variant, present: bool, label: String, errors: PackedStringArray) -> void:
	if not present:
		return
	if not value is Dictionary or (value as Dictionary).is_empty():
		errors.append("%s version_overrides must be a non-empty object" % label)
		return
	var overrides: Dictionary = value
	for version_key: Variant in overrides.keys():
		var vk := str(version_key)
		if not VERSION_OVERRIDE_VERSIONS.has(vk):
			errors.append("%s version_overrides key '%s' must be 4.5 or 4.6" % [label, vk])
			continue
		var ov: Variant = overrides[version_key]
		if not ov is Dictionary or (ov as Dictionary).is_empty():
			errors.append("%s version_overrides[%s] must be a non-empty object" % [label, vk])
			continue
		for ok: Variant in (ov as Dictionary).keys():
			var field := str(ok)
			if not VERSION_OVERRIDE_FIELDS.has(field):
				errors.append("%s version_overrides[%s] unsupported field '%s'" % [label, vk, field])
			elif not (ov[field] is String and not str(ov[field]).strip_edges().is_empty()):
				errors.append("%s version_overrides[%s].%s must be non-empty string" % [label, vk, field])


## 本地目录匹配（#66）：返回过线条目的浅拷贝列表（分数降序，同分按 category 枚举序再按传入顺序），
## 最多 5 条，不过线返回空；不修改入参、不自动选择、不维护索引缓存。
static func match_catalog(entries: Array, query: String) -> Array[Dictionary]:
	var q := normalize_text(query)
	var results: Array[Dictionary] = []
	if q.is_empty():
		return results
	var category_labels := _category_labels()
	var q_compact := q.replace(" ", "")
	var has_cjk := _has_cjk(q)
	var q_words := q.split(" ", false)
	var cat_ranks := {}
	for i: int in range(CATEGORIES.size()):
		cat_ranks[CATEGORIES[i]] = i

	var scored: Array[Dictionary] = []
	for index: int in range(entries.size()):
		var raw: Variant = entries[index]
		if not raw is Dictionary:
			continue
		var entry: Dictionary = raw
		var score := _entry_score(entry, q, q_compact, has_cjk, q_words, category_labels)
		if score < MIN_SCORE:
			continue
		var cat_key := str(entry.get("category", ""))
		scored.append({
			"score": score,
			"cat_rank": int(cat_ranks.get(cat_key, CATEGORIES.size())),
			"index": index,
			"entry": entry.duplicate(),
		})
	scored.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["score"]) != int(b["score"]):
			return int(a["score"]) > int(b["score"])
		if int(a["cat_rank"]) != int(b["cat_rank"]):
			return int(a["cat_rank"]) < int(b["cat_rank"])
		return int(a["index"]) < int(b["index"])
	)
	for i: int in range(mini(scored.size(), MAX_RESULTS)):
		results.append(scored[i]["entry"])
	return results


static func _entry_score(entry: Dictionary, q: String, q_compact: String, has_cjk: bool, q_words: PackedStringArray, category_labels: Dictionary) -> int:
	var best := 0
	for name_field: String in ["name_zh", "name_en"]:
		best = maxi(best, _tier_score(normalize_text(str(entry.get(name_field, ""))), q, q_compact, has_cjk, q_words, SCORE_NAME_EXACT, SCORE_NAME_PREFIX, SCORE_NAME_SUBSTRING, SCORE_NAME_PARTIAL))
	var aliases_value: Variant = entry.get("aliases", [])
	if aliases_value is Array:
		for a: Variant in (aliases_value as Array):
			var alias_norm := normalize_text(str(a))
			if alias_norm.length() < 2:
				continue
			best = maxi(best, _tier_score(alias_norm, q, q_compact, has_cjk, q_words, SCORE_ALIAS_EXACT, SCORE_ALIAS_PREFIX, SCORE_ALIAS_SUBSTRING, SCORE_ALIAS_PARTIAL))

	var cat_key := str(entry.get("category", ""))
	if cat_key == q:
		best = maxi(best, SCORE_CATEGORY)
	elif category_labels.has(cat_key):
		var label_norm := normalize_text(str(category_labels[cat_key]))
		if _contains_phrase(label_norm, q, q_compact, has_cjk):
			best = maxi(best, SCORE_CATEGORY)

	# 正文（purpose / how_to / notes）低权重：整句（或词边界短语）命中给 SCORE_BODY；
	# 多词英文查询只命中部分词给 SCORE_BODY_PARTIAL（低于 MIN_SCORE，用于拦截弱噪声）。
	var body_texts := PackedStringArray([str(entry.get("purpose", ""))])
	var how_to_value: Variant = entry.get("how_to", [])
	if how_to_value is Array:
		for step: Variant in (how_to_value as Array):
			body_texts.append(str(step))
	body_texts.append(str(entry.get("notes", "")))
	var body_full := false
	var body_partial := false
	for body_raw: String in body_texts:
		var body_norm := normalize_text(body_raw)
		if body_norm.is_empty():
			continue
		if _contains_phrase(body_norm, q, q_compact, has_cjk):
			body_full = true
			break
		if not has_cjk and q_words.size() > 1:
			var matched_words := 0
			for w: String in q_words:
				if _contains_word_boundary(body_norm, w):
					matched_words += 1
			if matched_words > 0:
				body_partial = true
	if body_full:
		best = maxi(best, SCORE_BODY)
	elif body_partial:
		best = maxi(best, SCORE_BODY_PARTIAL)
	return best


static func _tier_score(field_norm: String, q: String, q_compact: String, has_cjk: bool, q_words: PackedStringArray, exact_w: int, prefix_w: int, substr_w: int, partial_w: int) -> int:
	if field_norm.is_empty():
		return 0
	var field_compact := field_norm.replace(" ", "")
	if field_norm == q or (has_cjk and field_compact == q_compact):
		return exact_w
	if field_norm.begins_with(q) or (has_cjk and field_compact.begins_with(q_compact)):
		return prefix_w
	if _contains_phrase(field_norm, q, q_compact, has_cjk):
		return substr_w
	if not has_cjk and q_words.size() > 1:
		var matched := 0
		for w: String in q_words:
			if _contains_word_boundary(field_norm, w):
				matched += 1
		if matched == q_words.size():
			return substr_w
		if matched * 2 >= q_words.size():
			return partial_w
	return 0


## 字段里是否包含完整查询短语：中文去空格后子串包含；英文连续词边界短语匹配。
static func _contains_phrase(field_norm: String, q: String, q_compact: String, has_cjk: bool) -> bool:
	if field_norm.is_empty() or q.is_empty():
		return false
	if has_cjk:
		return field_norm.contains(q) or field_norm.replace(" ", "").contains(q_compact)
	return _contains_word_boundary(field_norm, q)


static func _has_cjk(text: String) -> bool:
	for i: int in range(text.length()):
		var code := text.unicode_at(i)
		if (code >= 0x4E00 and code <= 0x9FFF) or (code >= 0x3400 and code <= 0x4DBF):
			return true
	return false


static func _is_word_char(code: int) -> bool:
	return (code >= 97 and code <= 122) or (code >= 48 and code <= 57) or code == 95


## 英文词边界匹配：`needle` 前后不能紧邻 ASCII 字母或数字（避免 "ender" 命中 "render"）。
static func _contains_word_boundary(text: String, needle: String) -> bool:
	if text.is_empty() or needle.is_empty():
		return false
	var needle_len := needle.length()
	var from_idx := 0
	while from_idx <= text.length() - needle_len:
		var pos := text.find(needle, from_idx)
		if pos < 0:
			return false
		var left_ok := pos == 0 or not _is_word_char(text.unicode_at(pos - 1))
		var end_pos := pos + needle_len
		var right_ok := end_pos >= text.length() or not _is_word_char(text.unicode_at(end_pos))
		if left_ok and right_ok:
			return true
		from_idx = pos + 1
	return false


## 按 Godot 版本选覆盖（`version_overrides`）：只覆盖 4.5 / 4.6 写明的差异字段，
## `shortcut_text` 写进 `entry`，其余（`name_zh` / `name_en` / `setting_key`）在顶层。不修改入参。
static func entry_for_version(entry: Dictionary, godot_version: String) -> Dictionary:
	var result := entry.duplicate(true)
	var ver := _version_tuple(godot_version)
	if ver.x < 0:
		return result
	var vkey := "%d.%d" % [ver.x, ver.y]
	var raw_overrides: Variant = entry.get("version_overrides", {})
	if not raw_overrides is Dictionary:
		return result
	var overrides: Dictionary = raw_overrides
	if not overrides.get(vkey) is Dictionary:
		return result
	var ov: Dictionary = overrides[vkey]
	for field: String in VERSION_OVERRIDE_FIELDS:
		if not ov.has(field):
			continue
		if field == "shortcut_text":
			var entry_sub: Variant = result.get("entry", {})
			if entry_sub is Dictionary:
				(entry_sub as Dictionary)["shortcut_text"] = str(ov[field])
		else:
			result[field] = str(ov[field])
	return result


## 带路前纯规划：`guide_only` 永不产生步骤；`bring` 在 `min_version` 不满足、4.5 依赖 `open_dock`（无 EditorDock）
## 或 `state.has_exclusive_window` 为真时降级为只指路并给出原因文案与步骤空数组；文案来自 `finder.json`。
static func plan_bring(entry: Dictionary, godot_version: String, state: Dictionary = {}) -> Dictionary:
	var copy := load_copy()
	var templates := {}
	var raw_reasons: Variant = copy.get("reasons", {})
	if raw_reasons is Dictionary:
		templates = raw_reasons
	var badges := {"bring": str(copy.get("badge_bring", "")), "guide_only": str(copy.get("badge_guide_only", ""))}
	var resolved_entry := entry_for_version(entry, godot_version)

	if str(entry.get("navigation", "")) != NAVIGATION_BRING:
		var g_reason := str(entry.get("guide_reason", ""))
		return {
			"navigation": NAVIGATION_GUIDE_ONLY,
			"navigation_label": badges["guide_only"],
			"reason_code": g_reason,
			"reason": _format_reason(templates, g_reason, {}),
			"steps": [],
			"entry": resolved_entry,
		}

	var min_v := str(entry.get("min_version", DEFAULT_MIN_VERSION)) if MIN_VERSIONS.has(entry.get("min_version")) else DEFAULT_MIN_VERSION
	var reason_code := ""
	var reason_args := {}
	var ver := _version_tuple(godot_version)
	var min_tuple := _version_tuple(min_v)
	if ver.x < 0 or _compare_major_minor(ver, min_tuple) < 0:
		reason_code = "min_version"
		reason_args = {"min_version": min_v}
	elif _has_open_dock_action(entry) and _compare_major_minor(ver, Vector2i(4, 6)) < 0:
		reason_code = "no_editor_dock"
	elif bool(state.get("has_exclusive_window", false)):
		reason_code = "exclusive_window"

	if not reason_code.is_empty():
		return {
			"navigation": NAVIGATION_GUIDE_ONLY,
			"navigation_label": badges["guide_only"],
			"reason_code": reason_code,
			"reason": _format_reason(templates, reason_code, reason_args),
			"steps": [],
			"entry": resolved_entry,
		}

	var raw_steps: Variant = entry.get("actions", [])
	return {
		"navigation": NAVIGATION_BRING,
		"navigation_label": badges["bring"],
		"reason_code": "",
		"reason": "",
		"steps": (raw_steps as Array).duplicate(true) if raw_steps is Array else [],
		"entry": resolved_entry,
	}


static func _has_open_dock_action(entry: Dictionary) -> bool:
	var actions_value: Variant = entry.get("actions", [])
	if not actions_value is Array:
		return false
	for a: Variant in (actions_value as Array):
		if a is Dictionary and str((a as Dictionary).get("type", "")) == ACTION_OPEN_DOCK:
			return true
	return false


static func _format_reason(templates: Dictionary, code: String, args: Dictionary) -> String:
	var template := str(templates.get(code, ""))
	var result := template
	for key: Variant in args.keys():
		result = result.replace("{%s}" % str(key), str(args[key]))
	return result


static func _version_tuple(text: String) -> Vector2i:
	var re := RegEx.create_from_string("(\\d+)\\.(\\d+)")
	var m := re.search(text)
	if m == null:
		return Vector2i(-1, -1)
	return Vector2i(int(m.get_string(1)), int(m.get_string(2)))


static func _compare_major_minor(a: Vector2i, b: Vector2i) -> int:
	if a.x != b.x:
		return -1 if a.x < b.x else 1
	if a.y != b.y:
		return -1 if a.y < b.y else 1
	return 0
