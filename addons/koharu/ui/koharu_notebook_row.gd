@tool
class_name KoharuNotebookRow
extends Control

## 小本子里的一条记录行（自绘 [Control]，非模态、不抢焦点）：
## 第一行小字是记录类型 · 锚点类型 · 时间，第二行手写体是问句（没有问句时是锚点摘要）。
## 只在自身矩形内响应左键（[signal pressed]），不碰键盘焦点；悬停提亮，选中加强调色左条与描边
## （形状 + 文字共同区分，不单靠颜色）。颜色全部来自 [KoharuTheme] token，
## 字号 / 行高 / 内边距随 `_ui_scale` 重排。

signal pressed(record: Dictionary)

const BASE_PAD_X := 10.0
const BASE_PAD_Y := 7.0
const BASE_META_FONT_SIZE := 11
const BASE_TITLE_FONT_SIZE := 15
const BASE_LINE_GAP := 2.0
const BASE_RADIUS := 6.0
const BASE_SELECTED_BAR := 3.0
const BASE_SELECTED_BAR_INSET := 4.0
const BG_ALPHA := 0.04
const HOVER_BG_ALPHA := 0.10
const SELECTED_BG_ALPHA := 0.16
const META_ALPHA := 0.62
const BORDER_ALPHA := 0.40
const SELECTED_BORDER_ALPHA := 0.70

var _theme: KoharuTheme
var _font: Font
var _ui_scale: float = 1.0
var _meta: String = ""
var _title: String = ""
var _ellipsis: String = ""
var _record: Dictionary = {}
var _selected: bool = false
var _hovered: bool = false
var _style: StyleBoxFlat


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	clip_contents = true


## 只在节点已加入场景树后调用（面板先 `add_child` 再 `setup`）。
func setup(
		theme: KoharuTheme,
		font_names: PackedStringArray,
		ui_scale: float,
		meta: String,
		title: String,
		record: Dictionary,
		ellipsis_text: String = "") -> void:
	_theme = theme
	_font = KoharuUiKit.handwriting_font(font_names)
	_ui_scale = maxf(ui_scale, 0.1)
	_meta = meta
	_title = title
	_ellipsis = ellipsis_text
	_record = record.duplicate(true)
	_style = StyleBoxFlat.new()
	if not mouse_entered.is_connected(_on_mouse_entered):
		mouse_entered.connect(_on_mouse_entered)
	if not mouse_exited.is_connected(_on_mouse_exited):
		mouse_exited.connect(_on_mouse_exited)
	_apply_metrics()
	_apply_colors()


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
	_apply_metrics()


func set_selected(selected: bool) -> void:
	if _selected == selected:
		return
	_selected = selected
	_apply_colors()


func meta_text() -> String:
	return _meta


func title_text() -> String:
	return _title


func _gui_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton:
		return
	var mouse_event := event as InputEventMouseButton
	if mouse_event.button_index != MOUSE_BUTTON_LEFT or not mouse_event.pressed:
		return
	accept_event()
	pressed.emit(_record.duplicate(true))


func _on_mouse_entered() -> void:
	_hovered = true
	_apply_colors()


func _on_mouse_exited() -> void:
	_hovered = false
	_apply_colors()


func _meta_font() -> Font:
	var font: Variant = get_theme_font("font", "Label")
	if font is Font:
		return font as Font
	return ThemeDB.fallback_font


func _meta_font_size() -> int:
	return maxi(roundi(float(BASE_META_FONT_SIZE) * _ui_scale), 1)


func _title_font_size() -> int:
	return maxi(roundi(float(BASE_TITLE_FONT_SIZE) * _ui_scale), 1)


func _apply_metrics() -> void:
	if _style == null or _font == null:
		return
	var ui := _ui_scale
	_style.set_corner_radius_all(int(round(BASE_RADIUS * ui)))
	_style.set_border_width_all(maxi(int(round(ui)), 1))
	var meta_height := _meta_font().get_height(_meta_font_size())
	var title_height := _font.get_height(_title_font_size())
	var row_height := 2.0 * BASE_PAD_Y * ui + meta_height + BASE_LINE_GAP * ui + title_height
	custom_minimum_size = Vector2(0.0, ceilf(row_height))
	queue_redraw()


func _apply_colors() -> void:
	if _style == null or _theme == null:
		return
	var accent := _theme.color(KoharuTheme.TOKEN_ACCENT)
	var ink := _theme.color(KoharuTheme.TOKEN_INK)
	var line := _theme.color(KoharuTheme.TOKEN_LINE)
	var bg_alpha := BG_ALPHA
	var bg_source := ink
	if _selected:
		bg_alpha = SELECTED_BG_ALPHA
		bg_source = accent
	elif _hovered:
		bg_alpha = HOVER_BG_ALPHA
		bg_source = accent
	_style.bg_color = KoharuUiKit.with_alpha(bg_source, bg_alpha)
	if _selected:
		_style.border_color = KoharuUiKit.with_alpha(accent, SELECTED_BORDER_ALPHA)
	else:
		_style.border_color = KoharuUiKit.with_alpha(line, BORDER_ALPHA)
	queue_redraw()


func _draw() -> void:
	if _theme == null or _font == null:
		return
	var ink := _theme.color(KoharuTheme.TOKEN_INK)
	var accent := _theme.color(KoharuTheme.TOKEN_ACCENT)
	var ui := _ui_scale
	var pad_x := BASE_PAD_X * ui
	var pad_y := BASE_PAD_Y * ui
	var content_width := maxf(size.x - 2.0 * pad_x, 1.0)
	draw_style_box(_style, Rect2(Vector2.ZERO, size))
	if _selected:
		var bar_width := BASE_SELECTED_BAR * ui
		var inset := BASE_SELECTED_BAR_INSET * ui
		draw_rect(Rect2(Vector2(bar_width * 0.5, inset), Vector2(bar_width, maxf(size.y - inset * 2.0, 0.0))), accent, true)
	var meta_font := _meta_font()
	var meta_size := _meta_font_size()
	var meta_ascent := meta_font.get_ascent(meta_size)
	var meta_height := meta_font.get_height(meta_size)
	var baseline := pad_y + meta_ascent
	draw_string(meta_font, Vector2(pad_x, baseline), _fit_text(meta_font, _meta, meta_size, content_width), HORIZONTAL_ALIGNMENT_LEFT, content_width, meta_size, KoharuUiKit.with_alpha(ink, META_ALPHA))
	var title_size := _title_font_size()
	var title_ascent := _font.get_ascent(title_size)
	var title_baseline := pad_y + meta_height + BASE_LINE_GAP * ui + title_ascent
	draw_string(_font, Vector2(pad_x, title_baseline), _fit_text(_font, _title, title_size, content_width), HORIZONTAL_ALIGNMENT_LEFT, content_width, title_size, ink)


## 单行文字超出可用宽度时按字符裁短并补内容数据里的省略号（不依赖字体省略回退）。
func _fit_text(font: Font, text: String, font_size: int, max_width: float) -> String:
	if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x <= max_width:
		return text
	if _ellipsis.is_empty() or max_width <= 0.0:
		return text
	var low := 0
	var high := text.length()
	while low < high:
		var mid := (low + high + 1) / 2
		var candidate := text.left(mid) + _ellipsis
		if font.get_string_size(candidate, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x <= max_width:
			low = mid
		else:
			high = mid - 1
	return text.left(low) + _ellipsis
