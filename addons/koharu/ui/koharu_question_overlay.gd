@tool
class_name KoharuQuestionOverlay
extends Control

## 疑问模式的临时全窗口透明覆盖层（[Control] 自绘，非模态、不抢焦点）：
## 只在疑问模式激活期间挂在编辑器 base control 最上层，`mouse_filter = STOP` 接住鼠标
## 画选区框 / 点选一处；松手即隐藏并恢复鼠标穿透（`IGNORE`），发 [signal selection_made]；
## Esc 退出由插件路由（覆盖层不碰键盘焦点：`focus_mode = NONE`）。
## 选区框：强调色（`koharu_accent`）焦点角标 + 中性色（`koharu_line`）线框 + 半透明强调色底，
## 所有颜色来自 [KoharuTheme] token，线宽与角标长度随 `_ui_scale` 重排。

signal selection_made(rect: Rect2)

const BASE_LINE_WIDTH := 1.5
const BASE_FOCUS_WIDTH := 3.0
const BASE_FOCUS_CORNER := 14.0
const FILL_ALPHA := 0.10
const WIREFRAME_ALPHA := 0.9

var _theme: KoharuTheme
var _ui_scale: float = 1.0
var _dragging: bool = false
var _press_position: Vector2 = Vector2.ZERO
var _current_position: Vector2 = Vector2.ZERO


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	visible = true


## 只在节点已加入父控件后调用：铺满父控件（编辑器 base control），接管鼠标手势。
func setup(theme: KoharuTheme, ui_scale: float = 1.0) -> void:
	_theme = theme
	_ui_scale = maxf(ui_scale, 0.1)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	visible = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	queue_redraw()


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
	queue_redraw()


## 隐藏并恢复鼠标穿透（松手选完或 Esc 退出时调用；节点由插件在问句卡关闭后释放）。
func close() -> void:
	_dragging = false
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	queue_redraw()


## 当前选区矩形（按按下点与当前点归一化；点选时宽高为 0）。
func selection_rect() -> Rect2:
	var top_left := Vector2(minf(_press_position.x, _current_position.x), minf(_press_position.y, _current_position.y))
	var bottom_right := Vector2(maxf(_press_position.x, _current_position.x), maxf(_press_position.y, _current_position.y))
	return Rect2(top_left, bottom_right - top_left)


func _gui_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		if mouse_event.button_index != MOUSE_BUTTON_LEFT:
			return
		if mouse_event.pressed:
			_dragging = true
			_press_position = mouse_event.position
			_current_position = mouse_event.position
			queue_redraw()
			accept_event()
		elif _dragging:
			_dragging = false
			_current_position = mouse_event.position
			var rect := selection_rect()
			close()
			selection_made.emit(rect)
			accept_event()
	elif event is InputEventMouseMotion and _dragging:
		_current_position = (event as InputEventMouseMotion).position
		queue_redraw()
		accept_event()


func _draw() -> void:
	if _theme == null or not _dragging:
		return
	var rect := selection_rect()
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	var accent := _theme.color(KoharuTheme.TOKEN_ACCENT)
	var line := _theme.color(KoharuTheme.TOKEN_LINE)
	draw_rect(rect, _with_alpha(accent, FILL_ALPHA), true)
	draw_rect(rect, _with_alpha(line, WIREFRAME_ALPHA), false, BASE_LINE_WIDTH * _ui_scale)
	_draw_focus_corners(rect, accent, BASE_FOCUS_CORNER * _ui_scale, BASE_FOCUS_WIDTH * _ui_scale)


## 四个角上的强调色焦点角标（L 形，向选区内部伸出）。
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


static func _with_alpha(color: Color, alpha: float) -> Color:
	return Color(color.r, color.g, color.b, clampf(alpha, 0.0, 1.0))
