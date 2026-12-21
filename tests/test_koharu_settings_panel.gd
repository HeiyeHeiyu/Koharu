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
