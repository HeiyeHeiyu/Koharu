@tool
class_name KoharuQuestionCard
extends PanelContainer

## 非模态问句卡（挂在编辑器 base control 上、贴着选区出现；不独占、不阻塞编辑器）。
## 一页：标题、自动聚焦的手写风单行输入框、常用问句快捷条（点一下填入、可再改）、
## 操作提示与保存失败提示。Enter 发出 [signal submitted]（空问句不提交），Esc 发出 [signal cancelled]。
## 文案来自 [KoharuQuestionCopy]，颜色只从 [KoharuTheme] token 取；尺寸随 `ui_scale` 重排。

signal submitted(question: String)
signal cancelled

const BASE_WIDTH := 440.0
const BASE_PADDING := 16.0
const BASE_GAP := 10.0
const BASE_RADIUS := 10.0
const BASE_BORDER_WIDTH := 1.0
const BASE_SHADOW_SIZE := 8.0
const BASE_SHADOW_OFFSET := Vector2(0.0, 3.0)
const BASE_TITLE_FONT_SIZE := 18
const BASE_INPUT_FONT_SIZE := 17
const BASE_CHIP_FONT_SIZE := 14
const BASE_HINT_FONT_SIZE := 12
const BASE_INPUT_MIN_HEIGHT := 38.0
const BASE_CHIP_PAD_X := 10.0
const BASE_CHIP_PAD_Y := 5.0
const BASE_CHIP_RADIUS := 8.0
const BASE_INPUT_RADIUS := 6.0
const BASE_INPUT_PAD_X := 10.0
const BASE_CHIP_GAP := 6.0
const FOCUS_BORDER_MULTIPLIER := 1.5
const BASE_MARGIN := 12.0
const BASE_ANCHOR_GAP := 10.0
const CHIP_BG_ALPHA := 0.14
const CHIP_HOVER_ALPHA := 0.24
const CHIP_PRESSED_ALPHA := 0.32
const INPUT_BG_ALPHA := 0.06
const INPUT_FOCUS_ALPHA := 0.08
const PLACEHOLDER_ALPHA := 0.5
const CARET_SELECTION_ALPHA := 0.3
const SUBTLE_TEXT_ALPHA := 0.72

var _copy: KoharuQuestionCopy
var _theme: KoharuTheme
var _ui_scale: float = 1.0
var _font_names: PackedStringArray = PackedStringArray()
var _handwriting_font: SystemFont

var _panel_style: StyleBoxFlat
var _input_normal_style: StyleBoxFlat
var _input_focus_style: StyleBoxFlat
var _chip_normal_style: StyleBoxFlat
var _chip_hover_style: StyleBoxFlat
var _chip_pressed_style: StyleBoxFlat
var _title_label: Label
var _input_edit: LineEdit
var _chip_container: HFlowContainer
var _chip_buttons: Array[Button] = []
var _hint_label: Label
var _feedback_label: Label
var _content: VBoxContainer


## 先加入树再调用（插件先 `base.add_child(card)` 再 `setup`）。
func setup(copy: KoharuQuestionCopy, theme: KoharuTheme, font_names: PackedStringArray = PackedStringArray(), ui_scale: float = 1.0) -> void:
	_copy = copy
	_theme = theme
	_font_names = font_names
	_ui_scale = maxf(ui_scale, 0.1)
	name = "KoharuQuestionCard"
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	_handwriting_font = _make_handwriting_font(_font_names)
	_build_ui()
	_apply_theme()
	_apply_metrics()
	fit_size()


## 当前输入框里的文本（原样，不裁剪）。
func question_text() -> String:
	return _input_edit.text if _input_edit != null else ""


## 把输入焦点交给输入框（加入树后延迟一帧生效）。
func focus_input() -> void:
	if _input_edit != null:
		_input_edit.grab_focus.call_deferred()


## 显示保存失败等提示并保持输入焦点；再次输入时自动清掉。
func show_error(text: String) -> void:
	if _feedback_label == null:
		return
	_feedback_label.text = text
	_feedback_label.visible = not text.is_empty()
	fit_size()


func apply_theme(theme: KoharuTheme) -> void:
	if theme == null:
		return
	_theme = theme
	_apply_theme()


func set_ui_scale(factor: float) -> void:
	var safe := maxf(factor, 0.1)
	if is_equal_approx(safe, _ui_scale):
		return
	_ui_scale = safe
	_apply_metrics()
	fit_size()


## 按当前内容算出最小尺寸并铺开（宽度至少为基准宽 × 缩放；高度随内容）。
func fit_size() -> void:
	var min_size := get_combined_minimum_size()
	var width := maxf(BASE_WIDTH * _ui_scale, min_size.x)
	size = Vector2(width, min_size.y)


## 贴着选区放置卡片：优先选区下方，放不下改上方；水平方向夹在编辑器范围内。
func place_near(anchor_rect: Rect2, bounds: Rect2) -> void:
	position = place_position(size, anchor_rect, bounds, BASE_MARGIN * _ui_scale, BASE_ANCHOR_GAP * _ui_scale)


static func place_position(card_size: Vector2, anchor_rect: Rect2, bounds: Rect2, margin: float, gap: float) -> Vector2:
	var min_x := bounds.position.x + margin
	var max_x := maxf(bounds.end.x - margin - card_size.x, min_x)
	var min_y := bounds.position.y + margin
	var max_y := maxf(bounds.end.y - margin - card_size.y, min_y)
	var x := clampf(anchor_rect.position.x, min_x, max_x)
	var below_y := anchor_rect.end.y + gap
	var y := below_y if below_y <= max_y else anchor_rect.position.y - gap - card_size.y
	return Vector2(x, clampf(y, min_y, max_y))


func _build_ui() -> void:
	_content = VBoxContainer.new()
	_content.name = "Content"
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_content)

	_title_label = Label.new()
	_title_label.name = "Title"
	_title_label.text = _copy.copy("card_title") if _copy != null else ""
	_title_label.add_theme_font_override("font", _handwriting_font)
	_content.add_child(_title_label)

	_input_edit = LineEdit.new()
	_input_edit.name = "QuestionInput"
	_input_edit.placeholder_text = _copy.copy("input_placeholder") if _copy != null else ""
	_input_edit.add_theme_font_override("font", _handwriting_font)
	_input_edit.text_changed.connect(_on_text_changed)
	_content.add_child(_input_edit)

	_chip_container = HFlowContainer.new()
	_chip_container.name = "QuickQuestions"
	_chip_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(_chip_container)
	if _copy != null:
		for question: String in _copy.quick_questions():
			var chip := Button.new()
			chip.text = question
			chip.focus_mode = Control.FOCUS_NONE
			chip.add_theme_font_override("font", _handwriting_font)
			chip.pressed.connect(_on_chip_pressed.bind(question))
			_chip_container.add_child(chip)
			_chip_buttons.append(chip)

	_hint_label = Label.new()
	_hint_label.name = "Hint"
	_hint_label.text = _copy.copy("hint") if _copy != null else ""
	_content.add_child(_hint_label)

	_feedback_label = Label.new()
	_feedback_label.name = "Feedback"
	_feedback_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feedback_label.visible = false
	_content.add_child(_feedback_label)


func _apply_theme() -> void:
	if _theme == null or _content == null:
		return
	var ink := _theme.color(KoharuTheme.TOKEN_INK)
	var line := _theme.color(KoharuTheme.TOKEN_LINE)
	var surface := _theme.color(KoharuTheme.TOKEN_SURFACE)
	var accent := _theme.color(KoharuTheme.TOKEN_ACCENT)
	var shadow := _theme.color(KoharuTheme.TOKEN_SHADOW)

	if _panel_style == null:
		_panel_style = StyleBoxFlat.new()
	add_theme_stylebox_override("panel", _panel_style)
	_panel_style.bg_color = surface
	_panel_style.border_color = line
	_panel_style.shadow_color = shadow

	_title_label.add_theme_color_override("font_color", ink)
	_hint_label.add_theme_color_override("font_color", Color(ink, SUBTLE_TEXT_ALPHA))
	_feedback_label.add_theme_color_override("font_color", _theme.color(KoharuTheme.TOKEN_ERROR))

	_input_edit.add_theme_color_override("font_color", ink)
	_input_edit.add_theme_color_override("font_placeholder_color", Color(ink, PLACEHOLDER_ALPHA))
	_input_edit.add_theme_color_override("caret_color", accent)
	_input_edit.add_theme_color_override("selection_color", Color(accent, CARET_SELECTION_ALPHA))
	if _input_normal_style == null:
		_input_normal_style = StyleBoxFlat.new()
		_input_focus_style = StyleBoxFlat.new()
	_input_normal_style.bg_color = Color(ink, INPUT_BG_ALPHA)
	_input_normal_style.border_color = line
	_input_focus_style.bg_color = Color(ink, INPUT_FOCUS_ALPHA)
	_input_focus_style.border_color = accent
	_input_edit.add_theme_stylebox_override("normal", _input_normal_style)
	_input_edit.add_theme_stylebox_override("focus", _input_focus_style)
	_input_edit.add_theme_stylebox_override("read_only", _input_normal_style)

	if _chip_normal_style == null:
		_chip_normal_style = StyleBoxFlat.new()
		_chip_hover_style = StyleBoxFlat.new()
		_chip_pressed_style = StyleBoxFlat.new()
	_chip_normal_style.bg_color = Color(accent, CHIP_BG_ALPHA)
	_chip_hover_style.bg_color = Color(accent, CHIP_HOVER_ALPHA)
	_chip_pressed_style.bg_color = Color(accent, CHIP_PRESSED_ALPHA)
	for style: StyleBoxFlat in [_chip_normal_style, _chip_hover_style, _chip_pressed_style]:
		style.border_color = Color(line, 0.7)
	for chip: Button in _chip_buttons:
		chip.add_theme_color_override("font_color", ink)
		chip.add_theme_color_override("font_hover_color", ink)
		chip.add_theme_color_override("font_pressed_color", ink)
		chip.add_theme_color_override("font_focus_color", ink)
		chip.add_theme_stylebox_override("normal", _chip_normal_style)
		chip.add_theme_stylebox_override("hover", _chip_hover_style)
		chip.add_theme_stylebox_override("pressed", _chip_pressed_style)
		chip.add_theme_stylebox_override("focus", _chip_normal_style)


func _apply_metrics() -> void:
	if _content == null:
		return
	var pad := BASE_PADDING * _ui_scale
	_panel_style.set_content_margin_all(pad)
	_panel_style.set_corner_radius_all(maxi(int(round(BASE_RADIUS * _ui_scale)), 1))
	_panel_style.set_border_width_all(maxi(int(round(BASE_BORDER_WIDTH * _ui_scale)), 1))
	_panel_style.shadow_size = maxi(int(round(BASE_SHADOW_SIZE * _ui_scale)), 1)
	_panel_style.shadow_offset = BASE_SHADOW_OFFSET * _ui_scale
	custom_minimum_size = Vector2(BASE_WIDTH * _ui_scale, 0.0)
	_content.add_theme_constant_override("separation", maxi(int(round(BASE_GAP * _ui_scale)), 1))
	_title_label.add_theme_font_size_override("font_size", maxi(int(round(float(BASE_TITLE_FONT_SIZE) * _ui_scale)), 1))
	_input_edit.add_theme_font_size_override("font_size", maxi(int(round(float(BASE_INPUT_FONT_SIZE) * _ui_scale)), 1))
	_input_edit.custom_minimum_size = Vector2(0.0, BASE_INPUT_MIN_HEIGHT * _ui_scale)
	var input_radius := maxi(int(round(BASE_INPUT_RADIUS * _ui_scale)), 1)
	var input_border := maxi(int(round(BASE_BORDER_WIDTH * _ui_scale)), 1)
	for style: StyleBoxFlat in [_input_normal_style, _input_focus_style]:
		style.set_corner_radius_all(input_radius)
		style.set_border_width_all(input_border)
		style.content_margin_left = BASE_INPUT_PAD_X * _ui_scale
		style.content_margin_right = BASE_INPUT_PAD_X * _ui_scale
	_input_focus_style.set_border_width_all(maxi(int(round(BASE_BORDER_WIDTH * FOCUS_BORDER_MULTIPLIER * _ui_scale)), 1))
	_chip_container.add_theme_constant_override("h_separation", maxi(int(round(BASE_CHIP_GAP * _ui_scale)), 1))
	_chip_container.add_theme_constant_override("v_separation", maxi(int(round(BASE_CHIP_GAP * _ui_scale)), 1))
	var chip_radius := maxi(int(round(BASE_CHIP_RADIUS * _ui_scale)), 1)
	for style: StyleBoxFlat in [_chip_normal_style, _chip_hover_style, _chip_pressed_style]:
		style.set_corner_radius_all(chip_radius)
		style.set_border_width_all(maxi(int(round(BASE_BORDER_WIDTH * _ui_scale)), 1))
		style.content_margin_left = BASE_CHIP_PAD_X * _ui_scale
		style.content_margin_right = BASE_CHIP_PAD_X * _ui_scale
		style.content_margin_top = BASE_CHIP_PAD_Y * _ui_scale
		style.content_margin_bottom = BASE_CHIP_PAD_Y * _ui_scale
	for chip: Button in _chip_buttons:
		chip.add_theme_font_size_override("font_size", maxi(int(round(float(BASE_CHIP_FONT_SIZE) * _ui_scale)), 1))
	_hint_label.add_theme_font_size_override("font_size", maxi(int(round(float(BASE_HINT_FONT_SIZE) * _ui_scale)), 1))
	_feedback_label.add_theme_font_size_override("font_size", maxi(int(round(float(BASE_CHIP_FONT_SIZE) * _ui_scale)), 1))


func _input(event: InputEvent) -> void:
	if not visible or not is_visible_in_tree():
		return
	if not event is InputEventKey:
		return
	var key_event := event as InputEventKey
	if not key_event.pressed or key_event.echo:
		return
	if key_event.keycode == KEY_ESCAPE:
		var viewport := get_viewport()
		_cancel()
		if viewport != null:
			viewport.set_input_as_handled()
	elif key_event.keycode == KEY_ENTER or key_event.keycode == KEY_KP_ENTER:
		var viewport := get_viewport()
		_submit()
		if viewport != null:
			viewport.set_input_as_handled()


func _submit() -> void:
	var text := _input_edit.text.strip_edges()
	if text.is_empty():
		_input_edit.grab_focus()
		return
	submitted.emit(text)


func _cancel() -> void:
	if _input_edit != null:
		_input_edit.release_focus()
	cancelled.emit()


func _on_text_changed(_text: String) -> void:
	if _feedback_label != null and _feedback_label.visible:
		_feedback_label.visible = false
		fit_size()


func _on_chip_pressed(question: String) -> void:
	if _input_edit == null:
		return
	_input_edit.text = question
	_input_edit.caret_column = question.length()
	_input_edit.grab_focus()


static func _make_handwriting_font(font_names: PackedStringArray) -> SystemFont:
	var font := SystemFont.new()
	if not font_names.is_empty():
		font.font_names = font_names
	font.allow_system_fallback = true
	return font
