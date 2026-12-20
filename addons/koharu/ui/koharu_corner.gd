@tool
class_name KoharuCorner
extends TextureRect

## 编辑器角落的角色宿主（Control 层）。
##
## 结构：`TextureRect`（本节点，左下角锚定在右下角、`mouse_filter = IGNORE`、
## `focus_mode = NONE`）→ `SubViewport`（[KoharuCharacterStage]）。
## 只做四件事：按角色包配置展示尺寸、把主题 token 应用到角色、驱动更新频率
## 状态机（idle 低帧 / react 全帧 / hidden 停渲染）、在 `_process` 里兜底修正
## 被重置的 `render_target_update_mode`。

const CORNER_MARGIN := 10.0

var _pack: KoharuCharacterPack
var _theme: KoharuTheme
var _stage: KoharuCharacterStage
var _machine: KoharuUpdateStateMachine
var _anim_player: AnimationPlayer
var _anim_length: float = 0.0
var _anim_time: float = 0.0


## 只在节点已加入场景树后调用（插件先 `add_child` 再 `setup`）。
func setup(pack: KoharuCharacterPack, theme: KoharuTheme) -> void:
	_pack = pack
	_theme = theme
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
	_bind_idle_animation()
	apply_theme(theme)
	_publish_state()


func get_stage() -> KoharuCharacterStage:
	return _stage


func get_state() -> String:
	return _machine.state() if _machine != null else ""


func is_hidden() -> bool:
	return _machine != null and not _machine.is_visible()


func apply_theme(theme: KoharuTheme) -> void:
	if theme == null:
		return
	_theme = theme
	modulate = theme.character_modulate()
	if _stage != null and is_instance_valid(_stage):
		_stage.apply_theme(theme)


func set_hidden(hidden: bool) -> void:
	if _machine == null:
		return
	_machine.set_hidden(hidden)
	_publish_state()


func react(duration: float = KoharuUpdateStateMachine.REACT_DURATION) -> void:
	if _machine == null:
		return
	_machine.start_react(duration)
	_publish_state()


func tick(delta: float) -> void:
	if _machine == null or _stage == null or not is_instance_valid(_stage):
		return
	if _machine.is_reacting():
		_machine.advance(delta)
	var ticks := _machine.consume_frame(delta)
	if ticks > 0:
		_advance_animation(ticks, delta)
	_publish_state()


func _process(delta: float) -> void:
	tick(delta)


func _exit_tree() -> void:
	if _stage != null and is_instance_valid(_stage):
		_stage.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _apply_corner_layout(pack: KoharuCharacterPack) -> void:
	var display_size := Vector2(pack.subviewport_size) * pack.display_scale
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


func _bind_idle_animation() -> void:
	_anim_player = null
	_anim_length = 0.0
	_anim_time = 0.0
	if _stage == null or _stage.character == null:
		return
	_anim_player = _find_animation_player(_stage.character)
	if _anim_player == null:
		return
	var animation_name := _pick_animation(_anim_player)
	if animation_name.is_empty():
		_anim_player = null
		return
	_anim_length = _anim_player.get_animation(animation_name).length
	# 播放器保持“已选中 idle、不自行推进”：动画只由低帧/全帧时钟 seek 驱动。
	_anim_player.play(animation_name)
	_anim_player.speed_scale = 0.0
	if _anim_length > 0.0:
		_anim_player.seek(0.0, true)


static func _find_animation_player(root: Node) -> AnimationPlayer:
	if root is AnimationPlayer:
		return root as AnimationPlayer
	for node: Node in root.find_children("*", "AnimationPlayer", true, false):
		return node as AnimationPlayer
	return null


static func _pick_animation(player: AnimationPlayer) -> StringName:
	if player.has_animation(KoharuPlaceholder.IDLE_ANIMATION):
		return KoharuPlaceholder.IDLE_ANIMATION
	var names := player.get_animation_list()
	return names[0] if names.size() > 0 else &""


func _advance_animation(ticks: int, delta: float) -> void:
	if _anim_player == null or _anim_length <= 0.0:
		return
	var fps := _machine.max_fps()
	var step := delta if fps <= 0.0 else 1.0 / fps
	_anim_time = fposmod(_anim_time + step * float(ticks), _anim_length)
	_anim_player.seek(_anim_time, true)


func _publish_state() -> void:
	if _machine == null or _stage == null or not is_instance_valid(_stage):
		return
	var should_show := _machine.is_visible()
	if visible != should_show:
		visible = should_show
	var expected_mode := _machine.update_mode()
	if _stage.render_target_update_mode != expected_mode:
		_stage.render_target_update_mode = expected_mode
