@tool
class_name KoharuQuestionCard
extends PanelContainer

## 疑问模式的非模态问句卡（[Control] 组合，不是 Window / 弹窗）：
## 自动聚焦的单行手写风输入框 + 3 个常用问句快捷条（一键填入再改）+ 按键提示。
## Enter 保存（[signal submitted]，空白问句不提交）、Esc 取消（[signal cancelled]）；
## 保存失败由插件调 [method show_save_error] 把提示换成失败文案并重新聚焦输入框。
## 只覆盖自己矩形（`mouse_filter = STOP`、`focus_mode = NONE`），快捷条不抢焦点；
## 打开时记住原焦点持有者，关闭时还回去。颜色全部来自 [KoharuTheme] token，
## 字号 / 内边距 / 圆角 / 最小尺寸随 `_ui_scale` 重排。

signal submitted(question: String)
signal cancelled

const BASE_MIN_WIDTH := 500.0
const BASE_PADDING := 14.0
const BASE_SEPARATION := 10.0
const BASE_RADIUS := 8.0
const BASE_BORDER_WIDTH := 1.0
const BASE_FOCUS_BORDER_WIDTH := 2.0
const BASE_INPUT_FONT_SIZE := 17
const BASE_INPUT_HEIGHT := 34.0
const BASE_INPUT_RADIUS := 5.0
const BASE_INPUT_PAD_X := 9.0
const BASE_INPUT_PAD_Y := 5.0
const BASE_CHIP_FONT_SIZE := 13
const BASE_CHIP_HEIGHT := 26.0
const BASE_CHIP_RADIUS := 10.0
const BASE_CHIP_PAD_X := 10.0
const BASE_CHIP_PAD_Y := 4.0
const BASE_CHIP_GAP := 6.0
const BASE_HINT_FONT_SIZE := 12

const INPUT_BG_ALPHA := 0.06
const PLACEHOLDER_ALPHA := 0.5
const SELECTION_ALPHA := 0.3
const CHIP_BG_ALPHA := 0.05
const CHIP_HOVER_BG_ALPHA := 0.14
const CHIP_PRESSED_BG_ALPHA := 0.24
const HINT_ALPHA := 0.72

var _theme: KoharuTheme
var _copy: KoharuQuestionCopy
var _font_names: PackedStringArray = PackedStringArray()
var _ui_scale: float = 1.0

var _panel_style: StyleBoxFlat
var _input_normal_style: StyleBoxFlat
var _input_focus_style: StyleBoxFlat
var _chip_normal_style: StyleBoxFlat
var _chip_hover_style: StyleBoxFlat
var _chip_pressed_style: StyleBoxFlat

var _layout: VBoxContainer
var _input_edit: LineEdit
var _chips: HFlowContainer
var _quick_chips: Array[Button] = []
var _feedback: Label
var _error_shown: bool = false
var _previous_focus: Control = null


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE


## 只在节点已加入场景树后调用（插件先 `add_child` 再 `setup`）。
## `editor_theme` 非空时作为基底主题（默认控件字体等走编辑器主题），颜色仍由 `koharu_theme` token 覆盖。
func setup(
		koharu_theme: KoharuTheme,
		copy: KoharuQuestionCopy,
		font_names: PackedStringArray = PackedStringArray(),
		ui_scale: float = 1.0,
		editor_theme: Theme = null) -> void:
	_theme = koharu_theme
	_copy = copy
	_font_names = font_names
	_ui_scale = maxf(ui_scale, 0.1)
	if editor_theme != null:
		theme = editor_theme
	if _layout == null:
		_build_ui()
	_apply_metrics()
	_apply_colors()


## 显示卡片、清空输入、回到提示文案，并把焦点自动放到输入框（记住原焦点持有者）。
func open() -> void:
	if _input_edit == null:
		return
	var focus_owner := _current_focus_owner()
	_previous_focus = focus_owner if focus_owner != _input_edit else null
	_input_edit.text = ""
	_show_hint()
	visible = true
	_input_edit.grab_focus()
	_input_edit.caret_column = 0


## 隐藏卡片并把焦点还给打开前的控件（若仍有效）。
func close() -> void:
	visible = false
	if _input_edit != null and _input_edit.has_focus():
		_input_edit.release_focus()
	if _previous_focus != null:
		var previous := _previous_focus
		_previous_focus = null
		if is_instance_valid(previous) and previous.is_inside_tree() and previous.is_visible_in_tree():
			previous.grab_focus()


## 保存失败：卡片保持打开，把底部提示换成失败文案并重新聚焦输入框（可重试）。
func show_save_error(text: String) -> void:
	_error_shown = true
	if _feedback != null:
		_feedback.text = text
	_apply_feedback_color()
	if _input_edit != null:
		_input_edit.grab_focus()


func apply_theme(theme: KoharuTheme) -> void:
	if theme == null:
		return
	_theme = theme
	_apply_colors()


func set_ui_scale(factor: float) -> void:
	var safe := maxf(factor, 0.1)
	if is_equal_approx(safe, _ui_scale):
		return
	_ui_scale = safe
	if _layout != null:
		_apply_metrics()


func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey:
		return
	var key_event := event as InputEventKey
	if not key_event.pressed or key_event.echo:
		return
	var key := key_event.keycode if key_event.keycode != KEY_NONE else key_event.physical_keycode
	if key != KEY_ESCAPE:
		return
	if key_event.ctrl_pressed or key_event.alt_pressed or key_event.shift_pressed or key_event.meta_pressed:
		return
	get_viewport().set_input_as_handled()
	cancelled.emit()


func _build_ui() -> void:
	_panel_style = StyleBoxFlat.new()
	add_theme_stylebox_override("panel", _panel_style)

	_layout = VBoxContainer.new()
	_layout.name = "Layout"
	_layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_layout)

	_input_edit = LineEdit.new()
	_input_edit.name = "QuestionInput"
	_input_edit.focus_mode = Control.FOCUS_ALL
	_input_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input_edit.placeholder_text = _copy.input_placeholder() if _copy != null else ""
	_input_normal_style = StyleBoxFlat.new()
	_input_focus_style = StyleBoxFlat.new()
	_input_focus_style.draw_center = false
	_input_edit.add_theme_stylebox_override("normal", _input_normal_style)
	_input_edit.add_theme_stylebox_override("focus", _input_focus_style)
	_input_edit.text_submitted.connect(_on_text_submitted)
	_input_edit.text_changed.connect(_on_input_text_changed)
	_layout.add_child(_input_edit)

	_chips = HFlowContainer.new()
	_chips.name = "QuickQuestions"
	_chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chips.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_layout.add_child(_chips)
	_chip_normal_style = StyleBoxFlat.new()
	_chip_hover_style = StyleBoxFlat.new()
	_chip_pressed_style = StyleBoxFlat.new()
	var chip_focus_style := StyleBoxEmpty.new()
	var quick_questions: PackedStringArray = _copy.quick_questions() if _copy != null else PackedStringArray()
	_quick_chips.clear()
	for index in quick_questions.size():
		var chip := Button.new()
		chip.name = "QuickQuestion_%d" % index
		chip.text = quick_questions[index]
		chip.focus_mode = Control.FOCUS_NONE
		chip.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		chip.add_theme_stylebox_override("normal", _chip_normal_style)
		chip.add_theme_stylebox_override("hover", _chip_hover_style)
		chip.add_theme_stylebox_override("pressed", _chip_pressed_style)
		chip.add_theme_stylebox_override("hover_pressed", _chip_pressed_style)
		chip.add_theme_stylebox_override("focus", chip_focus_style)
		chip.pressed.connect(_on_quick_question_pressed.bind(quick_questions[index]))
		_chips.add_child(chip)
		_quick_chips.append(chip)

	_feedback = Label.new()
	_feedback.name = "Feedback"
	_feedback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_feedback.text = _copy.hint_text() if _copy != null else ""
	_layout.add_child(_feedback)


func _apply_metrics() -> void:
	var ui := _ui_scale
	custom_minimum_size = Vector2(BASE_MIN_WIDTH * ui, 0.0)
	var padding := BASE_PADDING * ui
	_panel_style.content_margin_left = padding
	_panel_style.content_margin_right = padding
	_panel_style.content_margin_top = padding
	_panel_style.content_margin_bottom = padding
	_panel_style.set_corner_radius_all(int(round(BASE_RADIUS * ui)))
	_panel_style.set_border_width_all(maxi(int(round(BASE_BORDER_WIDTH * ui)), 1))
	_layout.add_theme_constant_override("separation", int(round(BASE_SEPARATION * ui)))

	_input_edit.custom_minimum_size = Vector2(0.0, BASE_INPUT_HEIGHT * ui)
	_input_edit.add_theme_font_size_override("font_size", maxi(roundi(float(BASE_INPUT_FONT_SIZE) * ui), 1))
	for input_style: StyleBoxFlat in [_input_normal_style, _input_focus_style]:
		input_style.content_margin_left = BASE_INPUT_PAD_X * ui
		input_style.content_margin_right = BASE_INPUT_PAD_X * ui
		input_style.content_margin_top = BASE_INPUT_PAD_Y * ui
		input_style.content_margin_bottom = BASE_INPUT_PAD_Y * ui
		input_style.set_corner_radius_all(int(round(BASE_INPUT_RADIUS * ui)))
	_input_normal_style.set_border_width_all(maxi(int(round(BASE_BORDER_WIDTH * ui)), 1))
	_input_focus_style.set_border_width_all(maxi(int(round(BASE_FOCUS_BORDER_WIDTH * ui)), 1))

	var chip_font_size := maxi(roundi(float(BASE_CHIP_FONT_SIZE) * ui), 1)
	for chip: Button in _quick_chips:
		chip.custom_minimum_size = Vector2(0.0, BASE_CHIP_HEIGHT * ui)
		chip.add_theme_font_size_override("font_size", chip_font_size)
	for chip_style: StyleBoxFlat in [_chip_normal_style, _chip_hover_style, _chip_pressed_style]:
		chip_style.content_margin_left = BASE_CHIP_PAD_X * ui
		chip_style.content_margin_right = BASE_CHIP_PAD_X * ui
		chip_style.content_margin_top = BASE_CHIP_PAD_Y * ui
		chip_style.content_margin_bottom = BASE_CHIP_PAD_Y * ui
		chip_style.set_corner_radius_all(int(round(BASE_CHIP_RADIUS * ui)))
		chip_style.set_border_width_all(maxi(int(round(BASE_BORDER_WIDTH * ui)), 1))
	_chips.add_theme_constant_override("h_separation", int(round(BASE_CHIP_GAP * ui)))
	_chips.add_theme_constant_override("v_separation", int(round(BASE_CHIP_GAP * ui)))

	_feedback.add_theme_font_size_override("font_size", maxi(roundi(float(BASE_HINT_FONT_SIZE) * ui), 1))


func _apply_colors() -> void:
	if _theme == null:
		return
	var ink := _theme.color(KoharuTheme.TOKEN_INK)
	var line := _theme.color(KoharuTheme.TOKEN_LINE)
	var surface := _theme.color(KoharuTheme.TOKEN_SURFACE)
	var accent := _theme.color(KoharuTheme.TOKEN_ACCENT)

	_panel_style.bg_color = surface
	_panel_style.border_color = line

	_input_normal_style.bg_color = _with_alpha(ink, INPUT_BG_ALPHA)
	_input_normal_style.border_color = line
	_input_focus_style.bg_color = _with_alpha(accent, 0.0)
	_input_focus_style.border_color = accent
	_input_edit.add_theme_font_override("font", _make_handwriting_font(_font_names))
	_input_edit.add_theme_color_override("font_color", ink)
	_input_edit.add_theme_color_override("font_placeholder_color", _with_alpha(ink, PLACEHOLDER_ALPHA))
	_input_edit.add_theme_color_override("caret_color", accent)
	_input_edit.add_theme_color_override("selection_color", _with_alpha(accent, SELECTION_ALPHA))
	_input_edit.add_theme_color_override("font_selected_color", ink)

	_chip_normal_style.bg_color = _with_alpha(ink, CHIP_BG_ALPHA)
	_chip_normal_style.border_color = line
	_chip_hover_style.bg_color = _with_alpha(accent, CHIP_HOVER_BG_ALPHA)
	_chip_hover_style.border_color = accent
	_chip_pressed_style.bg_color = _with_alpha(accent, CHIP_PRESSED_BG_ALPHA)
	_chip_pressed_style.border_color = accent
	for chip: Button in _quick_chips:
		for color_name: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
			chip.add_theme_color_override(color_name, ink)

	_apply_feedback_color()


func _apply_feedback_color() -> void:
	if _feedback == null or _theme == null:
		return
	var color := _theme.color(KoharuTheme.TOKEN_ERROR) if _error_shown \
		else _with_alpha(_theme.color(KoharuTheme.TOKEN_INK), HINT_ALPHA)
	_feedback.add_theme_color_override("font_color", color)


func _show_hint() -> void:
	_error_shown = false
	if _feedback != null and _copy != null:
		_feedback.text = _copy.hint_text()
	_apply_feedback_color()


func _submit(raw: String) -> void:
	var text := raw.strip_edges()
	if text.is_empty():
		if _input_edit != null:
			_input_edit.grab_focus()
		return
	submitted.emit(text)


func _on_text_submitted(text: String) -> void:
	_submit(text)


func _on_input_text_changed(_new_text: String) -> void:
	if _error_shown:
		_show_hint()


func _on_quick_question_pressed(text: String) -> void:
	if _input_edit == null:
		return
	_input_edit.text = text
	_input_edit.caret_column = text.length()
	if _error_shown:
		_show_hint()
	_input_edit.grab_focus()


func _current_focus_owner() -> Control:
	if not is_inside_tree():
		return null
	var viewport := get_viewport()
	return viewport.gui_get_focus_owner() if viewport != null else null


static func _make_handwriting_font(font_names: PackedStringArray) -> SystemFont:
	var font := SystemFont.new()
	font.font_names = font_names
	font.allow_system_fallback = true
	return font


static func _with_alpha(color: Color, alpha: float) -> Color:
	return Color(color.r, color.g, color.b, clampf(alpha, 0.0, 1.0))
