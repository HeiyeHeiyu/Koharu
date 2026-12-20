extends GutTest

const KoharuQuestionOverlay := preload("res://addons/koharu/ui/koharu_question_overlay.gd")
const KoharuQuestionCopy := preload("res://addons/koharu/core/koharu_question_copy.gd")
const KoharuTheme := preload("res://addons/koharu/core/koharu_theme.gd")


func _theme() -> KoharuTheme:
	return KoharuTheme.derive(KoharuTheme.FALLBACK_BASE, KoharuTheme.FALLBACK_ACCENT)


func _make_base() -> Control:
	var base := Control.new()
	base.name = "Base"
	base.position = Vector2.ZERO
	base.size = Vector2(800.0, 600.0)
	add_child_autofree(base)
	return base


func _attach_overlay(base: Control) -> KoharuQuestionOverlay:
	var overlay := KoharuQuestionOverlay.new()
	base.add_child(overlay)
	overlay.setup(base, _theme(), KoharuQuestionCopy.new().copy("overlay_hint"), 1.0)
	return overlay


func _mouse_button(position: Vector2, pressed: bool) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = position
	event.global_position = position
	return event


func _mouse_motion(position: Vector2) -> InputEventMouseMotion:
	var event := InputEventMouseMotion.new()
	event.position = position
	event.global_position = position
	return event


func _key(keycode: int) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.physical_keycode = keycode
	event.pressed = true
	return event


func test_overlay_covers_base_control_transparently_and_only_takes_mouse_while_active() -> void:
	var base := _make_base()
	var overlay := _attach_overlay(base)
	assert_eq(overlay.mouse_filter, Control.MOUSE_FILTER_STOP)
	assert_eq(overlay.focus_mode, Control.FOCUS_NONE)
	assert_eq(overlay.mouse_default_cursor_shape, Control.CURSOR_CROSS)
	assert_true(overlay.visible)
	assert_eq(overlay.size, Vector2(800.0, 600.0), "overlay fills the editor base control")
	assert_eq((overlay.find_child("Hint", true, false) as Label).text, KoharuQuestionCopy.new().copy("overlay_hint"))
	assert_true((overlay.find_child("Hint", true, false) as Label).mouse_filter == Control.MOUSE_FILTER_IGNORE)
	assert_false(overlay.is_dragging())


func test_drag_draws_selection_rect_and_emits_region_then_hides_overlay() -> void:
	var base := _make_base()
	var overlay := _attach_overlay(base)
	watch_signals(overlay)
	overlay._gui_input(_mouse_button(Vector2(100.0, 120.0), true))
	assert_true(overlay.is_dragging())
	overlay._gui_input(_mouse_motion(Vector2(220.0, 200.0)))
	overlay._gui_input(_mouse_motion(Vector2(300.0, 240.0)))
	overlay._gui_input(_mouse_button(Vector2(300.0, 240.0), false))
	assert_signal_emitted(overlay, "region_selected")
	var params: Array = get_signal_parameters(overlay, "region_selected")
	assert_eq(params[1], Rect2(100.0, 120.0, 200.0, 120.0), "selection rect is in base control coordinates")
	var region: Dictionary = params[0]
	assert_eq(region["name"], "unknown", "plain controls fall back to unknown region")
	assert_eq(region["control_class"], "Control")
	assert_eq(region["control_path"], "")
	assert_false(overlay.visible, "overlay hides immediately on release")
	assert_false(overlay.is_dragging())


func test_reverse_drag_is_normalized() -> void:
	var base := _make_base()
	var overlay := _attach_overlay(base)
	watch_signals(overlay)
	overlay._gui_input(_mouse_button(Vector2(300.0, 240.0), true))
	overlay._gui_input(_mouse_motion(Vector2(180.0, 160.0)))
	overlay._gui_input(_mouse_button(Vector2(100.0, 120.0), false))
	var params: Array = get_signal_parameters(overlay, "region_selected")
	assert_eq(params[1], Rect2(100.0, 120.0, 200.0, 120.0))


func test_click_without_drag_selects_a_small_box_around_the_point() -> void:
	var base := _make_base()
	var overlay := _attach_overlay(base)
	watch_signals(overlay)
	overlay._gui_input(_mouse_button(Vector2(400.0, 300.0), true))
	overlay._gui_input(_mouse_button(Vector2(400.0, 300.0), false))
	assert_signal_emitted(overlay, "region_selected")
	var rect: Rect2 = get_signal_parameters(overlay, "region_selected")[1]
	assert_eq(rect, Rect2(391.0, 291.0, 18.0, 18.0), "a click becomes an 18px box centered on the point")
	assert_false(overlay.visible)
	var near_edge := _attach_overlay(base)
	watch_signals(near_edge)
	near_edge._gui_input(_mouse_button(Vector2(2.0, 2.0), true))
	near_edge._gui_input(_mouse_button(Vector2(2.0, 2.0), false))
	assert_eq(get_signal_parameters(near_edge, "region_selected")[1], Rect2(0.0, 0.0, 18.0, 18.0), "click box stays inside the editor bounds")


func test_escape_and_right_click_cancel_without_emitting_region() -> void:
	var base := _make_base()
	var overlay := _attach_overlay(base)
	watch_signals(overlay)
	overlay._gui_input(_mouse_button(Vector2(100.0, 120.0), true))
	overlay._gui_input(_mouse_motion(Vector2(200.0, 200.0)))
	overlay._input(_key(KEY_ESCAPE))
	assert_signal_emitted(overlay, "cancelled")
	assert_signal_not_emitted(overlay, "region_selected")
	assert_false(overlay.visible)
	assert_false(overlay.is_dragging())

	var second := _attach_overlay(base)
	watch_signals(second)
	var right_click := _mouse_button(Vector2(50.0, 50.0), true)
	right_click.button_index = MOUSE_BUTTON_RIGHT
	second._gui_input(right_click)
	assert_signal_emitted(second, "cancelled")
	assert_signal_not_emitted(second, "region_selected")
	assert_false(second.visible)
	second._input(_key(KEY_ESCAPE))
	assert_signal_emit_count(second, "cancelled", 1, "hidden overlay ignores further keys")


func test_control_at_point_returns_deepest_topmost_visible_control_and_skips_overlay() -> void:
	var base := _make_base()
	var panel_a := Panel.new()
	panel_a.position = Vector2(0.0, 0.0)
	panel_a.size = Vector2(200.0, 200.0)
	base.add_child(panel_a)
	var label := Label.new()
	label.position = Vector2(10.0, 10.0)
	label.size = Vector2(60.0, 20.0)
	panel_a.add_child(label)
	var panel_b := Panel.new()
	panel_b.position = Vector2(100.0, 100.0)
	panel_b.size = Vector2(200.0, 200.0)
	base.add_child(panel_b)
	var hidden := Panel.new()
	hidden.position = Vector2(0.0, 0.0)
	hidden.size = Vector2(400.0, 400.0)
	hidden.visible = false
	base.add_child(hidden)
	var overlay := _attach_overlay(base)

	var to_global := base.get_global_transform()
	assert_eq(KoharuQuestionOverlay.control_at_point(base, to_global * Vector2(20.0, 15.0), overlay), label, "deepest child wins")
	assert_eq(KoharuQuestionOverlay.control_at_point(base, to_global * Vector2(150.0, 150.0), overlay), panel_b, "later sibling draws on top")
	assert_eq(KoharuQuestionOverlay.control_at_point(base, to_global * Vector2(30.0, 150.0), overlay), panel_a)
	assert_eq(KoharuQuestionOverlay.control_at_point(base, to_global * Vector2(500.0, 500.0), overlay), base, "falls back to the root control")
	assert_eq(KoharuQuestionOverlay.control_at_point(base, to_global * Vector2(20.0, 15.0), overlay), label, "hidden panel is ignored")


func test_selection_over_named_region_control_reports_control_class_and_path() -> void:
	var base := _make_base()
	var panel := Panel.new()
	panel.name = "InspectorLike"
	panel.position = Vector2(100.0, 100.0)
	panel.size = Vector2(200.0, 200.0)
	base.add_child(panel)
	var overlay := _attach_overlay(base)
	watch_signals(overlay)
	overlay._gui_input(_mouse_button(Vector2(150.0, 150.0), true))
	overlay._gui_input(_mouse_motion(Vector2(250.0, 220.0)))
	overlay._gui_input(_mouse_button(Vector2(250.0, 220.0), false))
	var region: Dictionary = get_signal_parameters(overlay, "region_selected")[0]
	assert_eq(region["name"], "unknown")
	assert_eq(region["control_class"], "Panel")
	assert_eq(region["control_path"], "InspectorLike")


func test_scaling_keeps_overlay_full_rect_and_updates_hint_metrics() -> void:
	var base := _make_base()
	var overlay := _attach_overlay(base)
	var hint := overlay.find_child("Hint", true, false) as Label
	var normal_height := hint.size.y
	overlay.set_ui_scale(1.5)
	assert_eq(overlay.size, Vector2(800.0, 600.0), "scaling never shrinks the full-window hit area")
	assert_eq(hint.get_theme_font_size("font_size"), int(round(13.0 * 1.5)))
	assert_true(hint.size.y > normal_height)
	assert_almost_eq(hint.position.y, 22.0 * 1.5, 0.001)
