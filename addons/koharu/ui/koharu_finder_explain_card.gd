@tool
class_name KoharuFinderExplainCard
extends PanelContainer

## 找功能独立轻量讲解卡（非模态 `PanelContainer` / `Control`，不是 `Window`）：
## 标题「已到达：…」或「入口在这儿：…」+ 名称与标记 + 原因/降级/失败说明横幅 +
## 做什么 / 入口在哪 / 怎么操作 / 注意点分块 + 底部「再找一次」与「Esc 收起」按钮。
## 所有按钮 `focus_mode = NONE`、卡片自身从不抢键盘焦点；鼠标只在卡自身矩形内 STOP；
## 颜色只走 `KoharuTheme` token，字号与留白随 `_ui_scale` 重排。文案全部来自视图模型。

signal retry_requested
signal close_requested

const BASE_WIDTH := 420.0
const BASE_PADDING := 14.0
const BASE_SEPARATION := 8.0
const BASE_RADIUS := 10.0
const BASE_BORDER_WIDTH := 1.0
const BASE_TITLE_FONT_SIZE := 17
const BASE_META_FONT_SIZE := 12
const BASE_SECTION_FONT_SIZE := 13
const BASE_BODY_FONT_SIZE := 14
const BASE_BUTTON_FONT_SIZE := 12
const BASE_BUTTON_HEIGHT := 28.0
const BASE_BUTTON_PAD_X := 10.0
const BASE_BUTTON_GAP := 8.0

const MUTED_ALPHA := 0.72
const REASON_BG_ALPHA := 0.08
const SECTION_ALPHA := 0.86
const BTN_BG_ALPHA := 0.06
const BTN_HOVER_ALPHA := 0.14
const BTN_PRESS_ALPHA := 0.24

var _copy: Dictionary = {}
var _theme: KoharuTheme
var _font_names: PackedStringArray = PackedStringArray()
var _ui_scale: float = 1.0

var _panel_style: StyleBoxFlat
var _reason_style: StyleBoxFlat
var _btn_normal_style: StyleBoxFlat
var _btn_hover_style: StyleBoxFlat
var _btn_pressed_style: StyleBoxFlat

var _layout: VBoxContainer
var _title: Label
var _meta_label: Label
var _reason_panel: PanelContainer
var _reason_label: Label
var _what_label: Label
var _what_body: Label
var _entry_label: Label
var _entry_body: Label
var _how_label: Label
var _how_body: Label
var _cautions_label: Label
var _cautions_body: Label
var _buttons_row: HBoxContainer
var _retry_button: Button
var _close_button: Button
var _section_labels: Array[Label] = []
var _body_labels: Array[Label] = []


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE


func setup(copy: Dictionary, koharu_theme: KoharuTheme, font_names: PackedStringArray = PackedStringArray(), ui_scale: float = 1.0, editor_theme: Theme = null) -> void:
	_copy = copy.duplicate(true)
	_theme = koharu_theme
	_font_names = font_names
	_ui_scale = maxf(ui_scale, 0.1)
	if editor_theme != null:
		theme = editor_theme
	if _layout == null:
		_build_ui()
	_apply_metrics()
	_apply_colors()


func show_view(view_model: Dictionary) -> void:
	if _layout == null:
		return
	_title.text = str(view_model.get("title", ""))
	_meta_label.text = str(view_model.get("name_line", "")) + "  [" + str(view_model.get("badge", "")) + "]"
	var reason := str(view_model.get("reason", ""))
	_reason_label.text = reason
	_reason_panel.visible = not reason.is_empty()

	_what_label.text = str(view_model.get("what_label", ""))
	_what_body.text = str(view_model.get("what", ""))
	_entry_label.text = str(view_model.get("entry_label", ""))
	_entry_body.text = str(view_model.get("entry", ""))
	_how_label.text = str(view_model.get("how_label", ""))
	_how_body.text = str(view_model.get("how", ""))
	var cautions := str(view_model.get("cautions", ""))
	_cautions_label.text = str(view_model.get("cautions_label", ""))
	_cautions_body.text = cautions
	_cautions_label.visible = not cautions.is_empty()
	_cautions_body.visible = not cautions.is_empty()

	_retry_button.text = str(view_model.get("button_retry", ""))
	_close_button.text = str(view_model.get("button_close_hint", ""))
	visible = true
	_refresh_label_min_heights()
	size = get_combined_minimum_size()


func close() -> void:
	visible = false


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
		_refresh_label_min_heights()
		size = get_combined_minimum_size()


func title_text() -> String:
	return _title.text if _title != null else ""


func body_text() -> String:
	if _layout == null:
		return ""
	var parts := PackedStringArray()
	parts.append(_meta_label.text)
	if _reason_panel.visible:
		parts.append(_reason_label.text)
	for l: Label in _section_labels:
		if l.visible:
			parts.append(l.text)
	for l: Label in _body_labels:
		if l.visible:
			parts.append(l.text)
	parts.append(_retry_button.text)
	parts.append(_close_button.text)
	return "\n".join(parts)


## 按内容宽度用字体多行测量显式设定每个 Label 的最小高度，避免 autowrap 在容器未排好宽度前
## 把逐字换行高度缓存进 `get_combined_minimum_size()` 导致卡片被虚高放大。
func _refresh_label_min_heights() -> void:
	if _layout == null or _body_labels.is_empty():
		return
	var ui := _ui_scale
	var content_width := maxf(BASE_WIDTH * ui - BASE_PADDING * 2.0 * ui, 1.0)
	_meta_label.custom_minimum_size = Vector2(content_width, 0.0)
	_title.custom_minimum_size = Vector2(content_width, 0.0)
	_measure_label_height(_title, content_width)
	_measure_label_height(_meta_label, content_width)
	for l: Label in _section_labels:
		l.custom_minimum_size = Vector2(content_width, 0.0)
		_measure_label_height(l, content_width)
	for l: Label in _body_labels:
		l.custom_minimum_size = Vector2(content_width, 0.0)
		_measure_label_height(l, content_width)
	var reason_w := maxf(content_width - 16.0 * ui, 1.0)
	_reason_panel.custom_minimum_size = Vector2(content_width, 0.0)
	_reason_label.custom_minimum_size = Vector2(reason_w, 0.0)
	_measure_label_height(_reason_label, reason_w)


static func _measure_label_height(label: Label, width: float) -> void:
	if label == null or not label.visible:
		return
	var fsize := label.get_theme_font_size("font_size")
	var font := label.get_theme_font("font")
	if font == null:
		font = ThemeDB.fallback_font
	label.size.x = width
	var measured := font.get_multiline_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, width, maxi(fsize, 1))
	label.custom_minimum_size.y = ceilf(measured.y)
	label.size.y = label.custom_minimum_size.y


func is_focus_in_card() -> bool:
	if not visible or not is_inside_tree() or get_viewport() == null:
		return false
	var owner := get_viewport().gui_get_focus_owner()
	return owner != null and (owner == self or is_ancestor_of(owner))


func _build_ui() -> void:
	_panel_style = StyleBoxFlat.new()
	add_theme_stylebox_override("panel", _panel_style)

	_layout = VBoxContainer.new()
	_layout.name = "Layout"
	_layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_layout)

	_title = _make_label("Title")
	_layout.add_child(_title)
	_meta_label = _make_label("Meta")
	_layout.add_child(_meta_label)

	_reason_panel = PanelContainer.new()
	_reason_panel.name = "ReasonPanel"
	_reason_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reason_style = StyleBoxFlat.new()
	_reason_panel.add_theme_stylebox_override("panel", _reason_style)
	_layout.add_child(_reason_panel)
	_reason_label = _make_label("ReasonLabel")
	_reason_panel.add_child(_reason_label)

	var captions: Array = _add_section("WhatSection", "WhatBody", false)
	_what_label = captions[0]
	_what_body = captions[1]
	captions = _add_section("EntrySection", "EntryBody", false)
	_entry_label = captions[0]
	_entry_body = captions[1]
	captions = _add_section("HowSection", "HowBody", false)
	_how_label = captions[0]
	_how_body = captions[1]
	captions = _add_section("CautionsSection", "CautionsBody", false)
	_cautions_label = captions[0]
	_cautions_body = captions[1]

	_buttons_row = HBoxContainer.new()
	_buttons_row.name = "BottomButtons"
	_buttons_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layout.add_child(_buttons_row)
	_retry_button = Button.new()
	_retry_button.name = "RetryButton"
	_retry_button.focus_mode = Control.FOCUS_NONE
	_retry_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_retry_button.pressed.connect(func() -> void: retry_requested.emit())
	_buttons_row.add_child(_retry_button)
	_close_button = Button.new()
	_close_button.name = "CloseButton"
	_close_button.focus_mode = Control.FOCUS_NONE
	_close_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_close_button.pressed.connect(func() -> void: close_requested.emit())
	_buttons_row.add_child(_close_button)

	_btn_normal_style = StyleBoxFlat.new()
	_btn_hover_style = StyleBoxFlat.new()
	_btn_pressed_style = StyleBoxFlat.new()
	for btn: Button in [_retry_button, _close_button]:
		btn.add_theme_stylebox_override("normal", _btn_normal_style)
		btn.add_theme_stylebox_override("hover", _btn_hover_style)
		btn.add_theme_stylebox_override("pressed", _btn_pressed_style)
		btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


func _make_label(node_name: String) -> Label:
	var l := Label.new()
	l.name = node_name
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _add_section(label_name: String, body_name: String, _bold_body: bool) -> Array:
	var l := _make_label(label_name)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_layout.add_child(l)
	var b := _make_label(body_name)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_layout.add_child(b)
	_section_labels.append(l)
	_body_labels.append(b)
	return [l, b]


func _apply_metrics() -> void:
	if _layout == null:
		return
	var ui := _ui_scale
	var padding := BASE_PADDING * ui
	_panel_style.content_margin_left = padding
	_panel_style.content_margin_right = padding
	_panel_style.content_margin_top = padding
	_panel_style.content_margin_bottom = padding
	_panel_style.set_corner_radius_all(int(round(BASE_RADIUS * ui)))
	_panel_style.set_border_width_all(maxi(int(round(BASE_BORDER_WIDTH * ui)), 1))
	custom_minimum_size.x = BASE_WIDTH * ui
	var content_width := maxf(BASE_WIDTH * ui - padding * 2.0, 1.0)
	_layout.add_theme_constant_override("separation", int(round(BASE_SEPARATION * ui)))

	_reason_style.content_margin_left = 8.0 * ui
	_reason_style.content_margin_right = 8.0 * ui
	_reason_style.content_margin_top = 5.0 * ui
	_reason_style.content_margin_bottom = 5.0 * ui
	_reason_style.set_corner_radius_all(int(round(6.0 * ui)))

	_title.add_theme_font_size_override("font_size", maxi(roundi(float(BASE_TITLE_FONT_SIZE) * ui), 1))
	_meta_label.add_theme_font_size_override("font_size", maxi(roundi(float(BASE_META_FONT_SIZE) * ui), 1))
	_reason_label.add_theme_font_size_override("font_size", maxi(roundi(float(BASE_BODY_FONT_SIZE) * ui), 1))
	for l: Label in _section_labels:
		l.add_theme_font_size_override("font_size", maxi(roundi(float(BASE_SECTION_FONT_SIZE) * ui), 1))
	for l: Label in _body_labels:
		l.add_theme_font_size_override("font_size", maxi(roundi(float(BASE_BODY_FONT_SIZE) * ui), 1))
		l.custom_minimum_size = Vector2(content_width, 0.0)
	_reason_label.custom_minimum_size = Vector2(content_width - 16.0 * ui, 0.0)

	_buttons_row.add_theme_constant_override("separation", int(round(BASE_BUTTON_GAP * ui)))
	for btn: Button in [_retry_button, _close_button]:
		btn.add_theme_font_size_override("font_size", maxi(roundi(float(BASE_BUTTON_FONT_SIZE) * ui), 1))
		btn.custom_minimum_size = Vector2(0.0, BASE_BUTTON_HEIGHT * ui)
	for s: StyleBoxFlat in [_btn_normal_style, _btn_hover_style, _btn_pressed_style]:
		s.content_margin_left = BASE_BUTTON_PAD_X * ui
		s.content_margin_right = BASE_BUTTON_PAD_X * ui
		s.content_margin_top = 3.0 * ui
		s.content_margin_bottom = 3.0 * ui
		s.set_corner_radius_all(int(round(6.0 * ui)))
		s.set_border_width_all(maxi(int(round(ui)), 1))


func _apply_colors() -> void:
	if _theme == null or _panel_style == null:
		return
	var ink := _theme.color(KoharuTheme.TOKEN_INK)
	var line := _theme.color(KoharuTheme.TOKEN_LINE)
	var surface := _theme.color(KoharuTheme.TOKEN_SURFACE)
	var accent := _theme.color(KoharuTheme.TOKEN_ACCENT)
	var warn := _theme.color(KoharuTheme.TOKEN_WARN)

	_panel_style.bg_color = surface
	_panel_style.border_color = line
	_reason_style.bg_color = KoharuUiKit.with_alpha(warn, REASON_BG_ALPHA)
	_reason_style.border_color = KoharuUiKit.with_alpha(warn, 0.35)
	_title.add_theme_color_override("font_color", accent)
	_meta_label.add_theme_color_override("font_color", KoharuUiKit.with_alpha(ink, MUTED_ALPHA))
	_reason_label.add_theme_color_override("font_color", ink)
	for l: Label in _section_labels:
		l.add_theme_color_override("font_color", KoharuUiKit.with_alpha(ink, SECTION_ALPHA))
	for l: Label in _body_labels:
		l.add_theme_color_override("font_color", ink)
		l.add_theme_font_override("font", KoharuUiKit.handwriting_font(_font_names))
	_btn_normal_style.bg_color = KoharuUiKit.with_alpha(ink, BTN_BG_ALPHA)
	_btn_normal_style.border_color = line
	_btn_hover_style.bg_color = KoharuUiKit.with_alpha(accent, BTN_HOVER_ALPHA)
	_btn_hover_style.border_color = accent
	_btn_pressed_style.bg_color = KoharuUiKit.with_alpha(accent, BTN_PRESS_ALPHA)
	_btn_pressed_style.border_color = accent
	for btn: Button in [_retry_button, _close_button]:
		for cname: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
			btn.add_theme_color_override(cname, ink)
