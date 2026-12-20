extends GutTest

const KoharuTheme := preload("res://addons/koharu/core/koharu_theme.gd")
const KoharuQuestionCopy := preload("res://addons/koharu/core/koharu_question_copy.gd")
const KoharuQuestionCard := preload("res://addons/koharu/ui/koharu_question_card.gd")

var _theme: KoharuTheme
var _copy: KoharuQuestionCopy
var _base: Control
var _previous: Button


func before_each() -> void:
	_theme = KoharuTheme.derive(Color("#252723"), Color("#699CE8"))
	_copy = KoharuQuestionCopy.new()
	_base = Control.new()
	_base.size = Vector2(1280, 720)
	add_child_autofree(_base)
	_previous = Button.new()
	_previous.name = "PreviousFocus"
	_base.add_child(_previous)


func _mount(ui_scale: float = 1.0) -> KoharuQuestionCard:
	var card := KoharuQuestionCard.new()
	_base.add_child(card)
	card.setup(_theme, _copy, PackedStringArray(["KaiTi"]), ui_scale)
	return card


func _input_of(card: KoharuQuestionCard) -> LineEdit:
	return card.find_child("QuestionInput", true, false) as LineEdit


func _chips(card: KoharuQuestionCard) -> Array[Button]:
	var result: Array[Button] = []
	for node: Node in card.find_children("QuickQuestion_*", "Button", true, false):
		result.append(node as Button)
	result.sort_custom(func(a: Button, b: Button) -> bool: return str(a.name) < str(b.name))
	return result


func _feedback(card: KoharuQuestionCard) -> Label:
	return card.find_child("Feedback", true, false) as Label


func _key(keycode: int, ctrl: bool = false, alt: bool = false, shift: bool = false) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.physical_keycode = keycode
	event.ctrl_pressed = ctrl
	event.alt_pressed = alt
	event.shift_pressed = shift
	event.pressed = true
	return event


func test_card_is_a_non_modal_control_with_handwriting_input_and_three_quick_chips() -> void:
	var card := _mount()
	assert_true(card is Control)
	assert_false((card as Node) is Window, "question card is an in-editor Control, never a Window")
	assert_eq(card.mouse_filter, Control.MOUSE_FILTER_STOP)
	assert_eq(card.focus_mode, Control.FOCUS_NONE, "card itself never takes keyboard focus")
	assert_eq(card.find_children("*", "Window", true, false).size(), 0, "no windows / dialogs")
	assert_eq(card.find_children("*", "AcceptDialog", true, false).size(), 0, "no modal dialogs")
	assert_false(card.visible, "card starts hidden")
	var input := _input_of(card)
	assert_not_null(input)
	assert_eq(input.placeholder_text, _copy.input_placeholder())
	assert_eq(input.focus_mode, Control.FOCUS_ALL, "only the single-line input is focusable")
	var chip_texts := []
	for chip: Button in _chips(card):
		chip_texts.append(chip.text)
		assert_eq(chip.focus_mode, Control.FOCUS_NONE, "quick chips never steal keyboard focus")
	assert_eq(chip_texts, ["这里为什么是灰的？", "这个是做什么用的？", "为什么改不了？"])
	assert_eq(_feedback(card).text, _copy.hint_text())
	var font := input.get_theme_font("font")
	assert_true(font is SystemFont, "the input uses the handwriting system font")
	assert_true((font as SystemFont).font_names.has("KaiTi"))


func test_open_auto_focuses_input_and_close_restores_previous_focus() -> void:
	var card := _mount()
	_previous.grab_focus()
	assert_eq(get_viewport().gui_get_focus_owner(), _previous)
	card.open()
	assert_true(card.visible)
	var input := _input_of(card)
	assert_true(input.has_focus(), "input is auto-focused when the card opens")
	assert_eq(get_viewport().gui_get_focus_owner(), input)
	card.close()
	assert_false(card.visible)
	assert_false(input.has_focus())
	assert_eq(get_viewport().gui_get_focus_owner(), _previous, "closing restores the editor focus owner")


func test_quick_chip_fills_input_for_further_editing_and_keeps_focus() -> void:
	var card := _mount()
	card.open()
	var input := _input_of(card)
	var chips := _chips(card)
	chips[1].pressed.emit()
	assert_eq(input.text, "这个是做什么用的？", "a chip fills the input in one click")
	assert_eq(input.caret_column, input.text.length(), "caret goes to the end so the text can be edited right away")
	assert_true(input.has_focus(), "input keeps focus after picking a chip")
	input.text = "这个是做什么用的？改一下"
	assert_eq(input.text, "这个是做什么用的？改一下", "filled text stays editable")


func test_enter_submits_trimmed_text_and_blank_text_is_not_submitted() -> void:
	var card := _mount()
	watch_signals(card)
	card.open()
	var input := _input_of(card)
	input.text = "  这里为什么是灰的？  "
	input.text_submitted.emit(input.text)
	assert_signal_emit_count(card, "submitted", 1)
	assert_signal_emitted_with_parameters(card, "submitted", ["这里为什么是灰的？"])
	assert_signal_emit_count(card, "cancelled", 0)
	input.text = "   "
	input.text_submitted.emit(input.text)
	assert_signal_emit_count(card, "submitted", 1, "blank question is not submitted")
	assert_true(input.has_focus(), "blank submit keeps typing in the input")


func test_escape_cancels_and_hidden_card_ignores_keys() -> void:
	var card := _mount()
	watch_signals(card)
	card.open()
	var input := _input_of(card)
	input.text = "写了一半"
	get_viewport().push_input(_key(KEY_ESCAPE))
	assert_signal_emit_count(card, "cancelled", 1)
	assert_signal_emit_count(card, "submitted", 0)
	assert_signal_emit_count(card, "cancelled", 1, "Esc emits cancel once")
	card.close()
	get_viewport().push_input(_key(KEY_ESCAPE))
	assert_signal_emit_count(card, "cancelled", 1, "hidden card ignores Esc")
	var reopened := _mount()
	watch_signals(reopened)
	reopened.open()
	get_viewport().push_input(_key(KEY_ESCAPE, true))
	assert_signal_emit_count(reopened, "cancelled", 0, "modified Esc is not a plain cancel")


func test_show_save_error_keeps_card_open_shows_feedback_and_refocuses_input() -> void:
	var card := _mount()
	card.open()
	var input := _input_of(card)
	input.release_focus()
	card.show_save_error(_copy.save_failed())
	assert_eq(_feedback(card).text, _copy.save_failed())
	assert_true(card.visible, "card stays open so the typed question is not lost")
	assert_true(input.has_focus(), "input is focused again for a retry")
	assert_eq(_feedback(card).text, _copy.save_failed(), "feedback stays until the user edits again")
	input.text = "再试一次"
	input.text_changed.emit(input.text)
	assert_eq(_feedback(card).text, _copy.hint_text(), "typing resets the error back to the hint")


func test_ui_scale_relayouts_metrics_and_fonts() -> void:
	var base_card := _mount(1.0)
	base_card.open()
	var base_input := _input_of(base_card)
	var base_font_size := base_input.get_theme_font_size("font_size")
	var base_input_height := base_input.custom_minimum_size.y
	var base_width := base_card.get_combined_minimum_size().x
	var base_height := base_card.get_combined_minimum_size().y
	assert_lt(base_height, 200.0, "card height hugs the input, one chip row and the hint (no empty autowrap gap)")
	var base_chip := _chips(base_card)[0]

	var scaled := _mount(1.5)
	scaled.open()
	var scaled_input := _input_of(scaled)
	assert_eq(scaled_input.get_theme_font_size("font_size"), int(round(float(base_font_size) * 1.5)), "input font size scales")
	assert_almost_eq(scaled_input.custom_minimum_size.y, base_input_height * 1.5, 0.01, "input height scales")
	assert_almost_eq(scaled.get_combined_minimum_size().x, base_width * 1.5, 0.01, "card width scales")
	assert_lt(scaled.get_combined_minimum_size().y, 320.0, "scaled card height stays compact")
	assert_gt(_chips(scaled)[0].get_theme_font_size("font_size"), base_chip.get_theme_font_size("font_size"), "chip font scales")
	assert_almost_eq(_chips(scaled)[0].custom_minimum_size.y, base_chip.custom_minimum_size.y * 1.5, 0.01, "chip height scales")
	scaled.set_ui_scale(1.0)
	assert_eq(scaled_input.get_theme_font_size("font_size"), base_font_size, "runtime scale change relayouts the card")
	assert_almost_eq(scaled.get_combined_minimum_size().x, base_width, 0.01)
