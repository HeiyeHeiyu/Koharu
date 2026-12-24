@tool
class_name KoharuSettingsPanel
extends Window

## 「小春设置」窗口（用户从「项目 → 工具 → 小春设置…」主动打开的非模态单页窗口）。
## 一页集中所有插件设置：显示/隐藏小春、图示主题、浮层大小、出场冷却、五个快捷键录制、
## 全部恢复默认与只读的记忆存档信息。窗口只负责界面与录制交互，读写与校验交给 [KoharuSettings]；
## 任何设置变化后发 [signal changed]，由插件即时应用到角落、图示与出场预算。

signal changed
signal restart_runtime_requested

const PANEL_SIZE := Vector2i(560, 640)

var _settings: KoharuSettings
var _builder: KoharuDiagramBuilder
var _editor_settings: Object
var _theme_ids: PackedStringArray = PackedStringArray()
var _refreshing: bool = false
var _recording_action: String = ""

var _show_check: CheckBox
var _theme_option: OptionButton
var _overlay_option: OptionButton
var _cooldown_spin: SpinBox
var _shortcut_buttons: Dictionary = {}
var _feedback: Label
var _reset_button: Button
var _notes_label: Label
var _opencode_check: CheckBox
var _opencode_status: Label
var _opencode_session: Label
var _opencode_detail: Label
var _opencode_timeout: SpinBox
var _opencode_notice: Label
var _restart_button: Button


func _init() -> void:
	exclusive = false
	transient = true
	unresizable = false
	min_size = Vector2i(440, 360)
	visible = false
	visibility_changed.connect(_on_visibility_changed)


func setup(settings: KoharuSettings, builder: KoharuDiagramBuilder, editor_settings: Object = null, editor_theme: Theme = null) -> void:
	_settings = settings
	_builder = builder
	_editor_settings = editor_settings
	_theme_ids = _builder.theme_ids()
	title = _settings.copy("title")
	_build_ui(editor_theme)
	refresh()


## 重新从 [KoharuSettings] 读入当前值（不触发 changed）。
func refresh() -> void:
	if _settings == null or _show_check == null:
		return
	_refreshing = true
	_show_check.button_pressed = _settings.is_character_visible()
	_theme_option.select(_settings.diagram_theme_index(_theme_ids))
	_overlay_option.select(_settings.overlay_size_index())
	_cooldown_spin.value = _settings.cooldown_seconds()
	_opencode_check.button_pressed = _settings.is_opencode_enabled()
	_opencode_timeout.value = float(_settings.request_timeout_ms()) / 1000.0
	for action: String in KoharuDiagramKeys.ACTIONS:
		_update_shortcut_button(action)
	_refreshing = false


func set_notes_text(text: String) -> void:
	if _notes_label != null:
		_notes_label.text = text


## 由插件填入本地运行时的连接状态、当前项目会话与旁注（未启用 / 连接中 / 已连接 / 未就绪 /
## 未安装运行时等）；`session_text` 留空显示「无」；仅在运行时反复退出停手时显示「重启运行时」。
func set_opencode_status(status_text: String, detail_text: String = "", show_restart: bool = false, session_text: String = "") -> void:
	if _opencode_status != null:
		_opencode_status.text = status_text
	if _opencode_session != null:
		_opencode_session.text = session_text if not session_text.is_empty() else _settings.copy("opencode_session_none")
	if _opencode_detail != null:
		_opencode_detail.text = detail_text
		_opencode_detail.visible = not detail_text.is_empty()
	if _restart_button != null:
		_restart_button.visible = show_restart


## 是否处于快捷键录制态（录制期间插件应让出全局快捷键，避免同一次按键既录制又触发动作）。
func is_recording() -> bool:
	return not _recording_action.is_empty()


## 进入某个动作的快捷键录制态（再点一次同一按钮或按 Esc 取消）。
func begin_recording(action: String) -> void:
	if _settings == null:
		return
	if _recording_action == action:
		_recording_action = ""
		_set_feedback(_settings.copy("record_cancelled"))
		refresh()
		return
	_recording_action = action
	_set_feedback("")
	refresh()


## 录制态下处理一次按键：Esc 取消；Backspace/Delete 清除停用；其余组合键保存。
## 与小春其它动作重复则拒绝并提示；与 Godot 内置快捷键重复允许并提示。返回是否消费该按键。
func handle_record_key(key_event: InputEventKey) -> bool:
	if _recording_action.is_empty():
		return false
	var action := _recording_action
	var plain := not key_event.ctrl_pressed and not key_event.alt_pressed and not key_event.shift_pressed and not key_event.meta_pressed
	if plain and key_event.keycode == KEY_ESCAPE:
		_recording_action = ""
		_set_feedback(_settings.copy("record_cancelled"))
		refresh()
		return true
	if plain and (key_event.keycode == KEY_BACKSPACE or key_event.keycode == KEY_DELETE):
		_settings.set_shortcut_binding(action, {})
		_recording_action = ""
		_set_feedback(_settings.copy("shortcut_cleared"))
		refresh()
		changed.emit()
		return true
	var binding := KoharuDiagramKeys.event_to_binding(key_event)
	var conflict := _settings.conflicting_action(action, binding)
	if not conflict.is_empty():
		_recording_action = ""
		_set_feedback(_settings.copy("shortcut_duplicate").replace("{action}", _action_label(conflict)))
		refresh()
		return true
	_settings.set_shortcut_binding(action, binding)
	_recording_action = ""
	var builtin := KoharuSettings.builtin_conflict(_editor_settings, binding)
	if not builtin.is_empty():
		_set_feedback(_settings.copy("shortcut_builtin_conflict").replace("{path}", builtin))
	else:
		_set_feedback(_settings.copy("shortcut_saved"))
	refresh()
	changed.emit()
	return true


## 窗口被关闭 / 隐藏时取消未完成的录制，避免重开时仍停留在录制态。
func _on_visibility_changed() -> void:
	if not visible and not _recording_action.is_empty():
		_recording_action = ""
		refresh()


func _input(event: InputEvent) -> void:
	if _recording_action.is_empty() or not visible:
		return
	if not event is InputEventKey:
		return
	var key_event := event as InputEventKey
	if not key_event.pressed or key_event.echo:
		return
	if handle_record_key(key_event):
		get_viewport().set_input_as_handled()


func _build_ui(editor_theme: Theme) -> void:
	var root := MarginContainer.new()
	root.name = "Root"
	if editor_theme != null:
		root.theme = editor_theme
	for side: String in ["left", "right", "top", "bottom"]:
		root.add_theme_constant_override("margin_" + side, 16)
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var scroll := ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(scroll)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 6)
	scroll.add_child(column)

	column.add_child(_section_label("section_display"))
	_show_check = CheckBox.new()
	_show_check.name = "ShowCharacterCheck"
	_show_check.text = _settings.copy("show_character")
	_show_check.toggled.connect(_on_visible_toggled)
	column.add_child(_show_check)

	column.add_child(_section_label("section_diagram"))
	_theme_option = _option_row(column, "ThemeOption", "diagram_theme", _theme_labels(), _on_theme_selected)
	_overlay_option = _option_row(column, "OverlaySizeOption", "overlay_size", _overlay_labels(), _on_overlay_selected)

	column.add_child(_section_label("section_budget"))
	var cooldown_row := HBoxContainer.new()
	var cooldown_label := Label.new()
	cooldown_label.text = _settings.copy("cooldown")
	cooldown_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cooldown_row.add_child(cooldown_label)
	_cooldown_spin = SpinBox.new()
	_cooldown_spin.name = "CooldownSpin"
	_cooldown_spin.min_value = KoharuSettings.COOLDOWN_MIN
	_cooldown_spin.max_value = KoharuSettings.COOLDOWN_MAX
	_cooldown_spin.step = 0.1
	_cooldown_spin.rounded = false
	_cooldown_spin.custom_arrow_step = 1.0
	_cooldown_spin.custom_arrow_round = true
	_cooldown_spin.allow_greater = false
	_cooldown_spin.custom_minimum_size = Vector2(130.0, 0.0)
	_cooldown_spin.value_changed.connect(_on_cooldown_changed)
	cooldown_row.add_child(_cooldown_spin)
	column.add_child(cooldown_row)

	column.add_child(_section_label("section_shortcuts"))
	for action: String in KoharuDiagramKeys.ACTIONS:
		var row := HBoxContainer.new()
		var label := Label.new()
		label.text = _action_label(action)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		var button := Button.new()
		button.name = "Shortcut_" + action
		button.custom_minimum_size = Vector2(190.0, 0.0)
		button.pressed.connect(begin_recording.bind(action))
		row.add_child(button)
		_shortcut_buttons[action] = button
		column.add_child(row)

	column.add_child(_section_label("section_opencode"))
	_opencode_check = CheckBox.new()
	_opencode_check.name = "OpenCodeCheck"
	_opencode_check.text = _settings.copy("opencode_enable")
	_opencode_check.toggled.connect(_on_opencode_toggled)
	column.add_child(_opencode_check)

	var status_row := HBoxContainer.new()
	var status_caption := Label.new()
	status_caption.text = _settings.copy("opencode_status")
	status_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_row.add_child(status_caption)
	_opencode_status = Label.new()
	_opencode_status.name = "OpenCodeStatus"
	_opencode_status.text = _settings.copy("opencode_status_disabled")
	status_row.add_child(_opencode_status)
	column.add_child(status_row)

	var session_row := HBoxContainer.new()
	var session_caption := Label.new()
	session_caption.text = _settings.copy("opencode_session")
	session_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	session_row.add_child(session_caption)
	_opencode_session = Label.new()
	_opencode_session.name = "OpenCodeSession"
	_opencode_session.text = _settings.copy("opencode_session_none")
	session_row.add_child(_opencode_session)
	column.add_child(session_row)

	_opencode_detail = Label.new()
	_opencode_detail.name = "OpenCodeDetail"
	_opencode_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_opencode_detail.visible = false
	column.add_child(_opencode_detail)

	var timeout_row := HBoxContainer.new()
	var timeout_label := Label.new()
	timeout_label.text = _settings.copy("opencode_timeout")
	timeout_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	timeout_row.add_child(timeout_label)
	_opencode_timeout = SpinBox.new()
	_opencode_timeout.name = "OpenCodeTimeoutSpin"
	_opencode_timeout.min_value = float(KoharuSettings.REQUEST_TIMEOUT_MIN_MS) / 1000.0
	_opencode_timeout.max_value = float(KoharuSettings.REQUEST_TIMEOUT_MAX_MS) / 1000.0
	_opencode_timeout.step = 1.0
	_opencode_timeout.rounded = true
	_opencode_timeout.allow_greater = false
	_opencode_timeout.custom_minimum_size = Vector2(130.0, 0.0)
	_opencode_timeout.value_changed.connect(_on_opencode_timeout_changed)
	timeout_row.add_child(_opencode_timeout)
	column.add_child(timeout_row)

	_restart_button = Button.new()
	_restart_button.name = "RestartRuntimeButton"
	_restart_button.text = _settings.copy("restart_runtime")
	_restart_button.visible = false
	_restart_button.pressed.connect(_on_restart_pressed)
	column.add_child(_restart_button)

	_opencode_notice = Label.new()
	_opencode_notice.name = "OpenCodeNotice"
	_opencode_notice.text = _settings.copy("opencode_data_notice")
	_opencode_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_opencode_notice)

	_feedback = Label.new()
	_feedback.name = "Feedback"
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_feedback)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(spacer)
	_reset_button = Button.new()
	_reset_button.name = "ResetButton"
	_reset_button.text = _settings.copy("reset_all")
	_reset_button.pressed.connect(_on_reset_pressed)
	column.add_child(_reset_button)
	_notes_label = Label.new()
	_notes_label.name = "NotesSummary"
	_notes_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_notes_label)


func _section_label(copy_key: String) -> Label:
	var label := Label.new()
	label.text = _settings.copy(copy_key)
	return label


func _option_row(parent: Control, node_name: String, copy_key: String, items: PackedStringArray, handler: Callable) -> OptionButton:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = _settings.copy(copy_key)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var option := OptionButton.new()
	option.name = node_name
	option.custom_minimum_size = Vector2(190.0, 0.0)
	for i in items.size():
		option.add_item(items[i], i)
	option.item_selected.connect(handler)
	row.add_child(option)
	parent.add_child(row)
	return option


func _theme_labels() -> PackedStringArray:
	var labels := PackedStringArray()
	for theme_id: String in _theme_ids:
		labels.append(_builder.theme_label(theme_id))
	return labels


func _overlay_labels() -> PackedStringArray:
	var labels_by_id: Dictionary = _builder.overlay_size_labels()
	var labels := PackedStringArray()
	for id: String in KoharuSettings.OVERLAY_SIZE_IDS:
		labels.append(str(labels_by_id.get(id, id)))
	return labels


func _action_label(action: String) -> String:
	# #73 契约：找功能动作名在 settings.json 的 shortcut_finder，其余动作名在 diagram_templates.json 的 shortcuts。
	if action == KoharuDiagramKeys.ACTION_FINDER:
		return _settings.copy("shortcut_finder")
	return str(_builder.shortcut_labels().get(action, action))


func _update_shortcut_button(action: String) -> void:
	var button: Button = _shortcut_buttons.get(action)
	if button == null:
		return
	if action == _recording_action:
		button.text = _settings.copy("record_prompt")
	elif _settings.shortcut_is_disabled(action):
		button.text = _settings.copy("shortcut_disabled")
	else:
		button.text = _settings.shortcut_label(action)


func _set_feedback(text: String) -> void:
	if _feedback != null:
		_feedback.text = text


func _on_visible_toggled(pressed: bool) -> void:
	if _refreshing or _settings == null:
		return
	_settings.set_character_visible(pressed)
	changed.emit()


func _on_theme_selected(index: int) -> void:
	if _refreshing or _settings == null:
		return
	_settings.set_diagram_theme_index(index)
	changed.emit()


func _on_overlay_selected(index: int) -> void:
	if _refreshing or _settings == null:
		return
	_settings.set_overlay_size_index(index)
	changed.emit()


func _on_cooldown_changed(value: float) -> void:
	if _refreshing or _settings == null:
		return
	_settings.set_cooldown_seconds(value)
	changed.emit()


func _on_opencode_toggled(pressed: bool) -> void:
	if _refreshing or _settings == null:
		return
	_settings.set_opencode_enabled(pressed)
	changed.emit()


func _on_opencode_timeout_changed(value: float) -> void:
	if _refreshing or _settings == null:
		return
	_settings.set_request_timeout_ms(int(round(value * 1000.0)))
	changed.emit()


func _on_restart_pressed() -> void:
	restart_runtime_requested.emit()


func _on_reset_pressed() -> void:
	if _settings == null:
		return
	_settings.reset_defaults()
	_recording_action = ""
	_set_feedback(_settings.copy("reset_done"))
	refresh()
	changed.emit()
