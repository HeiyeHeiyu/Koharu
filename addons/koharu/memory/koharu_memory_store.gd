@tool
class_name KoharuMemoryStore
extends RefCounted

## 记忆存储接口（纯逻辑，不依赖 EditorPlugin / 场景树）——#22 的存储契约：
## 疑问记录与记忆锚点都经本接口读写；v2 用本地 JSON [KoharuNotesStore] 实现，
## 将来换 SQLite 只换实现。插件的记录写入路径以本接口类型调用。
## - [method load]：读取全部记录（v1 旧记录读时归一化为 `memory_anchor`）
## - [method save]：把给定记录原子写回（`version: 2`）
## - [method add]：追加一条记录并落盘，缺 `id` / `created_at` 时自动补上；失败返回 `{}`
## - [method list_by_project]：属于该项目的记录，按 `created_at` 时间倒序
## - [method add_question]：构造并追加一条 `type: question` 记录（在 [method add] 之上）
## - [method add_memory_anchor]：追加一条 `type: memory_anchor` 记录（v1「记下这个疑惑」）

const QUESTION_TYPE := "question"


## 读取全部记录。
func load() -> Array[Dictionary]:
	push_error("KoharuMemoryStore: load() 未实现")
	return []


## 原子写回全部记录；失败返回 false（不打断编辑器）。
func save(_records: Array) -> bool:
	push_error("KoharuMemoryStore: save() 未实现")
	return false


## 追加一条记录并落盘；返回落盘后的记录（含生成的 `id` / `created_at`），失败返回 `{}`。
func add(_record: Dictionary) -> Dictionary:
	push_error("KoharuMemoryStore: add() 未实现")
	return {}


## 属于 `project` 的记录，按 `created_at` 时间倒序（同一时间戳后写入的在前）。
func list_by_project(_project: Dictionary) -> Array[Dictionary]:
	push_error("KoharuMemoryStore: list_by_project() 未实现")
	return []


## 追加一条疑问记录（`type: question`）：空白问句直接拒绝、不落盘；`anchor_type` 收进 schema 枚举。
## 返回落盘后的记录（含生成的 `id` / `created_at`），失败返回 `{}`（不留半条记录）。
func add_question(question: String, anchor: Dictionary, anchor_type: String, project: Dictionary) -> Dictionary:
	var text := question.strip_edges()
	if text.is_empty():
		return {}
	return add({
		"type": QUESTION_TYPE,
		"question": text,
		"anchor_type": KoharuQuestionAnchor.normalize_anchor_type(anchor_type),
		"anchor": anchor.duplicate(true),
		"project": project.duplicate(true),
	})


## 追加一条记忆锚点（v1「记下这个疑惑」）；实现方负责同项目同条去重与原子落盘。
func add_memory_anchor(_anchor: Dictionary, _theme_id: String, _beats: Array, _project: Dictionary) -> Dictionary:
	push_error("KoharuMemoryStore: add_memory_anchor() 未实现")
	return {}
