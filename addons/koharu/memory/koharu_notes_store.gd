@tool
class_name KoharuNotesStore
extends RefCounted

## 记忆锚点本地存档（纯逻辑，不依赖 EditorPlugin / 场景树）。
##
## 路径固定为 `EditorPaths.get_data_dir()/koharu/notes.json`（用户数据目录，不写项目目录、
## 不上传）。文件结构按 `protocol/koharu.schema.json` 的 `notes_file`（v2，`{version: 2, records}`）；
## 读取时兼容 v1 旧记录（无 `version` / `type`，按 `memory_anchor` 补 `type`），写回时升级为 v2 并
## 先把旧文件备份成 `notes.json.bak`。写入走同目录临时文件 → `rename_absolute` 原子替换；
## 写失败只 `push_warning`，不打断编辑器。同一项目里同一条记忆（锚点 + 主题 + 节拍全等）不重复写入。

const NOTES_DIR := "koharu"
const NOTES_FILENAME := "notes.json"
const BACKUP_FILENAME := "notes.json.bak"
const TEMP_FILENAME := "notes.json.tmp"
const SCHEMA_VERSION := 2
const MEMORY_ANCHOR_TYPE := "memory_anchor"
const JSON_INDENT := "  "

var _notes_dir: String
var _notes_path: String


func _init(data_dir: String) -> void:
	_notes_dir = data_dir.path_join(NOTES_DIR)
	_notes_path = notes_path_for(data_dir)


## `notes.json` 的固定路径（供设置窗口展示存档位置）。
static func notes_path_for(data_dir: String) -> String:
	return data_dir.path_join(NOTES_DIR).path_join(NOTES_FILENAME)


## 当前项目上下文：`{name, path}`（name 缺失时退到项目目录名；path 去掉末尾分隔符）。
static func project_context(project_name: String = "", project_path: String = "") -> Dictionary:
	var raw_path := project_path if not project_path.is_empty() else ProjectSettings.globalize_path("res://")
	var path := _normalize_path(raw_path)
	var name := project_name
	if name.is_empty() and not project_path.is_empty() and not path.is_empty():
		name = path.get_file()
	if name.is_empty():
		name = str(ProjectSettings.get_setting("application/config/name", ""))
	if name.is_empty() and not path.is_empty():
		name = path.get_file()
	var context := {"name": name}
	if not path.is_empty():
		context["path"] = path
	return context


## 当前 notes.json 里的全部记录（v1 旧记录读时补 `type: "memory_anchor"`；缺文件返回空数组）。
func records() -> Array[Dictionary]:
	return _load_document()["records"]


## 属于 `project` 的记录条数（按项目名 + 路径标识过滤；记录缺路径时只比项目名）。
func count_for_project(project: Dictionary) -> int:
	var count := 0
	for record: Dictionary in records():
		if _same_project(record.get("project", {}), project):
			count += 1
	return count


## 追加一条记忆锚点并原子落盘；同一项目里同一条（锚点 + 主题 + 节拍全等）已存在时直接返回原记录、不重复写。
## 写失败返回空字典（调用方据此不切到「已记下」）。
func add_memory_anchor(
		anchor: Dictionary,
		theme_id: String,
		beats: Array,
		project: Dictionary) -> Dictionary:
	var anchor_snapshot: Dictionary = anchor.duplicate(true)
	var beats_snapshot: Array = []
	for beat: Variant in beats:
		if beat is Dictionary:
			beats_snapshot.append((beat as Dictionary).duplicate(true))
	var loaded := _load_document()
	var stored: Array = loaded["records"]
	for existing: Variant in stored:
		if existing is Dictionary and _is_same_memory_anchor(existing, anchor_snapshot, theme_id, beats_snapshot, project):
			return (existing as Dictionary).duplicate(true)

	var record := {
		"id": _generate_record_id(),
		"type": MEMORY_ANCHOR_TYPE,
		"anchor": anchor_snapshot,
		"created_at": _now_iso8601_utc(),
		"project": project.duplicate(true),
	}
	if not theme_id.is_empty():
		record["theme"] = theme_id
	if not beats_snapshot.is_empty():
		record["beats"] = beats_snapshot
	stored.append(record)
	if not _save_records(stored, bool(loaded["needs_backup"])):
		return {}
	return record.duplicate(true)


# ---------------------------------------------------------------- file io

## 读文件并归一化：`{ records: Array[Dictionary], needs_backup: bool }`。
## 旧版（无 version: 2）或损坏的文件标记 needs_backup，首次写回前先备份原文件。
func _load_document() -> Dictionary:
	var result := {"records": [] as Array[Dictionary], "needs_backup": false}
	if not FileAccess.file_exists(_notes_path):
		return result
	var text := FileAccess.get_file_as_string(_notes_path)
	if text.strip_edges().is_empty():
		result["needs_backup"] = true
		return result
	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary:
		push_warning("KoharuNotesStore: notes.json 不是合法 JSON 对象，按空记录处理：%s" % _notes_path)
		result["needs_backup"] = true
		return result
	var document: Dictionary = parsed
	var raw_records: Variant = document.get("records")
	if not raw_records is Array:
		push_warning("KoharuNotesStore: notes.json 缺少 records 数组：%s" % _notes_path)
		result["needs_backup"] = true
		return result
	var normalized: Array[Dictionary] = []
	for raw: Variant in raw_records:
		if not raw is Dictionary:
			continue
		var normalized_raw: Variant = _normalize_numbers((raw as Dictionary).duplicate(true))
		if not normalized_raw is Dictionary:
			continue
		var record: Dictionary = normalized_raw
		if str(record.get("type", "")).is_empty():
			record["type"] = MEMORY_ANCHOR_TYPE
		normalized.append(record)
	result["records"] = normalized
	result["needs_backup"] = int(document.get("version", 0)) != SCHEMA_VERSION
	return result


func _save_records(records: Array, needs_backup: bool) -> bool:
	var dir_error := DirAccess.make_dir_recursive_absolute(_notes_dir)
	if dir_error != OK and dir_error != ERR_ALREADY_EXISTS:
		push_warning("KoharuNotesStore: 无法创建存档目录 %s（%s）" % [_notes_dir, error_string(dir_error)])
		return false
	if needs_backup and FileAccess.file_exists(_notes_path):
		var backup_error := DirAccess.copy_absolute(_notes_path, _notes_dir.path_join(BACKUP_FILENAME))
		if backup_error != OK:
			push_warning("KoharuNotesStore: 无法备份旧 notes.json（%s），已取消写入" % error_string(backup_error))
			return false
	var temp_path := _notes_dir.path_join(TEMP_FILENAME)
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		push_warning("KoharuNotesStore: 无法写临时存档 %s（%s）" % [temp_path, error_string(FileAccess.get_open_error())])
		return false
	file.store_string(JSON.stringify({"version": SCHEMA_VERSION, "records": records}, JSON_INDENT))
	file.flush()
	file.close()
	var rename_error := DirAccess.rename_absolute(temp_path, _notes_path)
	if rename_error != OK:
		DirAccess.remove_absolute(temp_path)
		push_warning("KoharuNotesStore: 无法替换 notes.json（%s）" % error_string(rename_error))
		return false
	return true


# ---------------------------------------------------------------- helpers

static func _normalize_path(path: String) -> String:
	var normalized := path.replace("\\", "/")
	while normalized.length() > 1 and normalized.ends_with("/"):
		normalized = normalized.left(normalized.length() - 1)
	return normalized


static func _same_project(a: Variant, b: Variant) -> bool:
	if not a is Dictionary or not b is Dictionary:
		return false
	var left: Dictionary = a
	var right: Dictionary = b
	if str(left.get("name", "")) != str(right.get("name", "")):
		return false
	var left_path := _normalize_path(str(left.get("path", "")))
	var right_path := _normalize_path(str(right.get("path", "")))
	if not left_path.is_empty() and not right_path.is_empty():
		return left_path == right_path
	return true


static func _is_same_memory_anchor(
		existing: Dictionary,
		anchor: Dictionary,
		theme_id: String,
		beats: Array,
		project: Dictionary) -> bool:
	if str(existing.get("type", "")) != MEMORY_ANCHOR_TYPE:
		return false
	if str(existing.get("theme", "")) != theme_id:
		return false
	if not _same_project(existing.get("project", {}), project):
		return false
	if existing.get("anchor", {}) != anchor:
		return false
	return existing.get("beats", []) == beats


static func _normalize_numbers(value: Variant) -> Variant:
	if value is float:
		var number: float = value
		if is_finite(number) and number == floorf(number) and absf(number) < 9007199254740992.0:
			return int(number)
		return number
	if value is Dictionary:
		var normalized_dict := {}
		for key: Variant in (value as Dictionary):
			normalized_dict[key] = _normalize_numbers((value as Dictionary)[key])
		return normalized_dict
	if value is Array:
		var normalized_array := []
		for item: Variant in (value as Array):
			normalized_array.append(_normalize_numbers(item))
		return normalized_array
	return value


static func _generate_record_id() -> String:
	var millis := int(Time.get_unix_time_from_system() * 1000.0)
	var random_part := randi() & 0xFFFFFF
	return "%d-%06x" % [millis, random_part]


static func _now_iso8601_utc() -> String:
	return Time.get_datetime_string_from_system(true) + "Z"
