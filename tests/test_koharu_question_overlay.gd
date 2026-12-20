extends GutTest

const KoharuTheme := preload("res://addons/koharu/core/koharu_theme.gd")
const KoharuQuestionOverlay := preload("res://addons/koharu/ui/koharu_question_overlay.gd")

var _theme: KoharuTheme
var _base: Control


func before_each() -> void:
	_theme = KoharuTheme.derive(Color("#252723"), Color("#699CE8"))
	_base = Control.new()
	_base.size = Vector2(800, 600)
	add_child_autofree(_base)


func _mount(ui_scale: float = 1.0) -> KoharuQuestionOverlay:
	var overlay := KoharuQuestionOverlay.new()
	_base.add_child(overlay)
	overlay.setup(_theme, ui_scale)
	return overlay


func _button(position: Vector2, pressed: bool, button: int = MOUSE_BUTTON_LEFT) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	event.position = position
	return event


func _motion(position: Vector2) -> InputEventMouseMotion:
	var event := InputEventMouseMotion.new()
	event.position = position
	return event


func test_overlay_is_a_full_window_stop_layer_with_focus_none() -> void:
	var overlay := _mount()
	assert_true(overlay.visible)
	assert_eq(overlay.get_parent(), _base)
	assert_eq(overlay.mouse_filter, Control.MOUSE_FILTER_STOP, "active overlay captures the selection gesture")
	assert_eq(overlay.focus_mode, Control.FOCUS_NONE, "overlay never steals keyboard focus")
	assert_eq(overlay.position, Vector2.ZERO)
	assert_eq(overlay.size, _base.size, "overlay covers the whole editor base control")
	_base.size = Vector2(1024, 768)
	await get_tree().process_frame
	assert_eq(overlay.size, Vector2(1024, 768), "overlay follows the editor base control size")


func test_drag_then_release_emits_normalized_rect_and_restores_mouse_passthrough() -> void:
	var overlay := _mount()
	watch_signals(overlay)
	overlay._gui_input(_button(Vector2(100, 80), true))
	assert_eq(overlay.selection_rect(), Rect2(100, 80, 0, 0), "press starts an empty selection")
	overlay._gui_input(_motion(Vector2(180, 140)))
	assert_eq(overlay.selection_rect(), Rect2(100, 80, 80, 60))
	overlay._gui_input(_button(Vector2(240, 200), false))
	assert_eq(overlay.selection_rect(), Rect2(100, 80, 140, 120))
	assert_signal_emit_count(overlay, "selection_made", 1)
	assert_signal_emitted_with_parameters(overlay, "selection_made", [Rect2(100, 80, 140, 120)])
	assert_false(overlay.visible, "overlay hides as soon as the selection is made")
	assert_eq(overlay.mouse_filter, Control.MOUSE_FILTER_IGNORE, "hidden overlay restores mouse passthrough")


func test_reverse_drag_normalizes_rect_and_click_selects_a_point() -> void:
	var reversed := _mount()
	watch_signals(reversed)
	reversed._gui_input(_button(Vector2(240, 200), true))
	reversed._gui_input(_motion(Vector2(100, 80)))
	reversed._gui_input(_button(Vector2(100, 80), false))
	assert_signal_emitted_with_parameters(reversed, "selection_made", [Rect2(100, 80, 140, 120)], 0)

	var clicked := _mount()
	watch_signals(clicked)
	clicked._gui_input(_button(Vector2(321, 123), true))
	clicked._gui_input(_button(Vector2(321, 123), false))
	assert_signal_emitted_with_parameters(clicked, "selection_made", [Rect2(321, 123, 0, 0)], 0)


func test_ignores_non_left_buttons_stray_events_and_closed_overlay() -> void:
	var overlay := _mount()
	watch_signals(overlay)
	overlay._gui_input(_motion(Vector2(50, 50)))
	overlay._gui_input(_button(Vector2(50, 50), false))
	assert_signal_emit_count(overlay, "selection_made", 0, "motion and release without press are ignored")
	overlay._gui_input(_button(Vector2(50, 50), true, MOUSE_BUTTON_RIGHT))
	overlay._gui_input(_button(Vector2(50, 50), false, MOUSE_BUTTON_RIGHT))
	assert_signal_emit_count(overlay, "selection_made", 0, "right button is not a selection gesture")
	assert_true(overlay.visible)
	overlay.close()
	assert_false(overlay.visible)
	assert_eq(overlay.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	overlay._gui_input(_button(Vector2(10, 10), true))
	overlay._gui_input(_motion(Vector2(60, 60)))
	overlay._gui_input(_button(Vector2(60, 60), false))
	assert_signal_emit_count(overlay, "selection_made", 0, "closed overlay ignores stray gestures")


func test_theme_and_scale_can_be_updated_live() -> void:
	var overlay := _mount()
	overlay.set_ui_scale(1.5)
	overlay.apply_theme(KoharuTheme.derive(Color("#EBE8DF"), Color("#699CE8")))
	assert_eq(overlay.mouse_filter, Control.MOUSE_FILTER_STOP, "theme/scale updates keep the overlay active")
	assert_true(overlay.visible)
