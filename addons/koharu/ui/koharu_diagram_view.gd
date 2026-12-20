@tool
class_name KoharuDiagramView
extends Control

## 自绘「便签」图示层（GDScript `Control` 自绘，非模态、不抢焦点）。
##
## 4 拍：便签卡（先看这里 / 关键线索 / 所以）+ 无纸手写收束句（`focus = freehand`）。
## 当前拍强调色焦点、已读拍 0.55 透明、未读隐藏；箭头从便签指向报错行。
## 所有颜色来自 [KoharuTheme] token，文案/控制标签/手写字体全部来自内容数据。
## 点击图示空白处推进下一拍；底部自绘控件提供上一拍 / 圆点 / 下一步或重播 /
## 自动播放或暂停 / 收起；控件没有独立子节点，不抢键盘焦点。

signal collapse_requested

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
const CONTROL_KEYS := ["prev", "next", "replay", "auto", "pause", "collapse"]

var _theme: KoharuTheme
var _font_names: PackedStringArray = PackedStringArray()
var _font: Font
var _output: Dictionary = {}
var _beats: Array[Dictionary] = []
var _kickers: PackedStringArray = PackedStringArray()
var _control_labels: Dictionary = {}
var _player: KoharuBeatPlayer
var _placement_side: String = "corner"
var _anchor_pointer_active: bool = false
var _anchor_pointer: Vector2 = Vector2.ZERO

var _diagram_size: Vector2 = Vector2.ZERO
var _content_rect: Rect2 = Rect2()
var _card_rects: Array[Rect2] = []
var _card_beat_indices: Array[int] = []
var _freehand_beat_index: int = -1
var _freehand_rect: Rect2 = Rect2()
var _controls: Dictionary = {}


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	visible = false
	_control_labels = {}
	for key: String in CONTROL_KEYS:
		_control_labels[key] = ""
	_font = _make_font(_font_names)
	_player = KoharuBeatPlayer.new(4)
	_player.beat_changed.connect(_on_beat_changed)
	_player.auto_changed.connect(_on_auto_changed)


func setup(theme: KoharuTheme, font_names: PackedStringArray = PackedStringArray()) -> void:
	_theme = theme
	_font_names = font_names
	_font = _make_font(_font_names)
	if not _beats.is_empty():
		_rebuild_layout()
	queue_redraw()


func load_output(output: Dictionary, kickers: PackedStringArray = PackedStringArray(), controls: Dictionary = {}) -> void:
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
	for key: String in CONTROL_KEYS:
		_control_labels[key] = str(controls.get(key, ""))
	_card_beat_indices.clear()
	_freehand_beat_index = -1
	for i in _beats.size():
		if str(_beats[i].get("focus", "")) == "freehand":
			if _freehand_beat_index < 0:
				_freehand_beat_index = i
		elif _card_beat_indices.size() < CARD_WIDTHS.size():
			_card_beat_indices.append(i)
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


## 报错行上的箭头落点（视图本地坐标）；`active = false` 时不画入箭头（角落兜底）。
func set_anchor_pointer(pointer: Vector2, active: bool) -> void:
	_anchor_pointer = pointer
	_anchor_pointer_active = active
	queue_redraw()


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


func _on_beat_changed(_index: int) -> void:
	queue_redraw()


func _on_auto_changed(_playing: bool) -> void:
	queue_redraw()


static func _hit(rect: Rect2, point: Vector2) -> bool:
	return rect.size.x > 0.0 and rect.size.y > 0.0 and rect.grow(2.0).has_point(point)


static func _make_font(font_names: PackedStringArray) -> Font:
	if font_names.is_empty():
		return ThemeDB.fallback_font
	var font := SystemFont.new()
	font.font_names = font_names
	font.allow_system_fallback = true
	return font


func _label(key: String) -> String:
	return str(_control_labels.get(key, ""))


# ---------------------------------------------------------------- layout

func _rebuild_layout() -> void:
	_card_rects.clear()
	_controls.clear()
	var y := ORIGIN.y
	for card_slot in _card_beat_indices.size():
		if card_slot >= CARD_WIDTHS.size():
			break
		var width: float = CARD_WIDTHS[card_slot]
		var height := _card_height(_card_beat_indices[card_slot], width)
		_card_rects.append(Rect2(ORIGIN.x + float(CARD_POS_X[card_slot]), y, width, height))
		y += height + CARD_GAP_Y
	var content_bottom := y - CARD_GAP_Y
	if _freehand_beat_index >= 0:
		_freehand_rect = Rect2(ORIGIN.x + 4.0, content_bottom + FREEHAND_GAP, 360.0, FREEHAND_HEIGHT)
		content_bottom = _freehand_rect.end.y
	var controls_y := content_bottom + CONTROLS_GAP
	var content_w := 0.0
	for rect: Rect2 in _card_rects:
		content_w = maxf(content_w, rect.end.x - ORIGIN.x)
	if _freehand_beat_index >= 0:
		content_w = maxf(content_w, _freehand_rect.end.x - ORIGIN.x)

	var x := ORIGIN.x
	_controls["prev"] = Rect2(x, controls_y, PREV_WIDTH, CONTROL_HEIGHT)
	x += PREV_WIDTH + CONTROL_GAP
	for i in _player.total_beats:
		_controls["dot_%d" % i] = Rect2(x, controls_y, DOT_CELL, CONTROL_HEIGHT)
		x += DOT_CELL
	x += CONTROL_GAP
	var next_width := maxf(_text_width(_label("next"), CONTROL_FONT_SIZE), _text_width(_label("replay"), CONTROL_FONT_SIZE)) + 2.0 * CONTROL_PAD_X
	_controls["next"] = Rect2(x, controls_y, next_width, CONTROL_HEIGHT)
	x += next_width + CONTROL_GAP
	var auto_width := maxf(_text_width(_label("auto"), CONTROL_FONT_SIZE), _text_width(_label("pause"), CONTROL_FONT_SIZE)) + 2.0 * CONTROL_PAD_X
	_controls["auto"] = Rect2(x, controls_y, auto_width, CONTROL_HEIGHT)
	x += auto_width + CONTROL_GAP
	var collapse_width := _text_width(_label("collapse"), CONTROL_FONT_SIZE) + 2.0 * CONTROL_PAD_X
	_controls["collapse"] = Rect2(x, controls_y, collapse_width, CONTROL_HEIGHT)
	var controls_width := x + collapse_width - ORIGIN.x

	var total_w := ORIGIN.x + maxf(content_w, controls_width) + RIGHT_PADDING
	_diagram_size = Vector2(total_w, controls_y + CONTROL_HEIGHT + BOTTOM_PADDING)
	_content_rect = Rect2(0.0, 0.0, total_w, ORIGIN.y + content_bottom - ORIGIN.y + 4.0)


func _card_height(beat_index: int, width: float) -> float:
	var text := str(_beats[beat_index].get("text", "")) if beat_index >= 0 and beat_index < _beats.size() else ""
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


func _palette() -> Dictionary:
	return {
		"ink": _theme.color(KoharuTheme.TOKEN_INK),
		"line": _theme.color(KoharuTheme.TOKEN_LINE),
		"surface": _theme.color(KoharuTheme.TOKEN_SURFACE),
		"accent": _theme.color(KoharuTheme.TOKEN_ACCENT),
		"sakura": _theme.color(KoharuTheme.TOKEN_SAKURA),
		"shadow": _theme.color(KoharuTheme.TOKEN_SHADOW),
	}


# ---------------------------------------------------------------- drawing

func _draw() -> void:
	if _theme == null or _beats.is_empty():
		return
	var palette := _palette()
	var ink: Color = palette["ink"]
	var current := _player.beat_index

	if _anchor_pointer_active and not _card_rects.is_empty():
		_draw_anchor_arrow(palette, KoharuBeatPlayer.visual_alpha(0, current))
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

	for slot in _card_rects.size():
		var beat_index: int = _card_beat_indices[slot]
		if beat_index > current:
			continue
		_draw_card(slot, beat_index, _card_rects[slot], palette, KoharuBeatPlayer.visual_alpha(beat_index, current), beat_index == current)

	if _freehand_beat_index >= 0 and _freehand_beat_index <= current:
		_draw_freehand(str(_beats[_freehand_beat_index].get("text", "")), palette, KoharuBeatPlayer.visual_alpha(_freehand_beat_index, current))

	_draw_controls(palette, current)


## 从第一张便签边缘弯向报错行落点，箭头尖端落在报错行上。
func _draw_anchor_arrow(palette: Dictionary, alpha: float) -> void:
	var card0 := _card_rects[0]
	var target := _anchor_pointer
	var from: Vector2
	if target.x >= card0.end.x:
		from = Vector2(card0.end.x, clampf(target.y, card0.position.y + 12.0, card0.end.y - 12.0))
	elif target.x <= card0.position.x:
		from = Vector2(card0.position.x, clampf(target.y, card0.position.y + 12.0, card0.end.y - 12.0))
	elif target.y >= card0.end.y:
		from = Vector2(clampf(target.x, card0.position.x + 12.0, card0.end.x - 12.0), card0.end.y)
	else:
		from = Vector2(clampf(target.x, card0.position.x + 12.0, card0.end.x - 12.0), card0.position.y)
	var middle := (from + target) * 0.5
	var direction := target - from
	var perpendicular := Vector2(-direction.y, direction.x).normalized() * minf(direction.length() * 0.22, 26.0)
	var ink: Color = palette["ink"]
	_draw_curved_arrow(from, from.lerp(middle, 0.5) + perpendicular, target, _with_alpha(ink, 0.9 * alpha))


func _draw_card(slot: int, beat_index: int, rect: Rect2, palette: Dictionary, alpha: float, is_current: bool) -> void:
	var ink: Color = palette["ink"]
	var line: Color = palette["line"]
	var surface: Color = palette["surface"]
	var accent: Color = palette["accent"]
	var sakura: Color = palette["sakura"]
	var shadow: Color = palette["shadow"]
	var center := rect.position + rect.size * 0.5
	draw_set_transform(center, deg_to_rad(float(CARD_ANGLES_DEG[slot])), Vector2.ONE)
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
	var kicker := _kicker_at(slot)
	if not kicker.is_empty():
		draw_string(
			_font,
			Vector2(x0 + 13.0, tick_center.y + 4.5),
			kicker,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1.0,
			KICKER_FONT_SIZE,
			_with_alpha(ink, ink.a * 0.76 * alpha))
	var text := str(_beats[beat_index].get("text", ""))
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


func _draw_freehand(text: String, palette: Dictionary, alpha: float) -> void:
	var ink: Color = palette["ink"]
	var accent: Color = palette["accent"]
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


func _draw_controls(palette: Dictionary, current: int) -> void:
	var line: Color = palette["line"]
	var accent: Color = palette["accent"]
	var prev_dim := current <= 0
	_draw_pill(_controls["prev"], _label("prev"), palette, prev_dim)
	for i in _player.total_beats:
		var dot_rect: Rect2 = _controls["dot_%d" % i]
		var center := dot_rect.get_center()
		if i < current:
			draw_circle(center, DOT_RADIUS, line, true, -1.0, true)
		elif i == current:
			draw_circle(center, DOT_ACTIVE_RADIUS, accent, true, -1.0, true)
		else:
			draw_circle(center, DOT_RADIUS, line, false, LINE_WIDTH, true)
	var next_label := _label("replay") if current >= _player.total_beats - 1 else _label("next")
	_draw_pill(_controls["next"], next_label, palette, false)
	var auto_label := _label("pause") if _player.auto_playing else _label("auto")
	_draw_pill(_controls["auto"], auto_label, palette, false, accent if _player.auto_playing else null)
	_draw_pill(_controls["collapse"], _label("collapse"), palette, false)


func _draw_pill(
		rect: Rect2,
		label: String,
		palette: Dictionary,
		dimmed: bool,
		border_override: Variant = null) -> void:
	var surface: Color = palette["surface"]
	var line: Color = palette["line"]
	var ink: Color = palette["ink"]
	var alpha := 0.32 if dimmed else 1.0
	var radius := rect.size.y * 0.5
	var radii := [radius, radius, radius, radius]
	var points := _rounded_rect_points(rect, radii)
	draw_colored_polygon(points, surface)
	var border: Color = border_override if border_override is Color else line
	var outline := points.duplicate()
	outline.append(outline[0])
	draw_polyline(outline, _with_alpha(border, border.a * alpha), LINE_WIDTH, true)
	if label.is_empty():
		return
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
