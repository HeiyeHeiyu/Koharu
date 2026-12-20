@tool
class_name KoharuCharacterPackLoader
extends RefCounted

## 解析角色资源包：本机用户数据目录有合法覆盖包就用它，否则回退内置占位包。
##
## 正式模型不进公开仓库，放这里即可生效：
##   `<EditorPaths.get_data_dir()>/koharu/character_pack/character_pack.tres`
## （场景等资源放在同一目录，由 `.tres` 相对引用）。

const BUNDLED_PACK_PATH := "res://character_packs/placeholder/character_pack.tres"
## 本机项目内覆盖包（留在用户自己的工程目录，进 Godot 导入管线，可放 glb 等模型；本项目 .gitignore 忽略该目录）。
const PROJECT_LOCAL_PACK_PATH := "res://character_packs/koharu/character_pack.tres"
## 用户数据目录覆盖包（`EditorPaths.get_data_dir()/koharu/character_pack/`）。
const LOCAL_DIR := "koharu"
const LOCAL_PACK_DIR := "character_pack"
const LOCAL_PACK_FILE := "character_pack.tres"


static func local_pack_dir(editor_data_dir: String) -> String:
	return editor_data_dir.path_join(LOCAL_DIR).path_join(LOCAL_PACK_DIR)


static func local_pack_path(editor_data_dir: String) -> String:
	return local_pack_dir(editor_data_dir).path_join(LOCAL_PACK_FILE)


## 返回可用角色包：项目内本机覆盖包 → 用户数据目录覆盖包 → 内置占位包。
static func resolve(editor_data_dir: String, project_pack_path: String = PROJECT_LOCAL_PACK_PATH) -> KoharuCharacterPack:
	for candidate: String in [project_pack_path, local_pack_path(editor_data_dir)]:
		var local_pack := _load_override(candidate)
		if local_pack != null:
			return local_pack
	return load_bundled()


static func _load_override(path: String) -> KoharuCharacterPack:
	if path.is_empty() or not FileAccess.file_exists(path):
		return null
	var pack := _try_load(path)
	if pack == null:
		push_warning("Koharu: 本地角色资源包无法读取，回退：%s" % path)
		return null
	var errors := pack.validate()
	if errors.is_empty():
		return pack
	push_warning("Koharu: 本地角色资源包不符合契约，回退：%s（%s）" % [path, "；".join(errors)])
	return null


static func load_bundled() -> KoharuCharacterPack:
	var packed := _try_load(BUNDLED_PACK_PATH)
	if packed != null and packed.validate().is_empty():
		return packed
	push_error("Koharu: 内置占位角色资源包缺失或不符合契约：%s" % BUNDLED_PACK_PATH)
	return null


static func _try_load(path: String) -> KoharuCharacterPack:
	if not FileAccess.file_exists(path):
		return null
	var resource: Resource = ResourceLoader.load(path)
	if resource is KoharuCharacterPack:
		return resource as KoharuCharacterPack
	return null
