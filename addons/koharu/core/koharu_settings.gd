@tool
class_name KoharuSettings
extends RefCounted

## 小春设置（纯逻辑，不依赖场景树）：所有插件设置的唯一读写入口。
##
## 存储在本机用户数据目录的 `koharu/settings.cfg`（与 `notes.json` 同目录、不进项目仓库）：
## 显示/隐藏小春、图示主题序号、浮层大小档位序号、出场冷却秒数、快捷键绑定（动作 → 按键字典；
## 显式空字典表示已清除停用，缺省用默认键位）、v3 opencode 接入开关 / 本地运行时路径 / 回答超时毫秒。
## 首次启动时从旧版 `EditorSettings` 的
## `koharu/*` 键与快捷键注册迁移一次，并把旧条目从编辑器设置里清掉（编辑器设置不再显示 koharu 条目）。
## 文案（设置窗口标题、分区名、反馈语、存档摘要模板）来自内容数据 `content/settings.json`。

const CONTENT_PATH := "res://addons/koharu/content/settings.json"
const SETTINGS_DIR := "koharu"
const SETTINGS_FILENAME := "settings.cfg"
const SECTION := "koharu"

const KEY_VISIBLE := "character_visible"
const KEY_DIAGRAM_THEME := "diagram_theme"
const KEY_COOLDOWN := "cooldown_seconds"
const KEY_OVERLAY_SIZE := "overlay_size"
const KEY_SHORTCUTS := "shortcuts"
const KEY_MIGRATED := "migrated_from_editor_settings"
const KEY_OPENCODE_ENABLED := "opencode_enabled"
const KEY_RUNTIME_PATH := "runtime_path"
const KEY_REQUEST_TIMEOUT_MS := "request_timeout_ms"

const DEFAULT_VISIBLE := true
const DEFAULT_OPENCODE_ENABLED := false
const DEFAULT_RUNTIME_PATH := ""
const DEFAULT_REQUEST_TIMEOUT_MS := 60000
const REQUEST_TIMEOUT_MIN_MS := 1000
const REQUEST_TIMEOUT_MAX_MS := 600000
const DEFAULT_COOLDOWN_SECONDS := KoharuPresenceBudget.DEFAULT_COOLDOWN_SECONDS
const COOLDOWN_MIN := 0.0
const COOLDOWN_MAX := 600.0
const DEFAULT_OVERLAY_SIZE_ID := "follow"
const OVERLAY_SIZE_IDS := ["follow", "small", "normal", "large"]
const OVERLAY_SIZE_MULTIPLIERS := {"follow": 1.0, "small": 0.9, "normal": 1.0, "large": 1.15}

## 旧版存放在 EditorSettings 的键名（迁移时读取并清理）。
const LEGACY_VISIBLE := "koharu/character_visible"
const LEGACY_DIAGRAM_THEME := "koharu/diagram_theme"
const LEGACY_COOLDOWN := "koharu/cooldown_seconds"
const LEGACY_OVERLAY_SIZE := "koharu/overlay_size"

var _path: String
var _config: ConfigFile = ConfigFile.new()
var _copy: Dictionary = {}


func _init(data_dir: String) -> void:
	_path = settings_path_for(data_dir)
	_load_content()
	_config.load(_path)


static func settings_path_for(data_dir: String) -> String:
	return data_dir.path_join(SETTINGS_DIR).path_join(SETTINGS_FILENAME)


## 设置窗口等界面文案（来自内容数据 settings.json）；缺失返回空串。
func copy(key: String) -> String:
	return str(_copy.get(key, ""))


# ---------------------------------------------------------------- values

func is_character_visible() -> bool:
	var value: Variant = _config.get_value(SECTION, KEY_VISIBLE, DEFAULT_VISIBLE)
	return bool(value) if value is bool else DEFAULT_VISIBLE


func set_character_visible(enabled: bool) -> void:
	_config.set_value(SECTION, KEY_VISIBLE, enabled)
	_save()


## 图示主题的默认序号：`KoharuDiagramBuilder.DEFAULT_THEME` 在可用主题列表里的位置。
static func default_theme_index(available: PackedStringArray) -> int:
	return maxi(available.find(KoharuDiagramBuilder.DEFAULT_THEME), 0)


func diagram_theme_index(available: PackedStringArray) -> int:
	if available.is_empty():
		return 0
	var fallback := default_theme_index(available)
	var value: Variant = _config.get_value(SECTION, KEY_DIAGRAM_THEME, fallback)
	var index := int(value) if value is int else fallback
	if index < 0 or index >= available.size():
		return fallback
	return index


func set_diagram_theme_index(index: int) -> void:
	_config.set_value(SECTION, KEY_DIAGRAM_THEME, maxi(index, 0))
	_save()


func diagram_theme_id(available: PackedStringArray) -> String:
	if available.is_empty():
		return KoharuDiagramBuilder.DEFAULT_THEME
	return available[diagram_theme_index(available)]


static func default_overlay_size_index() -> int:
	return maxi(OVERLAY_SIZE_IDS.find(DEFAULT_OVERLAY_SIZE_ID), 0)


func overlay_size_index() -> int:
	var fallback := default_overlay_size_index()
	var value: Variant = _config.get_value(SECTION, KEY_OVERLAY_SIZE, fallback)
	var index := int(value) if value is int else fallback
	if index < 0 or index >= OVERLAY_SIZE_IDS.size():
		return fallback
	return index


func set_overlay_size_index(index: int) -> void:
	_config.set_value(SECTION, KEY_OVERLAY_SIZE, clampi(index, 0, OVERLAY_SIZE_IDS.size() - 1))
	_save()


func overlay_size_id() -> String:
	return str(OVERLAY_SIZE_IDS[overlay_size_index()])


## 冷却时长：合法范围 0–600 秒；非法 / 非有限 / 负值回退默认 60 秒，超过 600 按 600。
static func _sanitize_cooldown(value: Variant) -> float:
	if not (value is int or value is float):
		return DEFAULT_COOLDOWN_SECONDS
	var seconds := float(value)
	if not is_finite(seconds) or seconds < COOLDOWN_MIN:
		return DEFAULT_COOLDOWN_SECONDS
	return minf(seconds, COOLDOWN_MAX)


func cooldown_seconds() -> float:
	return _sanitize_cooldown(_config.get_value(SECTION, KEY_COOLDOWN, DEFAULT_COOLDOWN_SECONDS))


func set_cooldown_seconds(seconds: float) -> void:
	_config.set_value(SECTION, KEY_COOLDOWN, _sanitize_cooldown(seconds))
	_save()


## 浮层视觉缩放 = 编辑器显示缩放 × 档位倍率；非正 / 非有限的编辑器缩放回退 1.0，未知档位按 1.0。
static func overlay_scale(editor_scale: float, tier: String) -> float:
	var safe := editor_scale if is_finite(editor_scale) and editor_scale > 0.0 else 1.0
	return safe * float(OVERLAY_SIZE_MULTIPLIERS.get(tier, 1.0))


# ---------------------------------------------------------------- opencode 接入

## v3 接入总开关（默认否）：启用后编辑器就绪时拉起本机运行时，停用只停进程不删文件。
func is_opencode_enabled() -> bool:
	var value: Variant = _config.get_value(SECTION, KEY_OPENCODE_ENABLED, DEFAULT_OPENCODE_ENABLED)
	return bool(value) if value is bool else DEFAULT_OPENCODE_ENABLED


func set_opencode_enabled(enabled: bool) -> void:
	_config.set_value(SECTION, KEY_OPENCODE_ENABLED, enabled)
	_save()


## 可选的本地运行时可执行文件路径；留空表示使用用户数据目录下的托管副本（#55 负责安装）。
func runtime_path() -> String:
	var value: Variant = _config.get_value(SECTION, KEY_RUNTIME_PATH, DEFAULT_RUNTIME_PATH)
	return value.strip_edges() if value is String else DEFAULT_RUNTIME_PATH


func set_runtime_path(path: String) -> void:
	_config.set_value(SECTION, KEY_RUNTIME_PATH, path.strip_edges())
	_save()


## 回答超时（毫秒）：合法范围 1000–600000；非法 / 非数值回退默认 60000，超界夹到范围端点。
static func _sanitize_request_timeout_ms(value: Variant) -> int:
	if not (value is int or value is float):
		return DEFAULT_REQUEST_TIMEOUT_MS
	var milliseconds := float(value)
	if not is_finite(milliseconds):
		return DEFAULT_REQUEST_TIMEOUT_MS
	return clampi(int(milliseconds), REQUEST_TIMEOUT_MIN_MS, REQUEST_TIMEOUT_MAX_MS)


func request_timeout_ms() -> int:
	return _sanitize_request_timeout_ms(_config.get_value(SECTION, KEY_REQUEST_TIMEOUT_MS, DEFAULT_REQUEST_TIMEOUT_MS))


func set_request_timeout_ms(milliseconds: int) -> void:
	_config.set_value(SECTION, KEY_REQUEST_TIMEOUT_MS, _sanitize_request_timeout_ms(milliseconds))
	_save()


# ---------------------------------------------------------------- shortcuts

## 某个动作当前的绑定：未存过 → 默认键位；显式存 {} → 已清除 / 停用；否则为保存的绑定字典。
func shortcut_binding(action: String) -> Dictionary:
	var stored := _stored_shortcuts()
	if stored.has(action):
		var value: Variant = stored[action]
		return (value as Dictionary).duplicate() if value is Dictionary else {}
	return KoharuDiagramKeys.default_binding(action)


func shortcut_event(action: String) -> InputEventKey:
	return KoharuDiagramKeys.binding_to_event(shortcut_binding(action))


## 按键的显示名；已清除停用时返回空串。
func shortcut_label(action: String) -> String:
	return KoharuDiagramKeys.binding_label(shortcut_binding(action))


func shortcut_is_disabled(action: String) -> bool:
	return shortcut_binding(action).is_empty()


func set_shortcut_binding(action: String, binding: Dictionary) -> void:
	var stored := _stored_shortcuts().duplicate(true)
	stored[action] = binding.duplicate(true)
	_config.set_value(SECTION, KEY_SHORTCUTS, stored)
	_save()


## 供 [method KoharuDiagramKeys.action_for_bindings] 用的输入绑定：每个动作都显式给出事件数组
## （已清除 → 空数组停用；默认 → 默认键位；自定义 → 保存的键位）。
func shortcut_bindings_for_input() -> Dictionary:
	var bindings := {}
	for action: String in KoharuDiagramKeys.ACTIONS:
		var event := shortcut_event(action)
		bindings[action] = [event] if event != null else []
	return bindings


## 检查是否与另一个小春动作重复（`action` 自身除外）；返回冲突的动作 id 或空串。
func conflicting_action(action: String, binding: Dictionary) -> String:
	if binding.is_empty():
		return ""
	for other: String in KoharuDiagramKeys.ACTIONS:
		if other == action:
			continue
		if _same_binding(shortcut_binding(other), binding):
			return other
	return ""


## 新绑定是否与 Godot 编辑器内置快捷键重复；返回冲突的快捷键路径（忽略 koharu 自身），无冲突返回空串。
static func builtin_conflict(editor_settings: Object, binding: Dictionary) -> String:
	if editor_settings == null or binding.is_empty():
		return ""
	var event := KoharuDiagramKeys.binding_to_event(binding)
	if event == null:
		return ""
	for path: String in editor_settings.get_shortcut_list():
		if path.begins_with("koharu/"):
			continue
		if editor_settings.is_shortcut(path, event):
			return path
	return ""


func reset_defaults() -> void:
	_config.set_value(SECTION, KEY_VISIBLE, DEFAULT_VISIBLE)
	if _config.has_section_key(SECTION, KEY_DIAGRAM_THEME):
		_config.erase_section_key(SECTION, KEY_DIAGRAM_THEME)
	_config.set_value(SECTION, KEY_COOLDOWN, DEFAULT_COOLDOWN_SECONDS)
	if _config.has_section_key(SECTION, KEY_OVERLAY_SIZE):
		_config.erase_section_key(SECTION, KEY_OVERLAY_SIZE)
	_config.set_value(SECTION, KEY_SHORTCUTS, {})
	_config.set_value(SECTION, KEY_OPENCODE_ENABLED, DEFAULT_OPENCODE_ENABLED)
	if _config.has_section_key(SECTION, KEY_RUNTIME_PATH):
		_config.erase_section_key(SECTION, KEY_RUNTIME_PATH)
	_config.set_value(SECTION, KEY_REQUEST_TIMEOUT_MS, DEFAULT_REQUEST_TIMEOUT_MS)
	_save()


func notes_summary(count: int, path: String) -> String:
	return copy("notes_format").replace("{count}", str(count)).replace("{path}", path)


# ---------------------------------------------------------------- migration

## 从旧版 EditorSettings 迁移：读取旧 `koharu/*` 设置与 add_shortcut 注册的快捷键写入本地配置（仅首次），
## 然后把旧条目从 EditorSettings 清掉（编辑器设置里不再显示 koharu 条目与快捷键分组）。
func migrate_from_editor_settings(editor_settings: Object) -> void:
	if editor_settings == null:
		return
	var migrated := bool(_config.get_value(SECTION, KEY_MIGRATED, false))
	if not migrated:
		_migrate_values(editor_settings)
		_config.set_value(SECTION, KEY_MIGRATED, true)
		if not _save():
			# 本地保存失败时保留旧条目，避免丢用户设置。
			return
	_erase_legacy_editor_settings(editor_settings)


func _migrate_values(editor_settings: Object) -> void:
	if _has_editor_setting(editor_settings, LEGACY_VISIBLE):
		var visible_value: Variant = editor_settings.get_setting(LEGACY_VISIBLE)
		if visible_value is bool:
			_config.set_value(SECTION, KEY_VISIBLE, visible_value)
	if _has_editor_setting(editor_settings, LEGACY_DIAGRAM_THEME):
		var theme_value: Variant = editor_settings.get_setting(LEGACY_DIAGRAM_THEME)
		if theme_value is int:
			_config.set_value(SECTION, KEY_DIAGRAM_THEME, maxi(int(theme_value), 0))
	if _has_editor_setting(editor_settings, LEGACY_COOLDOWN):
		_config.set_value(SECTION, KEY_COOLDOWN, _sanitize_cooldown(editor_settings.get_setting(LEGACY_COOLDOWN)))
	if _has_editor_setting(editor_settings, LEGACY_OVERLAY_SIZE):
		var overlay_value: Variant = editor_settings.get_setting(LEGACY_OVERLAY_SIZE)
		if overlay_value is int:
			_config.set_value(SECTION, KEY_OVERLAY_SIZE, clampi(int(overlay_value), 0, OVERLAY_SIZE_IDS.size() - 1))
	var stored := {}
	for action: String in KoharuDiagramKeys.SHORTCUT_PATHS:
		var path: String = KoharuDiagramKeys.SHORTCUT_PATHS[action]
		if not editor_settings.has_shortcut(path):
			continue
		var shortcut: Variant = editor_settings.get_shortcut(path)
		if not shortcut is Shortcut:
			continue
		var binding := {}
		for event: Variant in (shortcut as Shortcut).events:
			if event is InputEventKey:
				binding = KoharuDiagramKeys.event_to_binding(event as InputEventKey)
				break
		stored[action] = binding
	if not stored.is_empty():
		_config.set_value(SECTION, KEY_SHORTCUTS, stored)


func _erase_legacy_editor_settings(editor_settings: Object) -> void:
	for action: String in KoharuDiagramKeys.SHORTCUT_PATHS:
		var path: String = KoharuDiagramKeys.SHORTCUT_PATHS[action]
		if editor_settings.has_shortcut(path):
			editor_settings.remove_shortcut(path)
	for legacy: String in [LEGACY_VISIBLE, LEGACY_DIAGRAM_THEME, LEGACY_COOLDOWN, LEGACY_OVERLAY_SIZE]:
		if _has_editor_setting(editor_settings, legacy):
			editor_settings.erase(legacy)


static func _has_editor_setting(editor_settings: Object, setting_name: String) -> bool:
	return editor_settings.has_setting(setting_name)


# ---------------------------------------------------------------- storage

func _stored_shortcuts() -> Dictionary:
	var value: Variant = _config.get_value(SECTION, KEY_SHORTCUTS, {})
	return value if value is Dictionary else {}


static func _same_binding(a: Dictionary, b: Dictionary) -> bool:
	if a.is_empty() or b.is_empty():
		return false
	return int(a.get("keycode", 0)) == int(b.get("keycode", 0)) \
		and bool(a.get("ctrl", false)) == bool(b.get("ctrl", false)) \
		and bool(a.get("alt", false)) == bool(b.get("alt", false)) \
		and bool(a.get("shift", false)) == bool(b.get("shift", false)) \
		and bool(a.get("meta", false)) == bool(b.get("meta", false))


func _save() -> bool:
	var dir := _path.get_base_dir()
	var dir_error := DirAccess.make_dir_recursive_absolute(dir)
	if dir_error != OK and dir_error != ERR_ALREADY_EXISTS:
		push_warning("KoharuSettings: 无法创建设置目录 %s（%s）" % [dir, error_string(dir_error)])
		return false
	var temp_path := _path + ".tmp"
	var save_error := _config.save(temp_path)
	if save_error != OK:
		push_warning("KoharuSettings: 无法写设置临时文件 %s（%s）" % [temp_path, error_string(save_error)])
		return false
	var rename_error := DirAccess.rename_absolute(temp_path, _path)
	if rename_error != OK:
		DirAccess.remove_absolute(temp_path)
		push_warning("KoharuSettings: 无法替换设置文件 %s（%s）" % [_path, error_string(rename_error)])
		return false
	return true


func _load_content() -> void:
	if not FileAccess.file_exists(CONTENT_PATH):
		push_warning("KoharuSettings: 文案文件缺失：%s" % CONTENT_PATH)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONTENT_PATH))
	if parsed is Dictionary:
		_copy = parsed
	else:
		push_warning("KoharuSettings: 文案文件不是合法 JSON 对象：%s" % CONTENT_PATH)
