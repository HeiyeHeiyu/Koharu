@tool
class_name KoharuNotebookPanel
extends PanelContainer

## 小本子的非模态列表与详情面板（[Control] 组合，不是 Window / 弹窗）：
## 头部标题 + 收起按钮；点击一条后在头部下方固定显示锚点摘要、问句与三态标签
## （stale 时标签即「原位置已变化」），列表在其下方滚动并适配可用边界，底部 Esc 提示。
## 不抢焦点：面板与全部按钮 / 行 `focus_mode = NONE`，打开与点击不改变编辑器焦点持有者；
## 只覆盖自己矩形（`mouse_filter = STOP`）。颜色全部来自 [KoharuTheme] token，
## 字号 / 内边距 / 圆角 / 行高随 `_ui_scale` 重排。

signal record_selected(record: Dictionary)
signal close_requested

const BASE_WIDTH := 360.0
const BASE_PADDING := 14.0
const BASE_SEPARATION := 8.0
const BASE_RADIUS := 10.0
const BASE_BORDER_WIDTH := 1.0
const BASE_TITLE_FONT_SIZE := 16
const BASE_BODY_FONT_SIZE := 14
const BASE_CAPTION_FONT_SIZE := 11
const BASE_STATUS_FONT_SIZE := 13
const BASE_QUESTION_FONT_SIZE := 17
const BASE_HINT_FONT_SIZE := 11
const BASE_CLOSE_FONT_SIZE := 12
const BASE_CLOSE_HEIGHT := 26.0
const BASE_CLOSE_PAD_X := 9.0
const BASE_CLOSE_PAD_Y := 3.0
const BASE_CLOSE_RADIUS := 10.0
const BASE_LIST_GAP := 6.0
const BASE_DETAIL_GAP := 4.0
const BASE_LIST_MAX_HEIGHT := 260.0
const MIN_LIST_HEIGHT := 40.0
const CLOSE_BG_ALPHA := 0.05
const CLOSE_HOVER_ALPHA := 0.14
const CLOSE_PRESSED_ALPHA := 0.24
const MUTED_ALPHA := 0.62
const HINT_ALPHA := 0.68

var _theme: KoharuTheme
var _copy: KoharuNotebookCopy
var _font_names: PackedStringArray = PackedStringArray()
var _handwriting_font: Font
var _ui_scale: float = 1.0
var _bounds: Rect2 = Rect2()
var _content_width: float = BASE_WIDTH
var _row_nodes: Array[KoharuNotebookRow] = []
var _row_ids: Array[String] = []
var _selected_id: String = ""
var _status_kind: String = KoharuAnchorCollector.STATUS_LOCATED

var _style: StyleBoxFlat
var _close_normal_style: StyleBoxFlat
var _close_hover_style: StyleBoxFlat
var _close_pressed_style: StyleBoxFlat
var _layout: VBoxContainer
var _title: Label
var _close_button: Button
var _scroll: ScrollContainer
var _content: VBoxContainer
var _empty_label: Label
var _rows: VBoxContainer
var _detail: VBoxContainer
var _status_label: Label
var _caption_summary: Label
var _summary_label: Label
var _caption_question: Label
var _question_label: Label
var _hint_label: Label


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE


## 只在节点已加入场景树后调用（插件先 `add_child` 再 `setup`）。
func setup(
		koharu_theme: KoharuTheme,
		copy: KoharuNotebookCopy,
		font_names: PackedStringArray = PackedStringArray(),
		ui_scale: float = 1.0,
		editor_theme: Theme = null) -> void:
	_theme = koharu_theme
	_copy = copy
	_font_names = font_names
	_handwriting_font = KoharuUiKit.handwriting_font(font_names)
	_ui_scale = maxf(ui_scale, 0.1)
	if editor_theme != null:
		theme = editor_theme
	if _layout == null:
		_build_ui()
	_apply_metrics()
	_apply_colors()


## 编辑器可视区域（base control 本地坐标）；面板高度按它收缩，避免溢出屏幕。
func set_bounds(bounds: Rect2) -> void:
	_bounds = bounds
	if _layout == null:
		return
	_update_scroll_height()
	_refresh_size()


## 显示列表（保持传入顺序）；同时清空旧的详情与选中。
func open(items: Array) -> void:
	_clear_rows()
	for raw: Variant in items:
		if not raw is Dictionary:
			continue
		var item: Dictionary = raw
		var index := _row_nodes.size()
		var row := KoharuNotebookRow.new()
		row.name = "Record_%d" % index
		_rows.add_child(row)
		var record_value: Variant = item.get("record", {})
		var record: Dictionary = record_value if record_value is Dictionary else {}
		row.setup(_theme, _font_names, _ui_scale, str(item.get("meta", "")), str(item.get("title", "")), record, _copy.ellipsis() if _copy != null else "")
		row.pressed.connect(_on_row_pressed.bind(index))
		_row_nodes.append(row)
		_row_ids.append(str(item.get("id", "")))
	_selected_id = ""
	_clear_detail()
	_empty_label.visible = _row_nodes.is_empty()
	_rows.visible = not _row_nodes.is_empty()
	visible = true
	_scroll.scroll_vertical = 0
	_update_scroll_height()
	_refresh_size()


func close() -> void:
	visible = false


## 显示点击记录后的回放计划文案：状态标签、锚点摘要与问句（stale 时标签就是「原位置已变化」）。
func show_detail(plan: Dictionary) -> void:
	_selected_id = str(plan.get("id", ""))
	_status_kind = str(plan.get("status", KoharuAnchorCollector.STATUS_LOCATED))
	_status_label.text = str(plan.get("status_label", ""))
	_summary_label.text = str(plan.get("summary", ""))
	_question_label.text = str(plan.get("question_text", ""))
	_apply_status_color()
	_detail.visible = true
	_update_row_selection()
	_update_scroll_height()
	_refresh_size()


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
	_update_scroll_height()
	_refresh_size()


func _build_ui() -> void:
	_style = StyleBoxFlat.new()
	add_theme_stylebox_override("panel", _style)

	_layout = VBoxContainer.new()
	_layout.name = "Layout"
	_layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_layout)

	var header := HBoxContainer.new()
	header.name = "Header"
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layout.add_child(header)
	_title = Label.new()
	_title.name = "Title"
	_title.text = _copy.text("title") if _copy != null else ""
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(_title)
	_close_normal_style = StyleBoxFlat.new()
	_close_hover_style = StyleBoxFlat.new()
	_close_pressed_style = StyleBoxFlat.new()
	_close_button = Button.new()
	_close_button.name = "CloseButton"
	_close_button.text = _copy.text("close_label") if _copy != null else ""
	_close_button.focus_mode = Control.FOCUS_NONE
	_close_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_close_button.add_theme_stylebox_override("normal", _close_normal_style)
	_close_button.add_theme_stylebox_override("hover", _close_hover_style)
	_close_button.add_theme_stylebox_override("pressed", _close_pressed_style)
	_close_button.add_theme_stylebox_override("hover_pressed", _close_pressed_style)
	_close_button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_close_button.pressed.connect(_on_close_pressed)
	header.add_child(_close_button)

	_scroll = ScrollContainer.new()
	_scroll.name = "ContentScroll"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_layout.add_child(_scroll)

	_content = VBoxContainer.new()
	_content.name = "Content"
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scroll.add_child(_content)

	_empty_label = Label.new()
	_empty_label.name = "EmptyState"
	_empty_label.text = _copy.text("empty_text") if _copy != null else ""
	_empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(_empty_label)

	_rows = VBoxContainer.new()
	_rows.name = "Rows"
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(_rows)

	_detail = VBoxContainer.new()
	_detail.name = "Detail"
	_detail.visible = false
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layout.add_child(_detail)
	_layout.move_child(_detail, header.get_index() + 1)

	_status_label = Label.new()
	_status_label.name = "StatusLabel"
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detail.add_child(_status_label)

	_caption_summary = _make_caption("CaptionSummary", "caption_summary")
	_detail.add_child(_caption_summary)

	_summary_label = Label.new()
	_summary_label.name = "SummaryLabel"
	_summary_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_summary_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detail.add_child(_summary_label)

	_caption_question = _make_caption("CaptionQuestion", "caption_question")
	_detail.add_child(_caption_question)

	_question_label = Label.new()
	_question_label.name = "QuestionLabel"
	_question_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_question_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_question_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detail.add_child(_question_label)

	_hint_label = Label.new()
	_hint_label.name = "Hint"
	_hint_label.text = _copy.text("hint_text") if _copy != null else ""
	_hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layout.add_child(_hint_label)


func _make_caption(node_name: String, copy_key: String) -> Label:
	var label := Label.new()
	label.name = node_name
	label.text = _copy.text(copy_key) if _copy != null else ""
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _apply_metrics() -> void:
	if _layout == null:
		return
	var ui := _ui_scale
	var padding := BASE_PADDING * ui
	_style.content_margin_left = padding
	_style.content_margin_right = padding
	_style.content_margin_top = padding
	_style.content_margin_bottom = padding
	_style.set_corner_radius_all(int(round(BASE_RADIUS * ui)))
	_style.set_border_width_all(maxi(int(round(BASE_BORDER_WIDTH * ui)), 1))
	custom_minimum_size.x = BASE_WIDTH * ui
	_content_width = maxf(BASE_WIDTH * ui - padding * 2.0, 1.0)
	_layout.add_theme_constant_override("separation", int(round(BASE_SEPARATION * ui)))
	_content.add_theme_constant_override("separation", int(round(BASE_SEPARATION * ui)))
	_rows.add_theme_constant_override("separation", int(round(BASE_LIST_GAP * ui)))
	_detail.add_theme_constant_override("separation", int(round(BASE_DETAIL_GAP * ui)))

	_title.add_theme_font_size_override("font_size", maxi(roundi(float(BASE_TITLE_FONT_SIZE) * ui), 1))
	_close_button.add_theme_font_size_override("font_size", maxi(roundi(float(BASE_CLOSE_FONT_SIZE) * ui), 1))
	_close_button.custom_minimum_size = Vector2(0.0, BASE_CLOSE_HEIGHT * ui)
	for close_style: StyleBoxFlat in [_close_normal_style, _close_hover_style, _close_pressed_style]:
		close_style.content_margin_left = BASE_CLOSE_PAD_X * ui
		close_style.content_margin_right = BASE_CLOSE_PAD_X * ui
		close_style.content_margin_top = BASE_CLOSE_PAD_Y * ui
		close_style.content_margin_bottom = BASE_CLOSE_PAD_Y * ui
		close_style.set_corner_radius_all(int(round(BASE_CLOSE_RADIUS * ui)))
		close_style.set_border_width_all(maxi(int(round(ui)), 1))

	_empty_label.add_theme_font_size_override("font_size", maxi(roundi(float(BASE_BODY_FONT_SIZE) * ui), 1))
	_empty_label.custom_minimum_size = Vector2(_content_width, 0.0)
	_status_label.add_theme_font_size_override("font_size", maxi(roundi(float(BASE_STATUS_FONT_SIZE) * ui), 1))
	_status_label.custom_minimum_size = Vector2(_content_width, 0.0)
	for caption: Label in [_caption_summary, _caption_question]:
		caption.add_theme_font_size_override("font_size", maxi(roundi(float(BASE_CAPTION_FONT_SIZE) * ui), 1))
	_summary_label.add_theme_font_size_override("font_size", maxi(roundi(float(BASE_BODY_FONT_SIZE) * ui), 1))
	_summary_label.custom_minimum_size = Vector2(_content_width, 0.0)
	_question_label.add_theme_font_override("font", _handwriting_font)
	_question_label.add_theme_font_size_override("font_size", maxi(roundi(float(BASE_QUESTION_FONT_SIZE) * ui), 1))
	_question_label.custom_minimum_size = Vector2(_content_width, 0.0)
	_hint_label.add_theme_font_size_override("font_size", maxi(roundi(float(BASE_HINT_FONT_SIZE) * ui), 1))
	for row: KoharuNotebookRow in _row_nodes:
		row.set_ui_scale(ui)


func _apply_colors() -> void:
	if _theme == null or _style == null:
		return
	var ink := _theme.color(KoharuTheme.TOKEN_INK)
	var line := _theme.color(KoharuTheme.TOKEN_LINE)
	var surface := _theme.color(KoharuTheme.TOKEN_SURFACE)
	var accent := _theme.color(KoharuTheme.TOKEN_ACCENT)

	_style.bg_color = KoharuUiKit.with_alpha(surface, 1.0)
	_style.border_color = line
	_close_normal_style.bg_color = KoharuUiKit.with_alpha(ink, CLOSE_BG_ALPHA)
	_close_normal_style.border_color = line
	_close_hover_style.bg_color = KoharuUiKit.with_alpha(accent, CLOSE_HOVER_ALPHA)
	_close_hover_style.border_color = accent
	_close_pressed_style.bg_color = KoharuUiKit.with_alpha(accent, CLOSE_PRESSED_ALPHA)
	_close_pressed_style.border_color = accent
	for color_name: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		_close_button.add_theme_color_override(color_name, ink)
	_title.add_theme_color_override("font_color", ink)
	_empty_label.add_theme_color_override("font_color", KoharuUiKit.with_alpha(ink, MUTED_ALPHA))
	_hint_label.add_theme_color_override("font_color", KoharuUiKit.with_alpha(ink, HINT_ALPHA))
	for caption: Label in [_caption_summary, _caption_question]:
		caption.add_theme_color_override("font_color", KoharuUiKit.with_alpha(ink, MUTED_ALPHA))
	_summary_label.add_theme_color_override("font_color", ink)
	_question_label.add_theme_color_override("font_color", ink)
	_apply_status_color()
	for row: KoharuNotebookRow in _row_nodes:
		row.apply_theme(_theme)


func _apply_status_color() -> void:
	if _theme == null or _status_label == null:
		return
	var token := KoharuTheme.TOKEN_ACCENT
	match _status_kind:
		KoharuAnchorCollector.STATUS_PARTIAL:
			token = KoharuTheme.TOKEN_WARN
		KoharuAnchorCollector.STATUS_STALE:
			token = KoharuTheme.TOKEN_ERROR
	_status_label.add_theme_color_override("font_color", _theme.color(token))


func _clear_rows() -> void:
	for row: KoharuNotebookRow in _row_nodes:
		if is_instance_valid(row):
			_rows.remove_child(row)
			row.queue_free()
	_row_nodes.clear()
	_row_ids.clear()


func _clear_detail() -> void:
	_status_kind = KoharuAnchorCollector.STATUS_LOCATED
	_status_label.text = ""
	_summary_label.text = ""
	_question_label.text = ""
	_detail.visible = false


func _on_row_pressed(record: Dictionary, index: int) -> void:
	if index < 0 or index >= _row_ids.size():
		return
	_selected_id = _row_ids[index]
	_update_row_selection()
	record_selected.emit(record)


func _update_row_selection() -> void:
	for index in _row_nodes.size():
		var row := _row_nodes[index]
		var selected := not _selected_id.is_empty() and index < _row_ids.size() and _row_ids[index] == _selected_id
		row.set_selected(selected)


func _on_close_pressed() -> void:
	close_requested.emit()


func _update_scroll_height() -> void:
	if _scroll == null or _content == null:
		return
	var natural := _content.get_combined_minimum_size().y
	_scroll.custom_minimum_size = Vector2(_content_width, natural)
	var full_height := get_combined_minimum_size().y
	var overhead := maxf(full_height - natural, 0.0)
	var cap := BASE_LIST_MAX_HEIGHT * _ui_scale
	if _bounds.size.y > 0.0:
		var margin := KoharuDiagramPlacement.MARGIN * _ui_scale
		cap = minf(cap, maxf(_bounds.size.y - 2.0 * margin - overhead, MIN_LIST_HEIGHT * _ui_scale))
	_scroll.custom_minimum_size.y = minf(natural, cap)


func _refresh_size() -> void:
	var min_size := get_combined_minimum_size()
	size = Vector2(maxf(BASE_WIDTH * _ui_scale, min_size.x), min_size.y)
