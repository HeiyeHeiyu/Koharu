@tool
class_name KoharuQuestionToast
extends PanelContainer

## 疑问保存后的轻提示（底部居中、鼠标穿透、不抢焦点、自动淡出并释放）。
## 左侧一颗强调色圆点 + 一行文案；颜色只从 [KoharuTheme] token 取，尺寸随 `ui_scale` 重排。

const BASE_DURATION := 2.6
const FADE_SECONDS := 0.35
const BASE_FONT_SIZE := 14
const BASE_PADDING_X := 14.0
const BASE_PADDING_Y := 8.0
const BASE_RADIUS := 8.0
const BASE_BORDER_WIDTH := 1.0
const BASE_DOT_SIZE := 7.0
const BASE_DOT_GAP := 8.0
const BASE_BOTTOM_MARGIN := 18.0
const BASE_SHADOW_SIZE := 6.0
const BASE_SHADOW_OFFSET_Y := 2.0

var _theme: KoharuTheme
var _ui_scale: float = 1.0
var _duration: float = BASE_DURATION
var _life: float = 0.0
var _panel_style: StyleBoxFlat
var _dot_style: StyleBoxFlat
var _dot: Panel
var _label: Label


## 先加入树再调用。
func setup(theme: KoharuTheme, text: String, ui_scale: float = 1.0, duration: float = BASE_DURATION) -> void:
	_theme = theme
	_ui_scale = maxf(ui_scale, 0.1)
	_duration = maxf(duration, 0.1)
	name = "KoharuQuestionToast"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	z_index = 4095
	_panel_style = StyleBoxFlat.new()
	add_theme_stylebox_override("panel", _panel_style)
	_dot_style = StyleBoxFlat.new()
	_dot = Panel.new()
	_dot.name = "Dot"
	_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dot.focus_mode = Control.FOCUS_NONE
	_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_dot.add_theme_stylebox_override("panel", _dot_style)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(row)
	row.add_child(_dot)
	_label = Label.new()
	_label.name = "Text"
	_label.text = text
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.focus_mode = Control.FOCUS_NONE
	_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_label)
	_apply_theme()
	_apply_metrics()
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


## 放在 `bounds` 底部居中。
func place_in(bounds: Rect2) -> void:
	fit_size()
	position = Vector2(
		bounds.position.x + maxf((bounds.size.x - size.x) * 0.5, 0.0),
		bounds.end.y - size.y - BASE_BOTTOM_MARGIN * _ui_scale)


func fit_size() -> void:
	if _label == null:
		return
	var min_size := get_combined_minimum_size()
	size = Vector2(maxf(min_size.x, _panel_style.content_margin_left + _panel_style.content_margin_right), min_size.y)


func _process(delta: float) -> void:
	_life += delta
	var remaining := _duration - _life
	if remaining <= 0.0:
		queue_free()
		return
	modulate.a = clampf(remaining / FADE_SECONDS, 0.0, 1.0)


func _apply_theme() -> void:
	if _theme == null or _label == null:
		return
	_panel_style.bg_color = _theme.color(KoharuTheme.TOKEN_SURFACE)
	_panel_style.border_color = _theme.color(KoharuTheme.TOKEN_LINE)
	_panel_style.shadow_color = _theme.color(KoharuTheme.TOKEN_SHADOW)
	_dot_style.bg_color = _theme.color(KoharuTheme.TOKEN_ACCENT)
	_label.add_theme_color_override("font_color", _theme.color(KoharuTheme.TOKEN_INK))


func _apply_metrics() -> void:
	if _label == null:
		return
	_panel_style.set_content_margin_all(BASE_PADDING_Y * _ui_scale)
	_panel_style.content_margin_left = BASE_PADDING_X * _ui_scale
	_panel_style.content_margin_right = BASE_PADDING_X * _ui_scale
	_panel_style.set_corner_radius_all(maxi(int(round(BASE_RADIUS * _ui_scale)), 1))
	_panel_style.set_border_width_all(maxi(int(round(BASE_BORDER_WIDTH * _ui_scale)), 1))
	_panel_style.shadow_size = maxi(int(round(BASE_SHADOW_SIZE * _ui_scale)), 1)
	_panel_style.shadow_offset = Vector2(0.0, BASE_SHADOW_OFFSET_Y * _ui_scale)
	var dot_size := BASE_DOT_SIZE * _ui_scale
	_dot_style.set_corner_radius_all(maxi(int(round(dot_size * 0.5)), 1))
	_dot.custom_minimum_size = Vector2(dot_size, dot_size)
	_label.add_theme_font_size_override("font_size", maxi(int(round(float(BASE_FONT_SIZE) * _ui_scale)), 1))
	var row := get_child(0) as HBoxContainer
	if row != null:
		row.add_theme_constant_override("separation", maxi(int(round(BASE_DOT_GAP * _ui_scale)), 1))
