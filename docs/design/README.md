# Koharu 设定索引（`docs/design/`）

把 `Koharu 小春项目启始文档/` 六份原始设定按主题整理成的一份**可导航设定索引**：每条设定都标了状态，顺着「落点」能找到拍板它的 ADR / spec / 票 / 调研，顺着「待定」能看到它还挂在哪张地图票、哪片雾或哪个阶段上。

- **原始六份保持原样不动**（只读来源）：`0项目脉络.md`、`1Koharu 小春.md`、`2界面.md`、`3图示.md`、`4肉摇.md`、`一些补充.md`。
- **现行口径优先级**：`GLOSSARY.md`（词汇）→ `docs/adr/0001`–`0007`（决策）→ spec #1 与票 #2–#9（v1）→ spec #21 与票 #22–#26（v2 学习模式补全）→ 已关闭的决议票 #12、#14、#15、#17、#18、#19、#20 与调研 #11、#16 → 地图 #10（Notes 的 charting 口径与阶段顺序；Not yet specified 是雾）。
- **整理口径**：保留原意、不改写成新立场、不发明新决策；散落多份文档的同一主题合并到一处；原始文件里已不再成立的表述按现行口径标 `已被取代`，并写一句「旧 → 新」对照；拿不准的标 `待定` 并写明挂在哪。
- **快照**：本次刷新基于 `main` @ `eeb05e3`（2026-12-20，接在 #13 的索引提交 `093be9c` 之后），并纳入 2026-12-20 晚的进展：wayfinder 地图 #10 关闭（#11–#20 全部已关闭，Decisions so far 有决议摘要）；spec #1 更新（`Logger` 口径与五类新分类）；v2 spec #21 与实现票 #22–#26 开出；根 `LICENSE`（MIT）已定，随 2026-12-20 文档收尾落地（本分支快照里尚未包含该文件）。本目录为手动刷新快照，不随票自动更新。

## 状态图例

| 状态 | 含义 | 去哪找落点 |
| --- | --- | --- |
| `已定` | 已被 ADR / spec #1 / v1 票 #2–#9 / v2 spec #21 与票 #22–#26 / 已关闭的决议票 #12、#14、#15、#17–#20（或其调研 #11、#16 已收进口径）拍板，或已被现行文档直接采纳 | 同行「落点 / 说明」 |
| `待定` | 尚未拍板或尚未做：挂在地图 #10 的「Not yet specified」雾、后续阶段（v3+），或仍待实现验收 / 实机冒烟（如票 #3、调研 #11 §11） | 同行指向票号、雾或「未做，留作后续雾」 |
| `待定（未归类，待确认）` | 原始设定里有，但现行票与雾都没有明确归属 | 本版计数 0：原 9 条已归属，见文末（5 条转 `待定`、3 条 `已被取代`、1 条 `已定`） |
| `已被取代` | 后续 ADR / spec / 决议 / 调研 / 口径改了口径 | 同行写「→ 取代者」与一句新旧对照 |
| `探索记录` | 备选名、被淘汰候选、参考来源、技术方案草稿、参数起点、执行顺序建议等；不是现行约定 | — |
| `待对齐` | 现行落点与原始取材之间有已知口径出入，暂不替它下结论 | 本版计数 0：原 3 条已随 spec #1（2026-12-20 更新）改判 `已定`，见文末与 [04 §4](04-diagram-beats-and-memory.md)、[02 §6](02-character-and-copy.md) |

## 去哪找落点

| 落点 | 是什么 | 相关主题 |
| --- | --- | --- |
| `GLOSSARY.md` | 已对齐的领域词汇（Koharu、可忽略的在场、出场预算、锚点、选区、图示、节拍、第一拍、图示主题、记忆锚点、记忆书签、疑问、疑问模式、学习/工作模式、角色资源包、锚点采集器） | 全部 |
| ADR 0001 | 以结构化锚点为桥，而不是截图 | 01 / 04 / 06 / 08 |
| ADR 0002 | AI 的每次写入都必须经过 `EditorUndoRedoManager` | 06 |
| ADR 0003 | agent 外接默认走 CLI 子进程，MCP 只作可选薄壳 | 06 |
| ADR 0004 | v1 不接 LLM：报错图示由内置规则与模板生成 | 04 / 06 |
| ADR 0005 | v1 角色形态：3D SubViewport 待机，不做肉摇与配音 | 03 / 05 |
| ADR 0006 | v1 报错闭环：`Logger` 捕获、默认第一拍、疑惑落本地 JSON | 04 / 07 |
| ADR 0007 | v1 图示三档主题并存（便签 / 漫画 / 对照），默认便签；思维导图淘汰 | 04 |
| spec #1 | v1 规格全文（范围、规则、协议子集、测试、Out of Scope）；2026-12-20 更新：`Logger` 捕获口径与五类报错新分类（解析/语法错误、未声明标识符/找不到成员、类型不匹配、参数/调用错误、资源加载/引擎错误 + 通用兜底），原型 `Nil.get_child` 示例文案降为视觉与语气参照 | 01–04 / 07 / 08 |
| 票 #2–#9（开放） | v1 实现票（骨架/主题、报错与第一拍、便签、漫画、对照、记下疑惑、设置与多报错、验收与 README）；#3–#6 已同步「按错误类别模板取材/生成」 | 01–04 / 07 |
| spec #21（开放） | **v2 规格：学习模式补全（疑问模式 · 疑问记录 · 小本子回放）**——纯本地、不接 LLM；含 `notes.json` v2 结构、`AnchorCollector` / `MemoryStore`、`located / partial / stale` 回放判定、Out of Scope（含独立配置 dock / 知识库浏览面板） | 04 / 06 / 07 |
| 票 #22–#26（开放） | v2 实现票：#22 疑问模式：框选 → 问句卡 → 第一条疑问入 `notes.json` v2；#23 精确锚点采集与置信度；#24 小本子与回放定位；#25 节拍回放与 v1 记忆锚点兼容；#26 设置、手动验收与 README | 02 / 04 / 06 / 07 |
| #11 / #16（已关闭） | 调研：选区→锚点的编辑器 API 边界；opencode CLI 子进程调用方式（文档分别在 `research/selection-anchor-apis`、`research/opencode-cli` 分支的 `docs/research/`） | 06 / 03 |
| #12 / #14 / #15（已关闭） | #12 v2 学习模式闭环（疑问怎么记、记忆怎么回放）；#14 选区桥方案与锚点协议扩充；#15 疑问与记忆的存储（v2 继续本地 JSON `notes.json` v2，`MemoryStore`，SQLite 四表留 v3+） | 04 / 06 / 07 |
| #17（已关闭） | 运行时 ⇄ 插件协议与职责边界：仅本地 WebSocket `127.0.0.1`、信封 `dispatch/cancel/ping` → `result/error/busy`、上下文 ≤4k token、归一化（`explain` / `steps` 五段式，失败降级 `hint`）、单飞 + 60s 可配超时；MCP 薄壳 v3 不做 | 06 |
| #18（已关闭） | v3 首个 AI 能力 = 疑问的自由回答（仅用户主动触发；复用节拍化图示 + 五段式当节拍文案骨架；点「记下这个」才并入疑问并标「已解答」） | 01 / 04 / 06 / 07 |
| #19（已关闭） | 工作模式与 UndoRedo 可回放操作序列：单次动作级；`undoable_actions` 首版只允许 `set_property` / `edit_script`；预览勾选 →「应用」经 `EditorUndoRedoManager` 复合 action 落地；应用后生成可回放讲解节拍；三道硬闸守只读 | 01 / 06 |
| #20（已关闭） | 声音与角色表现力的交付顺序：v4 = 表现力包（动作库 + 肉摇 + 口型 + 配音包 + 静默降级）、v5 = 工作模式；配音随 `CharacterPack` 语音包 + `voice_manifest`；v1–v3 全程静音 | 02 / 05 |
| 地图 #10（已关闭） | 路线图：v1 之后的长线定型。Notes 有 charting 口径与阶段顺序（v1 → v2 → v3 → v4 → v5）；Decisions so far 有 #11–#20 一行结论；Not yet specified 是雾（多 agent 路由、渐进披露 schema、上下文缓存、相似疑问关联 / 再次停在同一区域的轻提示、独立配置 dock / 知识库浏览与历史疑惑界面、跨编辑器适配器与 snow-draw-engine C ABI 嫁接、AssetLib 上架 / 发布流程细节 / CI / 贡献指南、中文之外的多语言、遥测倾向于不做） | 全部 |
| `prototype/diagram-forms` 分支（`8d9103a`） | 一次性原型：三档主题的视觉形态、token、语气作视觉参照；原型示例文案取材自运行期 `Nil.get_child`，只作视觉与语气参照，正式文案按 spec #1 的分类表由票 #4–#6 重写；旧标签 B/C/D，不并回 main | 02 / 04 |

## 文件地图

| 文件 | 整理的主题 | 主要来源 |
| --- | --- | --- |
| [01-positioning-and-principles.md](01-positioning-and-principles.md) | 需求起源与痛点、定位与体验原则、一句话总括的分句落点、明确不该做的事、建议的落地顺序 | `0项目脉络.md` §1、§2、§15–§17；`1Koharu 小春.md` |
| [02-character-and-copy.md](02-character-and-copy.md) | 名字与称呼（含备选名）、人设气质、配色气质（角色侧）、文案调性、README 一句话 | `1Koharu 小春.md`；`3图示.md` |
| [03-visual-and-rendering.md](03-visual-and-rendering.md) | 三色分层与硬规则、主题 token 派生、手写感、3D SubViewport 渲染与状态机、CharacterPack 渲染字段、已知坑、前端绘制形态 | `2界面.md`；`3图示.md`；`0项目脉络.md` §7 |
| [04-diagram-beats-and-memory.md](04-diagram-beats-and-memory.md) | 图示是什么、节拍交互与硬约束、形态候选与三档图示主题、报错捕获源/分类/模板文案、触发与出场预算、记忆锚点与记忆书签、疑问与疑问模式（v2 spec #21） | `3图示.md`；`0项目脉络.md` §3、§4、§11 |
| [05-presence-jiggle-voice.md](05-presence-jiggle-voice.md) | 表现力总原则、动作库、肉摇（选型/参数/碰撞体/帧率/JiggleConfig）、口型、配音（v4 表现力包，#20 决议） | `4肉摇.md`；`3图示.md`；`1Koharu 小春.md` |
| [06-runtime-agent-and-work-mode.md](06-runtime-agent-and-work-mode.md) | 架构与运行时定位、agent 外接（opencode）、token 优化、协议与 schema（#17 决议）、选区桥与锚点协议扩充（v2）、学习/工作模式（#19 决议）、GodotPrompter 教学输出协议 | `0项目脉络.md` §5、§6、§8–§10；`一些补充.md` |
| [07-knowledge-and-privacy.md](07-knowledge-and-privacy.md) | 知识库定位与形态（疑问 / 锚点类型标签）、存储与隐私（本地 JSON v2 `notes.json`、迁移、`MemoryStore`） | `0项目脉络.md` §8、§11、§14；`3图示.md` |
| [08-cross-editor-and-open-source.md](08-cross-editor-and-open-source.md) | 跨编辑器、开源社区参考（借什么不借什么）、仓库结构与文档布局、许可证、角色资源与开源姿态 | `0项目脉络.md` §8、§12–§14；`1Koharu 小春.md` |

## 状态计数

按条目计（表格中每个标注行算一条；README 不计入）。2026-12-20 晚刷新后实际统计；`待定（未归类，待确认）` 与 `待对齐` 两列已清零（原因见图例与文末）：

| 文件 | 已定 | 待定 | 待定（未归类，待确认） | 已被取代 | 探索记录 | 待对齐 | 合计 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 01 定位与体验原则 | 33 | 6 | 0 | 6 | 0 | 0 | 45 |
| 02 角色与文案 | 22 | 0 | 0 | 3 | 3 | 0 | 28 |
| 03 视觉与渲染 | 46 | 0 | 0 | 10 | 8 | 0 | 64 |
| 04 图示·节拍·记忆锚点 | 55 | 4 | 0 | 8 | 1 | 0 | 68 |
| 05 表现力（肉摇·配音·口型） | 25 | 0 | 0 | 0 | 12 | 0 | 37 |
| 06 运行时·agent·协议·工作模式 | 49 | 5 | 0 | 5 | 6 | 0 | 65 |
| 07 知识库与隐私 | 10 | 2 | 0 | 4 | 1 | 0 | 17 |
| 08 跨编辑器与开源姿态 | 16 | 3 | 0 | 3 | 10 | 0 | 32 |
| **合计** | **256** | **20** | **0** | **39** | **41** | **0** | **356** |

（上一版 2026-12-20 早的快照为：已定 213 / 待定 57 / 待定未归类 9 / 已被取代 34 / 探索记录 40 / 待对齐 3，合计 356。条目总数不变，变的是判定。）

## 速查：口径对照（已被取代 + 2026-12-20 晚新决议）

| 旧口径（原始六份 / 早先待定） | 现行口径 | 依据 |
| --- | --- | --- |
| `addons/mentor/`；`--mentor-*` token；`MentorTheme.gd` | `addons/koharu/`；token 统一 `koharu` 前缀（`ink` / `line` / `surface` / `error` / `warn` / `info` / `accent`）；命名统一 `koharu` | GLOSSARY（_Avoid_: mentor）/ spec #1 / 票 #2 验收 / 票 #9 |
| `character_packs/koharu/`：正式 3D 模型放进公开仓库 | 正式 koharu 模型不进公开仓库、放本地目录即可加载；公开库只带满足契约的轻量占位角色 | spec #1 / 地图 #10 Notes（charting） |
| 「无感」 | 「可忽略的在场」（是「可忽略」，不是「不出现」） | GLOSSARY / spec #1 |
| 用 `EditorDebuggerPlugin` 等钩子捕获错误/调试输出 | `Logger` + `OS.add_logger`（Godot 4.5+），只收编辑器进程内 error 级错误；不含运行中游戏的报错；warning 不主动触发 | ADR 0006 / 调研 #11 §7 |
| 三分支思维导图（原型形态 A） | 淘汰，不进 v1 | ADR 0007 |
| 三档旧名：便利贴 + 箭头 / 三步小漫画 / 对比卡；原型旧标签 B 默认 / C 更深一层 / D 老手 | 便签 / 漫画 / 对照（`note` / `comic` / `contrast`），默认便签（原型只作视觉参照，仍用旧标签） | ADR 0007 / spec #1 |
| 「第一版先做便利贴 + 箭头和三步小漫画两种形态」 | 三档并存、用户可切换 | ADR 0007 |
| 一个图示 3–6 个节拍；节拍示例含「配音读这一句」 | v1 每档 4 拍、无配音（配音与节拍对齐归 v4 表现力包：#20 决议） | spec #1 / 票 #4–#6 / ADR 0005 / #20 决议 |
| 手写墨色：当前全亮、已读 60%、未读淡入；便签底 85% 不透明 | 当前拍强调色焦点、已读 0.55 透明度、未读隐藏；便签纸底 88% 不透明 | spec #1 / 票 #4 |
| 取色 `get_editor_theme()`；强调色从 `accent_color` 派生或「暖橙或青绿」 | token 从 `EditorSettings` 的 `interface/theme/base_color` 与 `accent_color` 派生；强调色定为春芽绿 `#8FBF7F`（浅色 `#6E9E62`），樱粉只做小细节 | spec #1 / `2界面.md` §1.2 |
| 覆盖层用 `_forward_canvas_draw_over_viewport` / `_forward_3d_draw_over_viewport` | 通用覆盖层用 `set_force_draw_over_forwarding_enabled()` + `_forward_*_force_draw_over_viewport` + `update_overlays()`；v2 疑问模式另用临时全窗口透明 overlay Control | 调研 #11 §8 / #14 决议 |
| 锚点字段 `control_path` | `region`（区域名 + 控件类/路径 + 选区矩形）；v1 的 `editor` + `error` 原样不动 | #14 决议 |
| 知识库 SQLite 起手四表（锚定记录、疑问、概念标签、解答状态）+ `memory` 类型；手动概念标签 | v1 落本地 JSON `EditorPaths.get_data_dir()/koharu/notes.json`（ADR 0006 / 票 #7）；v2 继续本地 JSON：`{version: 2, records: [...]}`，记录含 `id` / `type`（`question` \| `memory_anchor`）/ `question?` / `anchor_type` / `anchor` / `beats?` / `theme?` / `created_at` / `project`，按 `project` 过滤、读时兼容 v1、首写前备份 `notes.json.bak`、原子写 + 进程内串行，存储层抽 `MemoryStore`；只自动打锚点类型标签，不做手动概念标签；SQLite 四表留 v3+ 真需要相似关联 / 检索时再评估 | ADR 0006 / spec #1 / #12 决议 / #15 决议 / spec #21（票 #22、#25） |
| 模型选择：独立本地服务，先走 Ollama / LM Studio 式接口层 | 本地运行时不直接调用模型、不持有密钥；经短生命周期 CLI 子进程调用用户已登录的 agent CLI | ADR 0003 |
| 先接 opencode 或 codex 之一 | 唯一先行的 `AgentAdapter` = opencode；codex 不再考虑 | 地图 #10 Notes（charting） |
| 落地顺序：报错闭环 → 运行时 → SQLite → 选区桥 → 多 agent → 跨编辑器 | 阶段顺序：v1 报错闭环 → v2 学习模式补全（选区桥 + 疑问记录 + 小本子回放，纯本地、不接 LLM）→ v3 本地 Go 运行时 + opencode 适配器 + 疑问自由回答 → v4 表现力包 → v5 工作模式；更远项在 Not yet specified 雾 | 地图 #10 Notes（charting + 阶段顺序）/ #18–#20 决议 |
| 报错闭环带「一句柔和配音」；v1 含配音/肉摇/口型；肉摇 / 口型 / 配音「延后到 v1.1」 | v1–v3 全程静音，无肉摇、无口型；v4 = 表现力包四件全进（动作库 2–4 帧循环 + SpringBone 肉摇 `JiggleConfig` / 碰撞体 + 振幅驱动口型 + 预生成 OGG 配音包 + 静默降级；实现顺序建议 动作库 → 配音包 → 口型 → 肉摇）；配音随 `CharacterPack` 语音包 + `voice_manifest`（`id → 文件 / 文案 / 时长 / 来源与许可`），节拍按 `text_id` 查表，整包可替换、可静音；默认包不内置受限音色 | ADR 0005 / spec #1 / #20 决议 / 地图 #10 Notes |
| 独立配置 dock 放配置、知识库查询、历史疑惑列表（`add_to_dock()`） | v1 走 `EditorSettings` 设置项；v2 spec #21 仍把「独立配置 dock / 知识库浏览面板」列为 Out of Scope；独立 dock / 知识库浏览与历史疑惑界面待定（地图 #10 雾：等 v2/v3 数据形态稳定） | spec #1 / #8 / spec #21 / 地图 #10 |
| 主名 `godot-koharu`；agent 是「陪伴者、同学、老师」 | 代码与标识符统一 `koharu`；角色是邻家同学（_Avoid_: 老师） | GLOSSARY |
| Godot 4.4+ | 最低目标 Godot 4.5+（`Logger` 自 4.5 起可用） | spec #1 / ADR 0006 |
| `docs/design.md`、`docs/jiggle-character.md`、`docs/visual-theme-and-character-render.md` | 根 `GLOSSARY.md` + `docs/adr/` + `docs/agents/` + `docs/design/`（本目录）+ `docs/research/`（调研分支） | 仓库现状 / #13 |
| 五类报错：空实例 / 找不到成员 / 类型不匹配 / 索引越界 / 解析或语法错误；原型三档示例文案取材运行期 `Nil.get_child` | 五类新分类：解析/语法错误、未声明标识符/找不到成员、类型不匹配、参数/调用错误、资源加载/引擎错误 + 通用兜底；分类与文案取材以 `Logger` 收到的编辑器进程内 error 级错误为准；原型 `Nil.get_child`（运行期）降为视觉与语气参照，三档文案按类别模板由票 #4–#6 重写 | spec #1（2026-12-20 更新）/ 票 #3–#6 / [04 §4.2](04-diagram-beats-and-memory.md) |
| 疑问与记忆的交互 / 存储 / 回放（v1 只写不提供浏览界面；挂 #12 / #14 / #15） | v2 学习模式补全（spec #21，纯本地、不接 LLM）：疑问模式（快捷键 → 临时全窗口透明 overlay 框选 / 点选 → 非模态问句卡：自由单行输入 + 2–3 个常用问句快捷条，Enter 保存 / Esc 取消）；锚点分层采集 + `confidence`（`exact` / `mixed` / `approximate`），拿不到精确字段落 `region`；小本子（小春旁入口 + 快捷键，当前项目、时间倒序）点选 → 重定位 + 呼吸高亮 → 有节拍重放节拍、无节拍显示锚点摘要 + 问句，失效判定 `located` / `partial` / `stale` 并提示「原位置已变化」 | #12 / #14 决议 / spec #21（票 #22–#25） |
| 运行时的接口是「本地 HTTP / WebSocket JSON 接口」（早先挂 #17） | 仅本地 WebSocket：绑定 `127.0.0.1`、端口在 `EditorSettings` 可配、插件作客户端主动连 + 退避重连、消息进主线程队列；信封请求 `dispatch` / `cancel` / `ping`、响应 `result` / `error` / `busy`；`result.output = {kind(diagram\|explain\|steps\|hint), anchor_ref, payload, undoable_actions?}`（v3 启用后三者与 `undoable_actions`；`progress` 暂不做）；上下文 ≤4k token、不发截图 / 完整场景树 / 整份脚本；运行时归一化为受约束 JSON（`explain` / `steps` 用 GodotPrompter 五段式，解析失败降级 `hint`）；单飞 + 默认 60s 可配超时杀进程树 + `cancel`；MCP 薄壳 v3 不做 | #17 决议 |
| v3 首个 AI 能力落点未定（早先挂 #18） | v3 首个 AI 能力 = 疑问的自由回答：疑问提交后或小本子「问问小春」才 dispatch（仅用户主动触发，不受 60s 冷却限制；报错继续走 v1 规则模板）；回答复用节拍化图示、五段式当节拍文案骨架；等待轻量等待态 + Esc 取消，超时 / 失败回退「我这边没接上，先记着」并保留疑问；回答先不落盘，点「记下这个」才并入该疑问（小本子标「已解答」）；v3 只做学习模式只读 | #18 决议 |
| 工作模式与 `undoable_actions` 形态待定（早先挂 #19） | 单次动作级（「帮我做」/「/做」仅一次请求，无全局开关）；`undoable_actions` 为声明式列表，首版只允许 `set_property` 与 `edit_script`（按行替换、带 `expected_old_hash` 行指纹），结构操作留后续；先预览 diff 逐条可勾选 → 点「应用」经 `EditorUndoRedoManager` 一次复合 action 落地（一次 Ctrl+Z 撤回）；应用后生成可回放讲解节拍（默认收起）；三道硬闸守只读 | #19 决议 |
| 插件 MIT + 运行时 Apache 2.0（原始建议，早先未归类） | 根 `LICENSE` 用 MIT（已定，随 2026-12-20 文档收尾落地；本分支快照尚未包含该文件）；运行时 Apache-2.0 待 `runtime/` 落地时在 `runtime/` 下补（计划） | 2026-12-20 文档收尾 / 地图 #10 Notes（charting：v3 = 本地 Go 运行时） |

## 「待对齐」项（本版清零）

「五类报错」与原型三档示例文案已于 2026-12-20 晚随 spec #1 更新改判 `已定`。旧五类（空实例 / 找不到成员 / 类型不匹配 / 索引越界 / 解析或语法错误）与原型三档示例文案取材自**运行期报错**（原型示例：`res://scripts/flower_pot.gd:42` 的 `Invalid call. Nonexistent function 'get_child' in base 'Nil'.`，即 `Nil.get_child`），而 ADR 0006 的 v1 捕获源已是 `Logger`（只收编辑器进程内的 error 级脚本 / 引擎错误）。spec #1 已把口径改为编辑器进程内错误：五类 = 解析/语法错误、未声明标识符/找不到成员、类型不匹配、参数/调用错误、资源加载/引擎错误 + 通用兜底；分类与文案取材以 `Logger` 收到的编辑器进程内 error 级错误为准；原型 `Nil.get_child` 降为**视觉与语气参照**，三档主题文案按类别模板由票 #4–#6 重写（票 #4–#6 已同步写「按错误类别模板取材 / 生成」）。见 [04 §4.2](04-diagram-beats-and-memory.md) 与 [02 §6](02-character-and-copy.md)；本索引 `待对齐` 计数为 0。

## 原「未归类」项的归属（9 条，本版清零）

原标 `待定（未归类，待确认）` 的 9 条按 2026-12-20 晚的现行口径落到如下状态（`待定（未归类，待确认）` 计数为 0）：

| 原条目 | 现状态 | 归属 / 说明 |
| --- | --- | --- |
| 「反复撤销」作为轻动触发（[01 §2](01-positioning-and-principles.md)） | 待定 | 未做，留作后续雾：#19 讲的是工作模式的撤销语境，未提触发角色轻动；#18 决议明确「报错/停留/撤销不自动调 AI」 |
| 「可征求意见是否开关或弹出」（[01 §2](01-positioning-and-principles.md)） | 待定 | 未做，留作后续雾：现有交互是编辑器设置里的显示/隐藏（票 #2、#8）与可改快捷键（票 #8；v2 新增快捷键归票 #26） |
| 独立窗口用于「展开大图示 / 长动画」的例外（[03 §7](03-visual-and-rendering.md)） | 已被取代 | 不采纳为 v1/v2 的主前端：地图 #10 Out of scope（独立桌面窗口主前端）/ spec #1（Out of Scope）/ spec #21（Out of Scope）；例外留待以后（无票落点） |
| 可选「展开详细」（[04 §4.3](04-diagram-beats-and-memory.md)） | 待定 | 未做，留作后续雾：v1 闭环（spec #1）与 v2（spec #21）都不含；地图 #10 未列对应票 |
| 记忆锚点的「自动摘要」（[04 §6](04-diagram-beats-and-memory.md)） | 待定 | 未做，留作后续雾：等 v3+ 的 AI 摘要 / 回答能力；#15 决议的 v2 记录字段不含它，#12 的「锚点摘要」是锚点字段摘要 |
| 「当前编辑器模式（主屏）」作锚点字段（[06 §4](06-runtime-agent-and-work-mode.md)） | 已被取代 | 不采纳：调研 #11 §0 只有本地化 `main_screen_changed` 信号、无 getter；#14 锚点 schema 用 `region` 区域名（inspector / scene_tree / script_editor / filesystem / viewport_2d / viewport_3d / unknown）替代 |
| 运行时的 HTTP 接口（[06 §1](06-runtime-agent-and-work-mode.md)） | 已被取代 | 不做：#17 决议只做本地 WebSocket（绑 `127.0.0.1`、插件客户端主动连） |
| `examples/` 目录（[08 §3](08-cross-editor-and-open-source.md)） | 待定 | 尚不存在：原始目录草案列出，现行票与地图 #10 雾均未提 |
| 许可证 MIT + Apache 2.0（[08 §3](08-cross-editor-and-open-source.md)） | 已定 | 根 `LICENSE` 用 MIT（已定，随 2026-12-20 文档收尾落地；本分支快照尚未包含该文件）；运行时 Apache-2.0 待 `runtime/` 落地时在 `runtime/` 下补（计划） |

后续若给仍为 `待定` 的条目找归属，优先补进地图 #10 的票或雾。
