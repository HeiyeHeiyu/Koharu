extends GutTest

const KoharuQuestionCard := preload("res://addons/koharu/ui/koharu_question_card.gd")
const KoharuQuestionCopy := preload("res://addons/koharu/core/koharu_question_copy.gd")
const KoharuTheme := preload("res://addons/koharu/core/koharu_theme.gd")

var _card: KoharuQuestionCard
var _copy: KoharuQuestionCopy


func before_each() -> void:
	_copy = KoharuQuestionCopy.new()
	_card = KoharuQuestionCard.new()
	add_child_autofree(_card)
	_card.setup(_copy, KoharuTheme.derive(KoharuTheme.FALLBACK_BASE, KoharuTheme.FALLBACK_ACCENT), PackedStringArray(["LXGW WenKai", "KaiTi"]), 1.0)


func _key(keycode: int) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.physical_keycode = keycode
	event.pressed = true
	return event


func _input_edit() -> LineEdit:
	return _card.find_child("QuestionInput", true, false) as LineEdit


func _chip(index: int) -> Button:
	return (_card.find_child("QuickQuestions", true, false) as HFlowContainer).get_child(index) as Button


func _feedback() -> Label:
	return _card.find_child("Feedback", true, false) as Label


func test_content_data_covers_question_mode_copy_without_banned_punctuation() -> void:
	assert_eq(_copy.copy("saved_toast"), "这个我记下来了，回头一起看。")
	assert_eq(_copy.copy("overlay_hint"), "框选或点选一处 · Esc 取消")
	assert_ne(_copy.copy("card_title"), "")
	assert_ne(_copy.copy("input_placeholder"), "")
	assert_ne(_copy.copy("hint"), "")
	assert_ne(_copy.copy("save_failed"), "")
	assert_eq(_copy.copy("missing_key"), "")
	assert_eq(_copy.quick_questions(), PackedStringArray(["这里为什么是灰的？", "这个是做什么用的？", "为什么改不了？"]))
	for value: Variant in [str(_copy.copy("saved_toast")), str(_copy.copy("overlay_hint")), str(_copy.copy("card_title")), str(_copy.copy("input_placeholder")), str(_copy.copy("hint")), str(_copy.copy("save_failed"))]:
		for banned: String in ["！", "!", "主人", "您", "让我来帮你"]:
			assert_false(str(value).contains(banned), "question copy must not contain banned wording: %s" % str(value))


func test_card_builds_title_placeholder_chip_buttons_and_focusable_input() -> void:
	assert_eq((_card.find_child("Title", true, false) as Label).text, _copy.copy("card_title"))
	assert_eq((_card.find_child("Hint", true, false) as Label).text, _copy.copy("hint"))
	var input := _input_edit()
	assert_not_null(input)
	assert_true(input.editable)
	assert_eq(input.placeholder_text, _copy.copy("input_placeholder"))
	assert_eq(_card.question_text(), "")
	var chips := _card.find_child("QuickQuestions", true, false) as HFlowContainer
	assert_eq(chips.get_child_count(), 3)
	for i in 3:
		assert_eq((chips.get_child(i) as Button).text, _copy.quick_questions()[i])
	assert_eq(_card.mouse_filter, Control.MOUSE_FILTER_STOP, "clicks inside the card do not fall through to the editor")
	assert_false(_feedback().visible, "error feedback starts hidden")
	assert_eq((_card.find_child("Content", true, false) as VBoxContainer).get_theme_constant("separation"), 10)


func test_quick_question_chip_fills_input_and_can_be_edited_then_enter_submits() -> void:
	watch_signals(_card)
	var chip := _chip(0)
	assert_eq(chip.text, "这里为什么是灰的？")
	chip.pressed.emit()
	assert_eq(_card.question_text(), "这里为什么是灰的？", "chip fills the input")
	assert_eq(_input_edit().caret_column, "这里为什么是灰的？".length(), "caret lands at the end for editing")
	_input_edit().text = "这里为什么是灰的？能改吗？"
	_card._input(_key(KEY_ENTER))
	assert_signal_emitted_with_parameters(_card, "submitted", ["这里为什么是灰的？能改吗？"])
	assert_signal_not_emitted(_card, "cancelled")


func test_submit_trims_input_and_empty_input_is_not_submitted() -> void:
	watch_signals(_card)
	_card._input(_key(KEY_ENTER))
	assert_signal_not_emitted(_card, "submitted", "empty question is not submitted")
	_input_edit().text = "   "
	_card._input(_key(KEY_KP_ENTER))
	assert_signal_not_emitted(_card, "submitted", "whitespace-only question is not submitted")
	_input_edit().text = "  这个节点是做什么用的？  "
	_card._input(_key(KEY_KP_ENTER))
	assert_signal_emitted_with_parameters(_card, "submitted", ["这个节点是做什么用的？"])


func test_escape_cancels_and_error_feedback_clears_on_typing() -> void:
	watch_signals(_card)
	_card._input(_key(KEY_ESCAPE))
	assert_signal_emitted(_card, "cancelled")
	assert_signal_not_emitted(_card, "submitted")
	_card.show_error("没记下来，稍后再试一次。")
	assert_true(_feedback().visible)
	assert_eq(_feedback().text, "没记下来，稍后再试一次。")
	_input_edit().text = "再试一次"
	_input_edit().text_changed.emit("再试一次")
	assert_false(_feedback().visible, "typing dismisses the failure hint")


func test_card_only_handles_its_own_visible_keyboard_state() -> void:
	watch_signals(_card)
	_card.visible = false
	_card._input(_key(KEY_ENTER))
	_card._input(_key(KEY_ESCAPE))
	assert_signal_not_emitted(_card, "submitted")
	assert_signal_not_emitted(_card, "cancelled")
	_card.visible = true
	var release := _key(KEY_ESCAPE)
	release.pressed = false
	_card._input(release)
	var echo := _key(KEY_ESCAPE)
	echo.echo = true
	_card._input(echo)
	assert_signal_not_emitted(_card, "cancelled", "release and echo events are ignored")


func test_place_position_prefers_below_then_above_and_clamps_to_bounds() -> void:
	var bounds := Rect2(0.0, 0.0, 800.0, 600.0)
	var card_size := Vector2(300.0, 120.0)
	assert_eq(KoharuQuestionCard.place_position(card_size, Rect2(100.0, 100.0, 40.0, 30.0), bounds, 12.0, 10.0), Vector2(100.0, 140.0))
	assert_eq(KoharuQuestionCard.place_position(card_size, Rect2(100.0, 540.0, 40.0, 30.0), bounds, 12.0, 10.0), Vector2(100.0, 410.0), "moves above when below does not fit")
	assert_eq(KoharuQuestionCard.place_position(card_size, Rect2(760.0, 100.0, 40.0, 30.0), bounds, 12.0, 10.0), Vector2(488.0, 140.0), "clamps horizontally inside the editor")
	assert_eq(KoharuQuestionCard.place_position(card_size, Rect2(0.0, 0.0, 5.0, 5.0), bounds, 12.0, 10.0), Vector2(12.0, 15.0))


func test_ui_scale_reflows_fonts_and_minimum_width() -> void:
	_card.set_ui_scale(1.5)
	assert_eq(_card.custom_minimum_size.x, 440.0 * 1.5)
	assert_true(_card.size.x >= 440.0 * 1.5)
	assert_eq(_input_edit().get_theme_font_size("font_size"), int(round(17.0 * 1.5)))
	assert_eq(_chip(0).get_theme_font_size("font_size"), int(round(14.0 * 1.5)))
	assert_eq(_card.size.x, maxf(440.0 * 1.5, _card.get_combined_minimum_size().x))
	var scaled := KoharuQuestionCard.place_position(Vector2(300.0, 120.0), Rect2(100.0, 100.0, 40.0, 30.0), Rect2(0.0, 0.0, 800.0, 600.0), 18.0, 15.0)
	assert_eq(scaled, Vector2(100.0, 145.0))
