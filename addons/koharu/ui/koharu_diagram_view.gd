@tool
class_name KoharuDiagramView
extends Control

## 自绘图示层（GDScript `Control` 自绘，非模态、不抢焦点），按 `payload.theme` 分主题绘制：
## - 便签：3 张带樱粉折角的手写便签 + 无纸手写收束句（`focus = freehand`）；
## - 漫画：横向三格线框（格标题 + 格号 + 配文）+ 格间手绘箭头/小字；第 3 拍从第 ③ 格
##   拉长曲线锚回报错行；第 4 拍强调框回第 ① 格 + 收束句；
## - 对照：左卡「✕ 现在这样」/ 右卡「✓ 应该这样」+ 中间「差在这」与双向小箭头；
##   第 3 拍 diff 片段强调色高亮，第 4 拍无纸收束句。
## 当前拍强调色焦点、已读拍 0.55 透明、未读隐藏；所有颜色来自 [KoharuTheme] token，
## 文案/控制标签/格标题/手写字体全部来自内容数据。
## 点击图示空白处推进下一拍；底部自绘控件提供上一拍 / 圆点 / 下一步或重播 /
## 自动播放或暂停 / 记下这个疑惑 / 收起；控件没有独立子节点，不抢键盘焦点。
## 记下疑惑：点「✎ 记下这个疑惑」发 [signal note_requested]（不推进节拍），由插件落盘成功后
## 调 [method mark_noted] 切到「✓ 已记下」，并在主题模板指定的角落画春芽绿书签 + 固定提示行；
## 控件行与提示行始终预留，记下前后图示尺寸不重排。

signal collapse_requested
signal note_requested

const BASE_ORIGIN := Vector2(16.0, 12.0)
const BASE_RIGHT_PADDING := 16.0
const BASE_BOTTOM_PADDING := 16.0
const BASE_CARD_WIDTHS := [228.0, 250.0, 236.0]
const BASE_CARD_POS_X := [0.0, 162.0, 66.0]
const CARD_ANGLES_DEG := [-1.2, 0.9, 0.7]
const BASE_CARD_GAP_Y := 20.0
const BASE_CARD_RADII := [4.0, 9.0, 6.0, 8.0]
const BASE_CARD_PADDING := 12.0
const BASE_CARD_FOLD_SIZE := 14.0
const BASE_CARD_SHADOW_OFFSET := Vector2(2.0, 2.0)
const BASE_LINE_WIDTH := 1.5
const BASE_MAIN_FONT_SIZE := 15
const BASE_KICKER_FONT_SIZE := 12
const BASE_FREEHAND_FONT_SIZE := 15
const BASE_CONTROL_FONT_SIZE := 13
const BASE_KICKER_LINE_HEIGHT := 17.0
const BASE_CONTROL_HEIGHT := 27.0
const BASE_CONTROL_GAP := 5.0
const BASE_CONTROL_PAD_X := 10.0
const BASE_PREV_WIDTH := 30.0
const BASE_DOT_CELL := 15.0
const BASE_DOT_RADIUS := 4.0
const BASE_DOT_ACTIVE_RADIUS := 5.0
const BASE_FREEHAND_HEIGHT := 26.0
const BASE_FREEHAND_GAP := 8.0
const BASE_CONTROLS_GAP := 12.0
const BASE_TOAST_FONT_SIZE := 15
const BASE_TOAST_ROW_HEIGHT := 22.0
const BASE_TOAST_GAP := 8.0
const BASE_TOAST_DOT_RADIUS := 3.5
const BASE_TOAST_DOT_X := 4.0
const BASE_TOAST_DOT_Y := 11.0
const BASE_TOAST_TEXT_X := 15.0
const BASE_TOAST_TEXT_BASELINE := 16.0
const NOTE_BUTTON_SOFT_ALPHA := 0.16
const BASE_BOOKMARK_SIZE := Vector2(22.0, 34.0)
const BASE_BOOKMARK_SHADOW_OFFSET := Vector2(1.0, 1.5)
const BASE_BOOKMARK_CHECK_WIDTH := 1.9
const BASE_BOOKMARK_NOTE_OFFSET := Vector2(6.0, -8.0)
const BASE_BOOKMARK_COMIC_OFFSET := Vector2(-8.0, -12.0)
const BASE_BOOKMARK_CONTRAST_OFFSET := Vector2(-8.0, -8.0)
const BASE_ARROW_LENGTH := 9.5
const ARROW_SPREAD := 0.52
const ARROW_SEGMENTS := 16
const CONTROL_KEYS := ["prev", "next", "replay", "auto", "pause", "note", "noted", "toast", "collapse"]

const COMIC_PANEL_COUNT := 3
const BASE_COMIC_PANEL_WIDTH := 154.0
const BASE_COMIC_PANEL_MIN_HEIGHT := 96.0
const BASE_COMIC_PANEL_GAP := 46.0
const BASE_COMIC_PANEL_RADII := [8.0, 9.0, 7.0, 10.0]
const BASE_COMIC_PANEL_PADDING := 10.0
const BASE_COMIC_PANEL_FONT_SIZE := 14
const BASE_COMIC_BADGE_RADIUS := 10.0
const BASE_COMIC_BADGE_FONT_SIZE := 12
const BASE_COMIC_BADGE_OFFSET := Vector2(3.0, -3.0)
const BASE_COMIC_TITLE_HEIGHT := 20.0
const BASE_COMIC_TITLE_GAP := 8.0
const BASE_COMIC_CAPTION_FONT_SIZE := 13
const BASE_COMIC_GAP_FONT_SIZE := 11
const BASE_COMIC_CLOSING_GAP := 36.0
const BASE_COMIC_CURVE_DROP := 78.0
const BASE_COMIC_FOCUS_RING_GROW := 4.0

const BASE_CONTRAST_CARD_WIDTH := 204.0
const BASE_CONTRAST_CARD_GAP := 96.0
const BASE_CONTRAST_CARD_MIN_HEIGHT := 96.0
const BASE_CONTRAST_CARD_RADII := [9.0, 10.0, 8.0, 9.0]
const BASE_CONTRAST_CARD_PADDING := 11.0
const CONTRAST_SIDE_LEFT := "left"
const CONTRAST_SIDE_RIGHT := "right"
const BASE_CONTRAST_HEAD_HEIGHT := 22.0
const BASE_CONTRAST_CHIP_FONT_SIZE := 12
const BASE_CONTRAST_CHIP_PAD_X := 8.0
const BASE_CONTRAST_CHIP_RADIUS := 10.0
const CONTRAST_CHIP_BG_ALPHA := 0.12
const BASE_CONTRAST_CODE_FONT_SIZE := 13
const BASE_CONTRAST_CODE_TOP_GAP := 8.0
const CONTRAST_HIGHLIGHT_ALPHA := 0.26
const BASE_CONTRAST_HIGHLIGHT_RADIUS := 3.0
const BASE_CONTRAST_NOTE_FONT_SIZE := 12
const BASE_CONTRAST_NOTE_GAP := 8.0
const CONTRAST_NOTE_ALPHA := 0.82
const BASE_CONTRAST_DIFF_LABEL_FONT_SIZE := 15
const BASE_CONTRAST_DIFF_LABEL_Y := 30.0
const BASE_CONTRAST_DIFF_ARROW_Y := 50.0
const BASE_CONTRAST_DIFF_ARROW_BOW := 6.0
const BASE_CONTRAST_DIFF_ARROW_GAP := 4.0
const BASE_CONTRAST_DIFF_ARROW_INSET := 7.0
const BASE_CONTRAST_DIFF_TEXT_FONT_SIZE := 12
const BASE_CONTRAST_DIFF_TEXT_Y := 64.0
const BASE_CONTRAST_DIFF_TEXT_INSET := 4.0
const CONTRAST_DIFF_TEXT_ALPHA := 0.86
const BASE_CONTRAST_CLOSING_GAP := 18.0

var ORIGIN: Vector2 = BASE_ORIGIN
var RIGHT_PADDING: float = BASE_RIGHT_PADDING
var BOTTOM_PADDING: float = BASE_BOTTOM_PADDING
var CARD_WIDTHS: Array = []
var CARD_POS_X: Array = []
var CARD_GAP_Y: float = BASE_CARD_GAP_Y
var CARD_RADII: Array = []
var CARD_PADDING: float = BASE_CARD_PADDING
var CARD_FOLD_SIZE: float = BASE_CARD_FOLD_SIZE
var CARD_SHADOW_OFFSET: Vector2 = BASE_CARD_SHADOW_OFFSET
var LINE_WIDTH: float = BASE_LINE_WIDTH
var MAIN_FONT_SIZE: int = BASE_MAIN_FONT_SIZE
var KICKER_FONT_SIZE: int = BASE_KICKER_FONT_SIZE
var FREEHAND_FONT_SIZE: int = BASE_FREEHAND_FONT_SIZE
var CONTROL_FONT_SIZE: int = BASE_CONTROL_FONT_SIZE
var KICKER_LINE_HEIGHT: float = BASE_KICKER_LINE_HEIGHT
var CONTROL_HEIGHT: float = BASE_CONTROL_HEIGHT
var CONTROL_GAP: float = BASE_CONTROL_GAP
var CONTROL_PAD_X: float = BASE_CONTROL_PAD_X
var PREV_WIDTH: float = BASE_PREV_WIDTH
var DOT_CELL: float = BASE_DOT_CELL
var DOT_RADIUS: float = BASE_DOT_RADIUS
var DOT_ACTIVE_RADIUS: float = BASE_DOT_ACTIVE_RADIUS
var FREEHAND_HEIGHT: float = BASE_FREEHAND_HEIGHT
var FREEHAND_GAP: float = BASE_FREEHAND_GAP
var CONTROLS_GAP: float = BASE_CONTROLS_GAP
var TOAST_FONT_SIZE: int = BASE_TOAST_FONT_SIZE
var TOAST_ROW_HEIGHT: float = BASE_TOAST_ROW_HEIGHT
var TOAST_GAP: float = BASE_TOAST_GAP
var TOAST_DOT_RADIUS: float = BASE_TOAST_DOT_RADIUS
var TOAST_DOT_X: float = BASE_TOAST_DOT_X
var TOAST_DOT_Y: float = BASE_TOAST_DOT_Y
var TOAST_TEXT_X: float = BASE_TOAST_TEXT_X
var TOAST_TEXT_BASELINE: float = BASE_TOAST_TEXT_BASELINE
var BOOKMARK_SIZE: Vector2 = BASE_BOOKMARK_SIZE
var BOOKMARK_SHADOW_OFFSET: Vector2 = BASE_BOOKMARK_SHADOW_OFFSET
var BOOKMARK_CHECK_WIDTH: float = BASE_BOOKMARK_CHECK_WIDTH
var BOOKMARK_NOTE_OFFSET: Vector2 = BASE_BOOKMARK_NOTE_OFFSET
var BOOKMARK_COMIC_OFFSET: Vector2 = BASE_BOOKMARK_COMIC_OFFSET
var BOOKMARK_CONTRAST_OFFSET: Vector2 = BASE_BOOKMARK_CONTRAST_OFFSET
var ARROW_LENGTH: float = BASE_ARROW_LENGTH
var COMIC_PANEL_WIDTH: float = BASE_COMIC_PANEL_WIDTH
var COMIC_PANEL_MIN_HEIGHT: float = BASE_COMIC_PANEL_MIN_HEIGHT
var COMIC_PANEL_GAP: float = BASE_COMIC_PANEL_GAP
var COMIC_PANEL_RADII: Array = []
var COMIC_PANEL_PADDING: float = BASE_COMIC_PANEL_PADDING
var COMIC_PANEL_FONT_SIZE: int = BASE_COMIC_PANEL_FONT_SIZE
var COMIC_BADGE_RADIUS: float = BASE_COMIC_BADGE_RADIUS
var COMIC_BADGE_FONT_SIZE: int = BASE_COMIC_BADGE_FONT_SIZE
var COMIC_BADGE_OFFSET: Vector2 = BASE_COMIC_BADGE_OFFSET
var COMIC_TITLE_HEIGHT: float = BASE_COMIC_TITLE_HEIGHT
var COMIC_TITLE_GAP: float = BASE_COMIC_TITLE_GAP
var COMIC_CAPTION_FONT_SIZE: int = BASE_COMIC_CAPTION_FONT_SIZE
var COMIC_GAP_FONT_SIZE: int = BASE_COMIC_GAP_FONT_SIZE
var COMIC_CLOSING_GAP: float = BASE_COMIC_CLOSING_GAP
var COMIC_CURVE_DROP: float = BASE_COMIC_CURVE_DROP
var COMIC_FOCUS_RING_GROW: float = BASE_COMIC_FOCUS_RING_GROW
var CONTRAST_CARD_WIDTH: float = BASE_CONTRAST_CARD_WIDTH
var CONTRAST_CARD_GAP: float = BASE_CONTRAST_CARD_GAP
var CONTRAST_CARD_MIN_HEIGHT: float = BASE_CONTRAST_CARD_MIN_HEIGHT
var CONTRAST_CARD_RADII: Array = []
var CONTRAST_CARD_PADDING: float = BASE_CONTRAST_CARD_PADDING
var CONTRAST_HEAD_HEIGHT: float = BASE_CONTRAST_HEAD_HEIGHT
var CONTRAST_CHIP_FONT_SIZE: int = BASE_CONTRAST_CHIP_FONT_SIZE
var CONTRAST_CHIP_PAD_X: float = BASE_CONTRAST_CHIP_PAD_X
var CONTRAST_CHIP_RADIUS: float = BASE_CONTRAST_CHIP_RADIUS
var CONTRAST_CODE_FONT_SIZE: int = BASE_CONTRAST_CODE_FONT_SIZE
var CONTRAST_CODE_TOP_GAP: float = BASE_CONTRAST_CODE_TOP_GAP
var CONTRAST_HIGHLIGHT_RADIUS: float = BASE_CONTRAST_HIGHLIGHT_RADIUS
var CONTRAST_NOTE_FONT_SIZE: int = BASE_CONTRAST_NOTE_FONT_SIZE
var CONTRAST_NOTE_GAP: float = BASE_CONTRAST_NOTE_GAP
var CONTRAST_DIFF_LABEL_FONT_SIZE: int = BASE_CONTRAST_DIFF_LABEL_FONT_SIZE
var CONTRAST_DIFF_LABEL_Y: float = BASE_CONTRAST_DIFF_LABEL_Y
var CONTRAST_DIFF_ARROW_Y: float = BASE_CONTRAST_DIFF_ARROW_Y
var CONTRAST_DIFF_ARROW_BOW: float = BASE_CONTRAST_DIFF_ARROW_BOW
var CONTRAST_DIFF_ARROW_GAP: float = BASE_CONTRAST_DIFF_ARROW_GAP
var CONTRAST_DIFF_ARROW_INSET: float = BASE_CONTRAST_DIFF_ARROW_INSET
var CONTRAST_DIFF_TEXT_FONT_SIZE: int = BASE_CONTRAST_DIFF_TEXT_FONT_SIZE
var CONTRAST_DIFF_TEXT_Y: float = BASE_CONTRAST_DIFF_TEXT_Y
var CONTRAST_DIFF_TEXT_INSET: float = BASE_CONTRAST_DIFF_TEXT_INSET
var CONTRAST_CLOSING_GAP: float = BASE_CONTRAST_CLOSING_GAP

var _ui_scale: float = 1.0

var _theme: KoharuTheme
var _font_names: PackedStringArray = PackedStringArray()
var _font: Font
var _output: Dictionary = {}
var _theme_id: String = KoharuDiagramBuilder.DEFAULT_THEME
var _beats: Array[Dictionary] = []
var _kickers: PackedStringArray = PackedStringArray()
var _panel_labels: PackedStringArray = PackedStringArray()
var _gap_labels: PackedStringArray = PackedStringArray()
var _chip_labels: Dictionary = {}
var _card_codes: PackedStringArray = PackedStringArray()
var _card_marks: PackedStringArray = PackedStringArray()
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
var _panel_rects: Array[Rect2] = []
var _comic_strip_bottom: float = 0.0
var _comic_closing_beat_index: int = -1
var _comic_closing_panel_index: int = -1
var _contrast_card_rects: Dictionary = {}
var _controls: Dictionary = {}
var _noted: bool = false
var _read_only: bool = false
var _bookmark_rect: Rect2 = Rect2()
var _toast_pos: Vector2 = Vector2.ZERO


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
	_apply_scale()


## 按 `_ui_scale` 重算所有布局与字号尺寸（幂等：基数来自 `BASE_*` 常量）。
func _apply_scale() -> void:
	ORIGIN = BASE_ORIGIN * _ui_scale
	RIGHT_PADDING = BASE_RIGHT_PADDING * _ui_scale
	BOTTOM_PADDING = BASE_BOTTOM_PADDING * _ui_scale
	CARD_WIDTHS = _scaled_array(BASE_CARD_WIDTHS)
	CARD_POS_X = _scaled_array(BASE_CARD_POS_X)
	CARD_GAP_Y = BASE_CARD_GAP_Y * _ui_scale
	CARD_RADII = _scaled_array(BASE_CARD_RADII)
	CARD_PADDING = BASE_CARD_PADDING * _ui_scale
	CARD_FOLD_SIZE = BASE_CARD_FOLD_SIZE * _ui_scale
	CARD_SHADOW_OFFSET = BASE_CARD_SHADOW_OFFSET * _ui_scale
	LINE_WIDTH = BASE_LINE_WIDTH * _ui_scale
	MAIN_FONT_SIZE = maxi(roundi(float(BASE_MAIN_FONT_SIZE) * _ui_scale), 1)
	KICKER_FONT_SIZE = maxi(roundi(float(BASE_KICKER_FONT_SIZE) * _ui_scale), 1)
	FREEHAND_FONT_SIZE = maxi(roundi(float(BASE_FREEHAND_FONT_SIZE) * _ui_scale), 1)
	CONTROL_FONT_SIZE = maxi(roundi(float(BASE_CONTROL_FONT_SIZE) * _ui_scale), 1)
	KICKER_LINE_HEIGHT = BASE_KICKER_LINE_HEIGHT * _ui_scale
	CONTROL_HEIGHT = BASE_CONTROL_HEIGHT * _ui_scale
	CONTROL_GAP = BASE_CONTROL_GAP * _ui_scale
	CONTROL_PAD_X = BASE_CONTROL_PAD_X * _ui_scale
	PREV_WIDTH = BASE_PREV_WIDTH * _ui_scale
	DOT_CELL = BASE_DOT_CELL * _ui_scale
	DOT_RADIUS = BASE_DOT_RADIUS * _ui_scale
	DOT_ACTIVE_RADIUS = BASE_DOT_ACTIVE_RADIUS * _ui_scale
	FREEHAND_HEIGHT = BASE_FREEHAND_HEIGHT * _ui_scale
	FREEHAND_GAP = BASE_FREEHAND_GAP * _ui_scale
	CONTROLS_GAP = BASE_CONTROLS_GAP * _ui_scale
	TOAST_FONT_SIZE = maxi(roundi(float(BASE_TOAST_FONT_SIZE) * _ui_scale), 1)
	TOAST_ROW_HEIGHT = BASE_TOAST_ROW_HEIGHT * _ui_scale
	TOAST_GAP = BASE_TOAST_GAP * _ui_scale
	TOAST_DOT_RADIUS = BASE_TOAST_DOT_RADIUS * _ui_scale
	TOAST_DOT_X = BASE_TOAST_DOT_X * _ui_scale
	TOAST_DOT_Y = BASE_TOAST_DOT_Y * _ui_scale
	TOAST_TEXT_X = BASE_TOAST_TEXT_X * _ui_scale
	TOAST_TEXT_BASELINE = BASE_TOAST_TEXT_BASELINE * _ui_scale
	BOOKMARK_SIZE = BASE_BOOKMARK_SIZE * _ui_scale
	BOOKMARK_SHADOW_OFFSET = BASE_BOOKMARK_SHADOW_OFFSET * _ui_scale
	BOOKMARK_CHECK_WIDTH = BASE_BOOKMARK_CHECK_WIDTH * _ui_scale
	BOOKMARK_NOTE_OFFSET = BASE_BOOKMARK_NOTE_OFFSET * _ui_scale
	BOOKMARK_COMIC_OFFSET = BASE_BOOKMARK_COMIC_OFFSET * _ui_scale
	BOOKMARK_CONTRAST_OFFSET = BASE_BOOKMARK_CONTRAST_OFFSET * _ui_scale
	ARROW_LENGTH = BASE_ARROW_LENGTH * _ui_scale
	COMIC_PANEL_WIDTH = BASE_COMIC_PANEL_WIDTH * _ui_scale
	COMIC_PANEL_MIN_HEIGHT = BASE_COMIC_PANEL_MIN_HEIGHT * _ui_scale
	COMIC_PANEL_GAP = BASE_COMIC_PANEL_GAP * _ui_scale
	COMIC_PANEL_RADII = _scaled_array(BASE_COMIC_PANEL_RADII)
	COMIC_PANEL_PADDING = BASE_COMIC_PANEL_PADDING * _ui_scale
	COMIC_PANEL_FONT_SIZE = maxi(roundi(float(BASE_COMIC_PANEL_FONT_SIZE) * _ui_scale), 1)
	COMIC_BADGE_RADIUS = BASE_COMIC_BADGE_RADIUS * _ui_scale
	COMIC_BADGE_FONT_SIZE = maxi(roundi(float(BASE_COMIC_BADGE_FONT_SIZE) * _ui_scale), 1)
	COMIC_BADGE_OFFSET = BASE_COMIC_BADGE_OFFSET * _ui_scale
	COMIC_TITLE_HEIGHT = BASE_COMIC_TITLE_HEIGHT * _ui_scale
	COMIC_TITLE_GAP = BASE_COMIC_TITLE_GAP * _ui_scale
	COMIC_CAPTION_FONT_SIZE = maxi(roundi(float(BASE_COMIC_CAPTION_FONT_SIZE) * _ui_scale), 1)
	COMIC_GAP_FONT_SIZE = maxi(roundi(float(BASE_COMIC_GAP_FONT_SIZE) * _ui_scale), 1)
	COMIC_CLOSING_GAP = BASE_COMIC_CLOSING_GAP * _ui_scale
	COMIC_CURVE_DROP = BASE_COMIC_CURVE_DROP * _ui_scale
	COMIC_FOCUS_RING_GROW = BASE_COMIC_FOCUS_RING_GROW * _ui_scale
	CONTRAST_CARD_WIDTH = BASE_CONTRAST_CARD_WIDTH * _ui_scale
	CONTRAST_CARD_GAP = BASE_CONTRAST_CARD_GAP * _ui_scale
	CONTRAST_CARD_MIN_HEIGHT = BASE_CONTRAST_CARD_MIN_HEIGHT * _ui_scale
	CONTRAST_CARD_RADII = _scaled_array(BASE_CONTRAST_CARD_RADII)
	CONTRAST_CARD_PADDING = BASE_CONTRAST_CARD_PADDING * _ui_scale
	CONTRAST_HEAD_HEIGHT = BASE_CONTRAST_HEAD_HEIGHT * _ui_scale
	CONTRAST_CHIP_FONT_SIZE = maxi(roundi(float(BASE_CONTRAST_CHIP_FONT_SIZE) * _ui_scale), 1)
	CONTRAST_CHIP_PAD_X = BASE_CONTRAST_CHIP_PAD_X * _ui_scale
	CONTRAST_CHIP_RADIUS = BASE_CONTRAST_CHIP_RADIUS * _ui_scale
	CONTRAST_CODE_FONT_SIZE = maxi(roundi(float(BASE_CONTRAST_CODE_FONT_SIZE) * _ui_scale), 1)
	CONTRAST_CODE_TOP_GAP = BASE_CONTRAST_CODE_TOP_GAP * _ui_scale
	CONTRAST_HIGHLIGHT_RADIUS = BASE_CONTRAST_HIGHLIGHT_RADIUS * _ui_scale
	CONTRAST_NOTE_FONT_SIZE = maxi(roundi(float(BASE_CONTRAST_NOTE_FONT_SIZE) * _ui_scale), 1)
	CONTRAST_NOTE_GAP = BASE_CONTRAST_NOTE_GAP * _ui_scale
	CONTRAST_DIFF_LABEL_FONT_SIZE = maxi(roundi(float(BASE_CONTRAST_DIFF_LABEL_FONT_SIZE) * _ui_scale), 1)
	CONTRAST_DIFF_LABEL_Y = BASE_CONTRAST_DIFF_LABEL_Y * _ui_scale
	CONTRAST_DIFF_ARROW_Y = BASE_CONTRAST_DIFF_ARROW_Y * _ui_scale
	CONTRAST_DIFF_ARROW_BOW = BASE_CONTRAST_DIFF_ARROW_BOW * _ui_scale
	CONTRAST_DIFF_ARROW_GAP = BASE_CONTRAST_DIFF_ARROW_GAP * _ui_scale
	CONTRAST_DIFF_ARROW_INSET = BASE_CONTRAST_DIFF_ARROW_INSET * _ui_scale
	CONTRAST_DIFF_TEXT_FONT_SIZE = maxi(roundi(float(BASE_CONTRAST_DIFF_TEXT_FONT_SIZE) * _ui_scale), 1)
	CONTRAST_DIFF_TEXT_Y = BASE_CONTRAST_DIFF_TEXT_Y * _ui_scale
	CONTRAST_DIFF_TEXT_INSET = BASE_CONTRAST_DIFF_TEXT_INSET * _ui_scale
	CONTRAST_CLOSING_GAP = BASE_CONTRAST_CLOSING_GAP * _ui_scale


func _scaled_array(values: Array) -> Array:
	var scaled: Array = []
	for value: Variant in values:
		scaled.append(float(value) * _ui_scale)
	return scaled


## 浮层视觉缩放（编辑器显示缩放 × 档位）：在布局与绘制阶段按系数重排字号、尺寸与落点，
## 字体按目标像素重新光栅化，不用整层缩放。
func set_ui_scale(factor: float) -> void:
	var safe := maxf(factor, 0.1)
	if is_equal_approx(safe, _ui_scale):
		return
	_ui_scale = safe
	_apply_scale()
	if not _beats.is_empty():
		_rebuild_layout()
	queue_redraw()


func setup(theme: KoharuTheme, font_names: PackedStringArray = PackedStringArray()) -> void:
	_theme = theme
	_font_names = font_names
	_font = _make_font(_font_names)
	if not _beats.is_empty():
		_rebuild_layout()
	queue_redraw()


func load_output(output: Dictionary, kickers: PackedStringArray = PackedStringArray(), controls: Dictionary = {}, labels: Dictionary = {}) -> void:
	_output = output.duplicate(true)
	_beats.clear()
	_theme_id = KoharuDiagramBuilder.DEFAULT_THEME
	var payload: Variant = _output.get("payload")
	if payload is Dictionary:
		_theme_id = str((payload as Dictionary).get("theme", _theme_id))
		var raw_beats: Variant = (payload as Dictionary).get("beats")
		if raw_beats is Array:
			for beat: Variant in raw_beats:
				if beat is Dictionary:
					_beats.append((beat as Dictionary).duplicate(true))
	_kickers = kickers
	_panel_labels = _string_array(labels.get("panels", []))
	_gap_labels = _string_array(labels.get("gaps", []))
	_chip_labels = {}
	var raw_chips: Variant = labels.get("chips")
	if raw_chips is Dictionary:
		_chip_labels = (raw_chips as Dictionary).duplicate(true)
	_card_codes = _string_array(labels.get("codes", []))
	_card_marks = _string_array(labels.get("marks", []))
	for key: String in CONTROL_KEYS:
		_control_labels[key] = str(controls.get(key, ""))
	_noted = false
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


func is_noted() -> bool:
	return _noted


## 只读回放模式（小本子重放记忆锚点节拍）：去掉「记下这个疑惑」控件、不请求写入；
## 逐拍推进 / 自动播放 / 重播 / 收起照常。
func set_read_only(value: bool) -> void:
	if _read_only == value:
		return
	_read_only = value
	if not _beats.is_empty():
		_rebuild_layout()
	queue_redraw()


func note_button_text() -> String:
	if _read_only:
		return ""
	return _label("noted") if _noted else _label("note")


## 由插件在记忆锚点落盘成功后调用：切到「✓ 已记下」并显示书签与提示行；只读回放忽略。
func mark_noted() -> void:
	if _noted or _read_only:
		return
	_noted = true
	queue_redraw()


## 当前主题模板给记忆书签预留的角落（视图本地坐标，22×34）；布局未就绪时为空矩形。
func get_bookmark_rect() -> Rect2:
	return _bookmark_rect


## 漫画主题的第 `index` 格线框（视图本地坐标）；非漫画主题或越界返回空矩形。
func get_panel_rect(index: int) -> Rect2:
	if index >= 0 and index < _panel_rects.size():
		return _panel_rects[index]
	return Rect2()


## 对照主题的 `"left"` / `"right"` 卡片矩形（视图本地坐标）；其他主题或未知侧返回空矩形。
func get_card_rect(side: String) -> Rect2:
	if _contrast_card_rects.has(side):
		return _contrast_card_rects[side]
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
	if _hit(_controls.get("note", Rect2()), local_pos):
		if not _noted:
			note_requested.emit()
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
	_freehand_rect = Rect2()
	_panel_rects.clear()
	_comic_strip_bottom = 0.0
	_comic_closing_beat_index = -1
	_comic_closing_panel_index = -1
	_contrast_card_rects.clear()
	_controls.clear()
	_bookmark_rect = Rect2()
	_toast_pos = Vector2.ZERO
	if _theme_id == "comic":
		_layout_comic()
	elif _theme_id == "contrast":
		_layout_contrast()
	else:
		_layout_note()


## 收束句布局（便签 / 漫画 / 对照共用）：写在 `_freehand_rect`，返回内容底边。
func _layout_freehand_closing(beat_index: int, top: float, width: float, gap: float) -> float:
	if beat_index < 0 or beat_index >= _beats.size():
		return top
	var text := str(_beats[beat_index].get("text", ""))
	var height := maxf(_multiline_height(text, width, FREEHAND_FONT_SIZE), FREEHAND_HEIGHT)
	_freehand_rect = Rect2(ORIGIN.x + 4.0 * _ui_scale, top + gap, width, height)
	return _freehand_rect.end.y


func _layout_note() -> void:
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
		content_bottom = _layout_freehand_closing(_freehand_beat_index, content_bottom, 360.0 * _ui_scale, FREEHAND_GAP)
	var content_w := 0.0
	for rect: Rect2 in _card_rects:
		content_w = maxf(content_w, rect.end.x - ORIGIN.x)
	if _freehand_beat_index >= 0:
		content_w = maxf(content_w, _freehand_rect.end.x - ORIGIN.x)
	if not _card_rects.is_empty():
		_place_bookmark(_card_rects[0], BOOKMARK_NOTE_OFFSET)
	_layout_controls(content_bottom, content_w)


func _layout_comic() -> void:
	var count := mini(_beats.size(), COMIC_PANEL_COUNT)
	var inner_width := COMIC_PANEL_WIDTH - 2.0 * COMIC_PANEL_PADDING
	var max_caption_h := 0.0
	for i in count:
		max_caption_h = maxf(max_caption_h, _multiline_height(str(_beats[i].get("text", "")), inner_width, COMIC_CAPTION_FONT_SIZE))
	var panel_h := maxf(
		COMIC_PANEL_MIN_HEIGHT,
		COMIC_PANEL_PADDING + COMIC_TITLE_HEIGHT + COMIC_TITLE_GAP + max_caption_h + COMIC_PANEL_PADDING)
	for i in count:
		var x := ORIGIN.x + float(i) * (COMIC_PANEL_WIDTH + COMIC_PANEL_GAP)
		_panel_rects.append(Rect2(x, ORIGIN.y, COMIC_PANEL_WIDTH, panel_h))
	_comic_strip_bottom = ORIGIN.y + panel_h if count > 0 else ORIGIN.y
	var content_bottom := _comic_strip_bottom
	var content_w := float(COMIC_PANEL_COUNT) * COMIC_PANEL_WIDTH + float(COMIC_PANEL_COUNT - 1) * COMIC_PANEL_GAP if count > 0 else 0.0
	if _beats.size() > COMIC_PANEL_COUNT and content_w > 0.0:
		_comic_closing_beat_index = COMIC_PANEL_COUNT
		_comic_closing_panel_index = _panel_index_for_beat(_comic_closing_beat_index)
		content_bottom = _layout_freehand_closing(_comic_closing_beat_index, _comic_strip_bottom, content_w, COMIC_CLOSING_GAP)
		content_w = maxf(content_w, _freehand_rect.end.x - ORIGIN.x)
	if not _panel_rects.is_empty():
		_place_bookmark(_panel_rects[0], BOOKMARK_COMIC_OFFSET)
	_layout_controls(content_bottom, content_w)


func _layout_contrast() -> void:
	var inner_width := CONTRAST_CARD_WIDTH - 2.0 * CONTRAST_CARD_PADDING
	var max_note_h := 0.0
	for i in mini(_beats.size(), 2):
		max_note_h = maxf(max_note_h, _multiline_height(str(_beats[i].get("text", "")), inner_width, CONTRAST_NOTE_FONT_SIZE))
	var card_h := maxf(
		CONTRAST_CARD_MIN_HEIGHT,
		CONTRAST_CARD_PADDING + CONTRAST_HEAD_HEIGHT + CONTRAST_CODE_TOP_GAP + float(CONTRAST_CODE_FONT_SIZE) + CONTRAST_NOTE_GAP + max_note_h + CONTRAST_CARD_PADDING)
	if _beats.size() > 0:
		_contrast_card_rects[CONTRAST_SIDE_LEFT] = Rect2(ORIGIN.x, ORIGIN.y, CONTRAST_CARD_WIDTH, card_h)
	if _beats.size() > 1:
		_contrast_card_rects[CONTRAST_SIDE_RIGHT] = Rect2(ORIGIN.x + CONTRAST_CARD_WIDTH + CONTRAST_CARD_GAP, ORIGIN.y, CONTRAST_CARD_WIDTH, card_h)
	var strip_bottom := ORIGIN.y + card_h if _beats.size() > 0 else ORIGIN.y
	var content_bottom := strip_bottom
	var content_w := CONTRAST_CARD_WIDTH * 2.0 + CONTRAST_CARD_GAP if _beats.size() > 1 else 0.0
	if _freehand_beat_index >= 0 and content_w > 0.0:
		content_bottom = _layout_freehand_closing(_freehand_beat_index, strip_bottom, content_w, CONTRAST_CLOSING_GAP)
		content_w = maxf(content_w, _freehand_rect.end.x - ORIGIN.x)
	if _contrast_card_rects.has(CONTRAST_SIDE_LEFT):
		_place_bookmark(_contrast_card_rects[CONTRAST_SIDE_LEFT], BOOKMARK_CONTRAST_OFFSET)
	_layout_controls(content_bottom, content_w)


## 记忆书签钉在主题主卡片的右上角：`offset.x` 为正表示向右探出卡片边缘，
## `offset.y` 为负表示从卡片上沿略微探出（原型：便签探出右 6 / 上 8，漫画内收 8 / 上探 12，对照内收 8 / 上探 8）。
func _place_bookmark(primary_rect: Rect2, offset: Vector2) -> void:
	_bookmark_rect = Rect2(
		Vector2(primary_rect.end.x - BOOKMARK_SIZE.x + offset.x, primary_rect.position.y + offset.y),
		BOOKMARK_SIZE)


## 提示行固定预留在内容与控件之间（记下前就占位），记下后控件不跳位。
func _layout_controls(content_bottom: float, content_w: float) -> void:
	_toast_pos = Vector2(ORIGIN.x, content_bottom + TOAST_GAP)
	var controls_y := content_bottom + TOAST_GAP + TOAST_ROW_HEIGHT + CONTROLS_GAP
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
	if not _read_only:
		var note_width := maxf(_text_width(_label("note"), CONTROL_FONT_SIZE), _text_width(_label("noted"), CONTROL_FONT_SIZE)) + 2.0 * CONTROL_PAD_X
		_controls["note"] = Rect2(x, controls_y, note_width, CONTROL_HEIGHT)
		x += note_width + CONTROL_GAP
	var collapse_width := _text_width(_label("collapse"), CONTROL_FONT_SIZE) + 2.0 * CONTROL_PAD_X
	_controls["collapse"] = Rect2(x, controls_y, collapse_width, CONTROL_HEIGHT)
	var controls_width := x + collapse_width - ORIGIN.x

	var total_w := ORIGIN.x + maxf(content_w, controls_width) + RIGHT_PADDING
	_diagram_size = Vector2(total_w, controls_y + CONTROL_HEIGHT + BOTTOM_PADDING)
	_content_rect = Rect2(0.0, 0.0, total_w, ORIGIN.y + content_bottom - ORIGIN.y + 4.0 * _ui_scale)


func _card_height(beat_index: int, width: float) -> float:
	var text := str(_beats[beat_index].get("text", "")) if beat_index >= 0 and beat_index < _beats.size() else ""
	var inner_width := width - 2.0 * CARD_PADDING
	var text_height := _multiline_height(text, inner_width, MAIN_FONT_SIZE)
	return CARD_PADDING * 2.0 + KICKER_LINE_HEIGHT + 3.0 * _ui_scale + text_height


static func _label_at(values: PackedStringArray, index: int) -> String:
	return values[index] if index >= 0 and index < values.size() else ""


## 漫画里一拍聚焦的格子序号（由 beat 的 `focus = panel_N` 读出；非法值退回按拍序）。
func _panel_index_for_beat(beat_index: int) -> int:
	var focus := str(_beats[beat_index].get("focus", "")) if beat_index >= 0 and beat_index < _beats.size() else ""
	if focus.begins_with("panel_"):
		var parsed := int(focus.trim_prefix("panel_")) - 1
		if parsed >= 0 and parsed < COMIC_PANEL_COUNT:
			return parsed
	return clampi(beat_index, 0, COMIC_PANEL_COUNT - 1)


static func _string_array(value: Variant) -> PackedStringArray:
	var result := PackedStringArray()
	if value is PackedStringArray or value is Array:
		for item: Variant in value:
			result.append(str(item))
	return result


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
		"error": _theme.color(KoharuTheme.TOKEN_ERROR),
		"info": _theme.color(KoharuTheme.TOKEN_INFO),
		"accent": _theme.color(KoharuTheme.TOKEN_ACCENT),
		"sakura": _theme.color(KoharuTheme.TOKEN_SAKURA),
		"shadow": _theme.color(KoharuTheme.TOKEN_SHADOW),
	}


# ---------------------------------------------------------------- drawing

func _draw() -> void:
	if _theme == null or _beats.is_empty():
		return
	var palette := _palette()
	var current := _player.beat_index
	if _theme_id == "comic":
		_draw_comic(palette, current)
	elif _theme_id == "contrast":
		_draw_contrast(palette, current)
	else:
		_draw_note(palette, current)
	_draw_controls(palette, current)
	if _noted:
		_draw_bookmark(palette)
		_draw_toast(palette)


func _draw_note(palette: Dictionary, current: int) -> void:
	var ink: Color = palette["ink"]
	if _anchor_pointer_active and not _card_rects.is_empty():
		_draw_anchor_arrow(_card_rects[0], palette, KoharuBeatPlayer.visual_alpha(0, current))
	if _card_rects.size() >= 2 and current >= 1:
		var card0 := _card_rects[0]
		var card1 := _card_rects[1]
		_draw_curved_arrow(
			Vector2(card0.end.x - 30.0 * _ui_scale, card0.end.y),
			Vector2(card0.end.x + 6.0 * _ui_scale, card0.end.y + 4.0 * _ui_scale),
			Vector2(card1.position.x + 22.0 * _ui_scale, card1.position.y),
			_with_alpha(ink, KoharuBeatPlayer.visual_alpha(1, current)))
	if _card_rects.size() >= 3 and current >= 2:
		var card1b := _card_rects[1]
		var card2 := _card_rects[2]
		_draw_curved_arrow(
			Vector2(card1b.position.x + 34.0 * _ui_scale, card1b.end.y),
			Vector2(card1b.position.x + 4.0 * _ui_scale, card1b.end.y + 8.0 * _ui_scale),
			Vector2(card2.position.x + card2.size.x - 28.0 * _ui_scale, card2.position.y),
			_with_alpha(ink, KoharuBeatPlayer.visual_alpha(2, current)))

	for slot in _card_rects.size():
		var beat_index: int = _card_beat_indices[slot]
		if beat_index > current:
			continue
		_draw_card(slot, beat_index, _card_rects[slot], palette, KoharuBeatPlayer.visual_alpha(beat_index, current), beat_index == current)

	if _freehand_beat_index >= 0:
		_draw_closing_beat(palette, current, _freehand_beat_index)


## 从首张卡片边缘弯向报错行落点，箭头尖端落在报错行上。
func _draw_anchor_arrow(card_rect: Rect2, palette: Dictionary, alpha: float) -> void:
	var card0 := card_rect
	var target := _anchor_pointer
	var from: Vector2
	if target.x >= card0.end.x:
		from = Vector2(card0.end.x, clampf(target.y, card0.position.y + 12.0 * _ui_scale, card0.end.y - 12.0 * _ui_scale))
	elif target.x <= card0.position.x:
		from = Vector2(card0.position.x, clampf(target.y, card0.position.y + 12.0 * _ui_scale, card0.end.y - 12.0 * _ui_scale))
	elif target.y >= card0.end.y:
		from = Vector2(clampf(target.x, card0.position.x + 12.0 * _ui_scale, card0.end.x - 12.0 * _ui_scale), card0.end.y)
	else:
		from = Vector2(clampf(target.x, card0.position.x + 12.0 * _ui_scale, card0.end.x - 12.0 * _ui_scale), card0.position.y)
	var middle := (from + target) * 0.5
	var direction := target - from
	var perpendicular := Vector2(-direction.y, direction.x).normalized() * minf(direction.length() * 0.22, 26.0 * _ui_scale)
	var ink: Color = palette["ink"]
	_draw_curved_arrow(from, from.lerp(middle, 0.5) + perpendicular, target, _with_alpha(ink, 0.9 * alpha))


func _draw_card(slot: int, beat_index: int, rect: Rect2, palette: Dictionary, alpha: float, is_current: bool) -> void:
	var ink: Color = palette["ink"]
	var line: Color = palette["line"]
	var accent: Color = palette["accent"]
	var sakura: Color = palette["sakura"]
	var center := rect.position + rect.size * 0.5
	draw_set_transform(center, deg_to_rad(float(CARD_ANGLES_DEG[slot])), Vector2.ONE)
	var local_rect := Rect2(-rect.size * 0.5, rect.size)
	_draw_paper_card(local_rect, CARD_RADII, CARD_SHADOW_OFFSET, palette, alpha, accent if is_current else line)

	var fold := minf(CARD_FOLD_SIZE, local_rect.size.x * 0.5)
	draw_colored_polygon(PackedVector2Array([
		Vector2(local_rect.end.x - fold, local_rect.position.y),
		Vector2(local_rect.end.x, local_rect.position.y),
		Vector2(local_rect.end.x, local_rect.position.y + fold),
	]), _with_alpha(sakura, sakura.a * 0.92 * alpha))

	var pad := CARD_PADDING
	var x0 := local_rect.position.x + pad
	var tick_center := Vector2(x0 + 4.0 * _ui_scale, local_rect.position.y + pad + 8.0 * _ui_scale)
	var tick_color := accent if is_current else ink
	draw_circle(tick_center, 3.5 * _ui_scale, _with_alpha(tick_color, tick_color.a * alpha))
	var kicker := _label_at(_kickers, slot)
	if not kicker.is_empty():
		draw_string(
			_font,
			Vector2(x0 + 13.0 * _ui_scale, tick_center.y + 4.5 * _ui_scale),
			kicker,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1.0,
			KICKER_FONT_SIZE,
			_with_alpha(ink, ink.a * 0.76 * alpha))
	var text := str(_beats[beat_index].get("text", ""))
	var main_y := local_rect.position.y + pad + KICKER_LINE_HEIGHT + 3.0 * _ui_scale + float(MAIN_FONT_SIZE)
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


## 纸张卡底（阴影 + 半透明纸面 + 1.5px 描边），便签 / 漫画格 / 对照卡共用。
func _draw_paper_card(rect: Rect2, radii: Array, shadow_offset: Vector2, palette: Dictionary, alpha: float, border_color: Color) -> void:
	var surface: Color = palette["surface"]
	var shadow: Color = palette["shadow"]
	draw_colored_polygon(
		_rounded_rect_points(Rect2(rect.position + shadow_offset, rect.size), radii),
		_with_alpha(shadow, shadow.a * alpha))
	draw_colored_polygon(_rounded_rect_points(rect, radii), _with_alpha(surface, surface.a * alpha))
	draw_polyline(_rounded_rect_outline(rect, radii), _with_alpha(border_color, border_color.a * alpha), LINE_WIDTH, true)


## 收束句出现时（`beat_index` 已到）画 accent 圆点 + 无纸手写句。
func _draw_closing_beat(palette: Dictionary, current: int, beat_index: int) -> void:
	if beat_index < 0 or beat_index > current:
		return
	_draw_freehand(
		_freehand_rect,
		str(_beats[beat_index].get("text", "")),
		palette,
		KoharuBeatPlayer.visual_alpha(beat_index, current))


func _draw_freehand(rect: Rect2, text: String, palette: Dictionary, alpha: float) -> void:
	var ink: Color = palette["ink"]
	var accent: Color = palette["accent"]
	var origin := rect.position
	draw_circle(Vector2(origin.x + 4.0 * _ui_scale, origin.y + 11.0 * _ui_scale), 3.5 * _ui_scale, _with_alpha(accent, accent.a * alpha))
	draw_string(
		_font,
		Vector2(origin.x + 15.0 * _ui_scale, origin.y + 16.0 * _ui_scale),
		text,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1.0,
		FREEHAND_FONT_SIZE,
		_with_alpha(ink, ink.a * alpha))


# ---------------------------------------------------------------- comic drawing

func _draw_comic(palette: Dictionary, current: int) -> void:
	var ink: Color = palette["ink"]
	for i in range(1, _panel_rects.size()):
		if i > current:
			continue
		var arrow_alpha := KoharuBeatPlayer.visual_alpha(i, current)
		var left: Rect2 = _panel_rects[i - 1]
		var right: Rect2 = _panel_rects[i]
		var from := Vector2(left.end.x + 2.0 * _ui_scale, left.position.y + left.size.y * 0.42)
		var to := Vector2(right.position.x - 2.0 * _ui_scale, right.position.y + right.size.y * 0.48)
		var middle := from.lerp(to, 0.5) + Vector2(0.0, -9.0 * _ui_scale)
		_draw_curved_arrow(from, middle, to, _with_alpha(ink, ink.a * arrow_alpha))
		var gap_text := _label_at(_gap_labels, i - 1)
		if not gap_text.is_empty():
			var gap_width := _text_width(gap_text, COMIC_GAP_FONT_SIZE)
			var gap_pos := Vector2((from.x + to.x) * 0.5 - gap_width * 0.5, left.get_center().y + 11.0 * _ui_scale)
			draw_string(_font, gap_pos, gap_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, COMIC_GAP_FONT_SIZE, _with_alpha(ink, ink.a * 0.78 * arrow_alpha))

	if _anchor_pointer_active and _panel_rects.size() >= COMIC_PANEL_COUNT and current >= 2:
		_draw_comic_anchor_curve(palette, KoharuBeatPlayer.visual_alpha(2, current))

	for i in _panel_rects.size():
		if i > current:
			continue
		var is_focus := current == i
		var is_refocus := _comic_closing_beat_index >= 0 and current >= _comic_closing_beat_index and i == _comic_closing_panel_index
		var panel_alpha := 1.0 if is_refocus else KoharuBeatPlayer.visual_alpha(i, current)
		_draw_comic_panel(i, _panel_rects[i], palette, panel_alpha, is_focus or is_refocus, is_refocus)

	if _comic_closing_beat_index >= 0:
		_draw_closing_beat(palette, current, _comic_closing_beat_index)


func _draw_comic_panel(index: int, rect: Rect2, palette: Dictionary, alpha: float, focused: bool, refocused: bool) -> void:
	var ink: Color = palette["ink"]
	var line: Color = palette["line"]
	var surface: Color = palette["surface"]
	var accent: Color = palette["accent"]
	if refocused:
		draw_polyline(
			_rounded_rect_outline(rect.grow(COMIC_FOCUS_RING_GROW), COMIC_PANEL_RADII),
			_with_alpha(accent, accent.a * 0.34 * alpha),
			LINE_WIDTH,
			true)
	_draw_paper_card(rect, COMIC_PANEL_RADII, CARD_SHADOW_OFFSET, palette, alpha, accent if focused else line)

	var inner_width := rect.size.x - 2.0 * COMIC_PANEL_PADDING
	var title := _label_at(_panel_labels, index)
	if not title.is_empty():
		var title_y := rect.position.y + COMIC_PANEL_PADDING + float(COMIC_PANEL_FONT_SIZE)
		draw_string(
			_font,
			Vector2(rect.position.x + COMIC_PANEL_PADDING, title_y),
			title,
			HORIZONTAL_ALIGNMENT_CENTER,
			inner_width,
			COMIC_PANEL_FONT_SIZE,
			_with_alpha(ink, ink.a * alpha))
		var underline_y := rect.position.y + COMIC_PANEL_PADDING + COMIC_TITLE_HEIGHT + 2.0
		draw_polyline(PackedVector2Array([
			Vector2(rect.position.x + COMIC_PANEL_PADDING + 6.0 * _ui_scale, underline_y + 1.0 * _ui_scale),
			Vector2(rect.position.x + rect.size.x * 0.5, underline_y - 0.8 * _ui_scale),
			Vector2(rect.end.x - COMIC_PANEL_PADDING - 6.0 * _ui_scale, underline_y + 1.2 * _ui_scale),
		]), _with_alpha(line, line.a * 0.95 * alpha), LINE_WIDTH, true)

	var badge_center := rect.position + COMIC_BADGE_OFFSET
	draw_circle(badge_center, COMIC_BADGE_RADIUS, _with_alpha(surface, surface.a * alpha), true, -1.0, true)
	var badge_color := accent if focused else line
	draw_arc(badge_center, COMIC_BADGE_RADIUS, 0.0, TAU, 24, _with_alpha(badge_color, badge_color.a * alpha), LINE_WIDTH, true)
	var number := str(index + 1)
	var number_width := _text_width(number, COMIC_BADGE_FONT_SIZE)
	var number_pos := Vector2(badge_center.x - number_width * 0.5, badge_center.y + float(COMIC_BADGE_FONT_SIZE) * 0.34)
	draw_string(_font, number_pos, number, HORIZONTAL_ALIGNMENT_LEFT, -1.0, COMIC_BADGE_FONT_SIZE, _with_alpha(ink, ink.a * alpha))

	var caption := str(_beats[index].get("text", "")) if index < _beats.size() else ""
	if caption.is_empty():
		return
	var caption_y := rect.position.y + COMIC_PANEL_PADDING + COMIC_TITLE_HEIGHT + COMIC_TITLE_GAP + float(COMIC_CAPTION_FONT_SIZE)
	draw_multiline_string(
		_font,
		Vector2(rect.position.x + COMIC_PANEL_PADDING, caption_y),
		caption,
		HORIZONTAL_ALIGNMENT_CENTER,
		inner_width,
		COMIC_CAPTION_FONT_SIZE,
		-1,
		_with_alpha(ink, ink.a * alpha))


## 从第 ③ 格拉长曲线锚回报错行落点（视图本地坐标的 `_anchor_pointer`）。
func _draw_comic_anchor_curve(palette: Dictionary, alpha: float) -> void:
	var panel: Rect2 = _panel_rects[COMIC_PANEL_COUNT - 1]
	var target := _anchor_pointer
	var from := Vector2.ZERO
	var control := Vector2.ZERO
	if target.y < 0.0:
		from = Vector2(panel.get_center().x, panel.position.y)
		control = from.lerp(target, 0.5) + Vector2(26.0, -14.0) * _ui_scale
	elif target.y > _comic_strip_bottom or (target.x > panel.position.x and target.x < panel.end.x):
		from = Vector2(panel.get_center().x, panel.end.y)
		control = from.lerp(target, 0.5) + Vector2(30.0, 16.0) * _ui_scale
	elif target.x >= panel.end.x:
		from = Vector2(panel.end.x, panel.position.y + panel.size.y * 0.55)
		var direction := target - from
		var perpendicular := Vector2(-direction.y, direction.x).normalized() * minf(direction.length() * 0.28, 44.0 * _ui_scale)
		control = from.lerp(target, 0.5) + perpendicular
	elif target.y <= panel.position.y + panel.size.y * 0.5:
		# 报错行在左侧、与格子上半部同高：从第 ③ 格上沿绕到整条漫画上方再落回报错行。
		from = Vector2(panel.get_center().x, panel.position.y)
		control = Vector2(target.x + (from.x - target.x) * 0.42, minf(from.y, target.y) - 58.0 * _ui_scale)
	else:
		# 报错行在左侧、更低：从第 ③ 格右下沿从漫画下方绕过去。
		from = Vector2(panel.end.x, panel.end.y)
		control = Vector2(target.x + (from.x - target.x) * 0.5, maxf(from.y, target.y) + COMIC_CURVE_DROP)
	var ink: Color = palette["ink"]
	_draw_curved_arrow(from, control, target, _with_alpha(ink, ink.a * 0.9 * alpha))


# ---------------------------------------------------------------- contrast drawing

func _diff_beat_index() -> int:
	for i in _beats.size():
		if str(_beats[i].get("focus", "")) == "diff":
			return i
	return -1


func _card_side_for_beat(beat_index: int) -> String:
	var focus := str(_beats[beat_index].get("focus", "")) if beat_index >= 0 and beat_index < _beats.size() else ""
	if focus == "card_right":
		return CONTRAST_SIDE_RIGHT
	if focus == "card_left":
		return CONTRAST_SIDE_LEFT
	return CONTRAST_SIDE_RIGHT if beat_index > 0 else CONTRAST_SIDE_LEFT


func _draw_contrast(palette: Dictionary, current: int) -> void:
	var diff_beat := _diff_beat_index()
	var cards_refocused := diff_beat >= 0 and current == diff_beat
	if _anchor_pointer_active and _contrast_card_rects.has(CONTRAST_SIDE_LEFT):
		_draw_anchor_arrow(_contrast_card_rects[CONTRAST_SIDE_LEFT], palette, KoharuBeatPlayer.visual_alpha(0, current))
	for beat_index in 2:
		var side := _card_side_for_beat(beat_index)
		if not _contrast_card_rects.has(side) or beat_index > current:
			continue
		var is_focus := current == beat_index
		var card_alpha := 1.0 if is_focus or cards_refocused else KoharuBeatPlayer.visual_alpha(beat_index, current)
		_draw_contrast_card(
			beat_index,
			side,
			_contrast_card_rects[side],
			palette,
			card_alpha,
			is_focus,
			diff_beat >= 0 and current >= diff_beat)
	if diff_beat >= 0 and current >= diff_beat:
		_draw_contrast_diff(palette, KoharuBeatPlayer.visual_alpha(diff_beat, current))
	if _freehand_beat_index >= 0:
		_draw_closing_beat(palette, current, _freehand_beat_index)


func _draw_contrast_card(
		beat_index: int,
		side: String,
		rect: Rect2,
		palette: Dictionary,
		alpha: float,
		focused: bool,
		highlight: bool) -> void:
	var ink: Color = palette["ink"]
	var line: Color = palette["line"]
	var accent: Color = palette["accent"]
	var is_left := side == CONTRAST_SIDE_LEFT
	var side_color: Color = palette["error"] if is_left else palette["info"]
	var border_color: Color = accent if focused else line
	_draw_paper_card(rect, CONTRAST_CARD_RADII, CARD_SHADOW_OFFSET, palette, alpha, border_color)

	var inner_x := rect.position.x + CONTRAST_CARD_PADDING
	var inner_width := rect.size.x - 2.0 * CONTRAST_CARD_PADDING
	var chip_text := str(_chip_labels.get(side, ""))
	if not chip_text.is_empty():
		var chip_width := _text_width(chip_text, CONTRAST_CHIP_FONT_SIZE) + 2.0 * CONTRAST_CHIP_PAD_X
		var chip_rect := Rect2(inner_x, rect.position.y + CONTRAST_CARD_PADDING, chip_width, CONTRAST_HEAD_HEIGHT)
		var chip_radii := [CONTRAST_CHIP_RADIUS, CONTRAST_CHIP_RADIUS, CONTRAST_CHIP_RADIUS, CONTRAST_CHIP_RADIUS]
		draw_colored_polygon(_rounded_rect_points(chip_rect, chip_radii), _with_alpha(side_color, CONTRAST_CHIP_BG_ALPHA * alpha))
		draw_polyline(_rounded_rect_outline(chip_rect, chip_radii), _with_alpha(side_color, side_color.a * alpha), LINE_WIDTH, true)
		draw_string(
			_font,
			Vector2(chip_rect.position.x + CONTRAST_CHIP_PAD_X, chip_rect.position.y + 15.0 * _ui_scale),
			chip_text,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1.0,
			CONTRAST_CHIP_FONT_SIZE,
			_with_alpha(side_color, side_color.a * alpha))

	var code := _label_at(_card_codes, beat_index)
	var code_y := rect.position.y + CONTRAST_CARD_PADDING + CONTRAST_HEAD_HEIGHT + CONTRAST_CODE_TOP_GAP + float(CONTRAST_CODE_FONT_SIZE)
	if not code.is_empty():
		var mark := _label_at(_card_marks, beat_index)
		if highlight and not mark.is_empty():
			var mark_offset := code.find(mark)
			if mark_offset >= 0:
				var prefix_width := _text_width(code.substr(0, mark_offset), CONTRAST_CODE_FONT_SIZE)
				var mark_width := _text_width(mark, CONTRAST_CODE_FONT_SIZE)
				var highlight_rect := Rect2(
					inner_x + prefix_width - 1.0 * _ui_scale,
					code_y - float(CONTRAST_CODE_FONT_SIZE) + 1.0 * _ui_scale,
					mark_width + 2.0 * _ui_scale,
					float(CONTRAST_CODE_FONT_SIZE) + 3.0 * _ui_scale)
				draw_colored_polygon(
					_rounded_rect_points(highlight_rect, [CONTRAST_HIGHLIGHT_RADIUS, CONTRAST_HIGHLIGHT_RADIUS, CONTRAST_HIGHLIGHT_RADIUS, CONTRAST_HIGHLIGHT_RADIUS]),
					_with_alpha(accent, CONTRAST_HIGHLIGHT_ALPHA * alpha))
				draw_line(
					Vector2(highlight_rect.position.x, highlight_rect.end.y),
					highlight_rect.end,
					_with_alpha(accent, accent.a * 0.9 * alpha),
					LINE_WIDTH,
					true)
		draw_string(_font, Vector2(inner_x, code_y), code, HORIZONTAL_ALIGNMENT_LEFT, -1.0, CONTRAST_CODE_FONT_SIZE, _with_alpha(ink, ink.a * alpha))

	var note := str(_beats[beat_index].get("text", "")) if beat_index < _beats.size() else ""
	if not note.is_empty():
		var note_color: Color = side_color if is_left else ink
		var note_alpha := alpha if is_left else alpha * CONTRAST_NOTE_ALPHA
		var note_y := code_y + CONTRAST_NOTE_GAP + float(CONTRAST_NOTE_FONT_SIZE)
		draw_multiline_string(
			_font,
			Vector2(inner_x, note_y),
			note,
			HORIZONTAL_ALIGNMENT_LEFT,
			inner_width,
			CONTRAST_NOTE_FONT_SIZE,
			-1,
			_with_alpha(note_color, note_color.a * note_alpha))


## 两卡之间：强调色「差在这」+ 指向左右卡的双向小箭头 + 本拍 diff 短句。
func _draw_contrast_diff(palette: Dictionary, alpha: float) -> void:
	var diff_beat := _diff_beat_index()
	if diff_beat < 0 or not _contrast_card_rects.has(CONTRAST_SIDE_LEFT) or not _contrast_card_rects.has(CONTRAST_SIDE_RIGHT):
		return
	var left: Rect2 = _contrast_card_rects[CONTRAST_SIDE_LEFT]
	var right: Rect2 = _contrast_card_rects[CONTRAST_SIDE_RIGHT]
	var accent: Color = palette["accent"]
	var ink: Color = palette["ink"]
	var gap_center_x := (left.end.x + right.position.x) * 0.5
	var gap_width := right.position.x - left.end.x - 2.0 * CONTRAST_DIFF_TEXT_INSET
	var label := str(_chip_labels.get("diff", ""))
	if not label.is_empty():
		var label_width := _text_width(label, CONTRAST_DIFF_LABEL_FONT_SIZE)
		draw_string(
			_font,
			Vector2(gap_center_x - label_width * 0.5, left.position.y + CONTRAST_DIFF_LABEL_Y),
			label,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1.0,
			CONTRAST_DIFF_LABEL_FONT_SIZE,
			_with_alpha(accent, accent.a * alpha))
	var arrow_y := left.position.y + CONTRAST_DIFF_ARROW_Y
	var arrow_color := _with_alpha(accent, accent.a * 0.92 * alpha)
	var left_from := Vector2(gap_center_x - CONTRAST_DIFF_ARROW_GAP, arrow_y)
	var left_to := Vector2(left.end.x + CONTRAST_DIFF_ARROW_INSET, arrow_y + 2.0 * _ui_scale)
	_draw_curved_arrow(left_from, (left_from + left_to) * 0.5 + Vector2(0.0, -CONTRAST_DIFF_ARROW_BOW), left_to, arrow_color)
	var right_from := Vector2(gap_center_x + CONTRAST_DIFF_ARROW_GAP, arrow_y)
	var right_to := Vector2(right.position.x - CONTRAST_DIFF_ARROW_INSET, arrow_y + 2.0 * _ui_scale)
	_draw_curved_arrow(right_from, (right_from + right_to) * 0.5 + Vector2(0.0, -CONTRAST_DIFF_ARROW_BOW), right_to, arrow_color)
	var diff_text := str(_beats[diff_beat].get("text", ""))
	if not diff_text.is_empty():
		draw_multiline_string(
			_font,
			Vector2(left.end.x + CONTRAST_DIFF_TEXT_INSET, left.position.y + CONTRAST_DIFF_TEXT_Y + float(CONTRAST_DIFF_TEXT_FONT_SIZE)),
			diff_text,
			HORIZONTAL_ALIGNMENT_CENTER,
			gap_width,
			CONTRAST_DIFF_TEXT_FONT_SIZE,
			-1,
			_with_alpha(ink, ink.a * CONTRAST_DIFF_TEXT_ALPHA * alpha))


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
	if not _read_only:
		_draw_pill(
			_controls["note"],
			note_button_text(),
			palette,
			false,
			accent if _noted else null,
			_with_alpha(accent, NOTE_BUTTON_SOFT_ALPHA) if _noted else null)
	_draw_pill(_controls["collapse"], _label("collapse"), palette, false)


## 记忆书签：春芽绿丝带（底端 V 形缺口）+ 纸面颜色勾 + 1px/1.5px 阴影。
func _draw_bookmark(palette: Dictionary) -> void:
	if _bookmark_rect.size.x <= 0.0:
		return
	var accent: Color = palette["accent"]
	var shadow: Color = palette["shadow"]
	var surface: Color = palette["surface"]
	var origin := _bookmark_rect.position
	var s := _ui_scale
	var ribbon := PackedVector2Array([
		origin + Vector2(3.0, 2.0) * s,
		origin + Vector2(19.0, 2.0) * s,
		origin + Vector2(19.0, 32.0) * s,
		origin + Vector2(11.0, 25.5) * s,
		origin + Vector2(3.0, 32.0) * s,
	])
	var shadow_points := PackedVector2Array()
	for point: Vector2 in ribbon:
		shadow_points.append(point + BOOKMARK_SHADOW_OFFSET)
	draw_colored_polygon(shadow_points, shadow)
	draw_colored_polygon(ribbon, accent)
	var outline := PackedVector2Array(ribbon)
	outline.append(ribbon[0])
	draw_polyline(outline, accent, LINE_WIDTH, true)
	var check := PackedVector2Array([
		origin + Vector2(9.0, 12.5) * s,
		origin + Vector2(11.2, 14.7) * s,
		origin + Vector2(15.2, 10.1) * s,
	])
	# 勾用不透明的纸面色（surface token 自带 0.88 透明度，这里只把 alpha 提到 1）。
	draw_polyline(check, _with_alpha(surface, 1.0), BOOKMARK_CHECK_WIDTH, true)


## 记下后的提示行：accent 小圆点 + 提示文案（画在固定预留行里）。
func _draw_toast(palette: Dictionary) -> void:
	var text := _label("toast")
	if text.is_empty():
		return
	var ink: Color = palette["ink"]
	var accent: Color = palette["accent"]
	draw_circle(Vector2(_toast_pos.x + TOAST_DOT_X, _toast_pos.y + TOAST_DOT_Y), TOAST_DOT_RADIUS, accent, true, -1.0, true)
	draw_string(
		_font,
		Vector2(_toast_pos.x + TOAST_TEXT_X, _toast_pos.y + TOAST_TEXT_BASELINE),
		text,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1.0,
		TOAST_FONT_SIZE,
		ink)


func _draw_pill(
		rect: Rect2,
		label: String,
		palette: Dictionary,
		dimmed: bool,
		border_override: Variant = null,
		fill_override: Variant = null) -> void:
	var surface: Color = palette["surface"]
	var line: Color = palette["line"]
	var ink: Color = palette["ink"]
	var alpha := 0.32 if dimmed else 1.0
	var radius := rect.size.y * 0.5
	var radii := [radius, radius, radius, radius]
	var points := _rounded_rect_points(rect, radii)
	var fill: Color = fill_override if fill_override is Color else surface
	draw_colored_polygon(points, fill)
	var border: Color = border_override if border_override is Color else line
	draw_polyline(_rounded_rect_outline(rect, radii), _with_alpha(border, border.a * alpha), LINE_WIDTH, true)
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


## 圆角矩形闭合折线（可直接交给 `draw_polyline`）。
static func _rounded_rect_outline(rect: Rect2, radii: Array) -> PackedVector2Array:
	var outline := _rounded_rect_points(rect, radii)
	if not outline.is_empty():
		outline.append(outline[0])
	return outline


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
