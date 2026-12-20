@tool
class_name KoharuCorner
extends TextureRect

## 编辑器角落的角色宿主（Control 层）。
##
## 结构：`TextureRect`（本节点，右下角锚定、`mouse_filter = IGNORE`、
## `focus_mode = NONE`）→ `SubViewport`（[KoharuCharacterStage]），外加一行
## 贴着角色左侧的手写第一拍短句（[member _first_beat_note]，同样鼠标穿透）。
## 负责：按角色包配置展示尺寸、应用主题 token、驱动更新频率状态机
## （idle 低帧 / react 全帧 / hidden 停渲染）、第一拍呈现、`_process` 兜底修正
## 被重置的 `render_target_update_mode`。

const CORNER_MARGIN := 10.0
const IDLE_ANIMATION := &"idle"
const REACT_ANIMATION := &"react"

const FIRST_BEAT_NOTE_NAME := "KoharuFirstBeatNote"
const FIRST_BEAT_FONT_SIZE := 18
const FIRST_BEAT_OUTLINE_SIZE := 4
const FIRST_BEAT_DOT_SIZE := 8.0
const FIRST_BEAT_NOTE_SEPARATION := 7
const FIRST_BEAT_NOTE_GAP := 8.0
const FIRST_BEAT_NOTE_TOP := 20.0
const FIRST_BEAT_NOTE_PADDING := 8.0
const FIRST_BEAT_NOTE_VERTICAL_PADDING := 4.0
const FIRST_BEAT_NOTE_MIN_HEIGHT := 20.0
## 手写体默认列表（LXGW WenKai → 离线退 KaiTi）；实际取值可由内容数据 `first_beat.font_names` 覆盖。
const HANDWRITING_FONT_NAMES := ["LXGW WenKai", "霞鹜文楷", "KaiTi", "STKaiti", "Kaiti SC"]

var _pack: KoharuCharacterPack
var _stage: KoharuCharacterStage
var _machine: KoharuUpdateStateMachine

var _anim_player: AnimationPlayer
var _idle_animation: StringName = IDLE_ANIMATION
var _react_animation: StringName = &""
var _has_react_clip: bool = false
var _current_animation: StringName = &""
var _idle_length: float = 0.0
var _react_length: float = 0.0
var _anim_time: float = 0.0
var _react_time: float = 0.0

var _first_beat_note: HBoxContainer
var _first_beat_label: Label
var _first_beat_dot: Panel
var _first_beat_dot_style: StyleBoxFlat
var _first_beat_shown: bool = false
var _new_error_marker_shown: bool = false
var _ui_scale: float = 1.0
var _handwriting_font_names: PackedStringArray = PackedStringArray(HANDWRITING_FONT_NAMES)


## 只在节点已加入场景树后调用（插件先 `add_child` 再 `setup`）。
## `first_beat_font_names` 非空时覆盖默认手写体列表（来自内容数据，可替换）；
## `ui_scale` 让角色展示尺寸与角落短句一起等比放大（跟随编辑器显示缩放 × 档位，默认 1.0）。
func setup(
		pack: KoharuCharacterPack,
		theme: KoharuTheme,
		first_beat_font_names: PackedStringArray = PackedStringArray(),
		ui_scale: float = 1.0) -> void:
	_pack = pack
	_ui_scale = maxf(ui_scale, 0.1)
	if not first_beat_font_names.is_empty():
		_handwriting_font_names = first_beat_font_names
	name = "KoharuCorner"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_apply_corner_layout(pack)

	_stage = KoharuCharacterStage.new()
	add_child(_stage)
	_stage.setup(pack, theme)
	texture = _stage.get_texture()

	_machine = KoharuUpdateStateMachine.new(pack.update_state_map)
	_build_first_beat_note()
	_bind_idle_animation()
	apply_theme(theme)
	_publish_state()


func get_stage() -> KoharuCharacterStage:
	return _stage


func get_state() -> String:
	return _machine.state() if _machine != null else ""


func is_hidden() -> bool:
	return _machine != null and not _machine.is_visible()


func is_first_beat_visible() -> bool:
	return _first_beat_note != null and _first_beat_note.is_visible_in_tree()


func first_beat_text() -> String:
	return _first_beat_label.text if _first_beat_label != null else ""


func apply_theme(theme: KoharuTheme) -> void:
	if theme == null:
		return
	modulate = theme.character_modulate()
	if _stage != null and is_instance_valid(_stage):
		_stage.apply_theme(theme)
	_apply_note_theme(theme)


func set_hidden(hidden: bool) -> void:
	if _machine == null:
		return
	_machine.set_hidden(hidden)
	_publish_state()


func react(duration: float = KoharuUpdateStateMachine.REACT_DURATION) -> void:
	if _machine == null:
		return
	_machine.start_react(duration)
	if _machine.is_reacting() and _anim_player != null and _has_react_clip:
		_react_time = 0.0
		_select_animation(_react_animation, 0.0)
	_publish_state()


## 第一拍：轻动一下 + 角落露出这一行手写短句（不展开完整图示）。
func present_first_beat(text: String, duration: float = KoharuUpdateStateMachine.REACT_DURATION) -> void:
	if _machine == null or is_hidden():
		return
	set_corner_message(text)
	react(duration)


## 在角落显示一行手写短句（不触发轻动）：用于收起后的「我在这儿，需要再叫我。」。
func set_corner_message(text: String) -> void:
	if _first_beat_label == null:
		return
	_new_error_marker_shown = false
	_show_note(text)


## 图示展开期间来了新报错：在角落露出「有新报错」小标记（不触发轻动，隐藏时直接丢弃）。
func show_new_error_marker(text: String) -> void:
	if _first_beat_label == null or is_hidden():
		return
	_new_error_marker_shown = true
	_show_note(text)


func _show_note(text: String) -> void:
	_first_beat_shown = true
	_first_beat_label.text = text
	_layout_first_beat_note()
	_apply_first_beat_visibility()


func clear_new_error_marker() -> void:
	if not _new_error_marker_shown:
		return
	_new_error_marker_shown = false
	_first_beat_shown = false
	_apply_first_beat_visibility()


func is_new_error_marker_visible() -> bool:
	return _new_error_marker_shown and _first_beat_note != null and _first_beat_note.is_visible_in_tree()


## 清掉角落当前短句（展开图示时把位置让给图示）。
func clear_corner_message() -> void:
	_new_error_marker_shown = false
	_first_beat_shown = false
	_apply_first_beat_visibility()


func tick(delta: float) -> void:
	if _machine == null or _stage == null or not is_instance_valid(_stage):
		return
	if _machine.is_reacting():
		_machine.advance(delta)
	_sync_animation_to_state()
	var ticks := _machine.consume_frame(delta)
	if ticks > 0:
		_advance_animation(ticks, delta)
	_publish_state()


func _process(delta: float) -> void:
	tick(delta)


func _exit_tree() -> void:
	if _stage != null and is_instance_valid(_stage):
		_stage.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if _first_beat_note != null:
		_first_beat_note.visible = false


func _apply_corner_layout(pack: KoharuCharacterPack) -> void:
	var display_size := Vector2(pack.subviewport_size) * pack.display_scale * _ui_scale
	custom_minimum_size = display_size
	anchor_left = 1.0
	anchor_right = 1.0
	anchor_top = 1.0
	anchor_bottom = 1.0
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	offset_left = -display_size.x - CORNER_MARGIN
	offset_top = -display_size.y - CORNER_MARGIN
	offset_right = -CORNER_MARGIN
	offset_bottom = -CORNER_MARGIN


func _build_first_beat_note() -> void:
	_first_beat_dot_style = StyleBoxFlat.new()
	_first_beat_dot = Panel.new()
	_first_beat_dot.name = "Dot"
	_first_beat_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_first_beat_dot.focus_mode = Control.FOCUS_NONE
	_first_beat_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_first_beat_dot.add_theme_stylebox_override("panel", _first_beat_dot_style)

	_first_beat_label = Label.new()
	_first_beat_label.name = "Text"
	_first_beat_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_first_beat_label.focus_mode = Control.FOCUS_NONE
	_first_beat_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_first_beat_label.text = ""
	_first_beat_label.add_theme_font_override("font", _make_handwriting_font(_handwriting_font_names))

	_first_beat_note = HBoxContainer.new()
	_first_beat_note.name = FIRST_BEAT_NOTE_NAME
	_first_beat_note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_first_beat_note.focus_mode = Control.FOCUS_NONE
	_first_beat_note.visible = false
	_first_beat_note.add_child(_first_beat_dot)
	_first_beat_note.add_child(_first_beat_label)
	add_child(_first_beat_note)
	_apply_note_scale()


## 调整整体视觉缩放（编辑器显示缩放 × 档位变化时由插件调用）：角色与短句一起等比缩放。
func set_ui_scale(factor: float) -> void:
	var safe := maxf(factor, 0.1)
	if _first_beat_note != null and is_equal_approx(safe, _ui_scale):
		return
	_ui_scale = safe
	if _pack != null:
		_apply_corner_layout(_pack)
	_apply_note_scale()


## 把角落短句的字号、描边、圆点与间距按 `_ui_scale` 缩放后重新布局。
func _apply_note_scale() -> void:
	if _first_beat_note == null or _first_beat_label == null or _first_beat_dot == null:
		return
	var dot_size := FIRST_BEAT_DOT_SIZE * _ui_scale
	_first_beat_dot_style.set_corner_radius_all(int(round(dot_size / 2.0)))
	_first_beat_dot.custom_minimum_size = Vector2(dot_size, dot_size)
	_first_beat_label.add_theme_font_size_override("font_size", maxi(int(round(float(FIRST_BEAT_FONT_SIZE) * _ui_scale)), 1))
	_first_beat_label.add_theme_constant_override("outline_size", maxi(int(round(FIRST_BEAT_OUTLINE_SIZE * _ui_scale)), 1))
	_first_beat_note.add_theme_constant_override("separation", int(round(FIRST_BEAT_NOTE_SEPARATION * _ui_scale)))
	_layout_first_beat_note()


static func _make_handwriting_font(font_names: PackedStringArray) -> SystemFont:
	var font := SystemFont.new()
	font.font_names = font_names
	font.allow_system_fallback = true
	return font


func _apply_note_theme(theme: KoharuTheme) -> void:
	if _first_beat_note == null:
		return
	_first_beat_label.add_theme_color_override("font_color", theme.color(KoharuTheme.TOKEN_INK))
	_first_beat_label.add_theme_color_override("font_outline_color", theme.color(KoharuTheme.TOKEN_SURFACE))
	_first_beat_dot_style.bg_color = theme.color(KoharuTheme.TOKEN_ACCENT)
	_layout_first_beat_note()


func _layout_first_beat_note() -> void:
	if _first_beat_note == null:
		return
	var font := _first_beat_label.get_theme_font("font")
	var font_size := _first_beat_label.get_theme_font_size("font_size")
	var text_size := Vector2.ZERO
	if font != null:
		text_size = font.get_string_size(_first_beat_label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var note_size := Vector2(
		text_size.x + (FIRST_BEAT_DOT_SIZE + float(FIRST_BEAT_NOTE_SEPARATION) + FIRST_BEAT_NOTE_PADDING) * _ui_scale,
		maxf(text_size.y, FIRST_BEAT_NOTE_MIN_HEIGHT * _ui_scale) + FIRST_BEAT_NOTE_VERTICAL_PADDING * _ui_scale)
	_first_beat_note.size = note_size
	_first_beat_note.position = Vector2(-note_size.x - FIRST_BEAT_NOTE_GAP * _ui_scale, FIRST_BEAT_NOTE_TOP * _ui_scale)


func _apply_first_beat_visibility() -> void:
	if _first_beat_note == null:
		return
	var should_show := _first_beat_shown and visible and _machine != null and _machine.is_visible()
	if _first_beat_note.visible != should_show:
		_first_beat_note.visible = should_show


func _bind_idle_animation() -> void:
	_anim_player = null
	_current_animation = &""
	_idle_length = 0.0
	_react_length = 0.0
	_anim_time = 0.0
	_react_time = 0.0
	if _stage == null or _stage.character == null:
		return
	_anim_player = _find_animation_player(_stage.character)
	if _anim_player == null:
		return
	_idle_animation = _pick_animation(_anim_player)
	if _idle_animation.is_empty():
		_anim_player = null
		return
	_idle_length = _anim_player.get_animation(_idle_animation).length
	_has_react_clip = _anim_player.has_animation(REACT_ANIMATION)
	_react_animation = REACT_ANIMATION if _has_react_clip else _idle_animation
	_react_length = _anim_player.get_animation(_react_animation).length
	# 播放器保持“已选中当前动画、不自行推进”：动画只由低帧/全帧时钟 seek 驱动。
	_select_animation(_idle_animation, 0.0)


func _select_animation(animation_name: StringName, at_time: float) -> void:
	if _anim_player == null or animation_name.is_empty():
		return
	_anim_player.play(animation_name)
	_anim_player.speed_scale = 0.0
	_anim_player.seek(at_time, true)
	_current_animation = animation_name


func _sync_animation_to_state() -> void:
	if _anim_player == null:
		return
	var use_react_clip := _machine.is_reacting() and _has_react_clip
	var desired: StringName = _react_animation if use_react_clip else _idle_animation
	if desired == _current_animation:
		return
	if use_react_clip:
		_react_time = 0.0
		_select_animation(desired, 0.0)
	else:
		_select_animation(desired, _anim_time)


static func _find_animation_player(root: Node) -> AnimationPlayer:
	if root is AnimationPlayer:
		return root as AnimationPlayer
	for node: Node in root.find_children("*", "AnimationPlayer", true, false):
		return node as AnimationPlayer
	return null


static func _pick_animation(player: AnimationPlayer) -> StringName:
	if player.has_animation(IDLE_ANIMATION):
		return IDLE_ANIMATION
	var names := player.get_animation_list()
	return names[0] if names.size() > 0 else &""


func _advance_animation(ticks: int, delta: float) -> void:
	if _anim_player == null:
		return
	var step := _machine.step_seconds(delta)
	if _machine.is_reacting() and _has_react_clip:
		_react_time = minf(_react_time + step * float(ticks), _react_length)
		_anim_player.seek(_react_time, true)
		return
	if _idle_length <= 0.0:
		return
	_anim_time = fposmod(_anim_time + step * float(ticks), _idle_length)
	_anim_player.seek(_anim_time, true)


func _publish_state() -> void:
	if _machine == null or _stage == null or not is_instance_valid(_stage):
		return
	var should_show := _machine.is_visible()
	if visible != should_show:
		visible = should_show
	_apply_first_beat_visibility()
	if _machine.should_repair(_stage.render_target_update_mode):
		_stage.render_target_update_mode = _machine.update_mode()
