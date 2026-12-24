# Koharu 协议（`protocol/`）

先于代码落地的「最小 JSON Schema」：锚点怎么描述、图示 / 回答输出长什么样、记下疑惑怎么写进 `notes.json`，以及 v3 插件与本地运行时、运行时与 opencode 插件之间的消息契约。

- 文件：`protocol/koharu.schema.json`（JSON Schema draft 2020-12），用 `#/$defs/<name>` 取用各子 schema：
  - 锚点与上下文：`anchor`、`error`、`scene`、`scene_node`、`resource`、`property`、`script`、`region`、`recent_actions`、`confidence`
  - 输出与动作：`beat`、`diagram_payload`、`output`、`action`、`answer_payload`、`hint_payload`
  - 本地存档：`record`、`notes_file`、`answer`、`session`
  - v3 插件与运行时消息：`client_message`、`server_message`、`msg_hello`、`msg_hello_ok`、`msg_dispatch`、`msg_cancel`、`msg_ping`、`msg_pong`、`msg_shutdown`、`msg_result`、`msg_error`、`msg_busy`、`dispatch_payload`、`question_payload`、`dispatch_context`、`code_excerpt`、`dispatch_options`、`result_payload`、`error_payload`
  - 找功能增补：`msg_find`、`find_payload`、`finder_entry`、`find_options`、`finder_explain`、`finder_candidate`、`finder_payload`
- 决策依据：`docs/adr/0001`–`0012`；wayfinder 决议 #12 / #14 / #15 / #17 / #18 / #19 / #20 / #32–#45；v1 spec #1、v2 spec #21；设计见 `docs/design/06-runtime-agent-and-work-mode.md`、`07-knowledge-and-privacy.md`。

## 版本与谁用哪些

| 阶段 | 用到的定义 | 说明 |
|---|---|---|
| **v1** 报错时的角落同学 | `anchor`（只填 `editor` + `error`）、`output`（`kind: "diagram"`，`payload.theme` ∈ `note` / `comic` / `contrast`，`beats` 4 拍）、旧版 `notes.json` 记录 | 规则/模板生成，不经过运行时；`anchor_ref` 是本次图示所引用的锚点标识 |
| **v2** 学习模式补全 | `anchor` 的可选对象（`scene` / `scene_node` / `resource` / `property` / `script` / `region` / `recent_actions` / `confidence` / `captured_at`）、`record`、`notes_file` | 缺省字段不写；`confidence` = `exact` / `mixed` / `approximate`；草稿里的 `control_path` 并入 `region.control_path` |
| **v3** 本地运行时 + opencode | `client_message` / `server_message` 与 `msg_*` / 载荷、`output` 的 `kind: explain / steps / hint`、`record.answer`、`record.session`、`action`（`undoable_actions` 仅工作模式保留位） | 仅用户主动触发；学习模式只读；`notes_file.version` 仍 2；桥协议 `bridge: 1` 见下 |
| **找功能（finder，v3 之后可选能力）** | `msg_find`、`finder_entry`、`finder_explain`、`finder_candidate`、`finder_payload`、`output.kind = "finder"` | `protocol: 1` 可选增补，不升协议号；目录数据不在 schema；不写 `notes.json`；见下「找功能」 |

## 要点

- **锚点**：`editor` 必填（`"godot"`，为跨编辑器留位）。精确语义来自编辑器持久状态；拿不到就落 `region` 并标 `confidence`。`recent_actions` 只是本地化动作名，不含对象与时间戳。
- **错误分类** `error.category`：`parse_syntax` 解析/语法错误 · `undeclared_missing_member` 未声明标识符/找不到成员 · `type_mismatch` 类型不匹配 · `call_argument` 参数/调用错误 · `resource_engine` 资源加载/引擎错误 · `fallback` 通用兜底。规则与文案见 `docs/content/v1-error-copy.md`。
- **输出**：`output.kind` 五值（`diagram` / `explain` / `steps` / `hint` / `finder`）；v1 只写 `diagram`。`undoable_actions` 只在工作模式由运行时返回，未确认前不落地；v3 学习模式永不返回。
- **notes.json**：路径 `EditorPaths.get_data_dir()/koharu/notes.json`；v2 顶层 `{version: 2, records: [...]}`。**v1 旧记录**（无 `version`、无 `type`/`anchor_type`，形如 `{ "records": [ {id, anchor, theme?, beats?, created_at, project} ] }`）读时按 `memory_anchor` 兼容；写回时升级为 v2 并先备份 `notes.json.bak`。
- **校验**：实现时可用任意 JSON Schema 2020-12 校验器按 `#/$defs/<name>` 校验；GUT 测试亦可用字段断言对照本 schema。文档里的「reserved / 预留」字段只声明不实现，不写入 v1 输出。

## v3 插件与运行时（`protocol: 1`）

- **协议版本**：整数 `protocol: 1`（破坏性变更才 +1）；只在就绪行与 `hello` / `hello_ok` 带，信封每条消息不重复带 `protocol`。兼容条件：`protocol` 精确相等，且 runtime 版本不低于插件内置最低版本（v3 首发 `0.1.0`）；`hello.runtime` 是插件要求的最低运行时版本，运行时检查自身版本不低于它。
- **就绪行**：runtime 监听成功后向 stdout 输出单行 `KOHARU_READY {"port":54321,"runtime":"0.1.0","protocol":1}`；stdout 仅此一行，诊断走 stderr 与 `runtime.log`。插件按 `KOHARU_READY ` 前缀解析，只把 `hello_ok` 当握手成功。
- **访问门票**：环境变量 `KOHARU_RUNTIME_TOKEN`（每次拉起由插件生成 32 字节随机 hex 的 64 位串）；runtime 读不到即拒启。token 放 WS 首条 `hello.payload.token`（不走 URL 或 HTTP 头）；缺失或校验失败回 `error`（`unauthorized` / `protocol_incompatible`）后关连接；5 秒内无合法 `hello` 或首条不是 `hello` 直接关；保留 `coder/websocket` 默认 Origin 校验。
- **消息集合**（统一信封 `{id?, type, payload}`；`id` 必带的消息其响应原样回传 `id`）：

| 方向 | `type` | `id` | `payload` |
|---|---|---|---|
| 插件到运行时 | `hello` | 必带 | `{token, runtime, protocol}` |
| 运行时到插件 | `hello_ok` | 必带（回传） | `{runtime, protocol}` |
| 插件到运行时 | `dispatch` | 必带 | `#/$defs/dispatch_payload` |
| 插件到运行时 | `find` | 必带 | `#/$defs/find_payload` |
| 插件到运行时 | `cancel` | 无（无回执） | `{target}` |
| 插件到运行时 | `shutdown` | 无（无回执） | `{}` |
| 插件到运行时 | `ping` | 必带 | `{}` |
| 运行时到插件 | `pong` | 必带（回传） | `{}` |
| 运行时到插件 | `result` | 必带（回传） | `#/$defs/result_payload` |
| 运行时到插件 | `error` | 必带（回传） | `#/$defs/error_payload` |
| 运行时到插件 | `busy` | 必带（回传） | `{active_id}` |

- **心跳与上限**：插件每 15 秒发 `ping`，10 秒内没回 `pong`（或连续丢 2 次）判连接失效并按退避重连；消息上限 1 MiB（Godot 两端 `inbound_buffer_size` / `outbound_buffer_size` = `1048576`，runtime `SetReadLimit(1 << 20)`，入站超限以 1009 关闭）。
- **单飞与终态**：每条连接一条在飞；在飞时再来 `dispatch` 立刻回 `busy{active_id}`，不排队。每个 `dispatch` 的 `id` 恰好收到 `result` / `error` / `busy` 三者之一；迟到、重复、未知 `id` 一律忽略并记日志。不做 `progress` 流式事件。
- **超时与取消**：计时权在运行时（默认 `timeout_ms` = 60000，可由 `settings.cfg [koharu]` 的 `request_timeout_ms` / 小春设置「回答超时（秒）」经 `dispatch.options.timeout_ms` 下发）；到点回 `timeout` 并中止 adapter 进程树。插件守卫超时 = `timeout_ms + 5 秒`。Esc 发 `cancel{target}`，收到 `cancelled` 终态才算取消；`shutdown` 后在飞请求由插件随关闭直接结束等待（runtime 1 秒内退出，插件等 1 秒后硬杀）。
- **`dispatch.payload`**（`#/$defs/dispatch_payload`）：
  - `anchor_ref` 必填（插件生成；runtime 原样回填到 `output.anchor_ref`）；`anchor` 必填，发**精简锚点**：保留 `editor`、`confidence` 与存在的 `scene` / `scene_node` / `resource` / `property` / `script` / `region`；不发 `captured_at`、`script.line_text_hash`、`region.rect`、`region.control_path`、`selected` / `hovered`；`recent_actions` 只进 `context`。只有 `region` 的近似锚点照发，并在 prompt 注明不得编造。
  - `question.text` 必填、永不截断；`question.beats` 没有就不写字段，最多 5 拍（超出裁掉）。
  - `context.editor_version` + `context.project_name` 必填（只带项目名，不带绝对路径）；`context.recent_actions` 最多 5 条；`context.code_excerpts` 只有 `script` 与 `error` 锚点带正负 3 行窗口（最多 7 行，每行 `"<行号>: <原文>"`；`file` 用 `res://` 相对路径，项目外只给 basename，永不发绝对路径）。
  - `options.mode` 必填且 v3 只有 `"learn"`；不设 `expect_kind`（`kind` 由运行时决定，模型自报只作一致性检查）。
  - **预算**：插件发前按 `ceil(UTF-8 字节数 / 3) <= 4000` 裁剪，顺序 = `recent_actions`（先缩到 3 条再清零）到 代码片段（正负 3 行收到正负 1 行再整段丢）到 `question.beats`（从尾删到 0）；`question.text` 始终完整。
  - **不发送清单**：截图、完整场景树、整份脚本 / 文件、其它疑问与记忆记录、项目绝对路径、环境变量、opencode 配置与凭证。
- **`output.payload`**（`#/$defs/output`）：
  - `explain` / `steps`：五字段 `{concept, where, how, verify, next}`（均必填字符串）+ 可选 `beats`（3 到 5 拍；缺失或畸形由运行时从五字段压缩补齐：每拍取对应字段原文、跳过空串、不套 kicker、不带 `focus`）。
  - `hint`：`{text}`（纯文本，单拍展示）。解析失败、截断且解析失败、空文本均降级 `hint`，不设 `parse_failed` 错误码，同时记诊断日志。
  - 五段全空（没有任何可展示文本）时走 `agent_failed`，不发空白回答（对「空文本降级 hint」的收紧）。
- **`result.payload`**（`#/$defs/result_payload`）：`{output, session?}`。`session: {id, message_id?}` 是本次回答实际落到的 opencode 会话引用（来自桥的 `answer`），无会话时省略；插件据此写入 `record.session` 并展示「当前项目会话」。可选字段，不升协议号。
- **错误码**（`#/$defs/error_payload`）：`error.payload = {code, message}`，`message` 只进日志、不直接展示给用户。8 个封闭错误码：`unauthorized` 门票不符 · `protocol_incompatible` 协议或版本不符 · `invalid_request` 请求校验不过 · `unavailable` 桥或桌面端未就绪、adapter 不可用 · `timeout` 运行时计时到点 · `cancelled` 被 cancel 或 shutdown 中止 · `agent_failed` agent 失败、非零退出、空回答或五段全空 · `internal` 其它运行时错误（未知码按 `internal` 处理）。`busy` 是独立响应类型，不混进错误码。

## v3 桥协议（`bridge: 1`）

- **形态**：runtime 在同一 `127.0.0.1:<端口>` 上开两条 WS 路径：`/ws`（Godot 插件）与 `/bridge`（opencode 插件的 server 部件作 WS 客户端主动连入）；`bridge: 1` 是独立协议号，不复用 `protocol: 1`。
- **发现文件**（临时运行态，不进项目、不进 Godot 数据目录）：
  - Windows `%LOCALAPPDATA%\koharu\bridge\runtime-<pid>.json`
  - macOS `~/Library/Application Support/koharu/bridge/runtime-<pid>.json`
  - Linux `${XDG_STATE_HOME:-$HOME/.local/state}/koharu/bridge/runtime-<pid>.json`
  - 目录 0700、文件 0600；内容 `{"port":54321,"token":"…","bridge":1,"runtime":"0.1.0","pid":1234,"project_dir":"…"}`；token 为每次启动新生成的桥专用随机值（与 `KOHARU_RUNTIME_TOKEN` 分开）；多编辑器多文件，插件按自身项目目录匹配 `project_dir`；runtime 正常退出删文件，残留文件由插件重试时忽略。
- **消息**（信封 `{"type", "id"?, "payload"}`，一次回包、无流式）：

| 方向 | `type` | `payload` |
|---|---|---|
| 插件到运行时 | `hello` | `{token, bridge, plugin_version, desktop_version?}` |
| 运行时到插件 | `hello_ok` | `{runtime, bridge}` |
| 运行时到插件 | `ask` | `{request_id, project_dir, session_id?, prompt, agent: "plan"}` |
| 插件到运行时 | `answer` | `{request_id, text, finish?, session_id, message_id?}` |
| 插件到运行时 | `error` | `{request_id?, code, message?}` |
| 插件到运行时 | `session_changed` | `{project_dir, session_id}` |
| 运行时到插件 | `cancel` | `{request_id}` |
| 运行时到插件 | `ping` | `{}` |
| 插件到运行时 | `pong` | `{}` |

  - 握手失败（token、`bridge` 或插件版本不符）回 `error` 后关闭；`hello_ok` 是桥就绪的唯一信号。
- **会话与单飞**：项目身份 = 规范化后的项目根绝对路径（插件拉起 runtime 时经环境变量 `KOHARU_PROJECT_DIR` 传入，本地专用，不进 prompt、notes 与日志）；runtime 内存缓存 `project_dir` 到 `session_id` 的映射，`ask` 时解析序 = 给定 `session_id`（会话存在）到 该项目最新会话 到 新建；用户手动新建会话时插件发 `session_changed` 切换之后的提问；一个项目一条持续会话（#45）。桥也最多一条 `ask` 在飞；超时先给 Godot 回 `timeout` 再向桥尽力发 `cancel`（不等回包，迟到 `answer` 按 `request_id` 忽略）；Godot 发 `cancel` 时先回 `cancelled` 再向桥发 `cancel`；在飞期间桥断开回 `unavailable`；插件每 15 秒 `ping`，30 秒无 `ping` 判桥死并标记未就绪。
- **错误映射**：桥未连接、握手失败、桥版本或插件版本不符、在飞断桥 到 `unavailable`；opencode 报错（未登录、额度、失败、空回答、建会话失败）到 `agent_failed`；`timeout` / `cancelled` 见上；解析失败或截断降级 `hint`；会话失效在同一次 `ask` 内自动重建重试，仍失败到 `agent_failed`。
- **只读与隐私**：`ask.agent` 固定 `"plan"`、绝不自动批准；不做桥层 permission deny hook（残留风险写进 README 与设置）；插件只记元数据日志（request id、耗时、文本长度、错误码、会话 id），不记 prompt 或回答正文，不读写 opencode 凭证；`answer.text` 只在内存与 WS 消息里。runtime 子进程环境用白名单加 `KOHARU_RUNTIME_TOKEN`、`KOHARU_PROJECT_DIR`。

## notes.json v3 增补

- `record.answer`（`#/$defs/answer`）：仅 `question` 记录可选；`kind` 必填（`explain` / `steps` / `hint`）、`theme`（缺省或未知回退 `note`）、`beats`（`explain` / `steps` 必填非空；`hint` 不写）、`text`（仅 `hint` 必填）、`answered_at`（UTC ISO 8601）。只存可重放数据与元数据：不存 prompt、上下文、代码片段、模型名或来源、request id、token、凭证、五段式原文。
- `record.session`（`#/$defs/session`）：仅 `question` 记录可选，`{id, message_id?}`；来源是 `result.payload.session`，点「✎ 记下这个」时与 `answer` 一起写入，未记下不写。
- `memory_anchor` 记录带 `answer` 或 `session` 视为不合法（schema 的 else 约束）。
- 「已解答」是派生状态（记录带合法 `answer`），不加布尔字段；重问后点「记下这个」整对象覆盖旧 `answer`；未点记下不写盘。`notes_file.version` 保持 2（向后兼容，不升 3 不迁移）。

## 找功能（finder，`protocol: 1` 可选能力）

- **新消息 `find`**（插件到运行时）：`{"id", "type": "find", "payload": {"query", "entries", "options"?}}`；`id` 必带、响应原样回传；`entries` 是 `#/$defs/finder_entry` 数组（≥ 1 条，全量 37 条目录 grounding，字段按预算裁剪、绝不丢条目，不含 `actions` / 内部类名 / `sources` / `verification`）；`options.timeout_ms` 可选（缺省 `request_timeout_ms` / 60000）。
- **响应复用**：`result` / `error` / `busy` 与错误码不变；`cancel` 可用 `find` 的 `id` 作 `target`；每个 `find` 的 `id` 恰好收到三者之一；与 `dispatch` 共用每连接单飞槽，在飞时新 `find` / `dispatch` 立即回 `busy{active_id}`。
- **输出 `kind: "finder"`**：`result.payload.output.payload = {"candidates": [...]}`（最多 5 条，可为空数组）；候选 `{source: "catalog" | "model", id?, name_zh, name_en, reason, explain: {what, when, entry, how, cautions}, uncertain?}`；`catalog` 候选必带 `id` 且须存在于请求 `entries`（无效则丢弃该候选），`model` 候选不得带 `id`；`finder` 输出不带 `anchor_ref`（`anchor_ref` 仍对 `diagram / explain / steps / hint` 必填）。
- **预算与隐私**：插件发前按 `ceil(UTF-8 字节 / 3) ≤ 4500` 裁剪 `entries`（顺序 `aliases → notes → how_to 截到首句 → purpose`，绝不丢条目）；运行时组装 prompt 的 grounding 摘要也按同一预算与顺序裁剪兜底；`query` 永不截断；只发描述与目录 grounding，不发项目代码 / 锚点 / `notes.json` / 绝对路径；日志只记候选数、来源计数、错误码、耗时。
- **契约 fixture**：`protocol/fixtures/finder_protocol.json` 由 Go（`runtime/internal/protocol/find_fixture_test.go`）与 GUT（`tests/test_koharu_finder_protocol_fixture.gd`）双端各读同一份解析与 schema 对账。
- **兜底**：`find` 不可用 / 失败 / 超时 / `busy` 或未启用 opencode 时，插件自动退回本地目录匹配 + 本地文案基础版，不重试、不报错。

## 宽容读与变更规则

- **宽容读**：运行时与插件解析都忽略未知字段；schema 的 `additionalProperties: false` 只作契约文档与测试断言用。
- 加字段：可选、缺省不写，向后兼容，**不升协议号**。
- 改字段含义、删除字段、必填变更或消息集合变更：先写 ADR，再改本 schema 并升 `protocol` / `bridge` 号、更新上述版本表。
- 不改 `editor` 取值（新增编辑器则新增枚举值，不删旧值）。
