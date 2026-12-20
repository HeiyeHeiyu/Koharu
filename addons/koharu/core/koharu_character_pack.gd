@tool
class_name KoharuCharacterPack
extends Resource

## 角色资源包契约（CharacterPack）。
##
## 插件只依赖这些字段，不关心模型长什么样：换角色只需提供一份满足契约的
## pack 资源（公开仓库内置 `character_packs/placeholder/` 占位包；正式模型
## 放本机用户数据目录即可覆盖，见 [KoharuCharacterPackLoader]）。

## 展示名（仅用于日志/调试）。
@export var display_name: String = ""

## 角色场景（3D 根节点；可带 `apply_theme(theme)` 以跟随编辑器主题 token）。
@export var scene: PackedScene

## 展示尺寸 = `subviewport_size * display_scale`（缩放只作用于 TextureRect，不缩放角色/Skeleton3D）。
@export var display_scale: float = 0.625

## SubViewport 分辨率（建议 256×256 或 512×512）。
@export var subviewport_size: Vector2i = Vector2i(256, 256)

## MSAA 档位：2（2×）或 4（4×）。SubViewport 不继承根视口抗锯齿，必须单独设。
@export var msaa_level: int = 2

## 独立相机：`fov`、`position`、`look_at`、`cull_mask`（只渲染角色所在层）。
@export var camera_3d: Dictionary = {
	"fov": 32.0,
	"position": Vector3(0.0, 0.98, 3.5),
	"look_at": Vector3(0.0, 0.94, 0.0),
	"cull_mask": 2,
}

## 光照预设：方向光/环境光从主题 `base_color` 低强度派生的参数；`tonemap` 必须为 `linear`（关闭 tonemap）。
@export var lighting_preset: Dictionary = {
	"key_energy": 1.0,
	"key_tint": 0.72,
	"key_rotation_deg": Vector3(-32.0, 28.0, 0.0),
	"ambient_energy": 0.25,
	"ambient_tint": 0.85,
	"tonemap": "linear",
}

## 主题 token 覆盖（键必须是 `koharu_` 前缀的已知 token，值为 Color）。
@export var theme_token_overrides: Dictionary = {}

## 状态 → 更新模式与帧率预算；idle 10–15fps 低帧、react 全帧、hidden 停渲染。
@export var update_state_map: Dictionary = KoharuUpdateStateMachine.default_map()

const _SUBVIEWPORT_MIN := 64
const _SUBVIEWPORT_MAX := 1024
const _VALID_MSAA_LEVELS := [2, 4]
const _VALID_TONEMAPS := ["linear"]


## 校验契约；空数组表示满足契约。
func validate() -> PackedStringArray:
	var errors := PackedStringArray()
	errors.append_array(_validate_scene())
	if subviewport_size.x < _SUBVIEWPORT_MIN or subviewport_size.y < _SUBVIEWPORT_MIN \
			or subviewport_size.x > _SUBVIEWPORT_MAX or subviewport_size.y > _SUBVIEWPORT_MAX:
		errors.append("subviewport_size 每边需在 %d–%d 之间，当前 %s" % [_SUBVIEWPORT_MIN, _SUBVIEWPORT_MAX, str(subviewport_size)])
	if not (msaa_level in _VALID_MSAA_LEVELS):
		errors.append("msaa_level 只能是 2 或 4，当前 %d" % msaa_level)
	if display_scale <= 0.0 or display_scale > 4.0:
		errors.append("display_scale 需在 (0, 4] 之间，当前 %.3f" % display_scale)
	errors.append_array(_validate_camera())
	errors.append_array(_validate_lighting())
	errors.append_array(_validate_token_overrides())
	errors.append_array(KoharuUpdateStateMachine.validate_state_map(update_state_map))
	return errors


func is_valid() -> bool:
	return validate().is_empty()


func _validate_scene() -> PackedStringArray:
	var errors := PackedStringArray()
	if scene == null:
		errors.append("缺少角色场景（scene）")
		return errors
	var state := scene.get_state()
	if state == null or state.get_node_count() == 0:
		errors.append("角色场景为空（scene）")
		return errors
	var root_type := state.get_node_type(0)
	if root_type != "Node3D" and not ClassDB.is_parent_class(root_type, "Node3D"):
		errors.append("角色场景根节点必须是 Node3D，当前 %s" % root_type)
	return errors


func _validate_camera() -> PackedStringArray:
	var errors := PackedStringArray()
	if not camera_3d.has("fov") or not _is_number(camera_3d["fov"]) \
			or float(camera_3d["fov"]) <= 1.0 or float(camera_3d["fov"]) >= 179.0:
		errors.append("camera_3d.fov 需在 (1, 179) 之间")
	if not camera_3d.has("position") or not camera_3d["position"] is Vector3:
		errors.append("camera_3d.position 必须是 Vector3")
	if not camera_3d.has("look_at") or not camera_3d["look_at"] is Vector3:
		errors.append("camera_3d.look_at 必须是 Vector3")
	if camera_3d.get("position") is Vector3 and camera_3d.get("look_at") is Vector3:
		if (camera_3d["position"] as Vector3).is_equal_approx(camera_3d["look_at"] as Vector3):
			errors.append("camera_3d.position 与 look_at 不能重合")
	var mask: Variant = camera_3d.get("cull_mask")
	if not _is_number(mask) or int(mask) < 1:
		errors.append("camera_3d.cull_mask 必须是非零层掩码")
	return errors


func _validate_lighting() -> PackedStringArray:
	var errors := PackedStringArray()
	if not _is_number(lighting_preset.get("key_energy")) \
			or float(lighting_preset["key_energy"]) < 0.0 or float(lighting_preset["key_energy"]) > 4.0:
		errors.append("lighting_preset.key_energy 需在 0–4 之间")
	if not _is_number(lighting_preset.get("ambient_energy")) \
			or float(lighting_preset["ambient_energy"]) < 0.0 or float(lighting_preset["ambient_energy"]) > 4.0:
		errors.append("lighting_preset.ambient_energy 需在 0–4 之间")
	for tint_key: String in ["key_tint", "ambient_tint"]:
		if not _is_number(lighting_preset.get(tint_key)) \
				or float(lighting_preset[tint_key]) < 0.0 or float(lighting_preset[tint_key]) > 1.0:
			errors.append("lighting_preset.%s 需在 0–1 之间" % tint_key)
	if not lighting_preset.get("key_rotation_deg") is Vector3:
		errors.append("lighting_preset.key_rotation_deg 必须是 Vector3")
	if not (lighting_preset.get("tonemap") in _VALID_TONEMAPS):
		errors.append("lighting_preset.tonemap 必须为 linear（SubViewport 内关闭 tonemap）")
	return errors


func _validate_token_overrides() -> PackedStringArray:
	var errors := PackedStringArray()
	for key: Variant in theme_token_overrides:
		if not key is String:
			errors.append("theme_token_overrides 的键必须是字符串")
			continue
		if not (key as String).begins_with(KoharuTheme.PREFIX):
			errors.append("theme_token_overrides 的键必须以 %s 开头：%s" % [KoharuTheme.PREFIX, key])
			continue
		if not KoharuTheme.is_known_token(key):
			errors.append("theme_token_overrides 含未知 token：%s" % key)
			continue
		if not theme_token_overrides[key] is Color:
			errors.append("theme_token_overrides['%s'] 必须是 Color" % key)
	return errors


static func _is_number(value: Variant) -> bool:
	return value is int or value is float
