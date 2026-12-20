# 07 · 知识库、疑问存储与隐私

> 来源：`Koharu 小春项目启始文档/0项目脉络.md`（§8 知识库条目、§11 知识库与「被浪费的疑惑」、§14 隐私、§15 落地顺序 4）、`3图示.md`（记忆锚点 / 知识库表加 `memory` 类型）、`1Koharu 小春.md`（目录结构里的 `memory/`）。
> 状态图例与口径见 [README.md](README.md)。疑问模式/回放的交互见 [04 §7](04-diagram-beats-and-memory.md)；锚点协议见 [06 §4](06-runtime-agent-and-work-mode.md)。

**总口径**：v1 用本地 JSON `EditorPaths.get_data_dir()/koharu/notes.json`，不默认上传、不写入项目目录（ADR 0006 / spec #1 / 票 #7）。**#15 决议（疑问与记忆的存储）**：v2 继续本地 JSON（`notes.json` 单文件），结构按未来 SQLite 预留；SQLite 四表等 v3+ 真需要相似关联 / 检索时再评估。v2 规格 spec #21（票 #22 第一条疑问入 `notes.json` v2、票 #25 v1 记录兼容与节拍回放、票 #26 设置 / 验收 / README）。

## 1. 知识库定位与形态

| 设定 | 状态 | 落点 / 说明 |
| --- | --- | --- |
| 日常大量「不解操作」被浪费掉了，应作为知识库储备；日常疑惑作为「锚定在具体编辑器位置上的问题」静默记录，形成私人知识库 | 已定 | 方向：#12 / #14（疑问记录：疑问模式 + 锚点）；spec #21 / 票 #22–#24；长期图谱形态见下两行 |
| 第一版甚至可以先不做实时建议，只做选区锚定的疑问记录：框选一个地方，写下「这里为什么是灰的？」，元数据自动附上 | 已定 | 口径演进为 v2「疑问模式」#12 / #14：快捷键进入 → 框选/点选 → 非模态问句卡（自由单行输入 + 常用问句快捷条）；只自动打锚点类型标签；spec #21 / 票 #22 落第一条疑问入 `notes.json` v2 |
| 积累后形成绑定在项目具体上下文上的私人编辑器知识图谱 | 待定 | 地图 #10 雾（「相似疑问关联、再次停在同一区域的轻提示——等知识库里真的攒下疑问数据」）；#12 留后 |
| 有了图谱，再让 LLM 做相似疑问关联、再次停在同一区域时轻轻提示上次答案 | 待定 | 地图 #10 雾（同上）；#12 决议「留后：相似疑问关联、再次停留轻提示（等 LLM/数据）」 |
| 是否引入「概念标签」（手动） | 已被取代 | → #12 决议。旧：知识库四表含「概念标签」、手动概念关联 → 新：只自动打锚点类型标签（检查器 / 脚本 / 场景树 / 资源 / 报错）+ 时间 + 项目，**不做手动概念标签** |
| 「解答状态」（四表之一） | 已定 | #15 决议：v2 继续本地 JSON，记录字段为 `id` / `type`（`question` \| `memory_anchor`）/ `question?` / `anchor_type` / `anchor` / `beats?` / `theme?` / `created_at` / `project`，不含「解答状态」字段；SQLite 四表留 v3+ 真需要相似关联 / 检索时再评估；v3 以「已解答」标记落地（#18 决议：点「记下这个」并入该疑问、小本子标「已解答」） |
| 数据模型参考 Lattice 的「实体—关系—锚点」图结构与「图 / 记忆」划分，但不集成 Lattice | 探索记录 | 设计参照 |
| 知识库：SQLite 起手，先四张表——锚定记录、疑问、概念标签、解答状态 | 已被取代 | → ADR 0006 / spec #1 / #15 决议 / spec #21。旧：SQLite 起手四表 → 新：v1/v2 落本地 JSON `notes.json`（v2 结构 `{version: 2, records: [...]}`，按 `project` 过滤，读时兼容 v1、写时升级并先备份 `notes.json.bak`）；SQLite 四表留 v3+ 真需要相似关联 / 检索时再评估 |
| 知识库表加一个 `memory` 类型，存节拍序列和备注（`3图示.md`） | 已被取代 | → ADR 0006 / spec #1 / #15 决议 / spec #21。旧：`anchor / question / concept_tags / resolved` 表加 `memory` 类型 → 新：v1 的 `notes.json` 每条记忆锚点含 `id`、`anchor`、`theme`、`beats`、`created_at`、项目上下文；v2 继续本地 JSON v2 结构，记录 `type` = `memory_anchor` \| `question`（#15 决议），小本子列出并可回放（spec #21 / 票 #24–#25）；SQLite 四表留 v3+ 再评估 |
| 疑问与记忆锚点同处存放 | 已定 | GLOSSARY「疑问」「记忆锚点」；v1 的落点是 `notes.json`（票 #7）；#15 决议：同一份 `notes.json` v2 `records[]`（`type` = `question` \| `memory_anchor`），详见 [04 §7](04-diagram-beats-and-memory.md) |

## 2. 存储与隐私

| 设定 | 状态 | 落点 / 说明 |
| --- | --- | --- |
| 隐私默认本地，不默认上传（「私人笔记是安全的」） | 已定 | ADR 0006 / spec #1（User Story 19）/ 票 #7 |
| 记忆锚点落在用户编辑器数据目录的本地 JSON：`EditorPaths.get_data_dir()/koharu/notes.json`（带项目与锚点上下文）；文件位置在用户数据目录，不写入项目目录、不污染项目仓库 | 已定 | ADR 0006 / spec #1 / 票 #7；v2 结构 `{version: 2, records: [...]}`（#15 决议） |
| 原子写入（先写临时文件再改名） | 已定 | spec #1 / 票 #7（原子写）；#15 决议：原子写 + 进程内串行，写失败不打断编辑器 |
| v1 只写、不提供浏览界面；收起图示时显示「已记下 N 条」 | 已定 | spec #1 / 票 #7；v2 起经「小本子」浏览（当前项目、时间倒序）并回放（#12 决议 / spec #21 / 票 #24–#25） |
| 知识库 SQLite 放用户目录，不默认上传 | 已被取代 | → ADR 0006 / #15 决议。旧：SQLite 放用户目录 → 新：v1/v2 为 `EditorPaths.get_data_dir()/koharu/notes.json`（v2 结构 `{version: 2, records: [...]}`），不默认上传、不加密、不写项目目录；SQLite 四表留 v3+ 真需要相似关联 / 检索时再评估（若上，从 JSON 迁移） |
| 存储决策（延续 `notes.json` 还是升级 SQLite 四表 + `memory` 类型；schema、迁移方式、原子写与并发、隐私默认；何时为相似关联与检索做准备） | 已定 | #15 决议：v2 继续本地 JSON，结构按未来 SQLite 预留；顶层 `{version: 2, records: [...]}`；每条记录 `id`（时间戳 + 随机）、`type`（`question` \| `memory_anchor`）、`question?`、`anchor_type`（锚点类型标签）、`anchor`（#14 schema）、`beats?`、`theme?`、`created_at`、`project`（项目名 + 路径标识），小本子按当前 `project` 过滤；读时兼容 v1 旧记录（无 `type` / `question` 视为 `memory_anchor`），写时升级为 v2 并写 `version: 2`，首次写 v2 前备份 `notes.json.bak`；原子写（临时文件 → rename）+ 进程内串行，留在 `EditorPaths.get_data_dir()/koharu/notes.json`，不默认上传、不加密，写失败不打断编辑器；存储层抽 `MemoryStore`（`load` / `save` / `add` / `list-by-project`），v2 用 JSON 实现，将来换 SQLite 只换实现；SQLite 四表等 v3+ 真需要相似关联 / 检索时再评估 |
| 记忆存档目录（`addons/koharu/memory/` 作为插件内模块） | 已定 | spec #1（记忆存档读写归插件薄前端；目录拆分归票 #2、#7） |
