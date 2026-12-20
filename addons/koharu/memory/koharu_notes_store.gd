@tool
class_name KoharuNotesStore
extends KoharuMemoryStore

## 记忆存储的本地 JSON 实现（纯逻辑，不依赖 EditorPlugin / 场景树）：实现
## [KoharuMemoryStore] 的 `load` / `save` / `add` / `list_by_project`，并额外提供
## 记忆锚点（去重）与疑问（`type: question`）两种记录的写入。
##
## 路径固定为 `EditorPaths.get_data_dir()/koharu/notes.json`（用户数据目录，不写项目目录、
## 不上传）。文件结构按 `protocol/koharu.schema.json` 的 `notes_file`（v2，`{version: 2, records}`）；
## 读取时兼容 v1 旧记录（无 `version` / `type`，按 `memory_anchor` 补 `type`），写回时升级为 v2 并
## 先把旧文件备份成 `notes.json.bak`。写入经同目录临时文件 → `rename_absolute` 原子替换，
## 同一进程内的读改写由进程级互斥锁串行；写失败只 `push_warning`，不打断编辑器。
## 同一项目里同一条记忆（锚点 + 主题 + 节拍全等）不重复写入。

const NOTES_DIR := "koharu"
const NOTES_FILENAME := "notes.json"
const BACKUP_FILENAME := "notes.json.bak"
const TEMP_FILENAME := "notes.json.tmp"
const SCHEMA_VERSION := 2
const MEMORY_ANCHOR_TYPE := "memory_anchor"
const QUESTION_TYPE := "question"
const JSON_INDENT := "  "

## 进程内串行：同一时刻只允许一个读改写走完（临时文件 → rename），不交叉覆盖。
static var _io_mutex: Mutex = Mutex.new()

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


# ---------------------------------------------------------------- MemoryStore

## 当前 notes.json 里的全部记录（v1 旧记录读时补 `type: "memory_anchor"`；缺文件返回空数组）。
func load() -> Array[Dictionary]:
	_io_mutex.lock()
	var document := _load_document()
	_io_mutex.unlock()
	return document["records"]


## 把给定记录升级并原子写回（`version: 2`，含 `notes.json.tmp` → rename）。
## 现有文件还是 v1 时先备份成 `notes.json.bak`；写失败返回 false，不改动原文件。
func save(records: Array) -> bool:
	var normalized: Array[Dictionary] = []
	for raw: Variant in records:
		if raw is Dictionary:
			var record := _normalize_record(raw as Dictionary)
			if not record.is_empty():
				normalized.append(record)
	_io_mutex.lock()
	var document := _load_document()
	var saved := _save_records(normalized, bool(document["needs_backup"]))
	_io_mutex.unlock()
	return saved


## 追加一条记录并原子落盘：缺 `id` / `created_at` 时自动补上；返回落盘后的记录（深拷贝），失败返回 `{}`。
func add(record: Dictionary) -> Dictionary:
	_io_mutex.lock()
	var document := _load_document()
	var stored: Array = document["records"]
	var entry := _prepare_record(record)
	stored.append(entry)
	var saved := _save_records(stored, bool(document["needs_backup"]))
	_io_mutex.unlock()
	return entry.duplicate(true) if saved else {}


## 属于 `project` 的记录，按 `created_at` 时间倒序（同一时间戳后写入的在前）。
func list_by_project(project: Dictionary) -> Array[Dictionary]:
	var indexed: Array = []
	var all := self.load()
	for index in all.size():
		var record: Dictionary = all[index]
		if _same_project(record.get("project", {}), project):
			indexed.append({"record": record, "index": index})
	indexed.sort_custom(_newest_first)
	var listed: Array[Dictionary] = []
	for item: Dictionary in indexed:
		listed.append((item["record"] as Dictionary).duplicate(true))
	return listed


static func _newest_first(a: Dictionary, b: Dictionary) -> bool:
	var left := str((a["record"] as Dictionary).get("created_at", ""))
	var right := str((b["record"] as Dictionary).get("created_at", ""))
	if left != right:
		return left > right
	return int(a["index"]) > int(b["index"])


# ---------------------------------------------------------------- record writers

## 写一条疑问记录（`type: question`）：空白问句直接拒绝、不落盘；`anchor_type` 收进 schema 枚举。
## 返回落盘后的记录，失败返回 `{}`（不留半条记录）。
func add_question(question: String, anchor: Dictionary, anchor_type: String, project: Dictionary) -> Dictionary:
	var text := question.strip_edges()
	if text.is_empty():
		return {}
	var record := {
		"id": _generate_record_id(),
		"type": QUESTION_TYPE,
		"question": text,
		"anchor_type": KoharuQuestionAnchor.normalize_anchor_type(anchor_type),
		"anchor": anchor.duplicate(true),
		"created_at": _now_iso8601_utc(),
		"project": project.duplicate(true),
	}
	return add(record)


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

	_io_mutex.lock()
	var loaded := _load_document()
	var stored: Array = loaded["records"]
	for existing: Variant in stored:
		if existing is Dictionary and _is_same_memory_anchor(existing, anchor_snapshot, theme_id, beats_snapshot, project):
			_io_mutex.unlock()
			return (existing as Dictionary).duplicate(true)
	stored.append(record)
	var saved := _save_records(stored, bool(loaded["needs_backup"]))
	_io_mutex.unlock()
	return record.duplicate(true) if saved else {}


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
		var record := _normalize_record(raw as Dictionary)
		if not record.is_empty():
			normalized.append(record)
	result["records"] = normalized
	result["needs_backup"] = int(document.get("version", 0)) != SCHEMA_VERSION
	return result


## 单条记录归一化（深拷贝）：数字规整为整数 / 浮点；v1 缺 `type` 补 `memory_anchor`。
static func _normalize_record(raw: Dictionary) -> Dictionary:
	var normalized_raw: Variant = _normalize_numbers(raw.duplicate(true))
	if not normalized_raw is Dictionary:
		return {}
	var record: Dictionary = normalized_raw
	if str(record.get("type", "")).is_empty():
		record["type"] = MEMORY_ANCHOR_TYPE
	return record


## 补齐 `id` / `created_at`、规整数字并深拷贝（不改调用方传入的字典），返回与 `load()` 读回一致的形状。
static func _prepare_record(record: Dictionary) -> Dictionary:
	var entry := _normalize_record(record)
	if str(entry.get("id", "")).is_empty():
		entry["id"] = _generate_record_id()
	if str(entry.get("created_at", "")).is_empty():
		entry["created_at"] = _now_iso8601_utc()
	return entry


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
