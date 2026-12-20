@tool
class_name KoharuCharacterPackLoader
extends RefCounted

## 解析角色资源包：本机用户数据目录有合法覆盖包就用它，否则回退内置占位包。
##
## 正式模型不进公开仓库，放这里即可生效：
##   `<EditorPaths.get_data_dir()>/koharu/character_pack/character_pack.tres`
## （场景等资源放在同一目录，由 `.tres` 相对引用）。

const BUNDLED_PACK_PATH := "res://character_packs/placeholder/character_pack.tres"
const LOCAL_DIR := "koharu"
const LOCAL_PACK_DIR := "character_pack"
const LOCAL_PACK_FILE := "character_pack.tres"


static func local_pack_dir(editor_data_dir: String) -> String:
	return editor_data_dir.path_join(LOCAL_DIR).path_join(LOCAL_PACK_DIR)


static func local_pack_path(editor_data_dir: String) -> String:
	return local_pack_dir(editor_data_dir).path_join(LOCAL_PACK_FILE)


## 返回可用角色包；本地包缺失/无效时回退内置占位包。
static func resolve(editor_data_dir: String) -> KoharuCharacterPack:
	var local_path := local_pack_path(editor_data_dir)
	if FileAccess.file_exists(local_path):
		var local_pack := _try_load(local_path)
		if local_pack != null:
			var errors := local_pack.validate()
			if errors.is_empty():
				return local_pack
			push_warning("Koharu: 本地角色资源包不符合契约，回退到内置占位角色：%s（%s）" % [local_path, "；".join(errors)])
		else:
			push_warning("Koharu: 本地角色资源包无法读取，回退到内置占位角色：%s" % local_path)
	return load_bundled()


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
