@tool
class_name KoharuQuestionToast
extends Control

## 疑问保存后的轻提示（自绘 [Control]，非模态、不抢焦点、鼠标穿透）：
## 编辑器底部居中的一行手写短句 + 强调色小圆点，停留数秒后自动淡出隐藏；
## 新提示会替换旧文案并重置计时。颜色全部来自 [KoharuTheme] token，
## 字号 / 描边 / 圆点 / 内边距随 `_ui_scale` 重排，字体按目标像素绘制。

const BASE_FONT_SIZE := 15
const BASE_OUTLINE_SIZE := 3
const BASE_DOT_RADIUS := 3.5
const BASE_DOT_GAP := 8.0
const BASE_PAD_X := 12.0
const BASE_PAD_Y := 7.0
const BASE_MARGIN_BOTTOM := 28.0
const BASE_DURATION := 2.6
const BASE_FADE := 0.35

var _theme: KoharuTheme
var _font: Font
var _ui_scale: float = 1.0

var _font_size: int = BASE_FONT_SIZE
var _outline_size: int = BASE_OUTLINE_SIZE
var _dot_radius: float = BASE_DOT_RADIUS
var _dot_gap: float = BASE_DOT_GAP
var _pad_x: float = BASE_PAD_X
var _pad_y: float = BASE_PAD_Y
var _margin_bottom: float = BASE_MARGIN_BOTTOM

var _message: String = ""
var _bounds: Rect2 = Rect2()
var _remaining: float = 0.0


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	set_process(false)


## 只在节点已加入场景树后调用。
func setup(
		theme: KoharuTheme,
		font_names: PackedStringArray = PackedStringArray(),
		ui_scale: float = 1.0) -> void:
	_theme = theme
	_font = _make_font(font_names)
	_ui_scale = maxf(ui_scale, 0.1)
	_apply_scale()


func apply_theme(theme: KoharuTheme) -> void:
	if theme == null:
		return
	_theme = theme
	queue_redraw()


func set_ui_scale(factor: float) -> void:
	var safe := maxf(factor, 0.1)
	if is_equal_approx(safe, _ui_scale):
		return
	_ui_scale = safe
	_apply_scale()


## 显示一条提示：`bounds` 是父控件（编辑器 base control）坐标系里的可视区域，提示落在底部居中。
func show_message(text: String, bounds: Rect2) -> void:
	_message = text
	_bounds = bounds
	_remaining = BASE_DURATION + BASE_FADE
	modulate = Color.WHITE
	visible = true
	set_process(true)
	_layout()
	queue_redraw()


## 编辑器尺寸变化时更新可视区域并重新摆放（隐藏时只记下区域）。
func set_bounds(bounds: Rect2) -> void:
	_bounds = bounds
	if visible:
		_layout()


## 当前提示文案（状态查询，供验收 / 测试对照）。
func message_text() -> String:
	return _message


func tick(delta: float) -> void:
	if not visible:
		return
	_remaining = maxf(_remaining - delta, 0.0)
	if _remaining <= 0.0:
		_dismiss()
		return
	var alpha := 1.0
	if _remaining < BASE_FADE:
		alpha = clampf(_remaining / BASE_FADE, 0.0, 1.0)
	modulate = _with_alpha(Color.WHITE, alpha)


func _process(delta: float) -> void:
	tick(delta)


func _dismiss() -> void:
	visible = false
	set_process(false)
	_remaining = 0.0
	modulate = Color.WHITE


func _apply_scale() -> void:
	_font_size = maxi(roundi(float(BASE_FONT_SIZE) * _ui_scale), 1)
	_outline_size = maxi(roundi(float(BASE_OUTLINE_SIZE) * _ui_scale), 1)
	_dot_radius = BASE_DOT_RADIUS * _ui_scale
	_dot_gap = BASE_DOT_GAP * _ui_scale
	_pad_x = BASE_PAD_X * _ui_scale
	_pad_y = BASE_PAD_Y * _ui_scale
	_margin_bottom = BASE_MARGIN_BOTTOM * _ui_scale
	if visible:
		_layout()
	queue_redraw()


func _layout() -> void:
	if _font == null:
		return
	var text_size := _font.get_string_size(_message, HORIZONTAL_ALIGNMENT_LEFT, -1, _font_size)
	var text_height := _font.get_ascent(_font_size) + _font.get_descent(_font_size)
	var content_height := maxf(text_height, _dot_radius * 2.0)
	size = Vector2(
		_pad_x * 2.0 + _dot_radius * 2.0 + _dot_gap + text_size.x,
		content_height + _pad_y * 2.0)
	var area := _bounds if _bounds.size.x > 0.0 and _bounds.size.y > 0.0 else Rect2(Vector2.ZERO, get_parent_area_size())
	var max_x := maxf(area.position.x, area.end.x - size.x)
	var x := clampf(area.position.x + (area.size.x - size.x) * 0.5, area.position.x, max_x)
	var y := maxf(area.position.y, area.end.y - _margin_bottom - size.y)
	position = Vector2(x, y)
	queue_redraw()


func _draw() -> void:
	if _theme == null or _message.is_empty() or _font == null:
		return
	var ink := _theme.color(KoharuTheme.TOKEN_INK)
	var surface := _theme.color(KoharuTheme.TOKEN_SURFACE)
	var accent := _theme.color(KoharuTheme.TOKEN_ACCENT)
	draw_circle(Vector2(_pad_x + _dot_radius, size.y * 0.5), _dot_radius, accent, true, -1.0, true)
	var ascent := _font.get_ascent(_font_size)
	var descent := _font.get_descent(_font_size)
	var baseline := (size.y - (ascent + descent)) * 0.5 + ascent
	var text_pos := Vector2(_pad_x + _dot_radius * 2.0 + _dot_gap, baseline)
	draw_string_outline(_font, text_pos, _message, HORIZONTAL_ALIGNMENT_LEFT, -1.0, _font_size, _outline_size, surface)
	draw_string(_font, text_pos, _message, HORIZONTAL_ALIGNMENT_LEFT, -1.0, _font_size, ink)


static func _make_font(font_names: PackedStringArray) -> Font:
	if font_names.is_empty():
		return ThemeDB.fallback_font
	var font := SystemFont.new()
	font.font_names = font_names
	font.allow_system_fallback = true
	return font


static func _with_alpha(color: Color, alpha: float) -> Color:
	return Color(color.r, color.g, color.b, clampf(alpha, 0.0, 1.0))
