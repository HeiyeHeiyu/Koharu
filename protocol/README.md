# Koharu 协议（`protocol/`）

先于代码落地的「最小 JSON Schema」：锚点怎么描述、图示输出长什么样、记下疑惑怎么写进 `notes.json`。

- 文件：`protocol/koharu.schema.json`（JSON Schema draft 2020-12），用 `#/$defs/<name>` 取用各子 schema：
  - `anchor`、`error`、`scene`、`scene_node`、`resource`、`property`、`script`、`region`、`recent_actions`、`confidence`
  - `beat`、`diagram_payload`、`output`、`action`
  - `record`、`notes_file`
- 决策依据：`docs/adr/0001`–`0007`；wayfinder 决议 #12 / #14 / #15 / #17 / #18 / #19 / #20；v1 spec #1、v2 spec #21。

## 版本与谁用哪些

| 阶段 | 用到的定义 | 说明 |
|---|---|---|
| **v1** 报错时的角落同学 | `anchor`（只填 `editor` + `error`）、`output`（`kind: "diagram"`，`payload.theme` ∈ `note` / `comic` / `contrast`，`beats` 4 拍）、旧版 `notes.json` 记录 | 规则/模板生成，不经过运行时；`anchor_ref` 是本次图示所引用的锚点标识 |
| **v2** 学习模式补全 | `anchor` 的可选对象（`scene` / `scene_node` / `resource` / `property` / `script` / `region` / `recent_actions` / `confidence` / `captured_at`）、`record`、`notes_file` | 缺省字段不写；`confidence` = `exact` / `mixed` / `approximate`；草稿里的 `control_path` 并入 `region.control_path` |
| **v3** 运行时 + opencode | `output` 的 `kind: explain / steps / hint`、`action`（`undoable_actions`） | 仅用户主动触发；学习模式只读；工作模式经 `EditorUndoRedoManager` 落地 |

## 要点

- **锚点**：`editor` 必填（`"godot"`，为跨编辑器留位）。精确语义来自编辑器持久状态；拿不到就落 `region` 并标 `confidence`。`recent_actions` 只是本地化动作名，不含对象与时间戳。
- **错误分类** `error.category`：`parse_syntax` 解析/语法错误 · `undeclared_missing_member` 未声明标识符/找不到成员 · `type_mismatch` 类型不匹配 · `call_argument` 参数/调用错误 · `resource_engine` 资源加载/引擎错误 · `fallback` 通用兜底。规则与文案见 `docs/content/v1-error-copy.md`。
- **输出**：`output.kind` 四值（`diagram` / `explain` / `steps` / `hint`）；v1 只写 `diagram`。`undoable_actions` 只在工作模式由运行时返回，未确认前不落地。
- **notes.json**：路径 `EditorPaths.get_data_dir()/koharu/notes.json`；v2 顶层 `{version: 2, records: [...]}`。**v1 旧记录**（无 `version`、无 `type`/`anchor_type`，形如 `{ "records": [ {id, anchor, theme?, beats?, created_at, project} ] }`）读时按 `memory_anchor` 兼容；写回时升级为 v2 并先备份 `notes.json.bak`。
- **校验**：实现时可用任意 JSON Schema 2020-12 校验器按 `#/$defs/<name>` 校验；GUT 测试亦可用字段断言对照本 schema。文档里的「reserved / 预留」字段只声明不实现，不写入 v1 输出。

## 变更规则

- 加字段：可选、缺省不写，向后兼容。
- 改字段含义或删除字段：先写 ADR，再改本 schema 并更新上述版本表。
- 不改 `editor` 取值（新增编辑器 → 新增枚举值，不删旧值）。
