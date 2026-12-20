@tool
extends EditorPlugin

## Koharu（小春）编辑器插件入口（薄前端）。
##
## 启用后：读取编辑器主题 token 与角色资源包（本机用户数据目录优先，其次内置
## 占位包），在 `EditorInterface.get_base_control()` 的右下角挂上 [KoharuCorner]，
## 并通过 [KoharuErrorBridge]（Logger）捕获编辑器进程内 error 级错误：命中出场
## 预算时小春轻动一下并在角落露出第一拍短句（不自动展开图示）。
## 停用时：移除 Logger 钩子、断开设置监听、移除角落控件与 SubViewport，不留残留。

const SETTING_VISIBLE := "koharu/character_visible"
const DEFAULT_VISIBLE := true

const EDITOR_BASE_KEY := "interface/theme/base_color"
const EDITOR_ACCENT_KEY := "interface/theme/accent_color"

var _corner: KoharuCorner
var _pack: KoharuCharacterPack
var _settings: EditorSettings

var _bridge: KoharuErrorBridge
var _responder: KoharuErrorResponder


func _enter_tree() -> void:
	_settings = EditorInterface.get_editor_settings()
	if _settings == null:
		push_warning("Koharu: 编辑器设置不可用，跳过插件启动")
		return
	_ensure_visible_setting()
	_start_error_capture()
	_mount_corner()
	if not _settings.settings_changed.is_connected(_on_settings_changed):
		_settings.settings_changed.connect(_on_settings_changed)


func _exit_tree() -> void:
	_stop_error_capture()
	if _settings != null and _settings.settings_changed.is_connected(_on_settings_changed):
		_settings.settings_changed.disconnect(_on_settings_changed)
	_settings = null
	_unmount_corner()


## 从编辑器设置派生主题 token；测试可传入带 `has_setting` / `get_setting` 的替身。
## `base_color` 明度决定深/浅套；`base_color` 缺失时用 `accent_color` 明度挑回退底色的深浅。
## 强调色 token 本身按 spec 固定为春芽绿两套值（不跟 `accent_color` 色相走）。
static func derive_theme(settings: Object, overrides: Dictionary = {}) -> KoharuTheme:
	var base := KoharuTheme.FALLBACK_BASE
	var accent := KoharuTheme.FALLBACK_ACCENT
	if settings != null:
		var accent_value: Variant = _read_setting(settings, EDITOR_ACCENT_KEY)
		var accent_present := accent_value is Color
		if accent_present:
			accent = accent_value
		var base_value: Variant = _read_setting(settings, EDITOR_BASE_KEY)
		if base_value is Color:
			base = base_value
		elif accent_present and accent.get_luminance() >= 0.5:
			base = KoharuTheme.FALLBACK_LIGHT_BASE
	return KoharuTheme.derive(base, accent, overrides)


static func is_character_visible(settings: Object) -> bool:
	if settings == null:
		return DEFAULT_VISIBLE
	var value: Variant = _read_setting(settings, SETTING_VISIBLE)
	if value == null:
		return DEFAULT_VISIBLE
	return bool(value)


static func _read_setting(settings: Object, setting_name: String) -> Variant:
	if not settings.has_setting(setting_name):
		return null
	return settings.get_setting(setting_name)


func _ensure_visible_setting() -> void:
	if not _settings.has_setting(SETTING_VISIBLE):
		_settings.set_initial_value(SETTING_VISIBLE, DEFAULT_VISIBLE, true)
		_settings.set_setting(SETTING_VISIBLE, DEFAULT_VISIBLE)
	_settings.add_property_info({"name": SETTING_VISIBLE, "type": TYPE_BOOL})


func _mount_corner() -> void:
	if _corner != null and is_instance_valid(_corner):
		return
	var base_control := EditorInterface.get_base_control()
	if base_control == null:
		push_warning("Koharu: 编辑器基础控件不可用，无法挂载角落角色")
		return
	var editor_paths := EditorInterface.get_editor_paths()
	var data_dir := editor_paths.get_data_dir() if editor_paths != null else OS.get_user_data_dir()
	_pack = KoharuCharacterPackLoader.resolve(data_dir)
	if _pack == null:
		return
	_corner = KoharuCorner.new()
	_corner.name = "KoharuCorner"
	base_control.add_child(_corner)
	var font_names := PackedStringArray()
	if _responder != null:
		font_names = _responder.classifier.first_beat_font_names()
	_corner.setup(_pack, derive_theme(_settings, _pack.theme_token_overrides), font_names)
	_corner.set_hidden(not is_character_visible(_settings))


func _unmount_corner() -> void:
	if _corner != null:
		if is_instance_valid(_corner):
			var parent := _corner.get_parent()
			if parent != null:
				parent.remove_child(_corner)
			_corner.queue_free()
		_corner = null
	_pack = null


func _start_error_capture() -> void:
	if _bridge != null:
		return
	_responder = KoharuErrorResponder.new(KoharuErrorClassifier.new(), KoharuPresenceBudget.new())
	_responder.first_beat_triggered.connect(_on_first_beat_triggered)
	_bridge = KoharuErrorBridge.new()
	OS.add_logger(_bridge)
	set_process(true)


func _stop_error_capture() -> void:
	set_process(false)
	if _responder != null:
		if _responder.first_beat_triggered.is_connected(_on_first_beat_triggered):
			_responder.first_beat_triggered.disconnect(_on_first_beat_triggered)
		_responder = null
	if _bridge != null:
		OS.remove_logger(_bridge)
		_bridge = null


func _process(_delta: float) -> void:
	if _bridge == null or _responder == null:
		return
	var events := _bridge.drain()
	if events.is_empty():
		return
	# 隐藏小春时保持彻底安静：事件直接丢弃，也不占用出场预算。
	if not _can_present_first_beat():
		return
	var now := _now_seconds()
	for raw_event: Dictionary in events:
		_responder.handle_raw_event(raw_event, now)


func _on_first_beat_triggered(_anchor: Dictionary) -> void:
	if not _can_present_first_beat() or _responder == null:
		return
	_corner.present_first_beat(_responder.first_beat_text(), _responder.first_beat_duration())


func _can_present_first_beat() -> bool:
	return _corner != null and is_instance_valid(_corner) and not _corner.is_hidden()


static func _now_seconds() -> float:
	return float(Time.get_ticks_msec()) / 1000.0


func _on_settings_changed() -> void:
	if _settings == null or _pack == null or _corner == null or not is_instance_valid(_corner):
		return
	_corner.apply_theme(derive_theme(_settings, _pack.theme_token_overrides))
	_corner.set_hidden(not is_character_visible(_settings))
