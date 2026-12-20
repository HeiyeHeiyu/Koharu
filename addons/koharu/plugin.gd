@tool
extends EditorPlugin

## Koharu（小春）编辑器插件入口（薄前端）。
##
## 启用后：读取编辑器主题 token 与角色资源包（本机用户数据目录优先，其次内置
## 占位包），在 `EditorInterface.get_base_control()` 的右下角挂上 [KoharuCorner]，
## 并通过 [KoharuErrorBridge]（Logger）捕获编辑器进程内 error 级错误：
## - 命中出场预算时小春轻动一下并在角落露出第一拍短句（不自动展开图示）；图示展开期间
##   来了新报错不打断当前节拍，只在角落标「有新报错」，收起后按冷却重新评估；
## - 按快捷键（默认 Ctrl+Alt+K，可在编辑器设置 → 快捷键 → koharu 改）在报错行旁展开 4 拍图示
##   （主题由编辑器设置 `koharu/diagram_theme` 选择：便签 / 漫画 / 对照，默认便签并记住选择；
##   冷却 `koharu/cooldown_seconds` 默认 60 秒；`koharu/character_visible` 显示/隐藏小春），
##   空格/点击下一拍，Ctrl+Alt+P 自动播放或暂停，R 重播，Esc 收起；定位不到报错行时退到角落小春旁；
##   图示里「✎ 记下这个疑惑」把当前锚点/主题/节拍写成一条记忆锚点，落盘到用户编辑器
##   数据目录的 `koharu/notes.json`（[KoharuNotesStore]，不写项目目录），成功后视图切「✓ 已记下」，
##   收起时角落文案显示「已记下 N 条」。
## 停用时：移除 Logger 钩子、移除图示与角落控件、断开设置监听，不留残留（设置与快捷键保留）。

const SETTING_VISIBLE := "koharu/character_visible"
const DEFAULT_VISIBLE := true
const SETTING_DIAGRAM_THEME := "koharu/diagram_theme"
const DEFAULT_DIAGRAM_THEME := KoharuDiagramBuilder.DEFAULT_THEME
const SETTING_COOLDOWN := "koharu/cooldown_seconds"
const DEFAULT_COOLDOWN_SECONDS := KoharuPresenceBudget.DEFAULT_COOLDOWN_SECONDS
const COOLDOWN_HINT := "0,600,1,or_greater"
const SETTING_OVERLAY_SIZE := "koharu/overlay_size"
const OVERLAY_SIZE_IDS := ["follow", "small", "normal", "large"]
const DEFAULT_OVERLAY_SIZE := "follow"
const OVERLAY_SIZE_MULTIPLIERS := {"follow": 1.0, "small": 0.9, "normal": 1.0, "large": 1.15}

const EDITOR_BASE_KEY := "interface/theme/base_color"
const EDITOR_ACCENT_KEY := "interface/theme/accent_color"

var _corner: KoharuCorner
var _pack: KoharuCharacterPack
var _settings: EditorSettings

var _bridge: KoharuErrorBridge
var _responder: KoharuErrorResponder

var _diagram_builder: KoharuDiagramBuilder
var _notes_store: KoharuNotesStore
var _diagram: KoharuDiagramView
var _diagram_base: Control
var _diagram_loaded_key: String = ""
var _last_anchor: Dictionary = {}


func _enter_tree() -> void:
	_settings = EditorInterface.get_editor_settings()
	if _settings == null:
		push_warning("Koharu: 编辑器设置不可用，跳过插件启动")
		return
	_diagram_builder = KoharuDiagramBuilder.new()
	_notes_store = KoharuNotesStore.new(_editor_data_dir())
	_ensure_visible_setting()
	_ensure_diagram_theme_setting()
	_ensure_cooldown_setting()
	_ensure_overlay_size_setting()
	_ensure_shortcut_settings()
	_start_error_capture()
	_mount_corner()
	if not _settings.settings_changed.is_connected(_on_settings_changed):
		_settings.settings_changed.connect(_on_settings_changed)


func _exit_tree() -> void:
	_stop_error_capture()
	if _settings != null and _settings.settings_changed.is_connected(_on_settings_changed):
		_settings.settings_changed.disconnect(_on_settings_changed)
	_settings = null
	_unmount_diagram()
	_unmount_corner()
	_diagram_builder = null
	_notes_store = null
	_last_anchor = {}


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


## 编辑器设置里的图示主题选择：`koharu/diagram_theme` 存的是主题下拉的序号，
## 对应 `available`（[method KoharuDiagramBuilder.theme_ids]）里的位置。
## 缺省、越界或非整数一律回退默认（便签）。
static func diagram_theme(settings: Object, available: PackedStringArray) -> String:
	if settings == null:
		return DEFAULT_DIAGRAM_THEME
	var value: Variant = _read_setting(settings, SETTING_DIAGRAM_THEME)
	if value is int:
		var index := int(value)
		if index >= 0 and index < available.size():
			return available[index]
	return DEFAULT_DIAGRAM_THEME


## 出场冷却时长（秒）：`koharu/cooldown_seconds`，缺省/非法/非有限值回退默认 60 秒，负数按 0。
static func cooldown_seconds(settings: Object) -> float:
	if settings == null:
		return DEFAULT_COOLDOWN_SECONDS
	var value: Variant = _read_setting(settings, SETTING_COOLDOWN)
	if not (value is int or value is float):
		return DEFAULT_COOLDOWN_SECONDS
	var seconds := float(value)
	if not is_finite(seconds):
		return DEFAULT_COOLDOWN_SECONDS
	return maxf(seconds, 0.0)


## 编辑器设置里的浮层大小档位（序号 → id）；缺省、越界或非整数回退默认「跟随编辑器」。
static func overlay_size_id(settings: Object) -> String:
	if settings == null:
		return DEFAULT_OVERLAY_SIZE
	var value: Variant = _read_setting(settings, SETTING_OVERLAY_SIZE)
	if value is int:
		var index := int(value)
		if index >= 0 and index < OVERLAY_SIZE_IDS.size():
			return OVERLAY_SIZE_IDS[index]
	return DEFAULT_OVERLAY_SIZE


## 浮层视觉缩放 = 编辑器显示缩放 × 档位倍率；非正 / 非有限的编辑器缩放回退 1.0，未知档位按 1.0。
static func overlay_scale(editor_scale: float, tier: String = DEFAULT_OVERLAY_SIZE) -> float:
	var safe := editor_scale if is_finite(editor_scale) and editor_scale > 0.0 else 1.0
	return safe * float(OVERLAY_SIZE_MULTIPLIERS.get(tier, 1.0))


static func _read_setting(settings: Object, setting_name: String) -> Variant:
	if not settings.has_setting(setting_name):
		return null
	return settings.get_setting(setting_name)


func _ensure_visible_setting() -> void:
	if not _settings.has_setting(SETTING_VISIBLE):
		_settings.set_initial_value(SETTING_VISIBLE, DEFAULT_VISIBLE, true)
		_settings.set_setting(SETTING_VISIBLE, DEFAULT_VISIBLE)
	_settings.add_property_info({"name": SETTING_VISIBLE, "type": TYPE_BOOL})


## 图示主题下拉：选项顺序 = [method KoharuDiagramBuilder.theme_ids]，标签取自内容数据。
## 每次启动都重挂 property info，重启后编辑器设置里仍显示为下拉（便签 / 漫画 / 对照）。
## 选项按模板主题列表顺序存序号：新增主题请追加在模板 `themes` 末尾，已存的选择才不漂移。
func _ensure_diagram_theme_setting() -> void:
	if _settings == null or _diagram_builder == null:
		return
	var ids := _diagram_builder.theme_ids()
	var default_index := maxi(ids.find(DEFAULT_DIAGRAM_THEME), 0)
	var labels := PackedStringArray()
	for theme_id: String in ids:
		labels.append(_diagram_builder.theme_label(theme_id))
	_ensure_enum_setting(SETTING_DIAGRAM_THEME, default_index, labels)


## 注册一个整型下拉设置：保留已有值、补默认值与下拉标签。
func _ensure_enum_setting(setting_name: String, default_index: int, labels: PackedStringArray) -> void:
	if not _settings.has_setting(setting_name):
		_settings.set_initial_value(setting_name, default_index, true)
		_settings.set_setting(setting_name, default_index)
	else:
		_settings.set_initial_value(setting_name, default_index, false)
	_settings.add_property_info({
		"name": setting_name,
		"type": TYPE_INT,
		"hint": PROPERTY_HINT_ENUM,
		"hint_string": ",".join(labels),
	})


func _diagram_theme_id() -> String:
	if _diagram_builder == null:
		return DEFAULT_DIAGRAM_THEME
	return diagram_theme(_settings, _diagram_builder.theme_ids())


## 出场冷却设置：`koharu/cooldown_seconds`（秒，0–600 滑条，可输入更大值）。
func _ensure_cooldown_setting() -> void:
	if _settings == null:
		return
	if not _settings.has_setting(SETTING_COOLDOWN):
		_settings.set_initial_value(SETTING_COOLDOWN, DEFAULT_COOLDOWN_SECONDS, true)
		_settings.set_setting(SETTING_COOLDOWN, DEFAULT_COOLDOWN_SECONDS)
	else:
		_settings.set_initial_value(SETTING_COOLDOWN, DEFAULT_COOLDOWN_SECONDS, false)
	_settings.add_property_info({
		"name": SETTING_COOLDOWN,
		"type": TYPE_FLOAT,
		"hint": PROPERTY_HINT_RANGE,
		"hint_string": COOLDOWN_HINT,
	})


## 浮层大小档位：`koharu/overlay_size` 存序号（对应 OVERLAY_SIZE_IDS），标签来自内容数据。
func _ensure_overlay_size_setting() -> void:
	if _settings == null or _diagram_builder == null:
		return
	var default_index := maxi(OVERLAY_SIZE_IDS.find(DEFAULT_OVERLAY_SIZE), 0)
	var labels: Dictionary = _diagram_builder.overlay_size_labels()
	var hint_labels := PackedStringArray()
	for id: String in OVERLAY_SIZE_IDS:
		hint_labels.append(str(labels.get(id, id)))
	_ensure_enum_setting(SETTING_OVERLAY_SIZE, default_index, hint_labels)


## 把图示快捷键注册进编辑器设置（设置 → 快捷键 → koharu 分组，显示名来自内容数据），
## 用户可改并持久化；已存在的注册不覆盖（保留用户改过的键位），只补上显示名。
func _ensure_shortcut_settings() -> void:
	if _settings == null:
		return
	var labels: Dictionary = _diagram_builder.shortcut_labels() if _diagram_builder != null else {}
	for action: String in KoharuDiagramKeys.SHORTCUT_PATHS:
		var path: String = KoharuDiagramKeys.SHORTCUT_PATHS[action]
		var shortcut: Shortcut = null
		if _settings.has_shortcut(path):
			var existing: Variant = _settings.get_shortcut(path)
			if existing is Shortcut:
				shortcut = existing
		else:
			shortcut = Shortcut.new()
			shortcut.events = KoharuDiagramKeys.default_events(action)
			_settings.add_shortcut(path, shortcut)
		if shortcut != null:
			shortcut.resource_name = str(labels.get(action, action))


## 当前生效的图示快捷键绑定（动作 → InputEventKey 数组）；每次按键实时读编辑器设置，
## 用户在快捷键页改完立刻生效。已注册但被清空的事件数组会原样带出（该动作停用，不回退默认）。
func _diagram_bindings() -> Dictionary:
	var bindings := {}
	if _settings == null:
		return bindings
	for action: String in KoharuDiagramKeys.SHORTCUT_PATHS:
		var shortcut: Variant = _settings.get_shortcut(KoharuDiagramKeys.SHORTCUT_PATHS[action])
		if not shortcut is Shortcut:
			continue
		var events: Array = []
		for binding: Variant in (shortcut as Shortcut).events:
			if binding is InputEventKey:
				events.append(binding)
		bindings[action] = events
	return bindings


static func _editor_data_dir() -> String:
	var editor_paths := EditorInterface.get_editor_paths()
	return editor_paths.get_data_dir() if editor_paths != null else OS.get_user_data_dir()


func _mount_corner() -> void:
	if _corner != null and is_instance_valid(_corner):
		return
	var base_control := EditorInterface.get_base_control()
	if base_control == null:
		push_warning("Koharu: 编辑器基础控件不可用，无法挂载角落角色")
		return
	_pack = KoharuCharacterPackLoader.resolve(_editor_data_dir())
	if _pack == null:
		return
	_corner = KoharuCorner.new()
	_corner.name = "KoharuCorner"
	base_control.add_child(_corner)
	_corner.setup(_pack, derive_theme(_settings, _pack.theme_token_overrides), _font_names(), _overlay_ui_scale())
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


func _font_names() -> PackedStringArray:
	if _responder != null:
		return _responder.classifier.first_beat_font_names()
	return PackedStringArray()


func _start_error_capture() -> void:
	if _bridge != null:
		return
	_responder = KoharuErrorResponder.new(KoharuErrorClassifier.new(), KoharuPresenceBudget.new(cooldown_seconds(_settings)))
	_responder.first_beat_triggered.connect(_on_first_beat_triggered)
	_responder.new_error_marked.connect(_on_new_error_marked)
	_bridge = KoharuErrorBridge.new()
	OS.add_logger(_bridge)
	set_process(true)


func _stop_error_capture() -> void:
	set_process(false)
	if _responder != null:
		if _responder.first_beat_triggered.is_connected(_on_first_beat_triggered):
			_responder.first_beat_triggered.disconnect(_on_first_beat_triggered)
		if _responder.new_error_marked.is_connected(_on_new_error_marked):
			_responder.new_error_marked.disconnect(_on_new_error_marked)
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
	var diagram_open := _diagram != null and is_instance_valid(_diagram) and _diagram.visible
	var now := _now_seconds()
	for raw_event: Dictionary in events:
		if diagram_open:
			# 图示展开期间不打断当前节拍：新报错记为待定，收起后再按冷却重新评估。
			_responder.defer_raw_event(raw_event)
		else:
			_responder.handle_raw_event(raw_event, now)


func _on_first_beat_triggered(anchor: Dictionary) -> void:
	if not _can_present_first_beat() or _responder == null:
		return
	if _diagram != null and is_instance_valid(_diagram) and _diagram.visible:
		# 图示展开时新报错先走 defer_raw_event，不打断当前节拍；这里只兜底不覆盖当前图示。
		return
	_last_anchor = anchor.duplicate(true)
	# 新报错命中第一拍：旧图示缓存作废，下次展开从第 1 拍重新讲这条报错。
	_diagram_loaded_key = ""
	_corner.present_first_beat(_responder.first_beat_text(), _responder.first_beat_duration())


## 图示展开期间来了新报错：只在角落标「有新报错」，不动当前图示与节拍。
func _on_new_error_marked() -> void:
	if not _can_present_first_beat() or _responder == null:
		return
	_corner.show_new_error_marker(_responder.classifier.new_error_marker_text())


func _can_present_first_beat() -> bool:
	return _corner != null and is_instance_valid(_corner) and not _corner.is_hidden()


func _input(event: InputEvent) -> void:
	if not event is InputEventKey or _settings == null:
		return
	var diagram_open := _diagram != null and is_instance_valid(_diagram) and _diagram.visible
	var action := KoharuDiagramKeys.action_for_bindings(event, diagram_open, _diagram_bindings())
	match action:
		KoharuDiagramKeys.ACTION_TOGGLE:
			if _last_anchor.is_empty():
				return
			_toggle_diagram()
			get_viewport().set_input_as_handled()
		KoharuDiagramKeys.ACTION_NEXT:
			_diagram.next_beat()
			get_viewport().set_input_as_handled()
		KoharuDiagramKeys.ACTION_REPLAY:
			_diagram.replay()
			get_viewport().set_input_as_handled()
		KoharuDiagramKeys.ACTION_AUTO:
			_diagram.toggle_auto()
			get_viewport().set_input_as_handled()
		KoharuDiagramKeys.ACTION_COLLAPSE:
			_collapse_diagram()
			get_viewport().set_input_as_handled()


func _toggle_diagram() -> void:
	if _diagram != null and is_instance_valid(_diagram) and _diagram.visible:
		_collapse_diagram()
	else:
		_open_diagram()


func _ensure_diagram_view() -> KoharuDiagramView:
	if _diagram != null and is_instance_valid(_diagram):
		return _diagram
	var base_control := EditorInterface.get_base_control()
	if base_control == null:
		return null
	var theme := derive_theme(_settings, _pack.theme_token_overrides if _pack != null else {})
	_diagram = KoharuDiagramView.new()
	_diagram.name = "KoharuDiagram"
	_diagram.visible = false
	_diagram_base = base_control
	base_control.add_child(_diagram)
	_diagram.setup(theme, _font_names())
	_diagram.set_ui_scale(_overlay_ui_scale())
	_diagram.collapse_requested.connect(_collapse_diagram)
	_diagram.note_requested.connect(_on_note_requested)
	if not _diagram_base.resized.is_connected(_on_editor_resized):
		_diagram_base.resized.connect(_on_editor_resized)
	return _diagram


## 视图请求记下当前疑惑：把锚点快照 + 主题 + 节拍 + 项目上下文交给存档层原子落盘；
## 只有写成功（或同一条已存在）才切到「✓ 已记下」，失败保持可重试；去重由 store 负责。
func _on_note_requested() -> void:
	if _diagram == null or not is_instance_valid(_diagram) or _diagram_builder == null or _notes_store == null:
		return
	if _last_anchor.is_empty():
		return
	var output := _diagram_builder.build_output(_last_anchor, _diagram_theme_id())
	var payload: Variant = output.get("payload")
	if not payload is Dictionary:
		return
	var payload_dict: Dictionary = payload
	var theme_id := str(payload_dict.get("theme", ""))
	var raw_beats: Variant = payload_dict.get("beats", [])
	var beats: Array = raw_beats if raw_beats is Array else []
	var record := _notes_store.add_memory_anchor(
		_last_anchor,
		theme_id,
		beats,
		KoharuNotesStore.project_context())
	if record.is_empty():
		return
	_diagram.mark_noted()


func _open_diagram() -> void:
	if _last_anchor.is_empty() or _settings == null or _diagram_builder == null:
		return
	if not is_character_visible(_settings):
		return
	var view := _ensure_diagram_view()
	if view == null:
		return
	var theme_id := _diagram_theme_id()
	if _diagram_loaded_key != _diagram_cache_key(theme_id):
		_reload_diagram(view, theme_id, -1)
	else:
		# 缓存命中也要重新落点：收起期间可能改过浮层大小或编辑器窗口尺寸。
		_position_diagram()
	view.open()
	if _corner != null and is_instance_valid(_corner):
		_corner.clear_corner_message()


func _load_diagram_output(view: KoharuDiagramView, theme_id: String) -> void:
	if _diagram_builder == null:
		return
	var output := _diagram_builder.build_output(_last_anchor, theme_id)
	var resolved := str(output["payload"]["theme"])
	view.load_output(
		output,
		_diagram_builder.kickers(resolved),
		_diagram_builder.controls(resolved),
		_diagram_builder.beat_labels(_last_anchor, resolved))


## 图示内容缓存键 = 锚点引用 + 主题；任一变化都要重建并重新落点。
func _diagram_cache_key(theme_id: String) -> String:
	return "%s|%s" % [KoharuDiagramBuilder.anchor_ref_for(_last_anchor), theme_id]


func _reload_diagram(view: KoharuDiagramView, theme_id: String, keep_beat: int) -> void:
	_load_diagram_output(view, theme_id)
	if keep_beat > 0:
		view.go_to_beat(keep_beat)
	_diagram_loaded_key = _diagram_cache_key(theme_id)
	_position_diagram()


## 图示展开期间设置变了：主题切换时按新主题重建（保留当前拍）并重新落点；
## 其他设置（如编辑器深浅主题）只重新落点。
func _refresh_open_diagram() -> void:
	if _diagram == null or not is_instance_valid(_diagram) or not _diagram.visible or _diagram_builder == null:
		return
	var theme_id := _diagram_theme_id()
	if _diagram_loaded_key != _diagram_cache_key(theme_id):
		_reload_diagram(_diagram, theme_id, _diagram.beat_index())
	else:
		_position_diagram()


func _collapse_diagram() -> void:
	if _diagram != null and is_instance_valid(_diagram):
		_diagram.close()
	if _corner != null and is_instance_valid(_corner):
		_corner.clear_new_error_marker()
	# 收起后按当前冷却重新评估展开期间攒下的新报错；被冷却压下的不触发。
	# 小春被隐藏时直接丢弃待定报错（不补放旧内容、不占预算）。
	var admitted := 0
	if _responder != null:
		if _can_present_first_beat():
			admitted = _responder.reconsider_pending(_now_seconds())
		else:
			_responder.discard_pending()
	if admitted > 0:
		# 新报错通过冷却并触发了第一拍，角落已换成第一拍短句，不再覆盖成收起句。
		return
	if _corner != null and is_instance_valid(_corner) and not _corner.is_hidden() and _responder != null:
		# 条数只问存档层（状态单一主人），插件不另存计数。
		var count := _notes_store.count_for_project(KoharuNotesStore.project_context()) if _notes_store != null else 0
		var message := _responder.classifier.collapsed_noted_message(count) if count > 0 else _responder.classifier.collapsed_message()
		if not message.is_empty():
			_corner.set_corner_message(message)


func _position_diagram() -> void:
	if _diagram == null or not is_instance_valid(_diagram):
		return
	var base_control := EditorInterface.get_base_control()
	if base_control == null:
		return
	var location := KoharuScriptLineLocator.locate(_last_anchor, base_control)
	var bounds := Rect2(Vector2.ZERO, base_control.size)
	var line_area: Rect2 = location.get("editor_rect", Rect2())
	var placement := KoharuDiagramPlacement.place(
		_diagram.get_diagram_size(),
		bool(location.get("found", false)),
		location.get("rect", Rect2()),
		_corner_rect_in_base(base_control),
		bounds,
		KoharuDiagramPlacement.GAP,
		KoharuDiagramPlacement.MARGIN,
		line_area)
	var rect: Rect2 = placement["rect"]
	var side := str(placement["side"])
	_diagram.size = _diagram.get_diagram_size()
	_diagram.position = rect.position
	_diagram.set_placement_side(side)
	if bool(location.get("found", false)):
		var line_rect: Rect2 = location.get("rect", Rect2())
		_diagram.set_anchor_pointer(_anchor_pointer_in_view(line_rect, rect, side), true)
	else:
		_diagram.set_anchor_pointer(Vector2.ZERO, false)


## 报错行在视图本地坐标里的箭头落点。
static func _anchor_pointer_in_view(line_rect: Rect2, view_rect: Rect2, side: String) -> Vector2:
	match side:
		"right":
			return Vector2(line_rect.end.x - view_rect.position.x, line_rect.position.y + line_rect.size.y * 0.5 - view_rect.position.y)
		"left":
			return Vector2(line_rect.position.x - view_rect.position.x, line_rect.position.y + line_rect.size.y * 0.5 - view_rect.position.y)
		"below":
			return Vector2(line_rect.position.x + minf(line_rect.size.x, 120.0) * 0.5 - view_rect.position.x, line_rect.end.y - view_rect.position.y)
		"above":
			return Vector2(line_rect.position.x + minf(line_rect.size.x, 120.0) * 0.5 - view_rect.position.x, line_rect.position.y - view_rect.position.y)
	return Vector2.ZERO


func _corner_rect_in_base(base_control: Control) -> Rect2:
	if _corner == null or not is_instance_valid(_corner):
		return Rect2()
	var to_base := base_control.get_global_transform().affine_inverse()
	return to_base * (_corner.get_global_transform() * Rect2(Vector2.ZERO, _corner.size))


func _on_editor_resized() -> void:
	if _diagram != null and is_instance_valid(_diagram) and _diagram.visible:
		_position_diagram()


func _unmount_diagram() -> void:
	if _diagram_base != null and is_instance_valid(_diagram_base):
		if _diagram_base.resized.is_connected(_on_editor_resized):
			_diagram_base.resized.disconnect(_on_editor_resized)
	if _diagram != null:
		if is_instance_valid(_diagram):
			var parent := _diagram.get_parent()
			if parent != null:
				parent.remove_child(_diagram)
			_diagram.queue_free()
		_diagram = null
	_diagram_base = null
	_diagram_loaded_key = ""


static func _now_seconds() -> float:
	return float(Time.get_ticks_msec()) / 1000.0


func _on_settings_changed() -> void:
	if _settings == null:
		return
	if _responder != null:
		_responder.budget.cooldown_seconds = cooldown_seconds(_settings)
	if _pack == null or _corner == null or not is_instance_valid(_corner):
		return
	var theme := derive_theme(_settings, _pack.theme_token_overrides)
	var character_visible := is_character_visible(_settings)
	var ui_scale := _overlay_ui_scale()
	_corner.apply_theme(theme)
	_corner.set_ui_scale(ui_scale)
	_corner.set_hidden(not character_visible)
	if _diagram != null and is_instance_valid(_diagram):
		_diagram.apply_theme(theme)
		_diagram.set_ui_scale(ui_scale)
		if not character_visible and _diagram.visible:
			_collapse_diagram()
		elif _diagram.visible:
			_refresh_open_diagram()


## 浮层视觉缩放：跟随编辑器显示缩放（设置里改显示缩放即时跟随）乘上档位倍率。
func _overlay_ui_scale() -> float:
	return overlay_scale(EditorInterface.get_editor_scale(), overlay_size_id(_settings))
