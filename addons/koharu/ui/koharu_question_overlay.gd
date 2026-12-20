@tool
class_name KoharuQuestionOverlay
extends Control

## 疑问模式的临时全窗口透明覆盖层（只在疑问模式激活期间存在于 base control 最上层）。
## `mouse_filter = STOP` 接管拖拽：画出强调色焦点 + 中性色线框的选区框，松开或 Esc 后隐藏并交出鼠标。
## 松手时把选区中心命中的编辑器控件沿祖先链归类成区域名（inspector / script_editor / …），
## 连同控件类 / 控件路径 / 选区矩形（base control 坐标）一起发出 [signal region_selected]。

signal region_selected(region: Dictionary, rect: Rect2)
signal cancelled

const BASE_HINT_FONT_SIZE := 13
const BASE_HINT_PADDING_X := 12.0
const BASE_HINT_PADDING_Y := 5.0
const BASE_HINT_RADIUS := 8.0
const BASE_HINT_TOP := 22.0
const BASE_FILL_ALPHA := 0.12
const BASE_BORDER_WIDTH := 1.0
const BASE_FOCUS_WIDTH := 3.0
const BASE_FOCUS_LENGTH := 14.0
const BASE_FOCUS_INSET := 2.0
const BASE_CLICK_BOX := 18.0
const CLICK_THRESHOLD := 4.0

var _base: Control
var _theme: KoharuTheme
var _ui_scale: float = 1.0
var _hint_label: Label
var _hint_style: StyleBoxFlat
var _dragging: bool = false
var _start: Vector2 = Vector2.ZERO
var _current: Vector2 = Vector2.ZERO


## 先加入树再调用（插件先 `base.add_child(overlay)` 再 `setup`）。
func setup(base: Control, theme: KoharuTheme, hint_text: String, ui_scale: float = 1.0) -> void:
	_base = base
	_theme = theme
	_ui_scale = maxf(ui_scale, 0.1)
	name = "KoharuQuestionOverlay"
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_CROSS
	z_index = 4096
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_hint(hint_text)
	_apply_theme()
	_layout_hint()
	queue_redraw()


func cancel() -> void:
	if not visible:
		return
	_dragging = false
	visible = false
	cancelled.emit()


func is_dragging() -> bool:
	return _dragging


func apply_theme(theme: KoharuTheme) -> void:
	if theme == null:
		return
	_theme = theme
	_apply_theme()
	queue_redraw()


func set_ui_scale(factor: float) -> void:
	var safe := maxf(factor, 0.1)
	if is_equal_approx(safe, _ui_scale):
		return
	_ui_scale = safe
	_apply_theme()
	_layout_hint()
	queue_redraw()


func _build_hint(hint_text: String) -> void:
	_hint_style = StyleBoxFlat.new()
	_hint_style.border_width_left = 1
	_hint_style.border_width_top = 1
	_hint_style.border_width_right = 1
	_hint_style.border_width_bottom = 1
	_hint_label = Label.new()
	_hint_label.name = "Hint"
	_hint_label.text = hint_text
	_hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_label.focus_mode = Control.FOCUS_NONE
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hint_label.add_theme_stylebox_override("normal", _hint_style)
	add_child(_hint_label)


func _apply_theme() -> void:
	if _theme == null or _hint_label == null or _hint_style == null:
		return
	_hint_label.add_theme_color_override("font_color", _theme.color(KoharuTheme.TOKEN_INK))
	_hint_label.add_theme_font_size_override("font_size", maxi(int(round(float(BASE_HINT_FONT_SIZE) * _ui_scale)), 1))
	_hint_style.bg_color = _theme.color(KoharuTheme.TOKEN_SURFACE)
	_hint_style.border_color = _theme.color(KoharuTheme.TOKEN_LINE)
	_hint_style.set_corner_radius_all(maxi(int(round(BASE_HINT_RADIUS * _ui_scale)), 1))
	_hint_style.border_width_left = maxi(int(round(BASE_BORDER_WIDTH * _ui_scale)), 1)
	_hint_style.border_width_top = maxi(int(round(BASE_BORDER_WIDTH * _ui_scale)), 1)
	_hint_style.border_width_right = maxi(int(round(BASE_BORDER_WIDTH * _ui_scale)), 1)
	_hint_style.border_width_bottom = maxi(int(round(BASE_BORDER_WIDTH * _ui_scale)), 1)


func _layout_hint() -> void:
	if _hint_label == null:
		return
	var font := _hint_label.get_theme_font("font")
	var font_size := _hint_label.get_theme_font_size("font_size")
	var text_size := Vector2.ZERO
	if font != null:
		text_size = font.get_string_size(_hint_label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var hint_size := Vector2(
		text_size.x + BASE_HINT_PADDING_X * 2.0 * _ui_scale,
		maxf(text_size.y, float(font_size) * 1.2) + BASE_HINT_PADDING_Y * 2.0 * _ui_scale)
	_hint_label.size = hint_size
	_hint_label.position = Vector2(maxf((size.x - hint_size.x) * 0.5, 0.0), BASE_HINT_TOP * _ui_scale)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_layout_hint()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey:
		var key_event := event as InputEventKey
		if key_event.pressed and not key_event.echo and key_event.keycode == KEY_ESCAPE:
			var viewport := get_viewport()
			cancel()
			if viewport != null:
				viewport.set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse_button := event as InputEventMouseButton
		if mouse_button.button_index == MOUSE_BUTTON_LEFT:
			accept_event()
			if mouse_button.pressed:
				_dragging = true
				_start = mouse_button.position
				_current = _start
				queue_redraw()
			elif _dragging:
				_finish_selection(mouse_button.position)
		elif mouse_button.pressed and mouse_button.button_index == MOUSE_BUTTON_RIGHT:
			accept_event()
			cancel()
	elif event is InputEventMouseMotion and _dragging:
		_current = (event as InputEventMouseMotion).position
		queue_redraw()
		accept_event()


func _finish_selection(end_local: Vector2) -> void:
	_dragging = false
	var rect_base := _rect_in_base(_start, end_local)
	var bounds := Rect2(Vector2.ZERO, _base.size)
	if rect_base.size.x < CLICK_THRESHOLD and rect_base.size.y < CLICK_THRESHOLD:
		var box_size := BASE_CLICK_BOX * _ui_scale
		var center := rect_base.get_center()
		var top_left := center - Vector2(box_size, box_size) * 0.5
		top_left.x = clampf(top_left.x, bounds.position.x, maxf(bounds.end.x - box_size, bounds.position.x))
		top_left.y = clampf(top_left.y, bounds.position.y, maxf(bounds.end.y - box_size, bounds.position.y))
		rect_base = Rect2(top_left, Vector2(box_size, box_size))
	else:
		rect_base = rect_base.intersection(bounds)
	visible = false
	queue_redraw()
	var region := _describe_region(rect_base.get_center())
	region_selected.emit(region, rect_base)


func _describe_region(base_point: Vector2) -> Dictionary:
	var global_point := _base.get_global_transform() * base_point
	var hit := control_at_point(_base, global_point, self)
	if hit == null:
		hit = _base
	var classes := PackedStringArray()
	var node: Node = hit
	while node != null:
		classes.append(node.get_class())
		node = node.get_parent()
	var region_name := KoharuQuestionAnchor.region_for_classes(classes)
	var control_path := str(_base.get_path_to(hit))
	if control_path == ".":
		control_path = ""
	return {
		"name": region_name,
		"control_class": hit.get_class(),
		"control_path": control_path,
	}


func _rect_in_base(a_local: Vector2, b_local: Vector2) -> Rect2:
	var to_base := _base.get_global_transform().affine_inverse() * get_global_transform()
	var a := to_base * a_local
	var b := to_base * b_local
	return Rect2(a, b - a).abs()


func _draw() -> void:
	if not _dragging or _theme == null:
		return
	var sel_rect := Rect2(_start, _current - _start).abs()
	if sel_rect.size.x < 1.0 or sel_rect.size.y < 1.0:
		return
	var accent := _theme.color(KoharuTheme.TOKEN_ACCENT)
	var line := _theme.color(KoharuTheme.TOKEN_LINE)
	draw_rect(sel_rect, Color(accent, BASE_FILL_ALPHA), true)
	draw_rect(sel_rect, Color(line, 0.95), false, maxf(BASE_BORDER_WIDTH * _ui_scale, 1.0))
	var inner := sel_rect.grow(-BASE_FOCUS_INSET * _ui_scale)
	if inner.size.x <= 0.0 or inner.size.y <= 0.0:
		return
	var focus_len := BASE_FOCUS_LENGTH * _ui_scale
	var arm_x := minf(focus_len, inner.size.x * 0.5)
	var arm_y := minf(focus_len, inner.size.y * 0.5)
	var width := maxf(BASE_FOCUS_WIDTH * _ui_scale, 1.0)
	var tl := inner.position
	var tr := Vector2(inner.end.x, inner.position.y)
	var bl := Vector2(inner.position.x, inner.end.y)
	var br := inner.end
	for points: PackedVector2Array in [
		PackedVector2Array([Vector2(tl.x + arm_x, tl.y), tl, Vector2(tl.x, tl.y + arm_y)]),
		PackedVector2Array([Vector2(tr.x - arm_x, tr.y), tr, Vector2(tr.x, tr.y + arm_y)]),
		PackedVector2Array([Vector2(bl.x + arm_x, bl.y), bl, Vector2(bl.x, bl.y - arm_y)]),
		PackedVector2Array([Vector2(br.x - arm_x, br.y), br, Vector2(br.x, br.y - arm_y)]),
	]:
		draw_polyline(points, accent, width, true)


## 在 `root` 的可见控件树里找全局坐标 `global_point` 命中的最上层（最深、后绘制）控件；跳过 `skip`（覆盖层自身）。
static func control_at_point(root: Node, global_point: Vector2, skip: Node = null) -> Control:
	if root == skip:
		return null
	if root is CanvasItem and not (root as CanvasItem).visible:
		return null
	if root is Window and not (root as Window).visible:
		return null
	if root is Control:
		var root_rect := (root as Control).get_global_rect()
		if not root_rect.has_point(global_point):
			return null
	for i in range(root.get_child_count() - 1, -1, -1):
		var child := root.get_child(i)
		var hit := control_at_point(child, global_point, skip)
		if hit != null:
			return hit
	if root is Control:
		return root as Control
	return null
