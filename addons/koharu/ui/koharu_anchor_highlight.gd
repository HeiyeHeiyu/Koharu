@tool
class_name KoharuAnchorHighlight
extends Control

## 小本子重定位后的呼吸高亮（自绘 [Control]，非模态、鼠标穿透、不抢焦点）：
## 贴着目标矩形（检查器属性行 / 脚本行 / 场景树节点 / 区域）画强调色焦点角标与柔和光晕，
## 旁附一枚带文字的小标签（形状 + 文字共同表达，不单靠颜色）；
## located 用实线角标，partial 用虚线框区分；只呼吸几个柔和周期就安静下来，
## 仍保持可见直到下一次点击或 [method hide_highlight] 收起。
## 颜色全部来自 [KoharuTheme] token，字号 / 线宽 / 角标 / 标签度量随 `_ui_scale` 重排。

const BASE_CORNER_LENGTH := 14.0
const BASE_LINE_WIDTH := 2.0
const BASE_HALO_GROW := 5.0
const BASE_BREATHE_CYCLES := 3
const BASE_BREATHE_CYCLE_SECONDS := 1.2
const BASE_TAG_FONT_SIZE := 13
const BASE_TAG_OUTLINE_SIZE := 3
const BASE_TAG_DOT_RADIUS := 3.0
const BASE_TAG_DOT_GAP := 6.0
const BASE_TAG_PAD_X := 9.0
const BASE_TAG_PAD_Y := 5.0
const BASE_TAG_RADIUS := 8.0
const BASE_TAG_GAP := 6.0
const BASE_TAG_MARGIN := 4.0
const HALO_ALPHA_MIN := 0.10
const HALO_ALPHA_MAX := 0.26
const OUTLINE_ALPHA := 0.9
const DASH_LENGTH := 7.0
const TAG_BG_ALPHA := 0.96
const TAG_BORDER_ALPHA := 0.75

var _theme: KoharuTheme
var _font: Font
var _ui_scale: float = 1.0
var _active: bool = false
var _partial: bool = false
var _label_text: String = ""
var _target_rect: Rect2 = Rect2()
var _tag_rect: Rect2 = Rect2()
var _tag_style: StyleBoxFlat
var _breathing: bool = false
var _breath_elapsed: float = 0.0
var _breath_alpha: float = 0.0


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	set_process(false)


## 只在节点已加入父控件后调用：铺满父控件（编辑器 base control），本地坐标即 base 坐标。
func setup(
		theme: KoharuTheme,
		font_names: PackedStringArray = PackedStringArray(),
		ui_scale: float = 1.0) -> void:
	_theme = theme
	_font = KoharuUiKit.handwriting_font(font_names)
	_ui_scale = maxf(ui_scale, 0.1)
	_tag_style = StyleBoxFlat.new()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_apply_metrics()


func apply_theme(theme: KoharuTheme) -> void:
	if theme == null:
		return
	_theme = theme
	_apply_tag_colors()
	queue_redraw()


func set_ui_scale(factor: float) -> void:
	var safe := maxf(factor, 0.1)
	if is_equal_approx(safe, _ui_scale):
		return
	_ui_scale = safe
	_apply_metrics()
	if _active:
		_layout_tag()
	queue_redraw()


## 高亮 `rect`（base 本地坐标）并显示 `label_text`；`partial` 为真时用虚线框区分 approximate。
## 空矩形或完全落在编辑器可视区域外时不激活；目标矩形与标签都夹回可视区域内。
func show_at(rect: Rect2, label_text: String, partial: bool = false) -> void:
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		hide_highlight()
		return
	var bounds := Rect2(Vector2.ZERO, size)
	var target := rect
	if bounds.size.x > 0.0 and bounds.size.y > 0.0:
		target = rect.intersection(bounds)
		if target.size.x <= 0.0 or target.size.y <= 0.0:
			hide_highlight()
			return
	_target_rect = target
	_label_text = label_text
	_partial = partial
	_active = true
	visible = true
	_breathing = true
	_breath_elapsed = 0.0
	_breath_alpha = 0.0
	_apply_tag_colors()
	_layout_tag()
	set_process(true)
	queue_redraw()


func hide_highlight() -> void:
	_active = false
	visible = false
	_breathing = false
	_breath_elapsed = 0.0
	_breath_alpha = 0.0
	_label_text = ""
	_target_rect = Rect2()
	_tag_rect = Rect2()
	set_process(false)
	queue_redraw()


func is_active() -> bool:
	return _active


func is_partial() -> bool:
	return _partial


func target_rect() -> Rect2:
	return _target_rect


func tag_text() -> String:
	return _label_text


func tag_rect() -> Rect2:
	return _tag_rect


## 当前呼吸强度（0 = 静止，1 = 一个柔和周期的高点）；供绘制与验收查询。
func breath_alpha() -> float:
	return _breath_alpha


func tick(delta: float) -> void:
	if not _active or not _breathing:
		return
	var total := float(BASE_BREATHE_CYCLES) * BASE_BREATHE_CYCLE_SECONDS
	_breath_elapsed = minf(_breath_elapsed + maxf(delta, 0.0), total)
	if _breath_elapsed >= total:
		_breathing = false
		_breath_alpha = 0.0
		set_process(false)
	else:
		var phase := TAU * _breath_elapsed / BASE_BREATHE_CYCLE_SECONDS
		_breath_alpha = clampf((1.0 - cos(phase)) * 0.5, 0.0, 1.0)
	queue_redraw()


func _process(delta: float) -> void:
	tick(delta)


func _apply_metrics() -> void:
	if _tag_style == null:
		return
	_tag_style.set_corner_radius_all(int(round(BASE_TAG_RADIUS * _ui_scale)))
	_tag_style.set_border_width_all(maxi(int(round(_ui_scale)), 1))
	_apply_tag_colors()


func _apply_tag_colors() -> void:
	if _tag_style == null or _theme == null:
		return
	_tag_style.bg_color = KoharuUiKit.with_alpha(_theme.color(KoharuTheme.TOKEN_SURFACE), TAG_BG_ALPHA)
	_tag_style.border_color = KoharuUiKit.with_alpha(_theme.color(KoharuTheme.TOKEN_ACCENT), TAG_BORDER_ALPHA)


func _tag_font_size() -> int:
	return maxi(roundi(float(BASE_TAG_FONT_SIZE) * _ui_scale), 1)


func _tag_outline_size() -> int:
	return maxi(roundi(float(BASE_TAG_OUTLINE_SIZE) * _ui_scale), 1)


func _layout_tag() -> void:
	if _font == null:
		return
	var ui := _ui_scale
	var font_size := _tag_font_size()
	var text_width := 0.0
	var text_height := 0.0
	if not _label_text.is_empty():
		var text_size := _font.get_string_size(_label_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size)
		text_width = text_size.x
		text_height = _font.get_ascent(font_size) + _font.get_descent(font_size)
	var dot_size := BASE_TAG_DOT_RADIUS * 2.0 * ui
	var tag_size := Vector2(
		ceilf(2.0 * BASE_TAG_PAD_X * ui + dot_size + BASE_TAG_DOT_GAP * ui + text_width),
		ceilf(maxf(text_height, dot_size) + 2.0 * BASE_TAG_PAD_Y * ui))
	var bounds := Rect2(Vector2.ZERO, size)
	var gap := BASE_TAG_GAP * ui
	var margin := BASE_TAG_MARGIN * ui
	var pos := Vector2(_target_rect.position.x, _target_rect.position.y - gap - tag_size.y)
	if pos.y < margin:
		pos.y = _target_rect.end.y + gap
	if bounds.size.x > 0.0 and bounds.size.y > 0.0:
		var max_x := maxf(margin, bounds.end.x - margin - tag_size.x)
		var max_y := maxf(margin, bounds.end.y - margin - tag_size.y)
		pos.x = clampf(pos.x, margin, max_x)
		pos.y = clampf(pos.y, margin, max_y)
	_tag_rect = Rect2(pos, tag_size)


func _draw() -> void:
	if not _active or _theme == null or _font == null:
		return
	var accent := _theme.color(KoharuTheme.TOKEN_ACCENT)
	var ink := _theme.color(KoharuTheme.TOKEN_INK)
	var ui := _ui_scale
	var pulse := _breath_alpha
	var halo_rect := _target_rect.grow(BASE_HALO_GROW * ui * (0.4 + 0.6 * pulse))
	var halo_color := KoharuUiKit.with_alpha(accent, lerpf(HALO_ALPHA_MIN, HALO_ALPHA_MAX, pulse))
	draw_rect(halo_rect, halo_color, false, maxf(BASE_LINE_WIDTH * ui * 0.5, 1.0))
	var line_width := maxf(BASE_LINE_WIDTH * ui, 1.0)
	var outline_color := KoharuUiKit.with_alpha(accent, OUTLINE_ALPHA)
	if _partial:
		_draw_dashed_rect(_target_rect, outline_color, line_width, maxf(DASH_LENGTH * ui, 1.0))
	else:
		draw_rect(_target_rect, outline_color, false, line_width)
		_draw_focus_corners(_target_rect, accent, BASE_CORNER_LENGTH * ui, maxf(BASE_LINE_WIDTH * 1.5 * ui, 1.0))
	_draw_tag(accent, ink)


func _draw_dashed_rect(rect: Rect2, color: Color, width: float, dash: float) -> void:
	draw_dashed_line(Vector2(rect.position.x, rect.position.y), Vector2(rect.end.x, rect.position.y), color, width, dash, true)
	draw_dashed_line(Vector2(rect.end.x, rect.position.y), Vector2(rect.end.x, rect.end.y), color, width, dash, true)
	draw_dashed_line(Vector2(rect.end.x, rect.end.y), Vector2(rect.position.x, rect.end.y), color, width, dash, true)
	draw_dashed_line(Vector2(rect.position.x, rect.end.y), Vector2(rect.position.x, rect.position.y), color, width, dash, true)


## 四个角上的强调色 L 形焦点角标（向矩形内部伸出），与疑问选区框同一套形状语言。
func _draw_focus_corners(rect: Rect2, color: Color, length: float, width: float) -> void:
	var corner := minf(length, minf(rect.size.x, rect.size.y) * 0.5)
	if corner <= 0.0:
		return
	var left := rect.position.x
	var right := rect.end.x
	var top := rect.position.y
	var bottom := rect.end.y
	var strokes := [
		[Vector2(left, top + corner), Vector2(left, top), Vector2(left + corner, top)],
		[Vector2(right - corner, top), Vector2(right, top), Vector2(right, top + corner)],
		[Vector2(right, bottom - corner), Vector2(right, bottom), Vector2(right - corner, bottom)],
		[Vector2(left + corner, bottom), Vector2(left, bottom), Vector2(left, bottom - corner)],
	]
	for stroke: Array in strokes:
		draw_polyline(PackedVector2Array(stroke), color, width, true)


func _draw_tag(accent: Color, ink: Color) -> void:
	if _label_text.is_empty() or _tag_rect.size.x <= 0.0:
		return
	draw_style_box(_tag_style, _tag_rect)
	var ui := _ui_scale
	var dot_radius := BASE_TAG_DOT_RADIUS * ui
	var pad_x := BASE_TAG_PAD_X * ui
	var dot_center := Vector2(_tag_rect.position.x + pad_x + dot_radius, _tag_rect.position.y + _tag_rect.size.y * 0.5)
	draw_circle(dot_center, dot_radius, accent, true, -1.0, true)
	var font_size := _tag_font_size()
	var ascent := _font.get_ascent(font_size)
	var descent := _font.get_descent(font_size)
	var text_pos := Vector2(
		_tag_rect.position.x + pad_x + dot_radius * 2.0 + BASE_TAG_DOT_GAP * ui,
		_tag_rect.position.y + (_tag_rect.size.y - (ascent + descent)) * 0.5 + ascent)
	draw_string_outline(_font, text_pos, _label_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, _tag_outline_size(), _tag_style.bg_color)
	draw_string(_font, text_pos, _label_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, ink)
