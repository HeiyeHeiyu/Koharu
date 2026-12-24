extends GutTest

const KoharuSettings := preload("res://addons/koharu/core/koharu_settings.gd")
const KoharuDiagramBuilder := preload("res://addons/koharu/core/koharu_diagram_builder.gd")
const KoharuDiagramKeys := preload("res://addons/koharu/core/koharu_diagram_keys.gd")
const KoharuSettingsPanel := preload("res://addons/koharu/ui/koharu_settings_panel.gd")


class FakeEditorSettings:
	extends RefCounted
	func get_shortcut_list() -> PackedStringArray:
		return PackedStringArray(["editor/save_all"])

	func is_shortcut(path: String, event: Object) -> bool:
		return path == "editor/save_all" and event is InputEventKey and (event as InputEventKey).keycode == KEY_S and (event as InputEventKey).ctrl_pressed and (event as InputEventKey).alt_pressed


var _data_dir: String = ""
var _settings: KoharuSettings
var _panel: KoharuSettingsPanel


func before_each() -> void:
	_data_dir = OS.get_temp_dir().path_join("koharu_panel_test_%d_%d" % [OS.get_process_id(), randi()])
	DirAccess.make_dir_recursive_absolute(_data_dir)
	_settings = KoharuSettings.new(_data_dir)
	_panel = KoharuSettingsPanel.new()
	add_child_autofree(_panel)
	_panel.setup(_settings, KoharuDiagramBuilder.new(), FakeEditorSettings.new())


func after_each() -> void:
	var dir := _data_dir.path_join("koharu")
	if DirAccess.dir_exists_absolute(dir):
		for file_name: String in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir.path_join(file_name))
		DirAccess.remove_absolute(dir)
	if DirAccess.dir_exists_absolute(_data_dir):
		DirAccess.remove_absolute(_data_dir)


func _key(keycode: int, ctrl: bool = false, alt: bool = false, shift: bool = false) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.physical_keycode = keycode
	event.ctrl_pressed = ctrl
	event.alt_pressed = alt
	event.shift_pressed = shift
	return event


func _button(action: String) -> Button:
	return _panel.find_child("Shortcut_" + action, true, false) as Button


func _feedback() -> String:
	return (_panel.find_child("Feedback", true, false) as Label).text


func test_panel_shows_current_settings_and_content_labels() -> void:
	assert_eq(_panel.title, "小春设置")
	var check := _panel.find_child("ShowCharacterCheck", true, false) as CheckBox
	assert_not_null(check)
	assert_true(check.button_pressed)
	assert_eq(check.text, "显示小春")
	var theme_option := _panel.find_child("ThemeOption", true, false) as OptionButton
	assert_eq(theme_option.item_count, 3)
	assert_eq(theme_option.get_item_text(0), "便签")
	assert_eq(theme_option.selected, 0)
	var overlay_option := _panel.find_child("OverlaySizeOption", true, false) as OptionButton
	assert_eq(overlay_option.item_count, 4)
	assert_eq(overlay_option.get_item_text(0), "跟随编辑器")
	assert_eq(overlay_option.selected, 0)
	var spin := _panel.find_child("CooldownSpin", true, false) as SpinBox
	assert_almost_eq(spin.value, 60.0, 0.001)
	assert_almost_eq(spin.max_value, 600.0, 0.001)
	assert_false(spin.allow_greater, "cooldown is capped at 600 seconds")
	assert_eq(_button("toggle").text, "Ctrl+Alt+K")
	assert_eq(_button("next").text, "Space")
	assert_eq(_button("auto").text, "Ctrl+Alt+P")
	assert_eq(_button("question").text, "Ctrl+Alt+Q")
	assert_eq(_button("notebook").text, "Ctrl+Alt+N")
	assert_eq((_panel.find_child("ResetButton", true, false) as Button).text, "全部恢复默认")
	_panel.set_notes_text("记忆存档：已记下 2 条 · C:/data/koharu/notes.json")
	assert_eq((_panel.find_child("NotesSummary", true, false) as Label).text, "记忆存档：已记下 2 条 · C:/data/koharu/notes.json")


func test_control_changes_update_settings_and_emit_changed() -> void:
	watch_signals(_panel)
	(_panel.find_child("ShowCharacterCheck", true, false) as CheckBox).button_pressed = false
	assert_false(_settings.is_character_visible(), "visibility checkbox writes through")
	assert_signal_emit_count(_panel, "changed", 1)
	var theme_option := _panel.find_child("ThemeOption", true, false) as OptionButton
	theme_option.select(1)
	theme_option.item_selected.emit(1)
	assert_eq(_settings.diagram_theme_index(PackedStringArray(["note", "comic", "contrast"])), 1)
	var overlay_option := _panel.find_child("OverlaySizeOption", true, false) as OptionButton
	overlay_option.select(3)
	overlay_option.item_selected.emit(3)
	assert_eq(_settings.overlay_size_id(), "large")
	var spin := _panel.find_child("CooldownSpin", true, false) as SpinBox
	spin.value = 15.0
	assert_almost_eq(_settings.cooldown_seconds(), 15.0, 0.001)
	assert_signal_emit_count(_panel, "changed", 4)
	_panel.refresh()
	assert_false((_panel.find_child("ShowCharacterCheck", true, false) as CheckBox).button_pressed)
	assert_eq(theme_option.selected, 1)
	assert_eq(overlay_option.selected, 3)


func test_shortcut_recording_saves_cancels_clears_and_rejects_duplicates() -> void:
	watch_signals(_panel)
	_panel.begin_recording("toggle")
	assert_eq(_button("toggle").text, "请按下新快捷键…")
	assert_true(_panel.handle_record_key(_key(KEY_ESCAPE)), "esc cancels recording")
	assert_eq(_button("toggle").text, "Ctrl+Alt+K")
	assert_eq(_feedback(), "已取消录制")
	_panel.begin_recording("next")
	assert_true(_panel.handle_record_key(_key(KEY_D)))
	assert_eq(_settings.shortcut_label("next"), "D")
	assert_eq(_button("next").text, "D")
	assert_eq(_feedback(), "已保存快捷键")
	assert_signal_emit_count(_panel, "changed", 1)
	_panel.begin_recording("replay")
	assert_true(_panel.handle_record_key(_key(KEY_BACKSPACE)))
	assert_true(_settings.shortcut_is_disabled("replay"))
	assert_eq(_button("replay").text, "已停用")
	assert_eq(_feedback(), "已清除该快捷键（已停用）")
	_panel.begin_recording("auto")
	assert_true(_panel.handle_record_key(_key(KEY_D)), "duplicate combo is rejected")
	assert_eq(_settings.shortcut_label("auto"), "Ctrl+Alt+P", "rejected duplicate keeps the old binding")
	assert_eq(_feedback(), "这个组合键已经绑给「下一拍」了")
	assert_eq(_button("auto").text, "Ctrl+Alt+P")


func test_builtin_conflict_is_allowed_with_warning_and_reset_restores_defaults() -> void:
	watch_signals(_panel)
	_panel.begin_recording("toggle")
	assert_true(_panel.handle_record_key(_key(KEY_S, true, true)))
	assert_eq(_settings.shortcut_label("toggle"), "Ctrl+Alt+S", "builtin conflict is allowed")
	assert_string_contains(_feedback(), "editor/save_all")
	assert_signal_emit_count(_panel, "changed", 1)
	_settings.set_character_visible(false)
	_settings.set_cooldown_seconds(5.0)
	_panel.refresh()
	(_panel.find_child("ResetButton", true, false) as Button).pressed.emit()
	assert_true(_settings.is_character_visible())
	assert_almost_eq(_settings.cooldown_seconds(), 60.0, 0.001)
	assert_eq(_settings.shortcut_label("toggle"), "Ctrl+Alt+K")
	assert_eq(_feedback(), "已恢复默认设置")
	assert_true((_panel.find_child("ShowCharacterCheck", true, false) as CheckBox).button_pressed)


func test_recording_question_and_notebook_shortcuts_persists_and_emits_changed() -> void:
	watch_signals(_panel)
	_panel.begin_recording("question")
	assert_true(_panel.handle_record_key(_key(KEY_W, true, true)), "question shortcut records a modified key")
	assert_eq(_settings.shortcut_label("question"), "Ctrl+Alt+W")
	assert_eq(_button("question").text, "Ctrl+Alt+W")
	_panel.begin_recording("notebook")
	assert_true(_panel.handle_record_key(_key(KEY_B, true, true)), "notebook shortcut records a modified key")
	assert_eq(_settings.shortcut_label("notebook"), "Ctrl+Alt+B")
	assert_eq(_button("notebook").text, "Ctrl+Alt+B")
	assert_signal_emit_count(_panel, "changed", 2)
	var reloaded := KoharuSettings.new(_data_dir)
	assert_eq(reloaded.shortcut_label("question"), "Ctrl+Alt+W", "recorded question shortcut persists")
	assert_eq(reloaded.shortcut_label("notebook"), "Ctrl+Alt+B", "recorded notebook shortcut persists")
	var bindings := reloaded.shortcut_bindings_for_input()
	var question_press := _key(KEY_W, true, true)
	question_press.pressed = true
	var notebook_press := _key(KEY_B, true, true)
	notebook_press.pressed = true
	assert_eq(KoharuDiagramKeys.action_for_bindings(question_press, false, bindings), "question")
	assert_eq(KoharuDiagramKeys.action_for_bindings(notebook_press, true, bindings), "notebook")


func test_closing_the_window_cancels_an_active_recording() -> void:
	_panel.show()
	_panel.begin_recording("toggle")
	assert_true(_panel.is_recording())
	assert_eq(_button("toggle").text, "请按下新快捷键…")
	_panel.hide()
	assert_false(_panel.is_recording(), "hiding the window cancels recording")
	assert_eq(_button("toggle").text, "Ctrl+Alt+K", "shortcut label is restored after closing")
	assert_false(_panel.handle_record_key(_key(KEY_Q)), "keys are no longer captured after closing")


func test_recording_escape_cancels_and_leaves_no_recording_state() -> void:
	_panel.begin_recording("next")
	assert_true(_panel.is_recording())
	_panel.handle_record_key(_key(KEY_ESCAPE))
	assert_false(_panel.is_recording())
	assert_eq(_button("next").text, "Space")


func _opencode_check() -> CheckBox:
	return _panel.find_child("OpenCodeCheck", true, false) as CheckBox


func _opencode_status() -> Label:
	return _panel.find_child("OpenCodeStatus", true, false) as Label


func _opencode_detail() -> Label:
	return _panel.find_child("OpenCodeDetail", true, false) as Label


func _opencode_timeout() -> SpinBox:
	return _panel.find_child("OpenCodeTimeoutSpin", true, false) as SpinBox


func _opencode_notice() -> Label:
	return _panel.find_child("OpenCodeNotice", true, false) as Label


func _restart_button() -> Button:
	return _panel.find_child("RestartRuntimeButton", true, false) as Button


func test_opencode_section_shows_switch_status_timeout_and_data_notice_without_port_field() -> void:
	assert_not_null(_opencode_check())
	assert_false(_opencode_check().button_pressed, "opencode 接入 is off by default")
	assert_eq(_opencode_check().text, "启用 opencode 接入")
	assert_eq(_opencode_status().text, "未启用")
	var session_label := _panel.find_child("OpenCodeSession", true, false) as Label
	assert_not_null(session_label)
	assert_eq(session_label.text, "无")
	assert_almost_eq(_opencode_timeout().value, 60.0, 0.001)
	assert_almost_eq(_opencode_timeout().min_value, 1.0, 0.001)
	assert_almost_eq(_opencode_timeout().max_value, 600.0, 0.001)
	assert_false(_opencode_timeout().allow_greater)
	assert_true(_opencode_notice().text.contains("7 行代码"))
	assert_true(_opencode_notice().text.contains("opencode 桌面端"))
	assert_false(_opencode_notice().visible == false and _opencode_notice().text == "", "data notice is present")
	assert_false(_restart_button().visible, "restart button stays hidden until the runtime is limited")
	assert_eq(_restart_button().text, "重启运行时")
	assert_false(_opencode_detail().visible)
	# 接入区块里不出现端口配置项或端口文案。
	for label: Node in _panel.find_children("*", "Label", true, false):
		assert_false((label as Label).text.contains("端口"), "opencode section must not mention ports")
	for control: Node in _panel.find_children("*", "SpinBox", true, false):
		assert_false((control as SpinBox).name.to_lower().contains("port"), "opencode section must not expose a port spin box")


func test_opencode_controls_write_settings_and_emit_changed() -> void:
	watch_signals(_panel)
	_opencode_check().button_pressed = true
	assert_true(_settings.is_opencode_enabled(), "switch writes through")
	assert_signal_emit_count(_panel, "changed", 1)
	_opencode_timeout().value = 30.0
	assert_eq(_settings.request_timeout_ms(), 30000)
	assert_signal_emit_count(_panel, "changed", 2)
	_panel.refresh()
	assert_true(_opencode_check().button_pressed)
	assert_almost_eq(_opencode_timeout().value, 30.0, 0.001)


func test_opencode_status_and_restart_signal_are_driven_by_plugin() -> void:
	watch_signals(_panel)
	_panel.set_opencode_status("连接中…", "", false)
	assert_eq(_opencode_status().text, "连接中…")
	assert_false(_opencode_detail().visible)
	assert_false(_restart_button().visible)
	_panel.set_opencode_status("运行时反复退出", "运行时来源：本地来源 · 未校验", true)
	assert_eq(_opencode_status().text, "运行时反复退出")
	assert_true(_opencode_detail().visible)
	assert_eq(_opencode_detail().text, "运行时来源：本地来源 · 未校验")
	assert_true(_restart_button().visible)
	_restart_button().pressed.emit()
	assert_signal_emit_count(_panel, "restart_runtime_requested", 1)
	_panel.set_opencode_status("已连接", "", false, "ses-1")
	assert_eq(_opencode_status().text, "已连接")
	assert_false(_opencode_detail().visible)
	assert_false(_restart_button().visible)
	assert_eq((_panel.find_child("OpenCodeSession", true, false) as Label).text, "ses-1")
	_panel.set_opencode_status("已连接", "", false)
	assert_eq((_panel.find_child("OpenCodeSession", true, false) as Label).text, "无", "empty session falls back to none copy")


func test_reset_defaults_restores_opencode_switch_and_timeout() -> void:
	_settings.set_opencode_enabled(true)
	_settings.set_request_timeout_ms(15000)
	_panel.refresh()
	assert_true(_opencode_check().button_pressed)
	assert_almost_eq(_opencode_timeout().value, 15.0, 0.001)
	(_panel.find_child("ResetButton", true, false) as Button).pressed.emit()
	assert_false(_settings.is_opencode_enabled())
	assert_eq(_settings.request_timeout_ms(), 60000)
	assert_false(_opencode_check().button_pressed)
	assert_almost_eq(_opencode_timeout().value, 60.0, 0.001)
