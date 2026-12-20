# Koharu 设定索引（`docs/design/`）

把 `Koharu 小春项目启始文档/` 六份原始设定按主题整理成的一份**可导航设定索引**：每条设定都标了状态，顺着「落点」能找到拍板它的 ADR / spec / 票 / 调研，顺着「待定」能看到它还挂在哪张地图票或雾上。

- **原始六份保持原样不动**（只读来源）：`0项目脉络.md`、`1Koharu 小春.md`、`2界面.md`、`3图示.md`、`4肉摇.md`、`一些补充.md`。
- **现行口径优先级**：`GLOSSARY.md`（词汇）→ `docs/adr/0001`–`0007`（决策）→ spec #1 与票 #2–#9（v1）→ 已关闭的决议票 #12、#14（v2 学习模式）与调研 #11、#16 → 地图 #10 与开放票 #15、#17–#20。
- **整理口径**：保留原意、不改写成新立场、不发明新决策；散落多份文档的同一主题合并到一处；原始文件里已不再成立的表述按现行口径标 `已被取代`，并写一句「旧 → 新」对照；拿不准的标 `待定（未归类，待确认）`。
- **快照**：基于 `main` @ `093be9c`（2026-12-20），对应 wayfinder 票 #13（本目录由该票一次整理成型，不随票自动更新）。

## 状态图例

| 状态 | 含义 | 去哪找落点 |
| --- | --- | --- |
| `已定` | 已被 ADR / spec #1 / v1 票 #2–#9 / 已关闭的决议票 #12、#14（或其调研 #11、#16 已收进口径）拍板，或已被现行文档直接采纳 | 同行「落点 / 说明」 |
| `待定` | 尚未拍板，挂在开放的地图票 #15、#17–#20，或地图 #10 的「Not yet specified」雾上 | 同行指向票号或雾 |
| `待定（未归类，待确认）` | 原始设定里有，但现行票与雾都没有明确归属 | 需后续确认 |
| `已被取代` | 后续 ADR / spec / 决议 / 调研 / 口径改了口径 | 同行写「→ 取代者」与一句新旧对照 |
| `探索记录` | 备选名、被淘汰候选、参考来源、技术方案草稿、参数起点、执行顺序建议等；不是现行约定 | — |
| `待对齐` | 现行落点与原始取材之间有已知口径出入，暂不替它下结论 | 仅「五类报错与示例文案」：留待 v1 实现票 #3–#6 重校（见 [04 §4](04-diagram-beats-and-memory.md)） |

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
| spec #1 | v1 规格全文（范围、规则、协议子集、测试、Out of Scope） | 01–04 / 07 / 08 |
| 票 #2–#9 | v1 实现票（骨架/主题、报错与第一拍、便签、漫画、对照、记下疑惑、设置与多报错、验收与 README） | 01–04 / 07 |
| #11 / #16（已关闭） | 调研：选区→锚点的编辑器 API 边界；opencode CLI 子进程调用方式（文档分别在 `research/selection-anchor-apis`、`research/opencode-cli` 分支的 `docs/research/`） | 06 / 03 |
| #12 / #14（已关闭） | v2 学习模式闭环；选区桥方案与锚点协议扩充 | 04 / 06 / 07 |
| #15（开放） | 疑问与记忆的存储：JSON 还是 SQLite | 07 |
| #17（开放） | 运行时 ⇄ 插件协议与职责边界 | 06 |
| #18（开放） | v3 首个 AI 能力落点 | 01 / 06 |
| #19（开放） | 工作模式与 UndoRedo 可回放操作序列 | 01 / 06 |
| #20（开放） | 声音与角色表现力的交付顺序 | 02 / 05 |
| 地图 #10 | 路线图：v1 之后的长线定型；Notes 有 charting 口径，Not yet specified 是雾 | 全部 |
| `prototype/diagram-forms` 分支（`8d9103a`） | 一次性原型，三档主题的拍内容、token、文案以它为准（旧标签 B/C/D，不并回 main） | 02 / 04 |

## 文件地图

| 文件 | 整理的主题 | 主要来源 |
| --- | --- | --- |
| [01-positioning-and-principles.md](01-positioning-and-principles.md) | 需求起源与痛点、定位与体验原则、一句话总括的分句落点、明确不该做的事、建议的落地顺序 | `0项目脉络.md` §1、§2、§15–§17；`1Koharu 小春.md` |
| [02-character-and-copy.md](02-character-and-copy.md) | 名字与称呼（含备选名）、人设气质、配色气质（角色侧）、文案调性、README 一句话 | `1Koharu 小春.md`；`3图示.md` |
| [03-visual-and-rendering.md](03-visual-and-rendering.md) | 三色分层与硬规则、主题 token 派生、手写感、3D SubViewport 渲染与状态机、CharacterPack 渲染字段、已知坑、前端绘制形态 | `2界面.md`；`3图示.md`；`0项目脉络.md` §7 |
| [04-diagram-beats-and-memory.md](04-diagram-beats-and-memory.md) | 图示是什么、节拍交互与硬约束、形态候选与三档图示主题、报错捕获源/分类/模板文案（含待对齐）、触发与出场预算、记忆锚点与记忆书签、疑问与疑问模式 | `3图示.md`；`0项目脉络.md` §3、§4、§11 |
| [05-presence-jiggle-voice.md](05-presence-jiggle-voice.md) | 表现力总原则、动作库、肉摇（选型/参数/碰撞体/帧率/JiggleConfig）、口型、配音 | `4肉摇.md`；`3图示.md`；`1Koharu 小春.md` |
| [06-runtime-agent-and-work-mode.md](06-runtime-agent-and-work-mode.md) | 架构与运行时定位、agent 外接（opencode）、token 优化、协议与 schema、选区桥与锚点协议扩充、学习/工作模式、GodotPrompter 教学输出协议 | `0项目脉络.md` §5、§6、§8–§10；`一些补充.md` |
| [07-knowledge-and-privacy.md](07-knowledge-and-privacy.md) | 知识库定位与形态（四表 / 疑问 / 概念标签）、存储与隐私（本地 JSON、迁移） | `0项目脉络.md` §8、§11、§14；`3图示.md` |
| [08-cross-editor-and-open-source.md](08-cross-editor-and-open-source.md) | 跨编辑器、开源社区参考（借什么不借什么）、仓库结构与文档布局、许可证、角色资源与开源姿态 | `0项目脉络.md` §8、§12–§14；`1Koharu 小春.md` |

## 状态计数

按条目计（表格中每个标注行算一条；README 不计入）：

| 文件 | 已定 | 待定 | 待定（未归类，待确认） | 已被取代 | 探索记录 | 待对齐 | 合计 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 01 定位与体验原则 | 31 | 6 | 2 | 6 | 0 | 0 | 45 |
| 02 角色与文案 | 19 | 3 | 0 | 2 | 3 | 1 | 28 |
| 03 视觉与渲染 | 43 | 4 | 1 | 8 | 8 | 0 | 64 |
| 04 图示·节拍·记忆锚点 | 50 | 5 | 2 | 8 | 1 | 2 | 68 |
| 05 表现力（肉摇·配音·口型） | 11 | 15 | 0 | 0 | 11 | 0 | 37 |
| 06 运行时·agent·协议·工作模式 | 38 | 16 | 2 | 3 | 6 | 0 | 65 |
| 07 知识库与隐私 | 8 | 4 | 0 | 4 | 1 | 0 | 17 |
| 08 跨编辑器与开源姿态 | 13 | 4 | 2 | 3 | 10 | 0 | 32 |
| **合计** | **213** | **57** | **9** | **34** | **40** | **3** | **356** |

## 速查：已被取代的口径对照

| 旧口径（原始六份） | 现行口径 | 依据 |
| --- | --- | --- |
| `addons/mentor/`；`--mentor-*` token；`MentorTheme.gd` | `addons/koharu/`；token 统一 `koharu` 前缀（`ink` / `line` / `surface` / `error` / `warn` / `info` / `accent`）；命名统一 `koharu` | GLOSSARY（_Avoid_: mentor）/ spec #1 / 票 #2 验收 / 票 #9 |
| `character_packs/koharu/`：正式 3D 模型放进公开仓库 | 正式 koharu 模型不进公开仓库、放本地目录即可加载；公开库只带满足契约的轻量占位角色 | spec #1 / 地图 #10 Notes（charting） |
| 「无感」 | 「可忽略的在场」（是「可忽略」，不是「不出现」） | GLOSSARY / spec #1 |
| 用 `EditorDebuggerPlugin` 等钩子捕获错误/调试输出 | `Logger` + `OS.add_logger`（Godot 4.5+），只收编辑器进程内 error 级错误；不含运行中游戏的报错；warning 不主动触发 | ADR 0006 / 调研 #11 §7 |
| 三分支思维导图（原型形态 A） | 淘汰，不进 v1 | ADR 0007 |
| 三档旧名：便利贴 + 箭头 / 三步小漫画 / 对比卡；原型旧标签 B 默认 / C 更深一层 / D 老手 | 便签 / 漫画 / 对照（`note` / `comic` / `contrast`），默认便签（原型只作视觉参照，仍用旧标签） | ADR 0007 / spec #1 |
| 「第一版先做便利贴 + 箭头和三步小漫画两种形态」 | 三档并存、用户可切换 | ADR 0007 |
| 一个图示 3–6 个节拍；节拍示例含「配音读这一句」 | v1 每档 4 拍、无配音（配音与节拍对齐挂 #20） | spec #1 / 票 #4–#6 / ADR 0005 |
| 手写墨色：当前全亮、已读 60%、未读淡入；便签底 85% 不透明 | 当前拍强调色焦点、已读 0.55 透明度、未读隐藏；便签纸底 88% 不透明 | spec #1 / 票 #4 |
| 取色 `get_editor_theme()`；强调色从 `accent_color` 派生或「暖橙或青绿」 | token 从 `EditorSettings` 的 `interface/theme/base_color` 与 `accent_color` 派生；强调色定为春芽绿 `#8FBF7F`（浅色 `#6E9E62`），樱粉只做小细节 | spec #1 / `2界面.md` §1.2 |
| 覆盖层用 `_forward_canvas_draw_over_viewport` / `_forward_3d_draw_over_viewport` | 通用覆盖层用 `set_force_draw_over_forwarding_enabled()` + `_forward_*_force_draw_over_viewport` + `update_overlays()`；v2 疑问模式另用临时全窗口透明 overlay Control | 调研 #11 §8 / #14 |
| 锚点字段 `control_path` | `region`（区域名 + 控件类/路径 + 选区矩形）；v1 的 `editor` + `error` 原样不动 | #14 |
| 知识库 SQLite 起手四表（锚定记录、疑问、概念标签、解答状态）+ `memory` 类型；手动概念标签 | v1 落本地 JSON `EditorPaths.get_data_dir()/koharu/notes.json`；只自动打锚点类型标签，不做手动概念标签；是否上 SQLite → #15 | ADR 0006 / spec #1 / #12 / #15 |
| 模型选择：独立本地服务，先走 Ollama / LM Studio 式接口层 | 本地运行时不直接调用模型、不持有密钥；经短生命周期 CLI 子进程调用用户已登录的 agent CLI | ADR 0003 |
| 先接 opencode 或 codex 之一 | 唯一先行的 `AgentAdapter` = opencode；codex 不再考虑 | 地图 #10 Notes（charting） |
| 落地顺序：报错闭环 → 运行时 → SQLite → 选区桥 → 多 agent → 跨编辑器 | v1 报错闭环 → v2 学习模式补全（选区桥 + 疑问记录 + 记忆回放）→ v3 运行时 + opencode；其余待定 | 地图 #10 Notes（charting） |
| 报错闭环带「一句柔和配音」；v1 含配音/肉摇/口型 | v1 全程静音，无肉摇、无口型；SpringBone 肉摇、振幅驱动口型、配音延后（阶段与顺序挂 #20） | ADR 0005 / spec #1 |
| 独立配置 dock 放配置、知识库查询、历史疑惑列表（`add_to_dock()`） | v1 走 `EditorSettings` 设置项；独立 dock / 浏览界面待定（地图 #10 雾） | spec #1 / #8 / 地图 #10 |
| 主名 `godot-koharu`；agent 是「陪伴者、同学、老师」 | 代码与标识符统一 `koharu`；角色是邻家同学（_Avoid_: 老师） | GLOSSARY |
| Godot 4.4+ | 最低目标 Godot 4.5+（`Logger` 自 4.5 起可用） | spec #1 / ADR 0006 |
| `docs/design.md`、`docs/jiggle-character.md`、`docs/visual-theme-and-character-render.md` | 根 `GLOSSARY.md` + `docs/adr/` + `docs/agents/` + `docs/design/`（本目录）+ `docs/research/`（调研分支） | 仓库现状 / #13 |

## 已知的「待对齐」项

「五类报错」（空实例 / 找不到成员 / 类型不匹配 / 索引越界 / 解析或语法错误）与原型三档示例文案取材自**运行期报错**（原型示例：`res://scripts/flower_pot.gd:42` 的 `Invalid call. Nonexistent function 'get_child' in base 'Nil'.`，即 `Nil.get_child`）。ADR 0006 已把 v1 捕获源换成 `Logger`（只收编辑器进程内的 error 级脚本/引擎错误），两者取材口径有出入；spec #1 与票 #3–#6 仍沿用这五类与原型文案。本索引按现状标 `待对齐`（见 [04 §4](04-diagram-beats-and-memory.md) 的 2 条与 [02 §6](02-character-and-copy.md) 的 1 条，共 3 条），留待 v1 实现票 #3–#6 重校，不替它下新决定。

## 尚未归类的 `待定`（9 条）

原始设定里有、但现行 ADR / spec / 地图票与雾都没有明确归属的条目，已标 `待定（未归类，待确认）`：「反复撤销」作为轻动触发；「可征求意见是否开关或弹出」；独立窗口用于「展开大图示 / 长动画」的例外；可选「展开详细」；记忆锚点的「自动摘要」由谁生成；「当前编辑器模式（主屏）」作为锚点字段；运行时的 HTTP 接口（#17 只列 WebSocket）；`examples/` 目录；许可证（插件 MIT + 运行时 Apache 2.0 的原始建议）。后续若给它们找归属，优先补进地图 #10 的票或雾。
