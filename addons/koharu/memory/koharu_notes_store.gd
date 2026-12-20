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
## 对外接口：`load` / `save` / `add`（疑问与记忆锚点通用）/ `list_for_project`（当前项目、时间倒序），
## 以及 v1 沿用的 `records` / `count_for_project` / `add_memory_anchor`。

const NOTES_DIR := "koharu"
const NOTES_FILENAME := "notes.json"
const BACKUP_FILENAME := "notes.json.bak"
const TEMP_FILENAME := "notes.json.tmp"
const SCHEMA_VERSION := 2
const MEMORY_ANCHOR_TYPE := "memory_anchor"
const QUESTION_TYPE := "question"
const RECORD_TYPES := [MEMORY_ANCHOR_TYPE, QUESTION_TYPE]
const ANCHOR_TYPES := ["inspector", "script", "scene_tree", "resource", "error", "viewport", "other"]
const THEME_IDS := ["note", "comic", "contrast"]
const JSON_INDENT := "  "

static var _write_mutex: Mutex = Mutex.new()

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


## 读出 v2 文档（`{version: 2, records: [...]}`）：v1 旧记录读时补 `type: "memory_anchor"`；缺文件返回空记录。
func load() -> Dictionary:
	var loaded := _load_document()
	var records: Array[Dictionary] = []
	for record: Dictionary in loaded["records"]:
		records.append(record.duplicate(true))
	return {"version": SCHEMA_VERSION, "records": records}


## 整份覆盖写入（v2、原子写；首写前若原文件是旧版 / 损坏则先备份 `notes.json.bak`）。
## 任何记录不合法或写失败返回 false，原文件保持不动。
func save(records: Array) -> bool:
	var prepared_records: Array[Dictionary] = []
	for raw: Variant in records:
		if not raw is Dictionary:
			return false
		var prepared := _prepare_record(raw as Dictionary)
		if prepared.is_empty():
			return false
		prepared_records.append(prepared)
	_write_mutex.lock()
	var loaded := _load_document()
	var ok := _save_records(prepared_records, bool(loaded["needs_backup"]))
	_write_mutex.unlock()
	return ok


## 追加一条记录（疑问 `type: "question"` 或记忆锚点 `type: "memory_anchor"`）并原子落盘。
## 自动补 `id` / `created_at`；缺省可选字段不写。校验失败或写失败返回空字典，不留半条记录。
func add(record: Dictionary) -> Dictionary:
	var prepared := _prepare_record(record)
	if prepared.is_empty():
		return {}
	_write_mutex.lock()
	var loaded := _load_document()
	var stored: Array[Dictionary] = loaded["records"]
	stored.append(prepared)
	var ok := _save_records(stored, bool(loaded["needs_backup"]))
	_write_mutex.unlock()
	if not ok:
		return {}
	return prepared.duplicate(true)


## 属于 `project` 的记录（按项目名 + 路径标识过滤），按 `created_at` 时间倒序（同刻后写入的在前）。
func list_for_project(project: Dictionary) -> Array[Dictionary]:
	var loaded := _load_document()
	var indexed: Array[Dictionary] = []
	for index: int in (loaded["records"] as Array).size():
		var record: Dictionary = (loaded["records"] as Array)[index]
		if _same_project(record.get("project", {}), project):
			indexed.append({"record": record.duplicate(true), "index": index})
	indexed.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var left := str(a["record"].get("created_at", ""))
		var right := str(b["record"].get("created_at", ""))
		if left != right:
			return left > right
		return int(a["index"]) > int(b["index"])
	)
	var listed: Array[Dictionary] = []
	for item: Dictionary in indexed:
		listed.append(item["record"])
	return listed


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
	_write_mutex.lock()
	var loaded := _load_document()
	var stored: Array[Dictionary] = loaded["records"]
	for existing: Dictionary in stored:
		if _is_same_memory_anchor(existing, anchor_snapshot, theme_id, beats_snapshot, project):
			_write_mutex.unlock()
			return existing.duplicate(true)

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
	var ok := _save_records(stored, bool(loaded["needs_backup"]))
	_write_mutex.unlock()
	if not ok:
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


## 规范化待写入记录：只保留 schema 声明的字段；补 id / created_at；不合法返回空字典。
static func _prepare_record(record: Dictionary) -> Dictionary:
	var record_type := str(record.get("type", ""))
	if not RECORD_TYPES.has(record_type):
		return {}
	var project: Variant = record.get("project")
	if not project is Dictionary or str((project as Dictionary).get("name", "")).is_empty():
		return {}
	var anchor: Variant = record.get("anchor")
	if not anchor is Dictionary or str((anchor as Dictionary).get("editor", "")).is_empty():
		return {}
	var prepared := {
		"id": str(record.get("id", "")),
		"type": record_type,
	}
	if prepared["id"].is_empty():
		prepared["id"] = _generate_record_id()
	if record_type == QUESTION_TYPE:
		var question := str(record.get("question", "")).strip_edges()
		var anchor_type := str(record.get("anchor_type", ""))
		if question.is_empty() or not ANCHOR_TYPES.has(anchor_type):
			return {}
		prepared["question"] = question
		prepared["anchor_type"] = anchor_type
	prepared["anchor"] = (anchor as Dictionary).duplicate(true)
	if record.has("beats") and record["beats"] is Array and not (record["beats"] as Array).is_empty():
		prepared["beats"] = (record["beats"] as Array).duplicate(true)
	var theme_id := str(record.get("theme", ""))
	if not theme_id.is_empty():
		if not THEME_IDS.has(theme_id):
			return {}
		prepared["theme"] = theme_id
	prepared["created_at"] = str(record.get("created_at", ""))
	if prepared["created_at"].is_empty():
		prepared["created_at"] = _now_iso8601_utc()
	prepared["project"] = (project as Dictionary).duplicate(true)
	var normalized: Variant = _normalize_numbers(prepared)
	return normalized if normalized is Dictionary else {}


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
