@tool
class_name KoharuCharacterStage
extends SubViewport

## 角色 3D 舞台：透明 SubViewport + 独立 3D 世界 + 主题派生的光照/环境 + 角色场景。
##
## 只负责「怎么渲染角色」，不碰更新频率（状态机与 `render_target_update_mode`
## 都归 [KoharuCorner] 管）。已知坑的处理：
## - `transparent_bg = true`、`own_world_3d = true`、`scaling_3d_mode` 不用 FSR；
## - `msaa_3d` 单独按角色包设置（SubViewport 不继承根视口 MSAA）；
## - `Environment.tonemap_mode = TONE_MAPPER_LINEAR`（SubViewport 内不做 tonemap）；
## - 缩放只施加在 TextureRect 上，这里从不改角色根节点或 Skeleton3D 的 scale。

var character: Node3D
var camera: Camera3D
var key_light: DirectionalLight3D
var world_environment: WorldEnvironment

var _lighting_preset: Dictionary = {}


func setup(pack: KoharuCharacterPack, theme: KoharuTheme) -> void:
	name = "KoharuStage"
	transparent_bg = true
	own_world_3d = true
	size = pack.subviewport_size
	msaa_3d = _msaa_mode_for(pack.msaa_level)
	scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	gui_disable_input = true
	physics_object_picking = false

	_lighting_preset = (pack.lighting_preset as Dictionary).duplicate(true)
	_build_world_environment(theme)
	_build_key_light(theme, int(pack.camera_3d["cull_mask"]))
	_build_camera(pack.camera_3d)
	_instance_character(pack, theme)


func apply_theme(theme: KoharuTheme) -> void:
	if theme == null or _lighting_preset.is_empty():
		return
	_apply_environment_theme(theme)
	_apply_light_theme(theme)
	if character != null and character.has_method("apply_theme"):
		character.call("apply_theme", theme)


static func _msaa_mode_for(msaa_level: int) -> int:
	return Viewport.MSAA_4X if msaa_level >= 4 else Viewport.MSAA_2X


func _build_world_environment(theme: KoharuTheme) -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.glow_enabled = false
	env.fog_enabled = false
	env.ssao_enabled = false
	world_environment = WorldEnvironment.new()
	world_environment.name = "KoharuEnvironment"
	world_environment.environment = env
	add_child(world_environment)
	_apply_environment_theme(theme)


func _apply_environment_theme(theme: KoharuTheme) -> void:
	var env := world_environment.environment
	var ambient_mix := float(_lighting_preset["ambient_tint"])
	env.ambient_light_color = theme.base_color().lerp(Color.WHITE, ambient_mix)
	env.ambient_light_energy = float(_lighting_preset["ambient_energy"])


func _build_key_light(theme: KoharuTheme, character_layer_mask: int) -> void:
	key_light = DirectionalLight3D.new()
	key_light.name = "KoharuKeyLight"
	key_light.rotation_degrees = _lighting_preset["key_rotation_deg"]
	key_light.shadow_enabled = false
	# 角色几何体只放在相机 cull_mask 这一层，灯光必须在同一层才会照到角色。
	key_light.layers = character_layer_mask
	key_light.light_cull_mask = character_layer_mask
	add_child(key_light)
	_apply_light_theme(theme)


func _apply_light_theme(theme: KoharuTheme) -> void:
	var key_mix := float(_lighting_preset["key_tint"])
	key_light.light_color = theme.base_color().lerp(Color.WHITE, key_mix)
	key_light.light_energy = float(_lighting_preset["key_energy"])


func _build_camera(camera_config: Dictionary) -> void:
	camera = Camera3D.new()
	camera.name = "KoharuCamera"
	camera.fov = float(camera_config["fov"])
	camera.cull_mask = int(camera_config["cull_mask"])
	camera.current = true
	var position: Vector3 = camera_config["position"]
	var look_at_target: Vector3 = camera_config["look_at"]
	camera.transform = Transform3D(Basis.looking_at(look_at_target - position, Vector3.UP), position)
	add_child(camera)


func _instance_character(pack: KoharuCharacterPack, theme: KoharuTheme) -> void:
	var instance := pack.scene.instantiate()
	if not instance is Node3D:
		push_error("Koharu: 角色资源包的场景根节点必须是 Node3D")
		instance.free()
		return
	character = instance as Node3D
	character.name = "KoharuCharacter"
	add_child(character)
	_assign_character_layers(character, camera.cull_mask)
	if character.has_method("apply_theme"):
		character.call("apply_theme", theme)


func _assign_character_layers(node: Node, mask: int) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).layers = mask
	for child: Node in node.get_children():
		_assign_character_layers(child, mask)
