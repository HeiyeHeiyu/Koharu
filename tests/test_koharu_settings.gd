extends GutTest

const KoharuSettings := preload("res://addons/koharu/core/koharu_settings.gd")
const KoharuDiagramKeys := preload("res://addons/koharu/core/koharu_diagram_keys.gd")


class FakeEditorSettings:
	extends RefCounted
	var values: Dictionary = {}
	var shortcuts: Dictionary = {}
	var builtin_paths: PackedStringArray = PackedStringArray()

	func has_setting(setting_name: String) -> bool:
		return values.has(setting_name)

	func get_setting(setting_name: String) -> Variant:
		return values.get(setting_name)

	func erase(setting_name: String) -> void:
		values.erase(setting_name)

	func has_shortcut(path: String) -> bool:
		return shortcuts.has(path)

	func get_shortcut(path: String) -> Variant:
		return shortcuts.get(path)

	func remove_shortcut(path: String) -> void:
		shortcuts.erase(path)

	func get_shortcut_list() -> PackedStringArray:
		var paths := PackedStringArray()
		for p: String in shortcuts:
			paths.append(p)
		for p: String in builtin_paths:
			paths.append(p)
		return paths

	func is_shortcut(path: String, event: Object) -> bool:
		if not shortcuts.has(path):
			return false
		var shortcut: Variant = shortcuts[path]
		if not shortcut is Shortcut:
			return false
		for existing: Variant in (shortcut as Shortcut).events:
			if existing is InputEventKey and event is InputEventKey and (existing as InputEventKey).is_match(event as InputEventKey):
				return true
		return false


var _data_dir: String = ""
var _settings: KoharuSettings


func before_each() -> void:
	_data_dir = OS.get_temp_dir().path_join("koharu_settings_test_%d_%d" % [OS.get_process_id(), randi()])
	DirAccess.make_dir_recursive_absolute(_data_dir)
	_settings = KoharuSettings.new(_data_dir)


func after_each() -> void:
	var dir := _data_dir.path_join("koharu")
	if DirAccess.dir_exists_absolute(dir):
		for file_name: String in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir.path_join(file_name))
		DirAccess.remove_absolute(dir)
	if DirAccess.dir_exists_absolute(_data_dir):
		DirAccess.remove_absolute(_data_dir)


func _key_event(keycode: int, ctrl: bool = false, alt: bool = false, shift: bool = false) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.physical_keycode = keycode
	event.ctrl_pressed = ctrl
	event.alt_pressed = alt
	event.shift_pressed = shift
	return event


func test_defaults_cover_visibility_theme_overlay_cooldown_and_shortcuts() -> void:
	assert_eq(KoharuSettings.settings_path_for(_data_dir), _data_dir.path_join("koharu").path_join("settings.cfg"))
	assert_true(_settings.is_character_visible())
	var themes := PackedStringArray(["note", "comic", "contrast"])
	assert_eq(_settings.diagram_theme_index(themes), 0)
	assert_eq(_settings.diagram_theme_id(themes), "note")
	assert_eq(_settings.overlay_size_index(), 0)
	assert_eq(_settings.overlay_size_id(), "follow")
	assert_almost_eq(_settings.cooldown_seconds(), 60.0, 0.001)
	assert_eq(_settings.shortcut_label("toggle"), "Ctrl+Alt+K")
	assert_eq(_settings.shortcut_label("next"), "Space")
	assert_eq(_settings.shortcut_label("replay"), "R")
	assert_eq(_settings.shortcut_label("collapse"), "Escape")
	assert_eq(_settings.shortcut_label("auto"), "Ctrl+Alt+P")
	assert_eq(_settings.shortcut_label("question"), "Ctrl+Alt+Q")
	assert_eq(_settings.shortcut_label("notebook"), "Ctrl+Alt+N")
	assert_false(_settings.shortcut_is_disabled("toggle"))
	assert_false(_settings.shortcut_is_disabled("question"))


func test_values_persist_across_instances_and_sanitize_invalid_input() -> void:
	_settings.set_character_visible(false)
	_settings.set_diagram_theme_index(2)
	_settings.set_overlay_size_index(3)
	_settings.set_cooldown_seconds(12.5)
	var reloaded := KoharuSettings.new(_data_dir)
	assert_false(reloaded.is_character_visible())
	var themes := PackedStringArray(["note", "comic", "contrast"])
	assert_eq(reloaded.diagram_theme_index(themes), 2)
	assert_eq(reloaded.diagram_theme_id(themes), "contrast")
	assert_eq(reloaded.overlay_size_index(), 3)
	assert_eq(reloaded.overlay_size_id(), "large")
	assert_almost_eq(reloaded.cooldown_seconds(), 12.5, 0.001)
	assert_eq(reloaded.diagram_theme_index(PackedStringArray(["note", "comic"])), 0, "out-of-range theme index falls back to note")
	assert_eq(KoharuSettings.default_theme_index(themes), 0, "default theme index follows the builder default theme")
	reloaded.set_cooldown_seconds(-5.0)
	assert_almost_eq(reloaded.cooldown_seconds(), 60.0, 0.001, "negative cooldown falls back to default 60")
	reloaded.set_cooldown_seconds(9999.0)
	assert_almost_eq(reloaded.cooldown_seconds(), 600.0, 0.001, "cooldown above 600 clamps to 600")
	reloaded.set_cooldown_seconds(NAN)
	assert_almost_eq(reloaded.cooldown_seconds(), 60.0, 0.001, "non-finite cooldown falls back to default")
	assert_eq(KoharuSettings.overlay_scale(1.5, "follow"), 1.5)
	assert_almost_eq(KoharuSettings.overlay_scale(1.5, "small"), 1.35, 0.0001)
	assert_almost_eq(KoharuSettings.overlay_scale(1.5, "large"), 1.725, 0.0001)
	assert_almost_eq(KoharuSettings.overlay_scale(0.0, "large"), 1.15, 0.0001)
	assert_almost_eq(KoharuSettings.overlay_scale(NAN, "small"), 0.9, 0.0001)
	assert_almost_eq(KoharuSettings.overlay_scale(1.5, "bogus"), 1.5, 0.0001)


func test_shortcut_bindings_can_be_rebound_cleared_and_persisted() -> void:
	var toggle := _key_event(KEY_J, true, true)
	_settings.set_shortcut_binding("toggle", KoharuDiagramKeys.event_to_binding(toggle))
	assert_eq(_settings.shortcut_label("toggle"), "Ctrl+Alt+J")
	var reloaded := KoharuSettings.new(_data_dir)
	assert_eq(reloaded.shortcut_label("toggle"), "Ctrl+Alt+J")
	var bindings := reloaded.shortcut_bindings_for_input()
	assert_eq((bindings["toggle"] as Array).size(), 1)
	assert_eq((bindings["next"] as Array).size(), 1)
	assert_eq((bindings["question"] as Array).size(), 1)
	reloaded.set_shortcut_binding("replay", {})
	assert_true(reloaded.shortcut_is_disabled("replay"))
	assert_eq(reloaded.shortcut_label("replay"), "")
	assert_eq((reloaded.shortcut_bindings_for_input()["replay"] as Array).size(), 0, "cleared shortcut disables the action")
	assert_eq(KoharuDiagramKeys.action_for_bindings(_key_event(KEY_R), true, reloaded.shortcut_bindings_for_input()), "", "cleared replay key no longer fires")


func test_question_and_notebook_shortcuts_rebind_persist_and_route_immediately() -> void:
	var question_event := _key_event(KEY_W, true, true)
	question_event.pressed = true
	var notebook_event := _key_event(KEY_B, true, true)
	notebook_event.pressed = true
	var old_question_event := _key_event(KEY_Q, true, true)
	old_question_event.pressed = true
	var old_notebook_event := _key_event(KEY_N, true, true)
	old_notebook_event.pressed = true
	_settings.set_shortcut_binding("question", KoharuDiagramKeys.event_to_binding(question_event))
	_settings.set_shortcut_binding("notebook", KoharuDiagramKeys.event_to_binding(notebook_event))
	var reloaded := KoharuSettings.new(_data_dir)
	assert_eq(reloaded.shortcut_label("question"), "Ctrl+Alt+W", "rebound question shortcut persists in settings.cfg")
	assert_eq(reloaded.shortcut_label("notebook"), "Ctrl+Alt+B", "rebound notebook shortcut persists in settings.cfg")
	var bindings := reloaded.shortcut_bindings_for_input()
	assert_eq(KoharuDiagramKeys.action_for_bindings(question_event, false, bindings), "question", "rebound question shortcut fires while diagram is closed")
	assert_eq(KoharuDiagramKeys.action_for_bindings(notebook_event, true, bindings), "notebook", "rebound notebook shortcut fires while diagram is open")
	assert_eq(KoharuDiagramKeys.action_for_bindings(old_question_event, false, bindings), "", "old question default stops firing after rebind")
	assert_eq(KoharuDiagramKeys.action_for_bindings(old_notebook_event, false, bindings), "", "old notebook default stops firing after rebind")


func test_duplicate_and_builtin_conflicts_are_detected() -> void:
	var toggle := _settings.shortcut_binding("toggle")
	assert_eq(_settings.conflicting_action("next", toggle), "toggle", "binding another action to toggle's combo conflicts")
	assert_eq(_settings.conflicting_action("toggle", toggle), "", "the action itself is not a conflict")
	assert_eq(_settings.conflicting_action("next", {}), "", "cleared binding never conflicts")
	var fake := FakeEditorSettings.new()
	var builtin := Shortcut.new()
	builtin.events = [_key_event(KEY_S, true, true)]
	var legacy := Shortcut.new()
	legacy.events = [_key_event(KEY_K, true, true)]
	fake.shortcuts = {"editor/save_all": builtin, "koharu/toggle_diagram": legacy}
	fake.builtin_paths = PackedStringArray(["editor/save_all"])
	assert_eq(KoharuSettings.builtin_conflict(fake, KoharuDiagramKeys.event_to_binding(_key_event(KEY_S, true, true))), "editor/save_all")
	assert_eq(KoharuSettings.builtin_conflict(fake, toggle), "", "koharu's own legacy registration is ignored")
	assert_eq(KoharuSettings.builtin_conflict(null, toggle), "")


func test_reset_defaults_restores_every_value_and_clears_overrides() -> void:
	_settings.set_character_visible(false)
	_settings.set_diagram_theme_index(1)
	_settings.set_overlay_size_index(2)
	_settings.set_cooldown_seconds(3.0)
	_settings.set_shortcut_binding("toggle", KoharuDiagramKeys.event_to_binding(_key_event(KEY_J, true, true)))
	_settings.set_shortcut_binding("replay", {})
	_settings.set_shortcut_binding("question", {})
	_settings.reset_defaults()
	assert_true(_settings.is_character_visible())
	assert_eq(_settings.diagram_theme_index(PackedStringArray(["note", "comic", "contrast"])), 0)
	assert_eq(_settings.overlay_size_index(), 0)
	assert_almost_eq(_settings.cooldown_seconds(), 60.0, 0.001)
	assert_eq(_settings.shortcut_label("toggle"), "Ctrl+Alt+K")
	assert_eq(_settings.shortcut_label("replay"), "R")
	assert_eq(_settings.shortcut_label("question"), "Ctrl+Alt+Q")


func test_migration_copies_legacy_editor_settings_and_clears_them() -> void:
	var fake := FakeEditorSettings.new()
	fake.values = {
		"koharu/character_visible": false,
		"koharu/diagram_theme": 2,
		"koharu/cooldown_seconds": 12.5,
		"koharu/overlay_size": 1,
	}
	var toggle := Shortcut.new()
	toggle.events = [_key_event(KEY_J, true, true)]
	var replay := Shortcut.new()
	replay.events = []
	fake.shortcuts = {"koharu/toggle_diagram": toggle, "koharu/replay": replay}
	_settings.migrate_from_editor_settings(fake)
	assert_false(_settings.is_character_visible(), "legacy visibility migrated")
	assert_eq(_settings.diagram_theme_index(PackedStringArray(["note", "comic", "contrast"])), 2, "legacy theme migrated")
	assert_almost_eq(_settings.cooldown_seconds(), 12.5, 0.001, "legacy cooldown migrated")
	assert_eq(_settings.overlay_size_id(), "small", "legacy overlay size migrated")
	assert_eq(_settings.shortcut_label("toggle"), "Ctrl+Alt+J", "legacy customized shortcut migrated")
	assert_true(_settings.shortcut_is_disabled("replay"), "legacy cleared shortcut stays disabled")
	assert_eq(fake.shortcuts.size(), 0, "legacy shortcut registrations are removed from EditorSettings")
	assert_false(fake.has_setting("koharu/character_visible"), "legacy EditorSettings keys are erased")
	assert_false(fake.has_setting("koharu/diagram_theme"))
	assert_false(fake.has_setting("koharu/cooldown_seconds"))
	assert_false(fake.has_setting("koharu/overlay_size"))
	var reloaded := KoharuSettings.new(_data_dir)
	assert_eq(reloaded.shortcut_label("toggle"), "Ctrl+Alt+J", "migrated values persist in settings.cfg")


func test_migration_does_not_overwrite_existing_local_settings() -> void:
	_settings.set_diagram_theme_index(1)
	_settings.set_shortcut_binding("toggle", KoharuDiagramKeys.event_to_binding(_key_event(KEY_H, true, true)))
	_settings.migrate_from_editor_settings(FakeEditorSettings.new())
	var fake := FakeEditorSettings.new()
	fake.values = {"koharu/diagram_theme": 2}
	var toggle := Shortcut.new()
	toggle.events = [_key_event(KEY_J, true, true)]
	fake.shortcuts = {"koharu/toggle_diagram": toggle}
	_settings.migrate_from_editor_settings(fake)
	assert_eq(_settings.diagram_theme_index(PackedStringArray(["note", "comic", "contrast"])), 1, "already-migrated local value wins")
	assert_eq(_settings.shortcut_label("toggle"), "Ctrl+Alt+H", "already-migrated shortcut wins")
	assert_eq(fake.shortcuts.size(), 0, "stale legacy registrations are still cleaned up")
	assert_false(fake.has_setting("koharu/diagram_theme"))


func test_copy_and_notes_summary_come_from_content_data() -> void:
	assert_eq(_settings.copy("title"), "小春设置")
	assert_eq(_settings.copy("record_prompt"), "请按下新快捷键…")
	assert_eq(_settings.copy("missing_key"), "")
	var summary := _settings.notes_summary(3, "C:/data/koharu/notes.json")
	assert_eq(summary, "记忆存档：已记下 3 条 · C:/data/koharu/notes.json")
	for key: String in ["title", "menu_item", "record_prompt", "shortcut_saved", "shortcut_cleared", "shortcut_duplicate", "reset_all"]:
		var text := _settings.copy(key)
		assert_ne(text, "", "settings copy exists for %s" % key)
		assert_false(text.contains("！"), "settings copy never uses exclamation marks")


func test_opencode_settings_default_to_off_default_path_and_sixty_seconds() -> void:
	assert_false(_settings.is_opencode_enabled(), "opencode 接入 is off by default")
	assert_eq(_settings.runtime_path(), "", "empty runtime_path means managed copy")
	assert_eq(_settings.request_timeout_ms(), 60000)


func test_opencode_settings_persist_and_sanitize_timeout() -> void:
	_settings.set_opencode_enabled(true)
	_settings.set_runtime_path("  D:/tools/koharu-runtime.exe  ")
	_settings.set_request_timeout_ms(90000)
	var reloaded := KoharuSettings.new(_data_dir)
	assert_true(reloaded.is_opencode_enabled())
	assert_eq(reloaded.runtime_path(), "D:/tools/koharu-runtime.exe", "paths are trimmed when stored")
	assert_eq(reloaded.request_timeout_ms(), 90000)
	reloaded.set_request_timeout_ms(1)
	assert_eq(reloaded.request_timeout_ms(), KoharuSettings.REQUEST_TIMEOUT_MIN_MS, "too small timeouts clamp to the minimum")
	reloaded.set_request_timeout_ms(99999999)
	assert_eq(reloaded.request_timeout_ms(), KoharuSettings.REQUEST_TIMEOUT_MAX_MS, "too large timeouts clamp to the maximum")
	assert_eq(KoharuSettings._sanitize_request_timeout_ms("not a number"), 60000)
	assert_eq(KoharuSettings._sanitize_request_timeout_ms(NAN), 60000)
	assert_eq(KoharuSettings._sanitize_request_timeout_ms(45000.4), 45000)
	assert_eq(KoharuSettings.new(_data_dir).request_timeout_ms(), KoharuSettings.REQUEST_TIMEOUT_MAX_MS, "clamped value persisted")


func test_reset_defaults_restores_opencode_settings() -> void:
	_settings.set_opencode_enabled(true)
	_settings.set_runtime_path("D:/tools/koharu-runtime.exe")
	_settings.set_request_timeout_ms(15000)
	_settings.reset_defaults()
	assert_false(_settings.is_opencode_enabled())
	assert_eq(_settings.runtime_path(), "")
	assert_eq(_settings.request_timeout_ms(), 60000)


func test_opencode_copy_keys_exist_without_exclamation_marks() -> void:
	for key: String in [
		"section_opencode", "opencode_enable", 		"opencode_status", "opencode_session", "opencode_session_none",
		"opencode_status_disabled", "opencode_status_not_installed", "opencode_status_connecting", "opencode_status_connected",
		"opencode_status_not_ready", "opencode_status_update_required", "opencode_status_restart_limited",
		"opencode_timeout", "opencode_data_notice", "opencode_local_unverified", "opencode_path_fallback",
		"restart_runtime",
	]:
		var text := _settings.copy(key)
		assert_ne(text, "", "opencode copy exists for %s" % key)
		assert_false(text.contains("！"), "opencode copy for %s never uses exclamation marks" % key)
	assert_string_contains(_settings.copy("opencode_data_notice"), "7 行代码")
	assert_false(_settings.copy("opencode_data_notice").contains("端口"))
