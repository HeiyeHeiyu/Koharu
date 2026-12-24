# 06 · 运行时 · agent · 协议 · 工作模式

> 来源：`Koharu 小春项目启始文档/0项目脉络.md`（§5 与 MCP/CLI 的关系、§6 架构分层、§8 技术栈、§9 Agent 外接层、§10 学习模式与工作模式、§15 落地顺序 3/6）、`一些补充.md`（GodotPrompter）。
> 状态图例与口径见 [README.md](README.md)。选区→锚点协议与选区桥的技术决议在 §4；疑问的交互见 [04 §7](04-diagram-beats-and-memory.md)、存储见 [07](07-knowledge-and-privacy.md)。

**总口径**：v1 不接 LLM、不启动运行时或子进程（ADR 0004 / spec #1）。阶段顺序（地图 #10 Notes：charting 2026-12-20 + 10 票关闭后的阶段顺序）：**v1 报错时的角落同学 → v2 学习模式补全（选区桥 + 疑问记录 + 小本子回放，纯本地、不接 LLM；spec #21 / 票 #22–#26）→ v3 本地 Go 运行时 + opencode 适配器 + 疑问自由回答 → v4 表现力包 → v5 工作模式**；更远项留在地图 #10「Not yet specified」雾。v1 之后的决议已于 2026-12-20 晚全部关闭：**#17**（运行时 ⇄ 插件协议：仅本地 WebSocket + 信封 + 归一化）、**#18**（v3 首个 AI 能力 = 疑问的自由回答）、**#19**（工作模式与 `undoable_actions`）、**#20**（v4 = 表现力包、v5 = 工作模式）。

## 1. 总体架构与运行时定位

| 设定 | 状态 | 落点 / 说明 |
| --- | --- | --- |
| 已确定的边界：插件做薄、运行时做哑、agent 可换、所有 AI 写入可撤销、学习模式和工作模式共享同一条元数据管道 | 已定 | ADR 0002（写入经 `EditorUndoRedoManager`）/ ADR 0003（运行时只做路由、上下文组装、结果归一化）/ spec #1（插件薄前端、只读）；「共享元数据管道」与工作模式落地见 #19 决议 |
| 四层架构蓝本：编辑器内选区与元数据提取层（`EditorPlugin`）→ 上下文组装与静默存储层 → 可忽略的交互层（原文「无感交互层」）→ LLM/Agent 适配层 | 已定 | 分层蓝本（ADR 0003 / ADR 0001）；v1 只做第 1、3 层的本地形态（ADR 0004 / spec #1）；运行时各层协议与上下文组装见 #17 决议 |
| 本地运行时：Go 单二进制优先（Python 可接受）；职责三件事——路由、上下文组装、结果归一化 | 已定 | 地图 #10 Notes（charting：v3 = 本地 Go 运行时 + opencode 适配器）；ADR 0003（职责）；协议与职责边界见 #17 决议 |
| v1 不接 LLM、不启动本地运行时：报错图示由内置规则与模板生成，接口上保留「内容提供者」接缝 | 已定 | ADR 0004 / spec #1（Out of Scope：LLM、本地 Go 运行时、agent CLI 适配、MCP 薄壳） |
| 运行时侧不做独立前端；只暴露本地 JSON 接口，插件是唯一消费者 | 已定 | #17 决议：运行时只经本地 WebSocket（仅绑 `127.0.0.1`）与插件通信，插件是唯一消费者；传输、信封与归一化见本节下方各行 |
| 运行时的接口是 HTTP（原始写「本地 HTTP / WebSocket JSON 接口」） | 已被取代 | → #17 决议。旧：本地 HTTP / WebSocket JSON 接口 → 新：仅本地 WebSocket，绑定 `127.0.0.1`，端口在 `EditorSettings` 可配；HTTP 接口不做 |
| 桥接层：本地 WebSocket，端口可配置（`EditorSetting` / 编辑器设置）、插件主动外连、自动重连、只传结构化 JSON 不做逻辑决策 | 已定 | #17 决议：本地 WebSocket 仅绑 `127.0.0.1`，端口在 `EditorSettings` 可配；插件作客户端主动连（`WebSocketPeer` 轮询、断线退避重连）；只传结构化 JSON |
| 队列派发：Godot 编辑器 API 对主线程敏感，WebSocket 回调不直接调编辑器 API，append 到 `command_queue` 在主线程消费 | 已定 | #17 决议：收到消息只 append 主线程队列，主线程消费后才碰编辑器 API；调研 #11 §9 第 21 条同向 |
| 派发生命周期：非阻塞 dispatch、异步结果回传（每次 dispatch 是短生命周期子进程，不维护长进程） | 已定 | #17 决议：单飞；每次 dispatch 起短生命周期子进程，默认超时 60s 可配（到点杀进程树回 `error: timeout`），`cancel` 杀进程回 `error: cancelled`，忙时回 `busy`，结果回主线程落地；插件发送非阻塞；ADR 0003（短生命周期 CLI 子进程） |
| 插件只发结构化锚点摘要，不发整张截图、不发完整场景树 | 已定 | #17 决议：上下文组装 = 紧凑锚点摘要 + 当前问题/节拍 + 最近动作名 + 必要最小代码片段（锚点附近 ±3 行含行号）+ editor 与版本、项目名（不带用户绝对路径）；绝不发整张截图、完整场景树、整份脚本；token 上限 ≤4k，预留领域技能注入位；其中「以结构化锚点而非截图」已是 ADR 0001 |
| 配置走编辑器内 dock；以后要脱离编辑器配置再考虑 Go `embed` 静态 HTML | 已被取代 | → spec #1（v1 走编辑器设置项；Out of Scope：独立的配置 dock 面板）/ #8 / spec #21。旧：dock 放配置、知识库查询、历史疑惑列表 → 新：v1 用 `EditorSettings` 自定义前缀键；独立 dock / 知识库浏览界面 → 待定（地图 #10 雾：等 v2/v3 数据形态稳定；v2 spec #21 Out of Scope 也列「独立配置 dock / 知识库浏览面板」）；Go `embed` 静态 HTML 的设想未进任何票 |
| 不从零写连接层：可复用 Godot MCP 插件的 `EditorPlugin` 骨架、WebSocket 客户端、自动重连、端口配置、生命周期管理；删除写入命令 | 探索记录 | 实现参考建议（「同源不同向」）；现行约束：v1 插件只读（spec #1）；WebSocket 连接层已由 #17 决议拍板（本地 WebSocket 127.0.0.1、插件客户端主动连、退避重连、消息进主线程队列） |
| 读取类能力（当前场景、选中节点、场景树、打开资源、检查器属性、最近操作等）改造成被动状态提供者 | 已定 | #14 决议的 exact 层采集字段（见 §4）与 #17 决议的上下文组装（紧凑锚点摘要 + 当前问题/节拍 + 最近动作名 + 最小代码片段） |

## 2. agent 外接（CLI 默认，opencode 唯一先行）

| 设定 | 状态 | 落点 / 说明 |
| --- | --- | --- |
| agent 无关的本地运行时：插件只跟运行时说一套固定协议，插件不关心背后是哪家 agent | 已定 | ADR 0003 / 地图 #10 Notes（charting） |
| **CLI 作为默认路径与真实来源**（token 消耗低，只把工具输出放进上下文）；**MCP 作为以后可加的薄适配壳**，从 CLI schema 机械派生，不是底座；不让运行时长成第二个 MCP server | 已定 | ADR 0003；地图 #10（Out of scope：一开始支持多家 agent CLI） |
| 对外通过 CLI 子进程调用用户已安装并已登录的 agent CLI；每次 dispatch 是短生命周期子进程；认证留在各家 CLI 内部，运行时不碰密钥 | 已定 | ADR 0003；地图 #10 Notes（charting）/ #16 调研 |
| 第一个也是唯一先做的真实 `AgentAdapter` = **opencode** | 已定 | 地图 #10 Notes（charting：opencode；codex 已卸载、不再考虑）；调研 #16 |
| 原始设定里的另一个候选 codex /「先接 opencode 或 codex 之一」 | 已被取代 | → 地图 #10 Notes（charting）。旧：opencode 或 codex 二选一 → 新：只做 opencode 适配器，codex 不再考虑 |
| 先写 `AgentAdapter` 接口，实现一个，另一个留空；不一开始支持多家 agent | 已定 | 地图 #10 Notes（charting）/ ADR 0003 / 地图 #10（Out of scope） |
| opencode 调用形态：`opencode run --format json --agent plan`（无位置参数时 prompt 从 stdin 读到 EOF；`--format json` 是 NDJSON，`text` 是增量不是全文；退出码 0 / 1 / 130 / 143） | 已定 | #16 调研（`research/opencode-cli` 分支 `docs/research/opencode-cli.md`，基线 OpenCode v2.6.6，未实测）；地图 #10 Decisions |
| 超时与取消：opencode 无内置超时、`run` 无 `--cwd`；运行时须自套 `context.WithTimeout` 并杀进程树；长 prompt 走 stdin | 已定 | #16 调研 / 地图 #10 Decisions |
| 只读姿态：没有 `--read-only` flag；学习模式用 `--agent plan` 且不加 `--auto`（非交互自动拒绝 `ask` 权限并反馈给模型）；但 plan 仍允许被用户配置放行的 shell，**不是硬只读** | 已定 | #16 调研；只读边界由 #19 决议的三道硬闸守住（见 §5） |
| Windows 行为：无 SIGTERM/SIGINT 投递，`kill()` 是硬终止（拿不到 143/130）；长 prompt 走 stdin 避开命令行长度限制；不要清空 `USERPROFILE` / `APPDATA`；后台服务默认端口 28894（详见 #16 调研） | 已定 | #16 调研（Windows 与 Git Bash 行为） |
| 每次 `run` 新建会话（可用 `--archived`）；建议运行时做 `opencode --version` 主版本门槛；已知 open issues（挂起、JSON 不含子代理事件等） | 已定 | #16 调研（已知限制与风险清单） |
| MCP 薄壳何时按需派生 | 已定 | #17 决议：MCP 薄壳 v3 不做（真有第二个 MCP 客户端需求再从 schema 派生）；ADR 0003 已定它是可选的薄适配层 |
| 多 agent 路由 | 待定 | 地图 #10 雾（「多 agent 路由、渐进披露 schema、上下文缓存——等运行时与 opencode 适配器跑起来才看得清」） |
| token 优化第 1 层：CLI 默认路径，避免 MCP schema 全量入上下文 | 已定 | ADR 0003 |
| token 优化第 2 层：渐进披露（先给紧凑能力卡片，详细 schema 需要时再加载） | 待定 | 地图 #10 雾（同上） |
| token 优化第 3 层：上下文复用（会话级缓存、稳定前缀、丢弃过期历史、去重工具定义，避免不必要的第二轮模型往返） | 待定 | 地图 #10 雾（同上） |
| 参考模式：central-mcp 的纯路由器思路 / 非阻塞 dispatch / dispatch-router preamble；orchestrator-mcp-server 的「CLI 即 agent」；fak 的 agent 边界/内核、上下文复用、journaling、恢复 | 探索记录 | 调研参考，不是现行约定 |

## 3. 协议（`protocol/`，最小 JSON schema）

| 设定 | 状态 | 落点 / 说明 |
| --- | --- | --- |
| 手写最小 JSON schema 先定下来（原始设定称「唯一必须先造的小轮子」）；与 README 不变量一起先行 | 已定 | spec #1（`protocol/` 最小 JSON schema v0，沿用设计文档草稿字段名；票 #4 落地） |
| 锚点字段 v1：`editor`、`error`（`file`、`line`、`function`、`message`、`stack`，`category` 由分类器补）；`control_path`、`scene_node`、`resource`、`property`、可选 `recent_actions` 在 schema 里列为 reserved / 可选，v1 不填 | 已定 | spec #1 / 票 #4（`protocol/` 有最小 JSON schema 与字段说明；v1 输出不含 reserved 字段） |
| 输出字段 v1：`kind: "diagram"`、`anchor_ref`、`payload`（`theme`: `note` / `comic` / `contrast`；`beats[]` 每拍含 `id`、`text`、`focus`、可选 `code_ref`） | 已定 | spec #1 / 票 #4 |
| `kind` 的 `hint` / `steps` / `explain` 与 `undoable_actions` 列为 reserved，不进 v1 输出 | 已定 | spec #1；#17 决议：v3 启用 `result.output.kind` 的 `explain` / `steps` / `hint` 与 `undoable_actions`（`progress` 流式事件暂不做）；`undoable_actions` 首版形态见 #19 决议（§5） |
| 记忆字段 v1：`id`、`anchor`（快照）、`theme`、`beats`、`created_at`、项目上下文 | 已定 | spec #1 / 票 #7 |
| 原始草稿锚点字段（`editor`、`control_path`、`scene_node`、`resource`、`property`、`error`、`recent_actions`）与输出字段（`kind`、`anchor_ref`、`payload`、`undoable_actions`） | 已定 | 字段名被 spec #1 沿用；v2 的锚点扩充与 `control_path` 的取代见 §4 |
| README 不变量（不移动光标、不改选中、不弹模态、不阻塞输入、AI 写入经 UndoRedo、默认静默出场预算） | 已定 | 票 #9（写进 README）；GLOSSARY「可忽略的在场」「出场预算」；ADR 0002；找功能带路为单次授权例外（ADR 0012，仅触发 + 选定候选那一次、仅本地目录 recipe） |
| 找功能（v3 之后的方向）：找功能只做找、带路与讲解，不替用户执行功能本身；模型不生成导航步骤、不直接碰界面，带路只走本地目录白名单 recipe；学习模式只读闸不放宽 | 已定 | ADR 0012；GLOSSARY「找功能」「带路」「未收录（只指路）」；wayfinder 地图 #61 决议（#64–#71）；规格「Koharu 找功能规格」 |

## 4. 选区桥与锚点协议扩充（v2 已定口径：#12 / #14）

背景：调研 #11（`research/selection-anchor-apis` 分支 `docs/research/selection-anchor-apis.md`，基线 Godot 4.7-stable，未实机冒烟，待验点见其 §11）划定编辑器 API 边界；交互由 #12 定义，技术方案与 schema 由 #14 定义；v2 规格 spec #21（票 #23 精确锚点采集与置信度、票 #24 小本子与回放定位）。

| 设定 | 状态 | 落点 / 说明 |
| --- | --- | --- |
| 不截图、不 OCR，直接走编辑器 API 拿结构化数据；视觉选区只是用户表达「我关注这里」的手势 | 已定 | ADR 0001 / GLOSSARY「锚点」「选区」 |
| 不追求完美语义 ID；「够用的结构化标识 + 编辑器当前状态」比高清截图有价值得多 | 已定 | ADR 0001；细化：#14 的 `confidence`（exact / mixed / approximate）与 `region` 兜底 |
| 覆盖层：疑问模式激活时在 `EditorInterface.get_base_control()` 最上层临时挂全窗口透明 overlay `Control`（`mouse_filter = STOP`，仅疑问模式存在），拖拽画选区、松手隐藏恢复穿透，Esc 退出 | 已定 | #14 决议 |
| 采集策略：分层采集 + 显式 `confidence`——精确层取检查器 edited object + selected path、脚本编辑器 line/column、`EditorSelection` 的 scene_file + 相对 node_path + class、resource_path、scene_file_path、UndoRedo 动作名；拿不到就落 `region`（区域名 + 控件类/路径 + 选区矩形）；标 `exact / mixed / approximate` | 已定 | #14 决议；调研 #11 §0、§10 |
| 锚点 schema 顶层沿用草稿字段名、各为可选小对象：`scene`、`scene_node`、`resource`、`property`、`script`、`region`、`recent_actions`、`confidence`、`captured_at`；v1 的 `editor` + `error` 原样不动；缺省字段不写 | 已定 | #14 决议 |
| `control_path` → `region` | 已被取代 | → #14 决议。旧：`control_path`（控件路径）→ 新：`region`（区域名 + 控件类/路径 + 选区矩形）取代 `control_path`；调研 #11 §10 建议 `control_path` 只作瞬时/可失效描述、找不到降级到「区域名」 |
| 失效判定：逐字段重校验 + 行指纹 `line_text_hash`；全中 `located` / 部分或仅 region `partial` / 全失 `stale`（显示摘要 + 问句 + 「原位置已变化」） | 已定 | #14 决议 / #12 决议 |
| `AnchorCollector` 契约：`collect(selection, editor_state) → anchor`、`resolve(anchor)`、`revalidate(anchor)`；v2 只实现 Godot 版；`anchor.editor` 标明是哪家采集器 | 已定 | #14 决议；GLOSSARY「锚点采集器」 |
| 原始设定里列出的锚点元数据：控件类型与路径、场景节点路径、当前打开资源/场景、检查器属性名、最近操作历史、错误类型/行/相关节点 | 已定 | 拆进 `scene` / `scene_node` / `resource` / `property` / `script` / `recent_actions` / `error` 字段（#14）；详细可用性见调研 #11 §0（如悬停控件与悬停属性只能近似、2D/3D 视口拾取无公开 API） |
| 原始设定里的「当前编辑器模式（主屏 2D/3D/Script/Game）」 | 已被取代 | → #14 决议 / 调研 #11 §0。旧：把「当前编辑器模式（主屏）」作锚点字段 → 新：不采纳；调研 #11 §0 判定只有本地化的 `main_screen_changed` 信号、名字是本地化文本、无 getter；#14 锚点 schema 用 `region` 的区域名（inspector / scene_tree / script_editor / filesystem / viewport_2d / viewport_3d / unknown）替代 |
| 悬停控件 / 悬停属性名（只能近似，如 `gui_get_hovered_control()`、遍历 `EditorProperty` 行） | 已定 | 调研 #11 §0 / §10；#14 决议的采集以精确层 + `region` 兜底；spec #21（Implementation Decisions）：悬停类 API 只作近似参考，不进 exact |
| 若将来要读运行中游戏的报错：只能走游戏侧上报（`EngineDebugger.send_message("koharu:…", [...])`） | 待定 | 调研 #11 §7.2；ADR 0006 已定 v1 不捕获运行中游戏报错，留待将来游戏侧上报通道；是否立项未定 |
| 覆盖层绘制常驻钩子：通用覆盖层用 `set_force_draw_over_forwarding_enabled()` + `_forward_canvas_force_draw_over_viewport` / `_forward_3d_force_draw_over_viewport` + `update_overlays()`；2D 无 always 输入转发，输入走插件 `_input` 或 `_handles()`；force 覆盖层仍画在编辑器标尺/焦点框之下 | 已定 | 调研 #11 §8（v2 覆盖层为疑问模式内的临时 overlay Control：#14） |
| 调研 #11 的 5 项待实机冒烟点（2D overlay 坐标、`EditorProperty` 复杂行、`Logger` 线程、脚本主屏隐藏时几何、3D 分屏 overlay↔camera） | 待定 | 调研 #11 §11；2D/3D overlay 相关随 v2 实现（spec #21 Further Notes 列出的待验证项：`EditorProperty` 行悬停遍历准确率、主屏未激活时 `get_base_editor()` 几何、多光标 / 外部编辑器边界），`Logger` 线程项在票 #3 验收实机确认 |

## 5. 学习模式与工作模式

| 设定 | 状态 | 落点 / 说明 |
| --- | --- | --- |
| 默认学习模式：AI 只读、只解释、只留记号 | 已定 | GLOSSARY「学习模式 / 工作模式」/ spec #1（v1 只做只读学习模式） |
| 模式切换的粒度是**单次动作**，不是全局开关 | 已定 | GLOSSARY「学习模式 / 工作模式」 |
| 当用户说「帮我做」时，那一次任务进入工作模式 | 已定 | 原则：GLOSSARY / ADR 0002；#19 决议：不做全局开关，单次动作级——在问句卡/结果卡点「帮我做」或输入「/做」，只有这一次请求进入工作模式，下一次回到学习模式 |
| 运行时返回的是**可回放的操作序列**，而不是既成事实；经用户确认后由插件通过 `EditorUndoRedoManager` 落地 | 已定 | ADR 0002（原则）；#19 决议：`undoable_actions` 为受约束的声明式列表（每步 `{op, target, params}`，target 用锚点引用/节点路径/资源路径/脚本行）；首版只允许 `set_property` 与 `edit_script`（按行替换，带 `expected_old_hash` 行指纹），结构操作留后续；结果先预览 diff 逐条可勾选（默认全选）→ 点「应用」后用 `EditorUndoRedoManager` 构造一次复合 action 落地，一次 Ctrl+Z 或「撤销」按钮撤回整组 |
| AI 的每一笔写入可见、可撤销；「实现好了现场讲解加实操练习」才成立 | 已定 | ADR 0002（原则）；#19 决议：应用后自动生成可回放讲解节拍（每个操作一拍：改了什么 → 为什么 → 在哪看效果），默认收起不打断，快捷键展开逐拍回放，可「记下」 |
| 学习模式和工作模式共享同一条元数据管道，只是输出端不同（学习模式把选区/报错元数据变成图示和解释；工作模式把同一上下文送给 LLM 做代码生成，经 undo 栈落地后复用图示能力讲解） | 已定 | 原则（ADR 0002 / ADR 0003）；#19 决议：学习模式 dispatch 带 `mode=learn/readonly`，工作模式由用户单次显式发起（「帮我做」/「/做」） |
| 工作模式在 v1 不做（v1 只读） | 已定 | spec #1（Out of Scope：工作模式（AI 写入经 UndoRedo）） |
| 学习模式默认只读的边界怎么守住（含 opencode `--agent plan` 非硬只读的问题） | 已定 | #19 决议三道硬闸：① 学习模式 dispatch 带 `mode=learn/readonly`，运行时强制 `--agent plan` 不加 `--auto`；② 插件只在收到含 `undoable_actions` 的结果且用户点「应用」时才碰 `EditorUndoRedoManager`，AI 文本不能直接触发写入；③ 工作模式请求由用户显式发起，一次 dispatch 一授权，确认前不落地 |
| Lattice 的设计哲学：AI 不是旁边的聊天框，而是和学习者共用一张工作台的第二个使用者，各有各的地盘，每次动手都看得见、退得回 | 探索记录 | 设计参照（与 ADR 0002 同向） |

## 6. 教学输出协议（GodotPrompter 参照，`一些补充.md`）

| 设定 | 状态 | 落点 / 说明 |
| --- | --- | --- |
| GodotPrompter 的定位：不是要「集成」的依赖，而是学习模式输出协议和教学边界的设计参照 | 探索记录 | 参考范本 |
| Mentor Mode 的五段式结构（① Godot 概念 + 为什么是这个节点；② 编辑器里的设置步骤；③ 带注释的 GDScript 或 C#；④ 运行后要验证什么；⑤ 一个建议的下一步）作为 `explain` / `steps` 类型的 payload 模板 | 已定 | #17 决议：`explain` / `steps` 的 payload 采用 GodotPrompter 五段式（概念定位 → 编辑器位置 → 操作步骤/代码 → 验证什么 → 下一步）；解析失败降级 `kind: hint` 纯文本；原型参考见 `一些补充.md`；v3 启用（#18 决议：五段式当节拍文案骨架） |
| 设计边界：「Mentor mode 包裹领域技能，而不是替代它们」；「不加载领域技能、直接从通用知识回答」是首要反模式；「一个自信但错误的点击路径，比沉默更糟」；编辑器指引限制在「今天可验证」 | 探索记录 | 参考原则；#17 决议已采用五段式 payload 模板（`explain` / `steps`），归一化与解析失败降级 `hint` 见 #17 决议 |
| 运行时的 prompt 组装层做一个「GodotPrompter 技能注入」钩子（送锚定上下文前先让 agent 加载对应技能） | 已定 | #17 决议：上下文组装预留领域技能注入位（具体注入内容未见单列）；原始设定里的设想 |
| token 纪律参照：每个 `SKILL.md` 16KB 的 token 预算、技能按需加载、不一次性全量注入；`AGENTS.md` 等入口文件与工具名映射的多平台 bootstrap | 探索记录 | 与「渐进披露 / 上下文复用」同向（后者见 §2 待定雾区）；多平台 bootstrap 只作参考（现行只考虑 opencode：地图 #10 charting） |
