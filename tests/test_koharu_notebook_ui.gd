extends GutTest

const KoharuTheme := preload("res://addons/koharu/core/koharu_theme.gd")
const KoharuNotebookCopy := preload("res://addons/koharu/core/koharu_notebook_copy.gd")
const KoharuNotebookEntry := preload("res://addons/koharu/ui/koharu_notebook_entry.gd")
const KoharuAnchorHighlight := preload("res://addons/koharu/ui/koharu_anchor_highlight.gd")
const KoharuNotebookPanel := preload("res://addons/koharu/ui/koharu_notebook_panel.gd")

const BOUNDS := Rect2(0, 0, 800, 600)
const CORNER_RECT := Rect2(690, 500, 100, 90)
const BOUNDS_LARGE := Rect2(0, 0, 1400, 700)

var _theme: KoharuTheme
var _theme_light: KoharuTheme
var _copy: KoharuNotebookCopy
var _base: Control
var _previous: Button


func before_each() -> void:
	_theme = KoharuTheme.derive(Color("#252723"), Color("#699CE8"))
	_theme_light = KoharuTheme.derive(Color("#EBE8DF"), Color("#699CE8"))
	_copy = KoharuNotebookCopy.new()
	_base = Control.new()
	_base.size = BOUNDS.size
	add_child_autofree(_base)
	_previous = Button.new()
	_previous.name = "PreviousFocus"
	_base.add_child(_previous)


func _mouse_button(position: Vector2, pressed: bool = true, button_index: int = MOUSE_BUTTON_LEFT) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.position = position
	event.button_index = button_index
	event.pressed = pressed
	return event


func _item(id: String, title: String, meta: String, record: Dictionary = {}) -> Dictionary:
	return {
		"id": id,
		"type": "question",
		"type_label": "疑问",
		"anchor_type": "inspector",
		"anchor_type_label": "检查器",
		"created_at": "2026-12-22T01:02:03Z",
		"time_label": "2026-12-22 01:02",
		"meta": meta,
		"title": title,
		"summary": "检查器 · Player 的 position",
		"question": title,
		"has_beats": false,
		"record": record if not record.is_empty() else {"id": id, "type": "question", "question": title, "anchor": {}},
	}


func _plan(id: String, status: String, status_label: String, summary: String, question_text: String) -> Dictionary:
	return {
		"id": id,
		"status": status,
		"status_label": status_label,
		"has_beats": false,
		"anchor_type": "inspector",
		"anchor_type_label": "检查器",
		"summary": summary,
		"question_text": question_text,
		"primary": {"field": "property", "property_path": "position"},
	}


func _mount_entry(ui_scale: float = 1.0) -> KoharuNotebookEntry:
	var entry := KoharuNotebookEntry.new()
	_base.add_child(entry)
	entry.setup(_theme, _copy, PackedStringArray(["KaiTi"]), ui_scale, "Ctrl+Alt+N")
	entry.place(CORNER_RECT, BOUNDS)
	return entry


func _mount_highlight(ui_scale: float = 1.0) -> KoharuAnchorHighlight:
	var highlight := KoharuAnchorHighlight.new()
	_base.add_child(highlight)
	highlight.setup(_theme, PackedStringArray(["KaiTi"]), ui_scale)
	return highlight


func _mount_panel(ui_scale: float = 1.0) -> KoharuNotebookPanel:
	var panel := KoharuNotebookPanel.new()
	_base.add_child(panel)
	panel.setup(_theme, _copy, PackedStringArray(["KaiTi"]), ui_scale)
	panel.set_bounds(BOUNDS_LARGE)
	return panel


# ---------------------------------------------------------------- entry


func test_entry_is_a_small_focusless_control_beside_the_corner() -> void:
	var entry := _mount_entry()
	assert_true(entry is Control)
	assert_false((entry as Node) is Window)
	assert_eq(entry.mouse_filter, Control.MOUSE_FILTER_STOP, "only accepts clicks inside its own small rect")
	assert_eq(entry.focus_mode, Control.FOCUS_NONE, "entry never steals keyboard focus")
	assert_eq(entry.find_children("*", "Window", true, false).size(), 0)
	assert_gt(entry.size.x, 0.0)
	assert_gt(entry.size.y, 0.0)
	assert_lt(entry.size.x, CORNER_RECT.size.x * 2.0, "entry stays small and ignorable")
	assert_eq(entry.tooltip_text, "打开或收起小本子（Ctrl+Alt+N）")
	assert_true(entry.visible)
	assert_true(Rect2(Vector2.ZERO, _base.size).encloses(Rect2(entry.position, entry.size)), "entry sits inside the editor bounds")
	assert_lt(entry.position.y, CORNER_RECT.position.y, "entry sits beside the corner character, above it")
	assert_almost_eq(entry.position.x, CORNER_RECT.position.x, 1.0)


func test_entry_click_emits_pressed_and_right_click_is_ignored() -> void:
	var entry := _mount_entry()
	watch_signals(entry)
	entry._gui_input(_mouse_button(Vector2(3, 3), true, MOUSE_BUTTON_RIGHT))
	entry._gui_input(_mouse_button(Vector2(3, 3), true, MOUSE_BUTTON_LEFT))
	assert_signal_emit_count(entry, "pressed", 1)
	entry._gui_input(_mouse_button(Vector2(3, 3), false, MOUSE_BUTTON_LEFT))
	assert_signal_emit_count(entry, "pressed", 1, "release does not double fire")


func test_entry_hidden_ignores_clicks_and_shortcut_label_updates_tooltip() -> void:
	var entry := _mount_entry()
	watch_signals(entry)
	entry.set_shortcut_label("")
	assert_eq(entry.tooltip_text, "打开或收起小本子")
	entry.set_shortcut_label("Ctrl+Alt+J")
	assert_eq(entry.tooltip_text, "打开或收起小本子（Ctrl+Alt+J）")
	entry.set_hidden(true)
	assert_false(entry.visible)
	entry._gui_input(_mouse_button(Vector2(3, 3)))
	assert_signal_emit_count(entry, "pressed", 0, "hidden entry ignores clicks")
	entry.set_hidden(false)
	assert_true(entry.visible)
	entry.apply_theme(_theme_light)
	assert_true(entry.visible)


func test_entry_scales_with_ui_scale_and_stays_inside_bounds() -> void:
	var base_entry := _mount_entry(1.0)
	var scaled := _mount_entry(1.5)
	scaled.place(CORNER_RECT, BOUNDS)
	assert_almost_eq(scaled.size.x / base_entry.size.x, 1.5, 0.12)
	assert_almost_eq(scaled.size.y / base_entry.size.y, 1.5, 0.2)
	assert_true(Rect2(Vector2.ZERO, _base.size).encloses(Rect2(scaled.position, scaled.size)))
	scaled.set_ui_scale(1.0)
	scaled.place(CORNER_RECT, BOUNDS)
	assert_almost_eq(scaled.size.x, base_entry.size.x, 0.75, "runtime scale change relayouts the entry")
	var top_corner := _mount_entry()
	top_corner.place(Rect2(690, 2, 100, 20), BOUNDS)
	assert_true(Rect2(Vector2.ZERO, _base.size).encloses(Rect2(top_corner.position, top_corner.size)), "placement clamps inside bounds")


# ---------------------------------------------------------------- breathing highlight


func test_highlight_is_passthrough_and_starts_hidden() -> void:
	var highlight := _mount_highlight()
	assert_false(highlight.visible)
	assert_eq(highlight.mouse_filter, Control.MOUSE_FILTER_IGNORE, "highlight never blocks editor input")
	assert_eq(highlight.focus_mode, Control.FOCUS_NONE, "highlight never steals keyboard focus")
	assert_eq(highlight.find_children("*", "Window", true, false).size(), 0)
	assert_eq(highlight.find_children("*", "AcceptDialog", true, false).size(), 0)
	assert_false(highlight.is_active())


func test_show_at_highlights_target_rect_with_text_tag_and_breathing_pulse() -> void:
	var highlight := _mount_highlight()
	var target := Rect2(100, 80, 180, 36)
	highlight.show_at(target, "疑问在这里 · 检查器", false)
	assert_true(highlight.visible)
	assert_true(highlight.is_active())
	assert_false(highlight.is_partial())
	assert_eq(highlight.target_rect(), target)
	assert_almost_eq(highlight.breath_alpha(), 0.0, 0.001, "pulse starts calm")
	highlight.tick(KoharuAnchorHighlight.BASE_BREATHE_CYCLE_SECONDS * 0.5)
	assert_gt(highlight.breath_alpha(), 0.5, "breath rises gently within a cycle")
	var peak := highlight.breath_alpha()
	highlight.tick(KoharuAnchorHighlight.BASE_BREATHE_CYCLE_SECONDS * KoharuAnchorHighlight.BASE_BREATHE_CYCLES)
	assert_almost_eq(highlight.breath_alpha(), 0.0, 0.001, "breathing settles after a few soft cycles")
	assert_true(peak <= 1.0, "pulse stays gentle")
	assert_true(highlight.visible, "highlight stays visible and still until dismissed")
	var tag := highlight.tag_rect()
	assert_gt(tag.size.x, 0.0)
	assert_gt(tag.size.y, 0.0)
	assert_true(BOUNDS.encloses(tag), "tag stays inside the editor bounds")
	highlight.show_at(target, "疑问在这里 · 检查器的一枚更长的标签", false)
	assert_gt(highlight.tag_rect().size.x, tag.size.x, "longer tag text widens the tag layout")
	highlight.hide_highlight()
	assert_false(highlight.visible)
	assert_false(highlight.is_active())


func test_partial_highlight_marks_shape_mode_and_clamps_inside_bounds() -> void:
	var highlight := _mount_highlight()
	highlight.show_at(Rect2(780, 580, 100, 40), "只找到附近 · 区域", true)
	assert_true(highlight.is_partial())
	var clamped := highlight.target_rect()
	assert_true(BOUNDS.encloses(clamped), "highlight rect is clamped inside the editor bounds")
	highlight.show_at(Rect2(-30, -20, 50, 30), "只找到附近 · 区域", true)
	assert_true(BOUNDS.encloses(highlight.target_rect()))
	var tag := highlight.tag_rect()
	assert_true(BOUNDS.encloses(tag), "tag is clamped even near edges")
	highlight.show_at(Rect2(300, 2, 100, 20), "疑问在这里 · 检查器", false)
	assert_true(BOUNDS.encloses(highlight.tag_rect()), "tag flips below when there is no room above")
	highlight.show_at(Rect2(100, 100, 0, 0), "疑问在这里 · 检查器", false)
	assert_false(highlight.is_active(), "an empty rect does not start a highlight")


func test_highlight_scales_tag_metrics_and_accepts_theme_updates() -> void:
	var base_highlight := _mount_highlight(1.0)
	base_highlight.show_at(Rect2(100, 80, 180, 36), "疑问在这里 · 检查器", false)
	var base_tag := base_highlight.tag_rect().size
	var scaled := _mount_highlight(1.5)
	scaled.show_at(Rect2(100, 80, 180, 36), "疑问在这里 · 检查器", false)
	var scaled_tag := scaled.tag_rect().size
	assert_almost_eq(scaled_tag.y / base_tag.y, 1.5, 0.2)
	assert_gt(scaled_tag.x, base_tag.x)
	scaled.set_ui_scale(1.0)
	assert_almost_eq(scaled.tag_rect().size.y, base_tag.y, 1.0, "runtime scale change relayouts the tag")
	scaled.apply_theme(_theme_light)
	assert_true(scaled.is_active())


# ---------------------------------------------------------------- notebook panel


func test_panel_is_a_non_modal_control_with_empty_state_and_hint() -> void:
	var panel := _mount_panel()
	assert_true(panel is Control)
	assert_false((panel as Node) is Window)
	assert_eq(panel.focus_mode, Control.FOCUS_NONE, "panel itself never takes focus")
	assert_eq(panel.find_children("*", "Window", true, false).size(), 0)
	assert_eq(panel.find_children("*", "AcceptDialog", true, false).size(), 0)
	assert_false(panel.visible)
	panel.open([])
	assert_true(panel.visible)
	var empty := panel.find_child("EmptyState", true, false) as Label
	assert_not_null(empty)
	assert_true(empty.visible)
	assert_eq(empty.text, _copy.text("empty_text"))
	assert_eq(panel.find_children("Record_*", "", true, false).size(), 0)
	assert_eq((panel.find_child("Title", true, false) as Label).text, "小本子")
	assert_eq((panel.find_child("Hint", true, false) as Label).text, "Esc 收起")
	var close_button := panel.find_child("CloseButton", true, false) as Button
	assert_not_null(close_button)
	assert_eq(close_button.text, "收起")
	assert_eq(close_button.focus_mode, Control.FOCUS_NONE)
	watch_signals(panel)
	close_button.pressed.emit()
	assert_signal_emit_count(panel, "close_requested", 1)
	panel.close()
	assert_false(panel.visible)


func test_panel_rows_show_meta_and_title_click_emits_record_without_stealing_focus() -> void:
	var panel := _mount_panel()
	var first_record := {"id": "a", "type": "question", "question": "这里为什么是灰的？", "anchor": {}}
	var second_record := {"id": "b", "type": "memory_anchor", "anchor": {}}
	panel.open([
		_item("a", "这里为什么是灰的？", "疑问 · 检查器 · 2026-12-22 01:02", first_record),
		_item("b", "脚本 · res://player.gd 第 4 行", "记忆锚点 · 脚本 · 2026-12-21 23:59", second_record),
	])
	assert_false((panel.find_child("EmptyState", true, false) as Label).visible)
	var rows := panel.find_children("Record_*", "", true, false)
	assert_eq(rows.size(), 2)
	rows.sort_custom(func(a: Node, b: Node) -> bool: return str(a.name) < str(b.name))
	var row_a := rows[0]
	var row_b := rows[1]
	assert_eq(row_a.focus_mode, Control.FOCUS_NONE, "rows never take keyboard focus")
	assert_eq(row_a.mouse_filter, Control.MOUSE_FILTER_STOP)
	assert_eq(row_a.name, "Record_0")
	assert_eq(row_b.name, "Record_1")
	assert_gt(row_a.size.y, 0.0)

	_previous.grab_focus()
	assert_eq(get_viewport().gui_get_focus_owner(), _previous)
	panel.open([
		_item("a", "这里为什么是灰的？", "疑问 · 检查器 · 2026-12-22 01:02", first_record),
		_item("b", "脚本 · res://player.gd 第 4 行", "记忆锚点 · 脚本 · 2026-12-21 23:59", second_record),
	])
	watch_signals(panel)
	row_a._gui_input(_mouse_button(Vector2(4, 4)))
	assert_signal_emit_count(panel, "record_selected", 1)
	assert_signal_emitted_with_parameters(panel, "record_selected", [first_record])
	assert_eq(get_viewport().gui_get_focus_owner(), _previous, "opening and clicking rows never steals editor focus")
	row_a._gui_input(_mouse_button(Vector2(4, 4), true, MOUSE_BUTTON_RIGHT))
	assert_signal_emit_count(panel, "record_selected", 1, "right click is ignored")


func test_panel_show_detail_displays_status_summary_question_and_stale_notice() -> void:
	var panel := _mount_panel()
	var record := {"id": "a", "type": "question", "question": "为什么是灰的？", "anchor": {}}
	panel.open([_item("a", "为什么是灰的？", "疑问 · 检查器 · 2026-12-22 01:02", record)])
	var detail := panel.find_child("Detail", true, false) as Control
	assert_false(detail.visible)
	panel.show_detail(_plan("a", "located", "已找到原位置", "检查器 · Player 的 position", "为什么是灰的？"))
	assert_true(detail.visible)
	assert_eq((panel.find_child("StatusLabel", true, false) as Label).text, "已找到原位置")
	assert_eq((panel.find_child("SummaryLabel", true, false) as Label).text, "检查器 · Player 的 position")
	assert_eq((panel.find_child("QuestionLabel", true, false) as Label).text, "为什么是灰的？")
	assert_eq((panel.find_child("CaptionSummary", true, false) as Label).text, "锚点摘要")
	assert_eq((panel.find_child("CaptionQuestion", true, false) as Label).text, "问句")
	var question_label := panel.find_child("QuestionLabel", true, false) as Label
	var font := question_label.get_theme_font("font")
	assert_true(font is SystemFont, "the question line uses the handwriting font")

	panel.show_detail(_plan("a", "stale", "原位置已变化", "脚本 · res://player.gd 第 4 行", "当时没写问句，只记下了这个位置。"))
	assert_eq((panel.find_child("StatusLabel", true, false) as Label).text, "原位置已变化")
	assert_eq((panel.find_child("SummaryLabel", true, false) as Label).text, "脚本 · res://player.gd 第 4 行")
	assert_eq((panel.find_child("QuestionLabel", true, false) as Label).text, "当时没写问句，只记下了这个位置。")
	assert_eq(panel.find_child("Detail", true, false).visible, true, "stale keeps summary and question visible")

	var detail_labels := panel.find_child("Detail", true, false).find_children("*", "Label", true, false)
	for label: Label in detail_labels:
		assert_false(label.text.contains("！"), "detail copy never uses exclamation marks")
	panel.open([_item("a", "为什么是灰的？", "疑问 · 检查器 · 2026-12-22 01:02", record)])
	assert_false(detail.visible, "reopening the list clears the previous detail")


func test_panel_scales_metrics_and_fits_small_bounds() -> void:
	var base_panel := _mount_panel(1.0)
	base_panel.open([_item("a", "这里为什么是灰的？", "疑问 · 检查器 · 2026-12-22 01:02")])
	base_panel.show_detail(_plan("a", "located", "已找到原位置", "检查器 · Player 的 position", "这里为什么是灰的？"))
	var base_size := base_panel.size
	var base_row_height := (base_panel.find_child("Record_0", true, false) as Control).size.y
	var scaled := _mount_panel(1.5)
	scaled.open([_item("a", "这里为什么是灰的？", "疑问 · 检查器 · 2026-12-22 01:02")])
	scaled.show_detail(_plan("a", "located", "已找到原位置", "检查器 · Player 的 position", "这里为什么是灰的？"))
	assert_almost_eq(scaled.size.x / base_size.x, 1.5, 0.08, "panel width scales")
	assert_almost_eq((scaled.find_child("Record_0", true, false) as Control).size.y / base_row_height, 1.5, 0.15, "row height scales")
	assert_gt((scaled.find_child("Title", true, false) as Label).get_theme_font_size("font_size"), (base_panel.find_child("Title", true, false) as Label).get_theme_font_size("font_size"))
	scaled.set_ui_scale(1.0)
	scaled.open([_item("a", "这里为什么是灰的？", "疑问 · 检查器 · 2026-12-22 01:02")])
	scaled.show_detail(_plan("a", "located", "已找到原位置", "检查器 · Player 的 position", "这里为什么是灰的？"))
	assert_almost_eq(scaled.size.x, base_size.x, 1.0, "runtime scale change relayouts the panel")

	var small := _mount_panel()
	small.set_bounds(Rect2(0, 0, 420, 320))
	small.open([_item("a", "这里为什么是灰的？", "疑问 · 检查器 · 2026-12-22 01:02")])
	small.show_detail(_plan("a", "located", "已找到原位置", "检查器 · Player 的 position", "这里为什么是灰的？"))
	assert_true(small.size.y <= 320.0, "panel fits the available editor height")
	var light_panel := _mount_panel()
	light_panel.open([])
	light_panel.apply_theme(_theme_light)
	assert_true(light_panel.visible)
