@tool
class_name KoharuMemoryStore
extends RefCounted

## 记忆存储接口（纯逻辑，不依赖 EditorPlugin / 场景树）。
## v2 用本地 JSON [KoharuNotesStore] 实现；将来换 SQLite 只换实现。
## - [method load]：读取全部记录（v1 旧记录读时归一化为 `memory_anchor`）
## - [method save]：把给定记录原子写回（`version: 2`）
## - [method add]：追加一条记录并落盘，缺 `id` / `created_at` 时自动补上；失败返回 `{}`
## - [method list_by_project]：属于该项目的记录，按 `created_at` 时间倒序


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
