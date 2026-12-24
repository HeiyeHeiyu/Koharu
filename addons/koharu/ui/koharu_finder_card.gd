@tool
class_name KoharuFinderCard
extends PanelContainer

## 找功能输入 / 候选卡（非模态 `PanelContainer` / `Control`，不是 `Window`）：
## 上方单行自动聚焦输入框 + 紧贴下方的候选列表（最多 5 条）或空态建议词。
## 候选每行含中文名 + 英文 UI 名 + 用途 + 入口摘要 + 来源标记；模态带路候选附模态提示。
## 鼠标点击候选立即选择；键盘 ↑↓ 进入导航态后 Enter 选当前项、数字 1–5 快选（输入框失焦时数字也直接快选）；
## 未进导航态且输入框有焦点时数字键照常输入文字（保证能搜「2D」「3D」）。输入法组合期不拦截 Enter、不搜索。
## 绝不自动选择或自动带路；Esc 交给插件全局路由统一处理；关闭时还焦点给打开前的控件。
## 颜色只走 `KoharuTheme` token，度量随 `_ui_scale` 重排。

signal search_requested(query: String)
signal candidate_chosen(entry: Dictionary)

const Planner := preload("res://addons/koharu/core/koharu_finder_planner.gd")

const BASE_WIDTH := 560.0
const BASE_PADDING := 12.0
const BASE_SEPARATION := 8.0
const BASE_RADIUS := 10.0
const BASE_BORDER_WIDTH := 1.0
const BASE_FOCUS_BORDER_WIDTH := 2.0
const BASE_INPUT_FONT_SIZE := 16
const BASE_INPUT_HEIGHT := 34.0
const BASE_INPUT_PAD_X := 8.0
const BASE_INPUT_PAD_Y := 3.0
const BASE_INPUT_RADIUS := 5.0
const BASE_ROW_FONT_SIZE := 13
const BASE_ROW_PAD_X := 10.0
const BASE_ROW_PAD_Y := 6.0
const BASE_ROW_RADIUS := 6.0
const BASE_ROW_GAP := 5.0
const BASE_ROW_BG_BORDER_ALPHA := 0.12
const BASE_HINT_FONT_SIZE := 12
const BASE_CHIP_FONT_SIZE := 12
const BASE_CHIP_HEIGHT := 26.0
const BASE_CHIP_RADIUS := 8.0
const BASE_CHIP_PAD_X := 9.0
const BASE_CHIP_GAP := 6.0

const INPUT_BG_ALPHA := 0.06
const PLACEHOLDER_ALPHA := 0.5
const SELECTION_ALPHA := 0.3
const ROW_BG_ALPHA := 0.04
const ROW_HOVER_ALPHA := 0.12
const ROW_PRESS_ALPHA := 0.24
const HINT_ALPHA := 0.7
const MUTED_ALPHA := 0.85

var _copy: Dictionary = {}
var _theme: KoharuTheme
var _font_names: PackedStringArray = PackedStringArray()
var _ui_scale: float = 1.0
var _previous_focus: Control = null

var _panel_style: StyleBoxFlat
var _input_normal_style: StyleBoxFlat
var _input_focus_style: StyleBoxFlat
var _chip_normal_style: StyleBoxFlat
var _chip_hover_style: StyleBoxFlat
var _chip_pressed_style: StyleBoxFlat

var _layout: VBoxContainer
var _input_edit: LineEdit
var _rows_box: VBoxContainer
var _empty_box: VBoxContainer
var _empty_title: Label
var _empty_hint: Label
var _chips_box: HFlowContainer
var _bottom_label: Label
var _retry_button: Button

var _row_buttons: Array[Button] = []
var _row_normal_styles: Array[StyleBoxFlat] = []
var _row_cursor_styles: Array[StyleBoxFlat] = []
var _entries: Array[Dictionary] = []
var _cursor: int = -1
var _nav_mode: bool = false
var _content_width: float = BASE_WIDTH


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE


func setup(copy: Dictionary, koharu_theme: KoharuTheme, font_names: PackedStringArray = PackedStringArray(), ui_scale: float = 1.0, editor_theme: Theme = null) -> void:
	_copy = copy.duplicate(true)
	_theme = koharu_theme
	_font_names = font_names
	_ui_scale = maxf(ui_scale, 0.1)
	if editor_theme != null:
		theme = editor_theme
	if _layout == null:
		_build_ui()
	_apply_metrics()
	_apply_colors()


func open_input(text: String, select_all_text: bool = false) -> void:
	if _input_edit == null:
		return
	_capture_focus_outside_card()
	_clear_candidates()
	_input_edit.text = text
	_bottom_label.text = str(_copy.get("input_hint", ""))
	_bottom_label.visible = true
	visible = true
	_input_edit.grab_focus()
	if select_all_text and not text.is_empty():
		_input_edit.select_all()
	else:
		_input_edit.caret_column = text.length()
	_refresh_size()


## `local_fallback` 仅纯本地路径显示底部「换个说法看看分类」行（#72：AI 路径不显示，留 F4 传 false）。
func show_candidates(entries: Array, local_fallback: bool = true) -> void:
	if _rows_box == null:
		return
	_clear_candidates()
	_entries.clear()
	for raw: Variant in entries:
		if raw is Dictionary and _entries.size() < 5:
			_entries.append((raw as Dictionary).duplicate())
	for i: int in range(_entries.size()):
		_make_row(_entries[i], i)
	_rows_box.visible = not _entries.is_empty()
	_empty_box.visible = _entries.is_empty()
	if _entries.is_empty():
		_build_suggestions()
	_bottom_label.text = str(_copy.get("local_category_row", "")) if local_fallback else ""
	_bottom_label.visible = local_fallback and not str(_copy.get("local_category_row", "")).is_empty()
	visible = true
	_refresh_size()


func close(restore_focus: bool = true) -> void:
	visible = false
	_nav_mode = false
	if _input_edit != null and _input_edit.has_focus():
		_input_edit.release_focus()
	if restore_focus and _previous_focus != null:
		var prev := _previous_focus
		_previous_focus = null
		if is_instance_valid(prev) and prev.is_inside_tree() and prev.is_visible_in_tree() and not is_ancestor_of(prev):
			prev.grab_focus()


func choose_index(index: int) -> void:
	if index < 0 or index >= _entries.size():
		return
	candidate_chosen.emit(_entries[index].duplicate())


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
	if _layout != null:
		_apply_metrics()
	_refresh_size()


func candidate_count() -> int:
	return _entries.size()


func cursor_index() -> int:
	return _cursor


func has_focus_in_card() -> bool:
	if not visible or not is_inside_tree() or get_viewport() == null:
		return false
	var owner := get_viewport().gui_get_focus_owner()
	return owner != null and (owner == self or is_ancestor_of(owner))


func is_empty_state_visible() -> bool:
	return visible and _empty_box != null and _empty_box.visible


## 候选导航按键决策纯函数：↑↓ 总是移光标；`action_ready`（导航态或输入框无焦点）时 Enter / 数字 1–5 选候选；
## 输入法组合期（ime_active）不拦截 Enter / 数字；非就绪态数字留给输入框打字（避免挡住搜「2D」）。
static func nav_action_for_key(key: int, no_mod: bool, action_ready: bool, cursor: int, count: int, ime_active: bool) -> Dictionary:
	var none := {"handled": false, "kind": "", "index": -1}
	if not no_mod or count <= 0:
		return none
	if key == KEY_UP or key == KEY_DOWN:
		var next_idx := 0 if cursor < 0 else posmod(cursor + 1, count)
		if key == KEY_UP:
			next_idx = (count - 1) if cursor < 0 else posmod(cursor - 1, count)
		return {"handled": true, "kind": "move", "index": next_idx}
	if key == KEY_ENTER or key == KEY_KP_ENTER:
		if action_ready and not ime_active and cursor >= 0 and cursor < count:
			return {"handled": true, "kind": "choose", "index": cursor}
		return none
	if key >= KEY_1 and key <= KEY_5 and action_ready and not ime_active:
		var index := int(key - KEY_1)
		if index < count:
			return {"handled": true, "kind": "choose", "index": index}
	return none


func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey:
		return
	var key_event := event as InputEventKey
	if not key_event.pressed or key_event.echo:
		return
	var key := key_event.keycode if key_event.keycode != KEY_NONE else key_event.physical_keycode
	var no_mod := not key_event.ctrl_pressed and not key_event.alt_pressed and not key_event.meta_pressed and not key_event.shift_pressed
	var ime_active := _input_edit != null and _input_edit.has_ime_text()
	var ready := _nav_mode or (_input_edit != null and not _input_edit.has_focus())
	var decision := nav_action_for_key(key, no_mod, ready, _cursor, _entries.size(), ime_active)
	if not bool(decision.get("handled", false)):
		return
	get_viewport().set_input_as_handled()
	match str(decision.get("kind", "")):
		"move":
			_nav_mode = true
			_cursor = int(decision["index"])
			_refresh_cursor_highlight()
		"choose":
			choose_index(int(decision["index"]))


func _build_ui() -> void:
	_panel_style = StyleBoxFlat.new()
	add_theme_stylebox_override("panel", _panel_style)

	_layout = VBoxContainer.new()
	_layout.name = "Layout"
	_layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_layout)

	_input_edit = LineEdit.new()
	_input_edit.name = "FinderInput"
	_input_edit.focus_mode = Control.FOCUS_ALL
	_input_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input_normal_style = StyleBoxFlat.new()
	_input_focus_style = StyleBoxFlat.new()
	_input_edit.add_theme_stylebox_override("normal", _input_normal_style)
	_input_edit.add_theme_stylebox_override("focus", _input_focus_style)
	_input_edit.text_submitted.connect(_on_text_submitted)
	_input_edit.text_changed.connect(_on_text_changed)
	_layout.add_child(_input_edit)

	_rows_box = VBoxContainer.new()
	_rows_box.name = "Candidates"
	_rows_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layout.add_child(_rows_box)

	_empty_box = VBoxContainer.new()
	_empty_box.name = "EmptyState"
	_empty_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layout.add_child(_empty_box)
	_empty_title = Label.new()
	_empty_title.name = "EmptyTitle"
	_empty_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_empty_box.add_child(_empty_title)
	_empty_hint = Label.new()
	_empty_hint.name = "EmptyHint"
	_empty_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_empty_box.add_child(_empty_hint)
	_chips_box = HFlowContainer.new()
	_chips_box.name = "Suggestions"
	_chips_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_empty_box.add_child(_chips_box)
	_chip_normal_style = StyleBoxFlat.new()
	_chip_hover_style = StyleBoxFlat.new()
	_chip_pressed_style = StyleBoxFlat.new()

	var bottom_row := HBoxContainer.new()
	bottom_row.name = "BottomRow"
	bottom_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layout.add_child(bottom_row)
	_bottom_label = Label.new()
	_bottom_label.name = "BottomHint"
	_bottom_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bottom_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom_row.add_child(_bottom_label)
	_retry_button = Button.new()
	_retry_button.name = "RetryButton"
	_retry_button.focus_mode = Control.FOCUS_NONE
	_retry_button.text = str(_copy.get("button_retry", ""))
	_retry_button.pressed.connect(_on_retry_pressed)
	bottom_row.add_child(_retry_button)


func _make_row(entry: Dictionary, index: int) -> void:
	var btn := Button.new()
	btn.name = "Candidate_%d" % index
	btn.focus_mode = Control.FOCUS_NONE
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.autowrap_mode = TextServer.AUTOWRAP_OFF
	btn.clip_text = true
	btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.custom_minimum_size = Vector2(_content_width, 0.0)

	var name_zh := str(entry.get("name_zh", ""))
	var name_en := str(entry.get("name_en", ""))
	var title_part := name_zh if name_en.is_empty() or name_en == name_zh else name_zh + "  " + name_en
	var badge := str(_copy.get("badge_bring" if str(entry.get("navigation", "")) == "bring" else "badge_guide_only", ""))
	var text := "%d. %s  [%s]\n%s" % [index + 1, title_part, badge, str(entry.get("purpose", ""))]
	var summary := Planner.entry_summary(entry)
	if not summary.is_empty():
		text += "\n" + summary
	if Planner.is_modal_bring(entry):
		text += "\n" + str(_copy.get("modal_notice", ""))
	btn.text = text
	btn.pressed.connect(choose_index.bind(index))

	var normal_style := StyleBoxFlat.new()
	var hover_style := StyleBoxFlat.new()
	var pressed_style := StyleBoxFlat.new()
	var cursor_style := StyleBoxFlat.new()
	btn.add_theme_stylebox_override("normal", normal_style)
	btn.add_theme_stylebox_override("hover", hover_style)
	btn.add_theme_stylebox_override("pressed", pressed_style)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

	for s: StyleBoxFlat in [normal_style, hover_style, pressed_style, cursor_style]:
		_apply_row_style_metrics(s)
	btn.add_theme_font_size_override("font_size", maxi(roundi(float(BASE_ROW_FONT_SIZE) * _ui_scale), 1))
	if _theme != null:
		var ink := _theme.color(KoharuTheme.TOKEN_INK)
		var accent := _theme.color(KoharuTheme.TOKEN_ACCENT)
		normal_style.bg_color = KoharuUiKit.with_alpha(ink, ROW_BG_ALPHA)
		normal_style.border_color = KoharuUiKit.with_alpha(ink, BASE_ROW_BG_BORDER_ALPHA)
		hover_style.bg_color = KoharuUiKit.with_alpha(accent, ROW_HOVER_ALPHA)
		hover_style.border_color = accent
		pressed_style.bg_color = KoharuUiKit.with_alpha(accent, ROW_PRESS_ALPHA)
		pressed_style.border_color = accent
		cursor_style.bg_color = KoharuUiKit.with_alpha(accent, ROW_HOVER_ALPHA)
		cursor_style.border_color = accent
		for cname: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
			btn.add_theme_color_override(cname, ink)

	_rows_box.add_child(btn)
	_row_buttons.append(btn)
	_row_normal_styles.append(normal_style)
	_row_cursor_styles.append(cursor_style)


func _apply_row_style_metrics(s: StyleBoxFlat) -> void:
	var ui := _ui_scale
	s.content_margin_left = BASE_ROW_PAD_X * ui
	s.content_margin_right = BASE_ROW_PAD_X * ui
	s.content_margin_top = BASE_ROW_PAD_Y * ui
	s.content_margin_bottom = BASE_ROW_PAD_Y * ui
	s.set_corner_radius_all(int(round(BASE_ROW_RADIUS * ui)))
	s.set_border_width_all(maxi(int(round(BASE_BORDER_WIDTH * ui)), 1))


func _build_suggestions() -> void:
	for child: Node in _chips_box.get_children():
		_chips_box.remove_child(child)
		child.queue_free()
	_empty_title.text = str(_copy.get("empty_title", ""))
	_empty_hint.text = str(_copy.get("empty_hint", ""))
	var raw_suggestions: Variant = _copy.get("empty_suggestions", [])
	if raw_suggestions is Array:
		for item: Variant in (raw_suggestions as Array):
			var word := str(item).strip_edges()
			if word.is_empty():
				continue
			var chip := Button.new()
			chip.name = "Suggestion_%d" % _chips_box.get_child_count()
			chip.text = word
			chip.focus_mode = Control.FOCUS_NONE
			chip.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			chip.custom_minimum_size = Vector2(0.0, BASE_CHIP_HEIGHT * _ui_scale)
			chip.add_theme_font_size_override("font_size", maxi(roundi(float(BASE_CHIP_FONT_SIZE) * _ui_scale), 1))
			chip.add_theme_stylebox_override("normal", _chip_normal_style)
			chip.add_theme_stylebox_override("hover", _chip_hover_style)
			chip.add_theme_stylebox_override("pressed", _chip_pressed_style)
			chip.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
			if _theme != null:
				for cname: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
					chip.add_theme_color_override(cname, _theme.color(KoharuTheme.TOKEN_INK))
			chip.pressed.connect(_on_suggestion_pressed.bind(word))
			_chips_box.add_child(chip)


func _apply_metrics() -> void:
	if _layout == null:
		return
	var ui := _ui_scale
	var padding := BASE_PADDING * ui
	_panel_style.content_margin_left = padding
	_panel_style.content_margin_right = padding
	_panel_style.content_margin_top = padding
	_panel_style.content_margin_bottom = padding
	_panel_style.set_corner_radius_all(int(round(BASE_RADIUS * ui)))
	_panel_style.set_border_width_all(maxi(int(round(BASE_BORDER_WIDTH * ui)), 1))
	custom_minimum_size.x = BASE_WIDTH * ui
	_content_width = maxf(BASE_WIDTH * ui - padding * 2.0, 1.0)
	_layout.add_theme_constant_override("separation", int(round(BASE_SEPARATION * ui)))
	_rows_box.add_theme_constant_override("separation", int(round(BASE_ROW_GAP * ui)))
	_empty_box.add_theme_constant_override("separation", int(round(BASE_SEPARATION * ui)))

	_input_edit.custom_minimum_size = Vector2(0.0, BASE_INPUT_HEIGHT * ui)
	_input_edit.add_theme_font_size_override("font_size", maxi(roundi(float(BASE_INPUT_FONT_SIZE) * ui), 1))
	for input_style: StyleBoxFlat in [_input_normal_style, _input_focus_style]:
		input_style.content_margin_left = BASE_INPUT_PAD_X * ui
		input_style.content_margin_right = BASE_INPUT_PAD_X * ui
		input_style.content_margin_top = BASE_INPUT_PAD_Y * ui
		input_style.content_margin_bottom = BASE_INPUT_PAD_Y * ui
		input_style.set_corner_radius_all(int(round(BASE_INPUT_RADIUS * ui)))
	_input_normal_style.set_border_width_all(maxi(int(round(BASE_BORDER_WIDTH * ui)), 1))
	_input_focus_style.set_border_width_all(maxi(int(round(BASE_FOCUS_BORDER_WIDTH * ui)), 1))

	for row: Button in _row_buttons:
		row.custom_minimum_size = Vector2(_content_width, 0.0)
		row.add_theme_font_size_override("font_size", maxi(roundi(float(BASE_ROW_FONT_SIZE) * ui), 1))
	for s: StyleBoxFlat in _row_normal_styles + _row_cursor_styles:
		_apply_row_style_metrics(s)

	_empty_title.custom_minimum_size = Vector2(_content_width, 0.0)
	_empty_hint.custom_minimum_size = Vector2(_content_width, 0.0)
	_empty_title.add_theme_font_size_override("font_size", maxi(roundi(float(BASE_INPUT_FONT_SIZE) * ui), 1))
	_empty_hint.add_theme_font_size_override("font_size", maxi(roundi(float(BASE_HINT_FONT_SIZE) * ui), 1))
	_bottom_label.add_theme_font_size_override("font_size", maxi(roundi(float(BASE_HINT_FONT_SIZE) * ui), 1))
	_retry_button.add_theme_font_size_override("font_size", maxi(roundi(float(BASE_HINT_FONT_SIZE) * ui), 1))
	_chips_box.add_theme_constant_override("h_separation", int(round(BASE_CHIP_GAP * ui)))
	_chips_box.add_theme_constant_override("v_separation", int(round(BASE_CHIP_GAP * ui)))
	for chip_node: Node in _chips_box.get_children():
		if chip_node is Button:
			var chip := chip_node as Button
			chip.custom_minimum_size = Vector2(0.0, BASE_CHIP_HEIGHT * ui)
			chip.add_theme_font_size_override("font_size", maxi(roundi(float(BASE_CHIP_FONT_SIZE) * ui), 1))
	for s: StyleBoxFlat in [_chip_normal_style, _chip_hover_style, _chip_pressed_style]:
		s.content_margin_left = BASE_CHIP_PAD_X * ui
		s.content_margin_right = BASE_CHIP_PAD_X * ui
		s.set_corner_radius_all(int(round(BASE_CHIP_RADIUS * ui)))


func _apply_colors() -> void:
	if _theme == null or _panel_style == null:
		return
	var ink := _theme.color(KoharuTheme.TOKEN_INK)
	var line := _theme.color(KoharuTheme.TOKEN_LINE)
	var surface := _theme.color(KoharuTheme.TOKEN_SURFACE)
	var accent := _theme.color(KoharuTheme.TOKEN_ACCENT)

	_panel_style.bg_color = surface
	_panel_style.border_color = line
	_input_normal_style.bg_color = KoharuUiKit.with_alpha(ink, INPUT_BG_ALPHA)
	_input_normal_style.border_color = line
	_input_focus_style.bg_color = KoharuUiKit.with_alpha(accent, 0.0)
	_input_focus_style.border_color = accent
	_input_edit.add_theme_font_override("font", KoharuUiKit.handwriting_font(_font_names))
	_input_edit.add_theme_color_override("font_color", ink)
	_input_edit.add_theme_color_override("font_placeholder_color", KoharuUiKit.with_alpha(ink, PLACEHOLDER_ALPHA))
	_input_edit.add_theme_color_override("caret_color", accent)
	_input_edit.add_theme_color_override("selection_color", KoharuUiKit.with_alpha(accent, SELECTION_ALPHA))
	_input_edit.add_theme_color_override("font_selected_color", ink)
	_input_edit.placeholder_text = str(_copy.get("placeholder", ""))

	_empty_title.add_theme_color_override("font_color", ink)
	_empty_hint.add_theme_color_override("font_color", KoharuUiKit.with_alpha(ink, MUTED_ALPHA))
	_bottom_label.add_theme_color_override("font_color", KoharuUiKit.with_alpha(ink, HINT_ALPHA))
	_retry_button.add_theme_color_override("font_color", ink)
	_chip_normal_style.bg_color = KoharuUiKit.with_alpha(ink, 0.05)
	_chip_normal_style.border_color = line
	_chip_hover_style.bg_color = KoharuUiKit.with_alpha(accent, 0.14)
	_chip_hover_style.border_color = accent
	_chip_pressed_style.bg_color = KoharuUiKit.with_alpha(accent, 0.24)
	_chip_pressed_style.border_color = accent
	_refresh_cursor_highlight()


func _refresh_cursor_highlight() -> void:
	for i: int in range(_row_buttons.size()):
		_row_buttons[i].add_theme_stylebox_override("normal", _row_cursor_styles[i] if (i == _cursor and _nav_mode) else _row_normal_styles[i])
		_row_buttons[i].queue_redraw()


func _clear_candidates() -> void:
	if _rows_box != null:
		for child: Node in _rows_box.get_children():
			_rows_box.remove_child(child)
			child.queue_free()
	if _chips_box != null:
		for chip: Node in _chips_box.get_children():
			_chips_box.remove_child(chip)
			chip.queue_free()
	_row_buttons.clear()
	_row_normal_styles.clear()
	_row_cursor_styles.clear()
	_entries.clear()
	if _empty_box != null:
		_empty_box.visible = false
	_cursor = -1
	_nav_mode = false


func _refresh_size() -> void:
	if _layout != null:
		size = get_combined_minimum_size()


func _capture_focus_outside_card() -> void:
	if not is_inside_tree() or get_viewport() == null:
		return
	var owner := get_viewport().gui_get_focus_owner()
	if owner != null and owner != _input_edit and not is_ancestor_of(owner):
		_previous_focus = owner


func _on_text_submitted(text: String) -> void:
	if _input_edit != null and _input_edit.has_ime_text():
		return
	var trimmed := text.strip_edges()
	if trimmed.is_empty():
		return
	_nav_mode = false
	search_requested.emit(trimmed)


func _on_text_changed(_new_text: String) -> void:
	_nav_mode = false


func _on_suggestion_pressed(word: String) -> void:
	_input_edit.text = word
	_input_edit.caret_column = word.length()
	_nav_mode = false
	_input_edit.grab_focus()
	search_requested.emit(word)


func _on_retry_pressed() -> void:
	if _input_edit == null:
		return
	_nav_mode = false
	_input_edit.grab_focus()
	if not _input_edit.text.is_empty():
		_input_edit.select_all()
