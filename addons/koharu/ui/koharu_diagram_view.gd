@tool
class_name KoharuDiagramView
extends Control

## 自绘「便签」图示层（GDScript `Control` 自绘，非模态、不抢焦点）。
##
## 4 拍：3 张带樱粉折角的手写便签（先看这里 / 关键线索 / 所以）+ 无纸手写收束句。
## 当前拍强调色焦点、已读拍 0.55 透明、未读隐藏；箭头连起报错行与便签。
## 所有颜色来自 [KoharuTheme] token，字体来自内容数据的手写体列表。
## 点击图示空白处推进下一拍，底部自绘控件提供上一拍 / 圆点 / 下一步或重播 /
## 自动播放或暂停 / 收起；控件没有独立子节点，不抢键盘焦点。

signal collapse_requested
signal beat_changed(index: int)
signal auto_changed(playing: bool)

const DEFAULT_FONT_NAMES := ["LXGW WenKai", "霞鹜文楷", "KaiTi", "STKaiti", "Kaiti SC"]

const ORIGIN := Vector2(16.0, 12.0)
const RIGHT_PADDING := 16.0
const BOTTOM_PADDING := 16.0
const CARD_WIDTHS := [228.0, 250.0, 236.0]
const CARD_POS_X := [0.0, 162.0, 66.0]
const CARD_ANGLES_DEG := [-1.2, 0.9, 0.7]
const CARD_GAP_Y := 20.0
const CARD_RADII := [4.0, 9.0, 6.0, 8.0]
const CARD_PADDING := 12.0
const CARD_FOLD_SIZE := 14.0
const CARD_SHADOW_OFFSET := Vector2(2.0, 2.0)
const LINE_WIDTH := 1.5
const MAIN_FONT_SIZE := 15
const KICKER_FONT_SIZE := 12
const FREEHAND_FONT_SIZE := 15
const CONTROL_FONT_SIZE := 13
const KICKER_LINE_HEIGHT := 17.0
const CONTROL_HEIGHT := 27.0
const CONTROL_GAP := 5.0
const CONTROL_PAD_X := 10.0
const PREV_WIDTH := 30.0
const DOT_CELL := 15.0
const DOT_RADIUS := 4.0
const DOT_ACTIVE_RADIUS := 5.0
const FREEHAND_HEIGHT := 26.0
const FREEHAND_GAP := 8.0
const CONTROLS_GAP := 12.0
const ARROW_LENGTH := 9.5
const ARROW_SPREAD := 0.52
const ARROW_SEGMENTS := 16

var _theme: KoharuTheme
var _font_names: PackedStringArray = PackedStringArray(DEFAULT_FONT_NAMES)
var _font: SystemFont
var _output: Dictionary = {}
var _beats: Array[Dictionary] = []
var _kickers: PackedStringArray = PackedStringArray()
var _player: KoharuBeatPlayer
var _placement_side: String = "corner"

var _diagram_size: Vector2 = Vector2.ZERO
var _content_rect: Rect2 = Rect2()
var _card_rects: Array[Rect2] = []
var _freehand_rect: Rect2 = Rect2()
var _controls: Dictionary = {}


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	visible = false
	_font = _make_font(_font_names)
	_player = KoharuBeatPlayer.new(4)
	_player.beat_changed.connect(_on_beat_changed)
	_player.auto_changed.connect(_on_auto_changed)


func setup(theme: KoharuTheme, font_names: PackedStringArray = PackedStringArray()) -> void:
	_theme = theme
	if not font_names.is_empty():
		_font_names = font_names
	_font = _make_font(_font_names)
	if not _beats.is_empty():
		_rebuild_layout()
	queue_redraw()


func load_output(output: Dictionary, kickers: PackedStringArray = PackedStringArray()) -> void:
	_output = output.duplicate(true)
	_beats.clear()
	var payload: Variant = _output.get("payload")
	if payload is Dictionary:
		var raw_beats: Variant = (payload as Dictionary).get("beats")
		if raw_beats is Array:
			for beat: Variant in raw_beats:
				if beat is Dictionary:
					_beats.append((beat as Dictionary).duplicate(true))
	_kickers = kickers
	_player.total_beats = maxi(_beats.size(), 1)
	_player.open()
	_rebuild_layout()


func apply_theme(theme: KoharuTheme) -> void:
	if theme == null:
		return
	_theme = theme
	queue_redraw()


func set_placement_side(side: String) -> void:
	_placement_side = side
	queue_redraw()


func get_output() -> Dictionary:
	return _output


func beats() -> Array[Dictionary]:
	return _beats


func beat_index() -> int:
	return _player.beat_index


func current_beat() -> Dictionary:
	if _player.beat_index >= 0 and _player.beat_index < _beats.size():
		return _beats[_player.beat_index]
	return {}


func is_auto_playing() -> bool:
	return _player.auto_playing


func beat_state(index: int) -> String:
	return KoharuBeatPlayer.visual_state(index, _player.beat_index)


func beat_alpha(index: int) -> float:
	return KoharuBeatPlayer.visual_alpha(index, _player.beat_index)


func hand_font() -> Font:
	return _font


func get_diagram_size() -> Vector2:
	return _diagram_size


func get_content_rect() -> Rect2:
	return _content_rect


func get_control_rect(control_id: String) -> Rect2:
	if _controls.has(control_id):
		return _controls[control_id]
	return Rect2()


func open() -> void:
	visible = true
	modulate.a = 1.0
	if is_inside_tree():
		var tween := create_tween()
		tween.tween_property(self, "modulate:a", 1.0, 0.18).from(0.35)
	queue_redraw()


func close() -> void:
	_player.pause_auto()
	visible = false


func next_beat() -> bool:
	return _player.next()


func prev_beat() -> bool:
	return _player.prev()


func go_to_beat(index: int) -> bool:
	return _player.go_to(index)


func replay() -> bool:
	return _player.replay()


func toggle_auto() -> bool:
	return _player.toggle_auto()


func tick(delta: float) -> void:
	if not visible:
		return
	_player.tick(delta)


## 左键点击：先判自绘控件，其余区域点击 = 下一拍。
func handle_click(local_pos: Vector2) -> void:
	if not visible:
		return
	if _hit(_controls.get("prev", Rect2()), local_pos):
		prev_beat()
		return
	for i in _player.total_beats:
		if _hit(_controls.get("dot_%d" % i, Rect2()), local_pos):
			go_to_beat(i)
			return
	if _hit(_controls.get("next", Rect2()), local_pos):
		if _player.beat_index >= _player.total_beats - 1:
			replay()
		else:
			next_beat()
		return
	if _hit(_controls.get("auto", Rect2()), local_pos):
		toggle_auto()
		return
	if _hit(_controls.get("collapse", Rect2()), local_pos):
		collapse_requested.emit()
		return
	next_beat()


func _process(delta: float) -> void:
	if visible:
		tick(delta)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		if mouse_event.pressed and mouse_event.button_index == MOUSE_BUTTON_LEFT:
			handle_click(mouse_event.position)
			accept_event()


func _on_beat_changed(index: int) -> void:
	queue_redraw()
	beat_changed.emit(index)


func _on_auto_changed(playing: bool) -> void:
	queue_redraw()
	auto_changed.emit(playing)


static func _hit(rect: Rect2, point: Vector2) -> bool:
	return rect.size.x > 0.0 and rect.size.y > 0.0 and rect.grow(2.0).has_point(point)


static func _make_font(font_names: PackedStringArray) -> SystemFont:
	var font := SystemFont.new()
	font.font_names = font_names
	font.allow_system_fallback = true
	return font


# ---------------------------------------------------------------- layout

func _rebuild_layout() -> void:
	_card_rects.clear()
	_controls.clear()
	var y := ORIGIN.y
	for i in 3:
		var width: float = CARD_WIDTHS[i]
		var height := _card_height(i, width)
		_card_rects.append(Rect2(ORIGIN.x + float(CARD_POS_X[i]), y, width, height))
		y += height + CARD_GAP_Y
	_freehand_rect = Rect2(ORIGIN.x + 4.0, y - CARD_GAP_Y + FREEHAND_GAP, 360.0, FREEHAND_HEIGHT)
	var controls_y := _freehand_rect.end.y + CONTROLS_GAP
	var content_w := 0.0
	for rect: Rect2 in _card_rects:
		content_w = maxf(content_w, rect.end.x - ORIGIN.x)
	content_w = maxf(content_w, _freehand_rect.end.x - ORIGIN.x)

	var x := ORIGIN.x
	_controls["prev"] = Rect2(x, controls_y, PREV_WIDTH, CONTROL_HEIGHT)
	x += PREV_WIDTH + CONTROL_GAP
	for i in _player.total_beats:
		_controls["dot_%d" % i] = Rect2(x, controls_y, DOT_CELL, CONTROL_HEIGHT)
		x += DOT_CELL
	x += CONTROL_GAP
	var next_width := maxf(_text_width("下一步 ›", CONTROL_FONT_SIZE), _text_width("重播 ↺", CONTROL_FONT_SIZE)) + 2.0 * CONTROL_PAD_X
	_controls["next"] = Rect2(x, controls_y, next_width, CONTROL_HEIGHT)
	x += next_width + CONTROL_GAP
	var auto_width := maxf(_text_width("▶ 自动", CONTROL_FONT_SIZE), _text_width("⏸ 暂停", CONTROL_FONT_SIZE)) + 2.0 * CONTROL_PAD_X
	_controls["auto"] = Rect2(x, controls_y, auto_width, CONTROL_HEIGHT)
	x += auto_width + CONTROL_GAP
	var collapse_width := _text_width("收起", CONTROL_FONT_SIZE) + 2.0 * CONTROL_PAD_X
	_controls["collapse"] = Rect2(x, controls_y, collapse_width, CONTROL_HEIGHT)
	var controls_width := x + collapse_width - ORIGIN.x

	var total_w := ORIGIN.x + maxf(content_w, controls_width) + RIGHT_PADDING
	_diagram_size = Vector2(total_w, controls_y + CONTROL_HEIGHT + BOTTOM_PADDING)
	var content_bottom := _freehand_rect.end.y - ORIGIN.y
	_content_rect = Rect2(0.0, 0.0, total_w, ORIGIN.y + content_bottom + 4.0)


func _card_height(index: int, width: float) -> float:
	var text := ""
	if index < _beats.size():
		text = str(_beats[index].get("text", ""))
	var inner_width := width - 2.0 * CARD_PADDING
	var text_height := _multiline_height(text, inner_width, MAIN_FONT_SIZE)
	return CARD_PADDING * 2.0 + KICKER_LINE_HEIGHT + 3.0 + text_height


func _kicker_at(index: int) -> String:
	return _kickers[index] if index >= 0 and index < _kickers.size() else ""


func _text_width(text: String, font_size: int) -> float:
	return _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x


func _multiline_height(text: String, width: float, font_size: int) -> float:
	var measured := _font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, width, font_size)
	return maxf(measured.y, float(font_size))


# ---------------------------------------------------------------- drawing

func _draw() -> void:
	if _theme == null or _beats.is_empty():
		return
	var ink := _theme.color(KoharuTheme.TOKEN_INK)
	var line := _theme.color(KoharuTheme.TOKEN_LINE)
	var surface := _theme.color(KoharuTheme.TOKEN_SURFACE)
	var accent := _theme.color(KoharuTheme.TOKEN_ACCENT)
	var sakura := _theme.color(KoharuTheme.TOKEN_SAKURA)
	var shadow := _theme.color(KoharuTheme.TOKEN_SHADOW)
	var current := _player.beat_index

	if _placement_side != "corner":
		_draw_incoming_arrow(_with_alpha(ink, 0.9 * KoharuBeatPlayer.visual_alpha(0, current)))
	if _card_rects.size() >= 2 and current >= 1:
		var card0 := _card_rects[0]
		var card1 := _card_rects[1]
		_draw_curved_arrow(
			Vector2(card0.end.x - 30.0, card0.end.y),
			Vector2(card0.end.x + 6.0, card0.end.y + 4.0),
			Vector2(card1.position.x + 22.0, card1.position.y),
			_with_alpha(ink, KoharuBeatPlayer.visual_alpha(1, current)))
	if _card_rects.size() >= 3 and current >= 2:
		var card1b := _card_rects[1]
		var card2 := _card_rects[2]
		_draw_curved_arrow(
			Vector2(card1b.position.x + 34.0, card1b.end.y),
			Vector2(card1b.position.x + 4.0, card1b.end.y + 8.0),
			Vector2(card2.position.x + card2.size.x - 28.0, card2.position.y),
			_with_alpha(ink, KoharuBeatPlayer.visual_alpha(2, current)))

	for i in 3:
		if i >= _beats.size() or i > current:
			continue
		var alpha := KoharuBeatPlayer.visual_alpha(i, current)
		_draw_card(i, _card_rects[i], ink, line, surface, accent, sakura, shadow, alpha, i == current)

	if _beats.size() > 3 and current >= 3:
		_draw_freehand(str(_beats[3].get("text", "")), ink, accent, KoharuBeatPlayer.visual_alpha(3, current))

	_draw_controls(ink, line, surface, accent, current)


func _draw_incoming_arrow(color: Color) -> void:
	if _card_rects.is_empty():
		return
	var card0 := _card_rects[0]
	var w := _diagram_size.x
	var h := _diagram_size.y
	match _placement_side:
		"right":
			_draw_curved_arrow(
				Vector2(0.0, card0.position.y + 30.0),
				Vector2(card0.position.x * 0.5, card0.position.y + 18.0),
				Vector2(card0.position.x - 2.0, card0.position.y + 30.0),
				color)
		"left":
			_draw_curved_arrow(
				Vector2(w, card0.position.y + 30.0),
				Vector2((w + card0.end.x) * 0.5, card0.position.y + 18.0),
				Vector2(card0.end.x + 2.0, card0.position.y + 30.0),
				color)
		"below":
			_draw_curved_arrow(
				Vector2(w * 0.55, 0.0),
				Vector2(w * 0.55, card0.position.y * 0.5),
				Vector2(card0.end.x - 44.0, card0.position.y - 2.0),
				color)
		"above":
			_draw_curved_arrow(
				Vector2(w * 0.55, h),
				Vector2(w * 0.55, card0.end.y + (h - card0.end.y) * 0.5),
				Vector2(card0.end.x - 44.0, card0.end.y + 2.0),
				color)


func _draw_card(
		index: int,
		rect: Rect2,
		ink: Color,
		line: Color,
		surface: Color,
		accent: Color,
		sakura: Color,
		shadow: Color,
		alpha: float,
		is_current: bool) -> void:
	var center := rect.position + rect.size * 0.5
	draw_set_transform(center, deg_to_rad(float(CARD_ANGLES_DEG[index])), Vector2.ONE)
	var local_rect := Rect2(-rect.size * 0.5, rect.size)
	draw_colored_polygon(
		_rounded_rect_points(Rect2(local_rect.position + CARD_SHADOW_OFFSET, local_rect.size), CARD_RADII),
		_with_alpha(shadow, shadow.a * alpha))
	draw_colored_polygon(
		_rounded_rect_points(local_rect, CARD_RADII),
		_with_alpha(surface, surface.a * alpha))
	var border_color := accent if is_current else line
	var outline := _rounded_rect_points(local_rect, CARD_RADII)
	outline.append(outline[0])
	draw_polyline(outline, _with_alpha(border_color, border_color.a * alpha), LINE_WIDTH, true)

	var fold := minf(CARD_FOLD_SIZE, local_rect.size.x * 0.5)
	draw_colored_polygon(PackedVector2Array([
		Vector2(local_rect.end.x - fold, local_rect.position.y),
		Vector2(local_rect.end.x, local_rect.position.y),
		Vector2(local_rect.end.x, local_rect.position.y + fold),
	]), _with_alpha(sakura, sakura.a * 0.92 * alpha))

	var pad := CARD_PADDING
	var x0 := local_rect.position.x + pad
	var tick_center := Vector2(x0 + 4.0, local_rect.position.y + pad + 8.0)
	var tick_color := accent if is_current else ink
	draw_circle(tick_center, 3.5, _with_alpha(tick_color, tick_color.a * alpha))
	var kicker := _kicker_at(index)
	if not kicker.is_empty():
		draw_string(
			_font,
			Vector2(x0 + 13.0, tick_center.y + 4.5),
			kicker,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1.0,
			KICKER_FONT_SIZE,
			_with_alpha(ink, ink.a * 0.76 * alpha))
	var text := str(_beats[index].get("text", ""))
	var main_y := local_rect.position.y + pad + KICKER_LINE_HEIGHT + 3.0 + float(MAIN_FONT_SIZE)
	draw_multiline_string(
		_font,
		Vector2(x0, main_y),
		text,
		HORIZONTAL_ALIGNMENT_LEFT,
		local_rect.size.x - 2.0 * pad,
		MAIN_FONT_SIZE,
		-1,
		_with_alpha(ink, ink.a * alpha))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_freehand(text: String, ink: Color, accent: Color, alpha: float) -> void:
	var origin := _freehand_rect.position
	draw_circle(Vector2(origin.x + 4.0, origin.y + 11.0), 3.5, accent)
	draw_string(
		_font,
		Vector2(origin.x + 15.0, origin.y + 16.0),
		text,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1.0,
		FREEHAND_FONT_SIZE,
		_with_alpha(ink, ink.a * alpha))


func _draw_controls(ink: Color, line: Color, surface: Color, accent: Color, current: int) -> void:
	var prev_rect: Rect2 = _controls["prev"]
	var prev_dim := current <= 0
	_draw_pill(prev_rect, "‹", surface, line, ink, prev_dim)
	for i in _player.total_beats:
		var dot_rect: Rect2 = _controls["dot_%d" % i]
		var center := dot_rect.get_center()
		if i < current:
			draw_circle(center, DOT_RADIUS, line, true, -1.0, true)
		elif i == current:
			draw_circle(center, DOT_ACTIVE_RADIUS, accent, true, -1.0, true)
		else:
			draw_circle(center, DOT_RADIUS, line, false, LINE_WIDTH, true)
	var next_label := "重播 ↺" if current >= _player.total_beats - 1 else "下一步 ›"
	_draw_pill(_controls["next"], next_label, surface, line, ink, false)
	var auto_label := "⏸ 暂停" if _player.auto_playing else "▶ 自动"
	_draw_pill(_controls["auto"], auto_label, surface, line, ink, false, accent if _player.auto_playing else line)
	_draw_pill(_controls["collapse"], "收起", surface, line, ink, false)


func _draw_pill(
		rect: Rect2,
		label: String,
		surface: Color,
		line: Color,
		ink: Color,
		dimmed: bool,
		border_override: Variant = null) -> void:
	var alpha := 0.32 if dimmed else 1.0
	var radius := rect.size.y * 0.5
	var radii := [radius, radius, radius, radius]
	var points := _rounded_rect_points(rect, radii)
	draw_colored_polygon(points, surface)
	var border: Color = border_override if border_override is Color else line
	var outline := points.duplicate()
	outline.append(outline[0])
	draw_polyline(outline, _with_alpha(border, border.a * alpha), LINE_WIDTH, true)
	var text_size := _font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, CONTROL_FONT_SIZE)
	var baseline := rect.position.y + rect.size.y * 0.68
	draw_string(
		_font,
		Vector2(rect.get_center().x - text_size.x * 0.5, baseline),
		label,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1.0,
		CONTROL_FONT_SIZE,
		_with_alpha(ink, ink.a * alpha))


func _draw_curved_arrow(from: Vector2, control: Vector2, to: Vector2, color: Color) -> void:
	var points := PackedVector2Array()
	for i in ARROW_SEGMENTS + 1:
		var t := float(i) / float(ARROW_SEGMENTS)
		var inv := 1.0 - t
		points.append(from * inv * inv + control * 2.0 * inv * t + to * t * t)
	draw_polyline(points, color, LINE_WIDTH, true)
	var tangent := to - control
	if tangent.length_squared() < 0.0001:
		return
	var angle := atan2(tangent.y, tangent.x)
	var a := to - Vector2(cos(angle - ARROW_SPREAD), sin(angle - ARROW_SPREAD)) * ARROW_LENGTH
	var b := to - Vector2(cos(angle + ARROW_SPREAD), sin(angle + ARROW_SPREAD)) * ARROW_LENGTH
	draw_polyline(PackedVector2Array([a, to, b]), color, LINE_WIDTH, true)


## 圆角矩形顶点（顺时针，四角半径顺序：左上 / 右上 / 右下 / 左下）。
static func _rounded_rect_points(rect: Rect2, radii: Array) -> PackedVector2Array:
	var half := minf(rect.size.x, rect.size.y) * 0.5
	var r_tl := minf(float(radii[0]), half)
	var r_tr := minf(float(radii[1]), half)
	var r_br := minf(float(radii[2]), half)
	var r_bl := minf(float(radii[3]), half)
	var corners := [
		[Vector2(rect.position.x + r_tl, rect.position.y + r_tl), r_tl, PI, PI * 1.5],
		[Vector2(rect.end.x - r_tr, rect.position.y + r_tr), r_tr, PI * 1.5, TAU],
		[Vector2(rect.end.x - r_br, rect.end.y - r_br), r_br, 0.0, PI * 0.5],
		[Vector2(rect.position.x + r_bl, rect.end.y - r_bl), r_bl, PI * 0.5, PI],
	]
	var points := PackedVector2Array()
	for corner: Array in corners:
		var center: Vector2 = corner[0]
		var radius: float = corner[1]
		var start_angle: float = corner[2]
		var end_angle: float = corner[3]
		if radius <= 0.001:
			points.append(center)
			continue
		for step in 5:
			var angle := lerpf(start_angle, end_angle, float(step) / 4.0)
			points.append(center + Vector2(cos(angle), sin(angle)) * radius)
	return points


static func _with_alpha(color: Color, alpha: float) -> Color:
	return Color(color.r, color.g, color.b, clampf(alpha, 0.0, 1.0))
