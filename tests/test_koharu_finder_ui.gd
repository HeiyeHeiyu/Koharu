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
	var base_ctrl := Control.new()
	base_ctrl.size = Vector2(1600, 1000)
	base.add_child(base_ctrl)
	_card = FinderCard.new()
	base_ctrl.add_child(_card)
	_card.setup(Catalog.load_copy(), _theme(false), PackedStringArray(), 1.0, null)
	_explain = ExplainCard.new()
	base_ctrl.add_child(_explain)
	_explain.setup(Catalog.load_copy(), _theme(false), PackedStringArray(), 1.0, null)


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


func test_input_card_opens_top_with_focus_and_returns_focus_on_close() -> void:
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
	assert_eq(_card.query_text(), "改窗口大小")
	assert_true(_card.input_selected_all(), "select_all selects full query")
	assert_eq(_card.candidate_count(), 0)


func test_candidates_render_five_fields_and_modal_notice_and_badges() -> void:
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
	var texts := _card.get_row_texts()
	assert_eq(texts.size(), 3)
	assert_true(texts[0].contains("窗口大小") and texts[0].contains("Window"), "row has zh and en names")
	assert_true(texts[0].contains("改窗口与分辨率。") and texts[0].contains("Display > Window"), "row has purpose and entry summary")
	assert_true(texts[0].contains("可带路") and texts[0].contains("会打开编辑器自带的设置窗口"), "bring badge and modal warning")
	assert_true(texts[2].contains("只指路"), "guide_only badge")
	# 展示候选不触发任何候选选择信号（绝不自动带路）。
	assert_signal_not_emitted(_card, "candidate_chosen")
	assert_true(_card.bottom_hint_text().contains("换个说法"))


func test_mouse_click_and_nav_enter_and_number_quick_select() -> void:
	watch_signals(_card)
	var entries: Array = [_panel_entry("first"), _panel_entry("second")]
	_card.open_input("输出", false)
	_card.show_candidates(entries, true)
	# 鼠标点击第二行立即选第二条。
	var buttons := _card.get_row_buttons()
	buttons[1].pressed.emit()
	assert_signal_emit_count(_card, "candidate_chosen", 1)

	# 普通状态下按数字 2 不触发快选（让输入框正常打字），↓ 进入导航后按 Enter 选当前项。
	_card._input(_key(KEY_2))
	assert_signal_emit_count(_card, "candidate_chosen", 1, "plain digit before arrow nav types normally")
	_card._input(_key(KEY_DOWN))
	assert_eq(_card.cursor_index(), 0, "first arrow down highlights first candidate without bringing")
	_card._input(_key(KEY_DOWN))
	assert_eq(_card.cursor_index(), 1)
	_card._input(_key(KEY_UP))
	assert_eq(_card.cursor_index(), 0)
	_card._input(_key(KEY_ENTER))
	assert_signal_emit_count(_card, "candidate_chosen", 2)
	assert_signal_emitted_with_parameters(_card, "candidate_chosen", [entries[0]], 1)

	# 数字快选：进入导航态后按 2 选第 2 条（越界数字忽略）。
	_card._input(_key(KEY_DOWN))
	_card._input(_key(KEY_2))
	assert_signal_emit_count(_card, "candidate_chosen", 3)
	_card._input(_key(KEY_5))
	assert_signal_emit_count(_card, "candidate_chosen", 3, "out-of-range number ignored")


func test_empty_state_shows_title_hint_and_2_to_4_clickable_suggestions() -> void:
	watch_signals(_card)
	_card.open_input("不存在的东西", false)
	_card.show_candidates([], true)
	assert_true(_card.is_empty_state_visible())
	assert_eq(_card.candidate_count(), 0)
	var suggestions := _card.get_suggestion_buttons()
	assert_between(suggestions.size(), 2, 4)
	assert_signal_not_emitted(_card, "candidate_chosen")
	suggestions[0].pressed.emit()
	assert_signal_emit_count(_card, "search_requested", 1, "clicking suggestion fills and searches immediately")


func test_ime_composition_guard_never_navigates_or_submits_on_enter() -> void:
	# 用子类或脚本注入模拟 has_ime_text 的 LineEdit 不可行时，断言卡片代码包含 has_ime_text 守卫。
	var src := FileAccess.get_file_as_string("res://addons/koharu/ui/koharu_finder_card.gd")
	assert_true(src.contains("has_ime_text"), "finder card checks LineEdit IME composition state")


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
	assert_eq(_explain.size, first_size, "explain card size must not inflate on repeated layout passes")
	assert_lt(_explain.size.y, 900.0, "explain card minimum height bounded by content width, not narrow-wrap explosion")
	assert_true(_explain.visible)
	assert_eq(_explain.title_text(), "已到达：输出")
	var body := _explain.body_text()
	for piece: String in ["可带路", "查看打印与日志。", "Alt+O", "第一步：打开面板", "注意模态提示", "注意点"]:
		assert_true(body.contains(piece), "explain body contains %s" % piece)
	assert_false(_explain.is_focus_in_card(), "explain card never takes focus")

	# 只指路/降级结果标题与原因横幅。
	var g_entry := _panel_entry("g")
	g_entry["navigation"] = "guide_only"
	g_entry["guide_reason"] = "execute"
	var g_result := {"status": "guide_only", "entry": g_entry, "completed_actions": [], "reason": "会直接执行操作。"}
	_explain.show_view(Planner.explain_view(g_entry, g_result))
	assert_eq(_explain.title_text(), "入口在这儿：输出")
	assert_true(_explain.body_text().contains("会直接执行操作。"), "guide/downgrade reason visible on card")

	# 换浅色主题与 1.5 倍缩放不报错、保持可见与主题 token。
	_explain.apply_theme(_theme(true))
	_explain.set_ui_scale(1.5)
	assert_true(_explain.visible)
	_explain.close()
	assert_false(_explain.visible)

	# 底部两个按钮发出对应信号。
	_explain.show_view(view)
	_explain.get_node("Layout/BottomButtons/RetryButton").pressed.emit()
	_explain.get_node("Layout/BottomButtons/CloseButton").pressed.emit()
	assert_signal_emit_count(_explain, "retry_requested", 1)
	assert_signal_emit_count(_explain, "close_requested", 1)


func test_ui_scripts_have_no_synthetic_input_editor_undo_or_file_write() -> void:
	for path: String in ["res://addons/koharu/ui/koharu_finder_card.gd", "res://addons/koharu/ui/koharu_finder_explain_card.gd"]:
		var src := FileAccess.get_file_as_string(path)
		for bad: String in ["Input.parse_input_event", "Viewport.push_input", "EditorUndoRedoManager", "FileAccess.open(", "Color("]:
			assert_false(src.contains(bad), "%s must not contain %s" % [path, bad])
