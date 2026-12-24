extends GutTest

const FinderCard := preload("res://addons/koharu/ui/koharu_finder_card.gd")
const ExplainCard := preload("res://addons/koharu/ui/koharu_finder_explain_card.gd")
const Planner := preload("res://addons/koharu/core/koharu_finder_planner.gd")
const Catalog := preload("res://addons/koharu/core/koharu_finder_catalog.gd")

var _card: FinderCard
var _explain: ExplainCard


func before_each() -> void:
	var base := Control.new()
	base.size = Vector2(1600, 1000)
	add_child_autofree(base)
	_card = FinderCard.new()
	base.add_child(_card)
	_card.setup(Catalog.load_copy(), _theme(false), PackedStringArray(), 1.0, null)
	_explain = ExplainCard.new()
	base.add_child(_explain)
	_explain.setup(_theme(false), PackedStringArray(), 1.0, null)


func _theme(light: bool) -> KoharuTheme:
	if light:
		return KoharuTheme.derive(KoharuTheme.FALLBACK_LIGHT_BASE, KoharuTheme.FALLBACK_ACCENT)
	return KoharuTheme.derive(KoharuTheme.FALLBACK_BASE, KoharuTheme.FALLBACK_ACCENT)


func _key(keycode: int, ctrl: bool = false, alt: bool = false) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = keycode
	e.physical_keycode = keycode
	e.pressed = true
	e.ctrl_pressed = ctrl
	e.alt_pressed = alt
	return e


func _row(i: int) -> Button:
	return _card.find_child("Candidate_%d" % i, true, false) as Button


func _input_edit() -> LineEdit:
	return _card.get_node("Layout/FinderInput") as LineEdit


func _panel_entry(id: String = "p1") -> Dictionary:
	return {
		"id": id, "category": "panel", "name_zh": "输出", "name_en": "Output",
		"purpose": "查看打印与日志。", "how_to": ["按 Alt+O 打开。"], "aliases": ["日志"],
		"navigation": "bring", "entry": {"panel_name": "Output", "shortcut_text": "Alt+O"},
		"actions": [{"type": "open_dock", "dock_class": "EditorLog"}],
		"sources": ["4.7-stable:editor/editor_log.cpp:488"], "verification": "source",
	}


func test_cards_are_nonmodal_controls_with_polite_mouse_and_focus() -> void:
	for c: Node in [_card, _explain]:
		assert_true(c is Control)
		assert_false(c is Window)
		assert_eq((c as Control).mouse_filter, Control.MOUSE_FILTER_STOP)
		assert_eq((c as Control).focus_mode, Control.FOCUS_NONE)


func test_input_card_opens_with_focus_and_returns_focus_on_close() -> void:
	var outside := LineEdit.new()
	add_child_autofree(outside)
	outside.grab_focus()
	_card.open_input("", false)
	assert_true(_card.visible)
	assert_true(_card.has_focus_in_card(), "input LineEdit auto-focused on open")
	_card.close()
	assert_false(_card.visible)
	assert_true(outside.has_focus(), "closing card restores previous focus owner")

	_card.open_input("改窗口大小", true)
	assert_eq(_input_edit().text, "改窗口大小")
	var le := _input_edit()
	assert_true(le.get_selection_from_column() == 0 and le.get_selection_to_column() == le.text.length(), "select_all selects full query")
	assert_eq(_card.candidate_count(), 0)


func test_candidates_render_fields_and_modal_notice_and_badges() -> void:
	watch_signals(_card)
	_card.open_input("改窗口大小", false)
	var modal_entry := {
		"id": "m1", "category": "project_settings", "name_zh": "窗口大小", "name_en": "Window",
		"purpose": "改窗口与分辨率。", "how_to": ["去窗口分区。"], "aliases": ["窗口"],
		"navigation": "bring", "entry": {"menu_path": ["Project", "Project Settings..."], "settings_group": "Display > Window"},
		"actions": [{"type": "open_project_settings", "tab": "General", "section": "display/window"}],
		"sources": ["4.7-stable:core/config/project_settings.cpp:1719"], "verification": "source",
	}
	var guide := _panel_entry("g1")
	guide["navigation"] = "guide_only"
	guide["guide_reason"] = "context"
	_card.show_candidates([modal_entry, _panel_entry("b1"), guide], true)
	assert_eq(_card.candidate_count(), 3)
	assert_eq(_card.cursor_index(), -1, "no keyboard cursor pre-selected on show")
	var t0 := _row(0).text
	assert_true(t0.contains("窗口大小") and t0.contains("Window"))
	assert_true(t0.contains("改窗口与分辨率。") and t0.contains("Display > Window"))
	assert_true(t0.contains("可带路") and t0.contains("会打开编辑器自带的设置窗口"))
	assert_true(_row(2).text.contains("只指路"))
	assert_signal_not_emitted(_card, "candidate_chosen")
	var hint := _card.find_child("BottomHint", true, false) as Label
	assert_true(hint.visible and hint.text.contains("换个说法"))


func test_mouse_click_and_nav_enter_and_number_quick_select() -> void:
	watch_signals(_card)
	var entries: Array = [_panel_entry("first"), _panel_entry("second")]
	_card.open_input("输出", false)
	_card.show_candidates(entries, true)
	_row(1).pressed.emit()
	assert_signal_emit_count(_card, "candidate_chosen", 1)

	_card._input(_key(KEY_2))
	assert_signal_emit_count(_card, "candidate_chosen", 1, "plain digit before arrow nav types normally")
	_card._input(_key(KEY_DOWN))
	assert_eq(_card.cursor_index(), 0)
	_card._input(_key(KEY_DOWN))
	assert_eq(_card.cursor_index(), 1)
	_card._input(_key(KEY_UP))
	assert_eq(_card.cursor_index(), 0)
	_card._input(_key(KEY_ENTER))
	assert_signal_emit_count(_card, "candidate_chosen", 2)
	assert_signal_emitted_with_parameters(_card, "candidate_chosen", [entries[0]], 1)

	_card._input(_key(KEY_DOWN))
	_card._input(_key(KEY_2))
	assert_signal_emit_count(_card, "candidate_chosen", 3)
	_card._input(_key(KEY_5))
	assert_signal_emit_count(_card, "candidate_chosen", 3, "out-of-range number ignored")


func test_card_leaves_escape_to_plugin_single_owner() -> void:
	_card.open_input("", false)
	_card._input(_key(KEY_ESCAPE))
	assert_true(_card.visible, "card itself does not close on Esc; plugin owns global Esc route")


func test_empty_state_shows_title_hint_and_clickable_suggestions() -> void:
	watch_signals(_card)
	_card.open_input("不存在的东西", false)
	_card.show_candidates([], true)
	assert_true(_card.is_empty_state_visible())
	assert_eq(_card.candidate_count(), 0)
	assert_eq((_card.find_child("EmptyTitle", true, false) as Label).text, "没找到对应的功能")
	var suggestions_box := _card.find_child("Suggestions", true, false)
	var chips := suggestions_box.find_children("*", "Button", true, false)
	assert_between(chips.size(), 2, 4)
	assert_signal_not_emitted(_card, "candidate_chosen")
	(chips[0] as Button).pressed.emit()
	assert_signal_emit_count(_card, "search_requested", 1, "clicking suggestion fills and searches immediately")


func test_explain_card_renders_sections_and_buttons_and_theme_scale() -> void:
	watch_signals(_explain)
	var entry := _panel_entry("exp")
	entry["how_to"] = ["第一步：打开面板", "第二步：看日志"]
	entry["notes"] = "注意模态提示"
	var result := {"status": "brought", "entry": entry, "completed_actions": entry["actions"], "reason": ""}
	var view: Dictionary = Planner.explain_view(entry, result)
	_explain.show_view(view)
	_explain.size = Vector2(60.0, 40.0)
	_explain.show_view(view)
	var first_size := _explain.size
	_explain.show_view(view)
	assert_eq(_explain.size, first_size, "explain card size deterministic across repeated layout passes")
	assert_lt(_explain.size.y, 900.0, "explain card height bounded by content width")
	assert_true(_explain.visible)
	assert_eq((_explain.find_child("Title", true, false) as Label).text, "已到达：输出")
	assert_eq((_explain.find_child("WhatBody", true, false) as Label).text, "查看打印与日志。")
	assert_true((_explain.find_child("EntryBody", true, false) as Label).text.contains("Alt+O"))
	assert_true((_explain.find_child("HowBody", true, false) as Label).text.contains("第一步：打开面板"))
	assert_eq((_explain.find_child("CautionsBody", true, false) as Label).text, "注意模态提示")
	assert_false(_explain.is_focus_in_card(), "explain card never takes focus")

	var g_entry := _panel_entry("g")
	g_entry["navigation"] = "guide_only"
	g_entry["guide_reason"] = "execute"
	var g_result := {"status": "guide_only", "entry": g_entry, "completed_actions": [], "reason": "会直接执行操作。"}
	_explain.show_view(Planner.explain_view(g_entry, g_result))
	assert_eq((_explain.find_child("Title", true, false) as Label).text, "入口在这儿：输出")
	var rp := _explain.find_child("ReasonPanel", true, false) as PanelContainer
	assert_true(rp.visible and (_explain.find_child("ReasonLabel", true, false) as Label).text.contains("会直接执行操作。"))

	_explain.apply_theme(_theme(true))
	_explain.set_ui_scale(1.5)
	assert_true(_explain.visible)
	_explain.close()
	assert_false(_explain.visible)

	_explain.show_view(view)
	_explain.get_node("Layout/BottomButtons/RetryButton").pressed.emit()
	_explain.get_node("Layout/BottomButtons/CloseButton").pressed.emit()
	assert_signal_emit_count(_explain, "retry_requested", 1)
	assert_signal_emit_count(_explain, "close_requested", 1)


func test_finder_production_files_have_no_synthetic_input_undo_or_file_write() -> void:
	var paths := [
		"res://addons/koharu/ui/koharu_finder_card.gd",
		"res://addons/koharu/ui/koharu_finder_explain_card.gd",
		"res://addons/koharu/core/koharu_finder_planner.gd",
		"res://addons/koharu/core/koharu_godot_finder_navigator.gd",
	]
	for path: String in paths:
		var src := FileAccess.get_file_as_string(path)
		for bad: String in ["Input.parse_input_event", "Viewport.push_input", "EditorUndoRedoManager", "FileAccess.open(", "Color("]:
			assert_false(src.contains(bad), "%s must not contain %s" % [path, bad])
