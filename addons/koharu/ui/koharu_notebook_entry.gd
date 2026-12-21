@tool
class_name KoharuNotebookEntry
extends Control

## 小春旁可忽略的「小本子」入口（自绘 [Control]，非模态、不抢焦点）：
## 紧凑的一行手写小标签 + 强调色圆点，只在自身小矩形内响应左键（[signal pressed]）；
## 悬停时轻微提亮，其余时候低调可忽略。颜色全部来自 [KoharuTheme] token，
## 字号 / 圆点 / 内边距随 `_ui_scale` 重排；`set_hidden` 跟随「显示小春」隐藏。

signal pressed

const BASE_FONT_SIZE := 13
const BASE_PAD_X := 8.0
const BASE_PAD_Y := 4.0
const BASE_DOT_RADIUS := 3.0
const BASE_DOT_GAP := 5.0
const BASE_RADIUS := 9.0
const BASE_OFFSET_Y := 6.0
const BG_ALPHA := 1.0
const HOVER_BG_ALPHA := 1.0
const BORDER_ALPHA := 0.5
const HOVER_BORDER_ALPHA := 0.75
const TEXT_ALPHA := 0.82
const DOT_ALPHA := 0.85

var _theme: KoharuTheme
var _copy: KoharuNotebookCopy
var _font: Font
var _label_text := ""
var _shortcut_label := ""
var _ui_scale := 1.0
var _hidden := false
var _hovered := false
var _placed := false
var _corner_rect := Rect2()
var _bounds := Rect2()
var _style: StyleBoxFlat


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


## 只在节点已加入场景树后调用（插件先 `add_child` 再 `setup`）。
func setup(
		theme: KoharuTheme,
		copy: KoharuNotebookCopy,
		font_names: PackedStringArray = PackedStringArray(),
		ui_scale: float = 1.0,
		shortcut_label: String = "") -> void:
	_theme = theme
	_copy = copy
	_font = KoharuUiKit.handwriting_font(font_names)
	_ui_scale = maxf(ui_scale, 0.1)
	_label_text = copy.text("entry_label") if copy != null else ""
	_shortcut_label = shortcut_label
	_style = StyleBoxFlat.new()
	if not mouse_entered.is_connected(_on_mouse_entered):
		mouse_entered.connect(_on_mouse_entered)
	if not mouse_exited.is_connected(_on_mouse_exited):
		mouse_exited.connect(_on_mouse_exited)
	_hidden = false
	visible = true
	_apply_metrics()
	_apply_colors()
	_refresh_tooltip()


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
	_apply_colors()
	if _placed:
		place(_corner_rect, _bounds)


func set_shortcut_label(shortcut_label: String) -> void:
	_shortcut_label = shortcut_label
	_refresh_tooltip()


## 跟随「显示小春」隐藏 / 恢复；隐藏时忽略点击且不显示自己。
func set_hidden(hidden: bool) -> void:
	_hidden = hidden
	visible = not hidden
	if hidden:
		_hovered = false
	queue_redraw()


## 放在角落小春上方、贴其左沿；越过编辑器边界时夹回 `bounds` 内（base control 本地坐标）。
func place(corner_rect: Rect2, bounds: Rect2) -> void:
	_corner_rect = corner_rect
	_bounds = bounds
	_placed = true
	var entry_size := _measure()
	custom_minimum_size = entry_size
	size = entry_size
	var pos := Vector2(
		corner_rect.position.x,
		corner_rect.position.y - entry_size.y - BASE_OFFSET_Y * _ui_scale)
	if bounds.size.x > 0.0 and bounds.size.y > 0.0:
		var max_x := maxf(bounds.position.x, bounds.end.x - entry_size.x)
		var max_y := maxf(bounds.position.y, bounds.end.y - entry_size.y)
		pos.x = clampf(pos.x, bounds.position.x, max_x)
		pos.y = clampf(pos.y, bounds.position.y, max_y)
	position = pos


func _gui_input(event: InputEvent) -> void:
	if _hidden or not visible:
		return
	if not event is InputEventMouseButton:
		return
	var mouse_event := event as InputEventMouseButton
	if mouse_event.button_index != MOUSE_BUTTON_LEFT or not mouse_event.pressed:
		return
	accept_event()
	pressed.emit()


func _on_mouse_entered() -> void:
	if _hidden:
		return
	_hovered = true
	_apply_colors()


func _on_mouse_exited() -> void:
	_hovered = false
	_apply_colors()


func _refresh_tooltip() -> void:
	if _copy != null:
		tooltip_text = _copy.entry_tooltip(_shortcut_label)


func _measure() -> Vector2:
	var ui := _ui_scale
	var font_size := _font_size()
	if _font == null or _label_text.is_empty():
		return Vector2.ONE
	var text_size := _font.get_string_size(_label_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size)
	var text_height := _font.get_ascent(font_size) + _font.get_descent(font_size)
	var dot_size := BASE_DOT_RADIUS * 2.0 * ui
	var height := maxf(text_height, dot_size) + 2.0 * BASE_PAD_Y * ui
	var width := 2.0 * BASE_PAD_X * ui + dot_size + BASE_DOT_GAP * ui + text_size.x
	return Vector2(ceilf(width), ceilf(height))


func _font_size() -> int:
	return maxi(roundi(float(BASE_FONT_SIZE) * _ui_scale), 1)


func _apply_metrics() -> void:
	if _style == null:
		return
	var ui := _ui_scale
	_style.set_corner_radius_all(int(round(BASE_RADIUS * ui)))
	_style.set_border_width_all(maxi(int(round(ui)), 1))
	var entry_size := _measure()
	custom_minimum_size = entry_size
	size = entry_size
	queue_redraw()


func _apply_colors() -> void:
	if _style == null or _theme == null:
		return
	var ink := _theme.color(KoharuTheme.TOKEN_INK)
	var accent := _theme.color(KoharuTheme.TOKEN_ACCENT)
	var line := _theme.color(KoharuTheme.TOKEN_LINE)
	var surface := _theme.color(KoharuTheme.TOKEN_SURFACE)
	_style.bg_color = KoharuUiKit.with_alpha(surface, HOVER_BG_ALPHA if _hovered else BG_ALPHA)
	_style.border_color = KoharuUiKit.with_alpha(accent, HOVER_BORDER_ALPHA) if _hovered else KoharuUiKit.with_alpha(line, BORDER_ALPHA)
	queue_redraw()


func _draw() -> void:
	if _theme == null or _font == null or _label_text.is_empty():
		return
	var ink := _theme.color(KoharuTheme.TOKEN_INK)
	var accent := _theme.color(KoharuTheme.TOKEN_ACCENT)
	var ui := _ui_scale
	draw_style_box(_style, Rect2(Vector2.ZERO, size))
	var dot_radius := BASE_DOT_RADIUS * ui
	var pad_x := BASE_PAD_X * ui
	var dot_center := Vector2(pad_x + dot_radius, size.y * 0.5)
	draw_circle(dot_center, dot_radius, KoharuUiKit.with_alpha(accent, 1.0 if _hovered else DOT_ALPHA), true, -1.0, true)
	var font_size := _font_size()
	var ascent := _font.get_ascent(font_size)
	var descent := _font.get_descent(font_size)
	var text_pos := Vector2(pad_x + dot_radius * 2.0 + BASE_DOT_GAP * ui, (size.y - (ascent + descent)) * 0.5 + ascent)
	var text_color := ink if _hovered else KoharuUiKit.with_alpha(ink, TEXT_ALPHA)
	draw_string(_font, text_pos, _label_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, text_color)
