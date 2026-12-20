# opencode CLI 子进程调用方式调研（票 #16）

> **本目录用途**：`docs/research/` 收纳支撑 ADR 与实现决策的一手来源调研笔记，不承载已裁决的规范；结论在被对应票据裁决前只作参考。本文对应 wayfinder 研究票 #16（<https://github.com/HeiyeHeiyu/Koharu/issues/16>），服务于 `docs/adr/0003-cli-default-mcp-as-thin-facade.md`（agent 外接默认走 CLI 子进程）与 Go 运行时里的 opencode 适配器。
>
> **调研日期**：2026-12-20。**基线版本**：OpenCode v2.6.6（npm `@opencode/cli@2.6.6`、GitHub Release `v2.6.6`，2026-12-20 发布；同时仓库 `dev` 为当日提交）。
>
> **来源限定**：只采用 opencode.ai 官方文档、`github.com/anomalyco/opencode`（`sst/opencode` 已重定向至此）的源码 / Release Notes / Issue、npm registry 元数据。**调研机未安装 opencode，未做真实调用实测**；未在文档或源码中直接看到的推断均标注「不确定 / 待实测」。
>
> **源码定位**：源码链接固定在 `dev` 提交 `b31fddf907b2580efa5ad8c6026b1119d94ccb74`（2026-12-20 抓取），因为 `dev` 是移动分支。

## 0. 给 Koharu 运行时的结论（TL;DR）

1. **调用形态**：一次性提交 prompt 用 `opencode run`（官方文档明确为脚本 / CI 设计）。推荐 `--format json` 拿到换行分隔 JSON（NDJSON）；长 prompt 走 stdin（省略位置参数），工作目录用子进程 `cwd` 控制——`run` 没有 `--cwd` / `--timeout` 参数。
2. **只读 / 学习模式**：没有专门的「只读 flag」。可用的只读姿态是 `--agent plan`（primary agent，默认拒绝编辑普通项目文件），并且**绝不加 `--auto`**；不加 `--auto` 时非交互 `run` 会自动拒绝所有 `ask` 权限请求并把「已拒绝」反馈给模型。注意 `plan` 不阻止被配置显式允许的 shell 命令。
3. **退出码**：`0` 成功；`1` 运行失败 / 参数错误 / 会话结果非 `succeeded`；`130` SIGINT；`143` SIGTERM（POSIX）。失败时在 `--format json` 下 stdout 还会多一行 `{"type":"error",...}`。
4. **超时与取消**：opencode **没有任何内置超时**；`run` 还会等待本次 prompt 启动的后台 shell / 子代理 / 图像任务，且官方说明「等待没有时限」。运行时必须自己套 `context.WithTimeout`，超时后杀进程**树**。
5. **Windows**：官方 CLI 测试明确写「Windows 没有 SIGTERM / SIGINT 信号投递」——`kill()` 是硬终止，拿不到 143/130 的优雅取消；npm 包与 standalone zip 都提供 Windows x64 / arm64 二进制；Windows 包管理器不受支持。Windows 后台服务默认端口 `28894`（macOS/Linux/WSL 为 `49374`）。
6. **认证**：登录态与密钥由 opencode 自己持有，存在**服务端 SQLite 数据库**（常规路径 `~/.local/share/opencode/opencode.db`，可用 `opencode debug paths db` 查询；V2 已从旧 `auth.json` 迁移）。Go 运行时**不要读取或传递任何密钥**，只调用用户已登录的 CLI。
7. **主要风险**：`--auto` 不是只读开关；JSON 流目前**不包含子代理事件**（#62380）且有已知挂起 bug（#72070，open）；后台等待无时限；Windows 硬杀可能留下子进程 / 后台服务（关联 #55908）；V1 第三方 cheatsheet 的事件形状与 V2 不同，不要照抄。

---

## 1. 版本、仓库与分发

| 事实 | 来源 |
| --- | --- |
| `opencode.ai` 自称 OpenCode v2 的来源；`sst/opencode` 重定向到 `github.com/anomalyco/opencode`（MIT，默认分支 `dev`）。 | <https://opencode.ai/llms.txt>；<https://github.com/sst/opencode>（重定向）；`gh api repos/anomalyco/opencode` |
| 截至 2026-12-20 最新正式版 `v2.6.6`（2026-12-20T07:28Z 发布）；前一日为 `v2.6.5`。 | <https://github.com/anomalyco/opencode/releases/tag/v2.6.6> |
| npm `@opencode/cli` `latest=2.6.6`；`os=[darwin,linux,win32]`、`cpu=[arm64,x64]`；`bin` 为 `opencode → bin/opencode.exe`；平台二进制由可选依赖分发（含 `@opencode/cli-windows-x64`、`-windows-arm64`、`-windows-x64-baseline` 等 12 个包）。 | <https://www.npmjs.com/package/@opencode/cli/v/2.6.6>（`npm view @opencode/cli@2.6.6`） |
| 发行物：`opencode run` 所在的 CLI 是 Bun 编译的 TypeScript 客户端；`packages/cli-rs` 的 Rust 原生 CLI 二进制名为 `opencode-native`，README 明言 **“does not ship yet”**，即当前随发行版发布的不是它（其 `help/run.txt` 仅可作为 help 文案印证）。 | `packages/cli-rs/README.md` <https://github.com/anomalyco/opencode/blob/b31fddf907b2580efa5ad8c6026b1119d94ccb74/packages/cli-rs/README.md>；`packages/cli-rs/crates/cli/tests/fixtures/cli/help/run.txt` <https://github.com/anomalyco/opencode/blob/b31fddf907b2580efa5ad8c6026b1119d94ccb74/packages/cli-rs/crates/cli/tests/fixtures/cli/help/run.txt> |
| 安装方式（官方页签）：`curl -fsSL https://opencode.ai/v2/install \| bash`、Homebrew、`npm install -g @opencode/cli`、bun/pnpm/yarn/vite+/AUR/mise，以及各平台 standalone 二进制压缩包（Windows：`opencode-windows-x64.zip`、`-arm64`、`-x64-baseline`）。文档明确写 **“Windows package managers are not supported.”** | <https://opencode.ai/docs/>（Intro / 下载区） |
| 系统要求：macOS / Linux / Windows，ARM64 与 x64；x64 需 SSE4.2 与 POPCNT；`baseline` 构建供无 AVX2 的 x64 CPU。缺指令集时启动即 `Illegal instruction` / SIGILL。 | <https://opencode.ai/docs/>；<https://opencode.ai/docs/troubleshooting/> |
| V1 → V2 有破坏性变更：权限配置从 `permission` 改为有序 `permissions` 数组，动作名 `bash→shell`、`task→subagent`、`write/patch→edit`；凭证从 `auth.json` 迁入 SQLite；插件不兼容。**运行时必须按 V2 假设并做版本门槛。** | <https://opencode.ai/docs/migrate-v1/> |

---

## 2. `opencode run`：命令与参数

官方命令参考对 `run` 的一句话定义：**“Sends a message and prints the reply without opening the interactive interface.”**（<https://opencode.ai/docs/cli/commands/>）。官方反复强调 `opencode run --help` 才是 flag 的最终来源。

`USAGE: opencode run [flags] [<message...>]`

参数取自 TS 源码 `commands.ts` 的 `Spec.make("run", …)`（<https://github.com/anomalyco/opencode/blob/b31fddf907b2580efa5ad8c6026b1119d94ccb74/packages/cli/src/commands/commands.ts#L420-L471>）与 `PermissionParams`（[同文件 `#L49-L60`](https://github.com/anomalyco/opencode/blob/b31fddf907b2580efa5ad8c6026b1119d94ccb74/packages/cli/src/commands/commands.ts#L49-L60)），并与仓库内 help fixture 逐项核对：

| 参数 | 说明（源码描述） | 备注 |
| --- | --- | --- |
| `message...`（位置参数，可变，可省略） | `Message to send` | 多个 argv 以空格拼接；**省略时从 stdin 读到 EOF**；给出 message 时，若 stdin 不是 TTY 还会尝试读已就绪的管道输入，最多等 **1000 ms**（`PIPED_INPUT_GRACE_MS`）。 |
| `-c, --continue` | `Continue the last session` | 继续最近会话。 |
| `-s, --session <id>` | `Session ID to continue, or to create if it does not exist` | 可续跑也可指定 ID 新建。 |
| `--fork` | `Fork the session before continuing` | 必须配 `--continue` 或 `--session`，否则报错退出（`run.ts` 校验）。 |
| `-w, --worktree[=name]` | `Start a new session in a new git worktree, optionally with this name` | 不能与 `--continue` / `--session` 同用（`run.ts` 校验；v2.2.6 新增）。 |
| `-m, --model <provider/model#variant>` | `Model to use in the format provider/model#variant` | 省略时见 §6「模型解析」。 |
| `--agent <name>` | `Agent to use` | 如 `build`（默认）、`plan`（只读规划）。 |
| `--format <default\|json>` | `Output format`，默认 `default` | `json` 为 NDJSON，见 §3。 |
| `-f, --file <path>`（最多 100 个） | `File to attach to the message` | 单个 ≤ 10 MiB；文本文件内联为 `<file name="…">…</file>`，图片 / PDF / 二进制作为 data URI 附件；目录 / 特殊文件 / 超限直接失败（exit 1）。 |
| `--title <title>` | `Session title` | 仅新建会话时生效。 |
| `--archived` | `Create the session archived so it stays out of session lists (useful for scripted or CI runs)` | 会话仍存在；归档会话对 TUI 列表隐藏且被 `--continue` 跳过（v2.2.6 新增，release notes）。 |
| `--thinking` | `Show thinking blocks` | 打开后 JSON 才输出 `reasoning` 事件。 |
| `--auto` | `Auto-approve permissions that are not explicitly denied` | **不是只读开关**。另有两个隐藏别名 `--yolo`、`--dangerously-skip-permissions`（源码 `Flag.withHidden`）。 |
| 全局 `--standalone` | `Run with a private server instead of the background service` | `run` 的 `globalFlags`。 |
| 全局 `--server <url>` | `Connect to a server URL instead of the background service` | `run` 的 `globalFlags`。 |
| 全局 `--print-logs` | `Print logs to stderr (server logs require --standalone)` | 日志走 stderr，不污染 stdout。 |
| 全局 `--log-level <all\|trace\|debug\|info\|warn\|warning\|error\|fatal\|none>` | `Sets the minimum log level` | 见 help fixture（TS 源码框架层未逐行核验，**确定存在**于 fixture）。 |
| 全局 `--help, -h`、`--version, -v`、`--wizard`、`--completions <shell>` | 帮助 / 版本 / 向导 / 补全脚本 | 来自 help fixture；`--wizard`、`--completions` 是否由框架注册**未在 TS 源码核验**。 |

**源码里明确不存在的参数**（不要编造）：`--timeout`、`--cwd` / `--dir`、`--output-format`、`--json`、`--read-only`、`--quiet`、`--skip-permissions`。工作目录由子进程的 `process.cwd()` 决定（v2.4.3 起 `run`/`mini` 使用 `process.cwd()` 而非 `PWD`：<https://github.com/anomalyco/opencode/releases/tag/v2.4.3>）。

**stdin 语义**（`packages/cli/src/run/run.ts`，<https://github.com/anomalyco/opencode/blob/b31fddf907b2580efa5ad8c6026b1119d94ccb74/packages/cli/src/run/run.ts#L58-L78>）：

- 不带位置参数 → `readStdin` 一直读到 EOF 才提交；无内容则报 `You must provide a message`（exit 1）。
- 带位置参数 → 若 stdin 非 TTY，`readStdinIfReady(1000ms)`：管道里已有数据就读完并拼在 message 后面，否则最多等 1 秒继续。测试注释写明这是为 `spawn` 默认给出的「永远沉默的 stdin 管道」准备的（<https://github.com/anomalyco/opencode/blob/b31fddf907b2580efa5ad8c6026b1119d94ccb74/packages/cli/test/run/process.test.ts#L151-L170>）。
- **给运行时的直接推论**：用 argv 传短 prompt 时把 `cmd.Stdin` 显式设为 `nil`（Go 会接 `/dev/null`）或关闭的管道，避免白等 1 秒；长 prompt 则省略位置参数、经 stdin 写入并关闭。

---

## 3. 输出格式、事件形状与退出码

### 3.1 `--format default`（默认）

- **stdout**：只写模型文本（`text` 增量按行输出；非 TTY 时 `process.stdout.write(line + EOL)`）。见 `noninteractive.ts` 的 `text()`（<https://github.com/anomalyco/opencode/blob/b31fddf907b2580efa5ad8c6026b1119d94ccb74/packages/cli/src/run/noninteractive.ts#L395-L434>）。
- **stderr**：所有界面性输出——工具调用行、`> build · model` 步骤头、`waiting for N background job(s)`、权限自动拒绝警告、错误行、以及 `--print-logs` 日志。`UI.println` 直接写 `process.stderr`（<https://github.com/anomalyco/opencode/blob/b31fddf907b2580efa5ad8c6026b1119d94ccb74/packages/cli/src/run/ui.ts#L10-L15>）。
- 不适合程序解析，只适合调试或人工查看。

### 3.2 `--format json`（NDJSON）

`opencode run --format json` 向 **stdout 每行写一个 JSON 对象**（`{type, timestamp, sessionID, …}`），`\n` 换行；stderr 仍可能有非 JSON 的诊断行（权限自动拒绝提示、工具渲染等），**解析器只读 stdout 即可**。实现见 `noninteractive.ts` 的 `emit()` / `renderer()`（<https://github.com/anomalyco/opencode/blob/b31fddf907b2580efa5ad8c6026b1119d94ccb74/packages/cli/src/run/noninteractive.ts#L376-L560>）。

| `type` | 关键字段 | 说明 |
| --- | --- | --- |
| `step_start` | `timestamp, sessionID, part{id, sessionID, messageID, type:"step-start", snapshot}` | 一步（一次模型调用）开始。 |
| `step_finish` | `… part{id, …, type:"step-finish", reason, snapshot, cost, tokens}` | 一步结束；含成本与 token 用量。 |
| `text` | `part{id, sessionID, messageID, type:"text", text, time{start,end}}` | **`text` 是自上次输出以来的增量（delta），不是累计全文**；拼接时按 `part.id`/`messageID` 累积。 |
| `reasoning` | 同 `text`，另有 `part.metadata` | 仅在加 `--thinking` 时出现。 |
| `tool_use` | `part{partID, sessionID, messageID, type:"tool", id, tool, state{status:"completed"\|"error", input, output?/error?, title, metadata, time}}` | 工具调用结束（成功或失败）时发出；失败时 `state.output` 被舍弃（测试 `keeps failed tool partial output out of the JSON tool_use shape`）。 |
| `retry` | `messageID, attempt, nextRetryAt, error` | 步骤在重试。 |
| `background_wait` | `jobs[{id, kind, title}]` | 等待本次 prompt 启动的后台任务时发出（v2.2.6 起）。 |
| `error` | `error{type, message}` | 运行失败的终结事件；会话 `outcome` 为 `aborted` 时 `type` 常为 `"aborted"`。 |

**出错时的 JSON**：任何在进入 prompt 前 / 之后的失败都会 `process.exitCode = 1`，并在 `--format json` 下往 **stdout** 写一行错误对象：`{"type":"error","timestamp":<ms>,"sessionID":"<id 或空串>","error":{"type":"unknown","message":"…"}}`，**不保证 stdout 整体是「一个 JSON 文档」**——始终按行解析、按事件处理（`reportRunError`，<https://github.com/anomalyco/opencode/blob/b31fddf907b2580efa5ad8c6026b1119d94ccb74/packages/cli/src/run/run.ts#L224-L238>；v2.2.0 起服务器连接错误也以 JSON 返回：<https://github.com/anomalyco/opencode/releases/tag/v2.2.0>）。

**事件收尾**：运行结束前 `renderer.reconcile()` 会按会话消息投影补发实时流漏掉的 `step_*` / `tool_use` / `text`（<https://github.com/anomalyco/opencode/blob/b31fddf907b2580efa5ad8c6026b1119d94ccb74/packages/cli/src/run/noninteractive.ts#L616-L672>）。因此事件顺序是「实时流 + 收尾补偿」，**不要假设严格的单调顺序或每步只发一次**。

**警告（V1 形状不同）**：网上流传的 V1 cheatsheet（如 `part.callID`、`part.state.time.ran`、`part.type:"step-start"` 等字段排布）与 V2 发射形状有差异；本文表格与源码为准，解析时对未知字段保持宽容、只依赖 `type` 与 `part.type` / `part.id` / `part.text` / `part.state.status` 等稳定字段。

### 3.3 退出码

| 退出码 | 含义 | 依据 |
| --- | --- | --- |
| `0` | 本次 prompt 的首个 idle 结果 `outcome == "succeeded"`（重试后恢复成功也算成功）。 | `finalError()` <https://github.com/anomalyco/opencode/blob/b31fddf907b2580efa5ad8c6026b1119d94ccb74/packages/cli/src/run/noninteractive.ts#L330-L356>；测试「a recovered step failure exits 0」(#L717-L748) |
| `1` | 任何运行失败：参数错误 / 无消息 / 文件不可附加 / 事件流断开 / 会话 `outcome` 为 `failed` 或 `interrupted` / 无法解答的表单。 | `reportRunError` 设 `process.exitCode = 1`；`noninteractive.ts#L320` |
| `130` | SIGINT（Ctrl+C）。 | `packages/cli/src/index.ts#L122-L123,L192-L195` <https://github.com/anomalyco/opencode/blob/b31fddf907b2580efa5ad8c6026b1119d94ccb74/packages/cli/src/index.ts#L122-L195>；测试 `process.test.ts#L218` |
| `143` | SIGTERM（v2.2.6 起：取消会话与后台任务后以 143 退出）。 | 同上；<https://github.com/anomalyco/opencode/releases/tag/v2.2.6> |
| 其他非零 | 信号中断码或崩溃码原样透传（`code === 130 && terminated ? 143 : code`）。 | `index.ts#L193` |

注意：**退出码 0 不保证 stdout 里一定有 `text`**（模型可能只调工具或空回复）；**退出码 1 时 stdout 里应当有 `error` 事件**，stderr 里可能有更详细原因。

---

## 4. 超时、取消与后台任务

- **没有内置超时**：`run` 的 flag 表里没有超时参数（§2）。官方 v2.2.6 发布说明明确：`opencode run` 会等待本次 prompt 启动的后台 shell 命令、子代理与图像任务，然后让模型处理结果再退出；等待期间打印 `waiting for N background job(s)`（JSON 为 `background_wait`）。**「There is no time limit」**——永不退出的任务（dev server、文件监听）会让命令一直挂到 Ctrl+C / SIGTERM，CI 必须自己设超时（<https://github.com/anomalyco/opencode/releases/tag/v2.2.6>）。
- **源码佐证**：`noninteractive.ts` 的 `lifecycle()` 在 `background()` 仍有任务时循环等待 `session.wait`，没有最大时长；`settle`/`cancel` 都没有计时器（<https://github.com/anomalyco/opencode/blob/b31fddf907b2580efa5ad8c6026b1119d94ccb74/packages/cli/src/run/noninteractive.ts#L184-L314>）。
- **取消语义**：
  - `SIGINT` / `SIGTERM` 触发 `AbortController.abort()`；`run` 会取消会话（`session.interrupt`）、取消 inbox 中未投递的 prompt、取消本次运行启动的 shell / 子代理 / codemode 任务，等安静后退出；持久 shell 在退出前被静默取消（v2.6.4：<https://github.com/anomalyco/opencode/releases/tag/v2.6.4>）。
  - 退出码：SIGINT → `130`，SIGTERM → `143`。
  - **Windows**：官方测试注释写明 **“Windows has no SIGTERM delivery: kill() terminates the process outright.”** 与 **“Windows has no SIGTERM/SIGINT signal delivery or POSIX FIFOs.”**（`process.test.ts#L151,L194`，且这两个用例被 `posix(...)` 包裹跳过 Windows）。即 Windows 上没有 143/130 的优雅取消路径，只有硬终止；**硬终止后会话/子进程是否干净无法由退出码体现**。
- **共享后台服务 vs 私有服务**：
  - 文档：默认 OpenCode 会「发现或启动」一个按用户共享的后台服务；`--standalone` 使用本次进程的私有服务，`--server <url>` 连指定服务（<https://opencode.ai/docs/cli/>）。
  - `run` 的处理函数注释：`A one-off run uses the background service when it is already up, but never leaves a new one running.`，并调用 `ServerConnection.resolve({ autostart: false })`（<https://github.com/anomalyco/opencode/blob/b31fddf907b2580efa5ad8c6026b1119d94ccb74/packages/cli/src/commands/handlers/run.ts#L7-L13>）。
  - 但 Issue #55908（2026-10-16，open，针对 2.0.22 Linux）报告：服务未运行时启动客户端（含 `opencode run`）会自行 detach 拉起 `serve --service` 并留在后台（<https://github.com/anomalyco/opencode/issues/55908>）。当前 `run` 源码已写 `autostart: false`，两者是否已一致**待实测**（见 §11）。该文件 `packages/cli/src/services/server-connection.ts` 的逐行核验被敏感内容过滤器拦截，未完成。
- **给 Go 运行时的做法**（Go 标准库，非 opencode 文档）：
  - `exec.CommandContext(ctx, …)` + `ctx` 超时；Go 1.20+ 可设 `cmd.Cancel` 与 `cmd.WaitDelay`，避免子进程被杀后 `Wait` 卡在未关闭的管道上（<https://pkg.go.dev/os/exec#Cmd>）。
  - `CommandContext` 默认 `Cancel` 只杀直接子进程；Windows 下若要连服务/孙进程一起收掉，用 `taskkill /T /F /PID <pid>` 或 Job Object；POSIX 下可设 `Setpgid` 后杀进程组。
  - 超时后不要把 `130/143` 当成功或当普通错误：在运行时归一化为「超时」这一独立结果类型。

---

## 5. 权限模式与「只读」姿态

### 5.1 V2 权限模型（官方文档）

- `permissions` 是**有序规则数组**，每条 `{action, resource, effect}`，`effect ∈ allow | deny | ask`；**最后匹配的规则生效**；无规则匹配时默认 `ask`（<https://opencode.ai/docs/permissions/>）。
- 动作示例：`read`、`edit`（覆盖 edit/write/patch）、`glob`、`grep`、`shell`、`subagent`、`skill`、`question`、`webfetch`、`websearch`、`generate_image`、`external_directory`、MCP 工具。
- 每个 agent 的**基础策略**都是先 `{action:"*", resource:"*", effect:"allow"}`，再加 `read *.env` / `*.env.*` 为 `ask`、`*.env.example` 为 `allow`；随后追加内置 agent 策略（见 5.3）。**默认允许读写工作区之外文件**（没有默认的 `external_directory` 规则）。
- **已保存的审批**（用户选过 “Allow always”）是项目级持久 `allow` 规则，但「never override a configured `deny`」（<https://opencode.ai/docs/permissions/#approvals>）。
- **策略（policies）** 是硬拒绝层：`policies: [{action:"tool.use", resource:"shell:sudo *", effect:"deny"}]`，只把 allow/ask 降为 deny，从不授予权限；组织 / 全局策略优先于项目配置（<https://opencode.ai/docs/permissions/#policies>、<https://opencode.ai/docs/policies/>）。
- `opencode.jsonc` 里 `permissions` 可按顶层与 `agents.<id>.permissions` 放置；agent 规则追加在全局规则之后（<https://opencode.ai/docs/permissions/#agents>）。

### 5.2 非交互 `run` 如何回答权限请求（源码）

`noninteractive.ts` 的 `replyPermission()`（<https://github.com/anomalyco/opencode/blob/b31fddf907b2580efa5ad8c6026b1119d94ccb74/packages/cli/src/run/noninteractive.ts#L97-L116>）：

- **没有 `--auto`**：对需要 `ask` 的请求立即回 `reject`，并附带反馈文案 `This non-interactive run cannot ask the user for permission, so the request was rejected. Continue without this action.`，模型继续跑但做不了该动作。
- **有 `--auto`**：回 `once`（仅本次批准），**但若 `request.metadata?.required === true` 仍然拒绝**（v2.4.4 修复：respect `metadata.required` approval policies，<https://github.com/anomalyco/opencode/releases/tag/v2.4.4>）。`--auto` 不会覆盖配置里的 `deny`。
- **提问 / 表单**：`question` 类表单被取消并回复 `This non-interactive run cannot ask the user questions, so the question was cancelled. Continue without an answer; make reasonable assumptions and state them.`；**非 question 的输入请求（如 MCP elicitation）被取消并导致本次运行失败（exit 1）**（同文件 `#L118-L141`、`#L54-L58`）。
- 源码注释明确：`--auto` 只是自动批准未被显式拒绝的权限（`commands.ts#L49-L53`），文档亦只承诺 “Auto-approve permissions that are not explicitly denied”（<https://opencode.ai/docs/cli/commands/>）。社区中文文档也提醒它不是只读开关（<https://opencodecn.com/docs/cli>，二手，仅作旁证）。

### 5.3 可用的「只读 / 解释」姿态

官方内置 agent（<https://opencode.ai/docs/agents/#built-ins>）：

| Agent | 模式 | 用途（原文摘要） |
| --- | --- | --- |
| `build` | primary | **默认**编码 agent；工具与工作区外访问默认允许，敏感 `.env` 读取需批准。 |
| `plan` | primary | “Explores and plans without editing normal project files. It may write OpenCode plan files when asked, and shell commands remain permission-controlled.”（相当于只读规划；可写 `~/.opencode/plan` 下的计划文件；shell 仍受权限控制） |
| `general` | subagent | 研究 / 多步子任务。 |
| `explore` | subagent | 只搜索 / 读取，不编辑文件（`mode: subagent`，**不能**作为 `run --agent` 的主 agent 候选，不确定框架是否拒绝但语义上是子代理）。 |

`permissions.md` 的默认表补充：`plan` 允许提问、**拒绝编辑（除 `~/.opencode/plan` 下文件）**；`explore` 除 shell/read/glob/grep/webfetch/websearch/external_directory 外全拒绝（`<https://opencode.ai/docs/permissions/#defaults>`）。

**结论**：Koharu 的「学习模式 = 只读」应映射为 `opencode run --agent plan`（不加 `--auto`），而不是任何不存在的 `--read-only`。但要注意：

- `plan` **不禁止 shell 命令**，只是让 shell 走权限判定。若用户 / 项目配置里有 `shell ... allow` 规则，或用户曾点过 “Allow always”，非交互 `run` 会直接放行这些 shell（无需 `--auto`）。所以「只有 `plan`」是**强提示性只读，不是数学意义上的只读**；若需要硬保证，只能依赖用户自己的配置或组织 `policies`，运行时不应擅自改写用户配置。
- `shell` 工具以宿主用户权限运行（文档 warning：`shell` runs with the host user's filesystem, process, and network authority）。
- 没有独立 flag 可以「拒绝一切 shell / 编辑」。

---

## 6. 认证、登录态与模型配置

**原则（ADR 0003）**：运行时不碰密钥，只复用用户已登录的 opencode。

### 6.1 凭证存在哪里

- 官方 CLI providers 文档：**保存的 API key 与 OAuth token 存在服务端的 SQLite 数据库里**；本地服务可用 `opencode debug paths db` 打印数据库路径；**常规发行路径 `~/.local/share/opencode/opencode.db`**，`XDG_DATA_HOME`、发布通道与 `OPENCODE_DB` 可改变它。文档提醒 **不要直接编辑数据库**，用 `/connect` 或 `opencode auth …` 管理。V2 在数据库迁移时从旧 `auth.json` 导入受支持的凭证，不再回写该文件（<https://opencode.ai/docs/cli/providers/#storage>、<https://opencode.ai/docs/llms.txt>）。
- `opencode debug paths [db|home|data|config|cache|state|tmp|bin|log|repos]` 只打印路径，**不会启动服务或打开数据库**（<https://opencode.ai/docs/cli/>）。
- 文档同时给出 `~/.local/state/opencode/service.json`（服务状态 / 注册）与 `~/.config/opencode/service.json`（服务私有配置）两个路径（<https://opencode.ai/docs/troubleshooting/#service-files>）。**Windows 上这些 `~` 路径实际解析到哪里未实测**，以 `opencode debug paths` 为准。

### 6.2 登录 / 账号命令（非交互可用性）

- `opencode auth list [--format json]`、`opencode auth login <provider> [--method …]`、`opencode auth logout`、`opencode auth switch`、`opencode auth export/import`（<https://opencode.ai/docs/cli/commands/#auth>）。
- API-key 输入与需要粘贴授权码的 OAuth **必须交互终端**；但 `auth list --format json`、带全参数的 `logout/switch` 可在无 TTY 下运行（<https://opencode.ai/docs/cli/providers/#cli>）。`auth list` / `models` 是否会顺带触碰或拉起后台服务**文档未明说、待实测**。
- **环境变量连接**：部分 provider 从**运行模型请求的服务进程**读取环境变量（如 `ANTHROPIC_API_KEY`）。对**一次性的私有服务**（`--standalone`），要在启动时把变量传给进程；对**共享后台服务**，用 `opencode service set env ANTHROPIC_API_KEY …` 写进其托管环境（会先停止运行中的服务，下次启动生效）。环境连接在 `auth list` 里显示为 `environment`，不是账号，已保存账号优先于环境变量（<https://opencode.ai/docs/cli/providers/#environment>）。
- 另有厂商原生凭证链：Bedrock（AWS 默认链）、Vertex（ADC + `GOOGLE_CLOUD_PROJECT`）、Azure（`az login`）、Claude Agent（`claude auth login`）等（同上）。
- **对 Koharu 的含义**：不要注入 / 读取 / 转发任何 API key；只要用户在其 shell 里用 `opencode auth login` 或 TUI `/connect` 登录过，保存的账号在任何新进程都可用（都读同一个 SQLite）。但如果用户**只靠环境变量**认证，而 Godot / 运行时进程环境里没有该变量：共享服务已运行时看的是服务的托管环境（可能有）；未运行而 `run` 自建私有服务时继承的是**我们子进程的环境**（可能没有）→ 可能出现「终端里能跑、运行时里 401」的差异，需要在错误归一化里可诊断（这是基于文档的推断，**待实测**）。

### 6.3 配置文件位置与模型解析

- 全局用户配置：`~/.config/opencode/opencode.json(c)`；项目配置：`<project>/opencode.json(c)` 或 `<project>/.opencode/opencode.json(c)`；系统级：macOS `/Library/Application Support/opencode`、Linux `/etc/opencode`、**Windows `%ProgramData%\opencode`**；Windows 还读取注册表 `HKLM\SOFTWARE\Policies\opencode` 的 `Config` 字符串（Intune / 组策略），macOS 还读 MDM managed preferences；托管配置优先级最高（<https://opencode.ai/docs/config/#locations>、<https://opencode.ai/docs/migrate-v1/>）。`OPENCODE_CONFIG_DIR` 可替换配置目录（`index.ts`）。
- 配置支持 `{env:VAR}` 与 `{file:path}` 字符串替换（<https://opencode.ai/docs/config/>）。
- **模型解析**：`-m provider/model#variant`；`opencode models` 列出可用模型。未传 `-m` 时用配置的默认模型；**若也没配默认模型，v2.4.5 起 `opencode run` 使用你最近一次会话的模型**，会话也保留上次运行的模型（<https://github.com/anomalyco/opencode/releases/tag/v2.4.5>）。对 Koharu 的建议：**不强制传 `-m`**（尊重用户 opencode 自己的模型选择），或仅在有明确用户选择时透传。
- 运行时**不要**去解析 `opencode.jsonc` 或数据库来猜模型 / 账号；需要展示状态时调用 `opencode models` / `opencode auth list`。

---

## 7. Windows 与 Git Bash 行为

### 7.1 安装与可执行文件

- `npm install -g @opencode/cli`：包支持 `win32` 的 `x64` 与 `arm64`，并按 CPU 自动选 `@opencode/cli-windows-x64` / `-windows-arm64` / `-windows-x64-baseline`（<https://www.npmjs.com/package/@opencode/cli/v/2.6.6>）。官方 CI 示例即用 `npm install --global @opencode/cli`（<https://opencode.ai/docs/cli/commands/#ci>）。
- 独立二进制：`opencode-windows-x64.zip`、`opencode-windows-arm64.zip`、`opencode-windows-x64-baseline.zip`（<https://opencode.ai/docs/>）。
- 官方文档明确 **Windows 包管理器不受支持**（winget / scoop / chocolatey 等）；`curl … | bash` 安装脚本是 bash 脚本，在 Git Bash 下是否能得到官方支持的安装**不确定**——Windows 上以 npm 或 standalone zip 为准。
- npm 的 `bin` 指向 `bin/opencode.exe`，但 npm 在 Windows 上通常生成 `opencode`（sh 脚本）、`opencode.cmd`、`opencode.ps1` 垫片，而不是把 `opencode.exe` 直接放进 PATH。**Go 的 `exec.LookPath("opencode")` 可能命中 `.cmd` 垫片而非真 exe**；建议运行时优先解析真实的 `opencode.exe`（例如在 npm 全局前缀的 `node_modules/@opencode/cli/bin/opencode.exe` 或 standalone 解压目录里找，或让用户配置路径），必要时才用 `cmd /c opencode …`。**该垫片行为未在本机实测**（本机未安装 opencode）。
- CPU 门槛：x64 需 SSE4.2 + POPCNT，无 AVX2 时用 baseline 包；否则启动即 `Illegal instruction` / SIGILL（<https://opencode.ai/docs/troubleshooting/#illegal-instruction-at-startup>）。

### 7.2 Windows 行为差异汇总

| 主题 | Windows 行为 | 来源 |
| --- | --- | --- |
| 信号 / 取消 | 官方测试：「Windows has no SIGTERM / SIGINT signal delivery」；`kill()` 直接终止进程。拿不到 143/130；`run` 的优雅取消（取消会话与后台任务）在 Windows 上不成立。 | `process.test.ts#L151,L194` |
| 后台服务端口 | 默认 `28894`（macOS / Linux / WSL 为 `49374`），监听 `127.0.0.1`；Windows 保留 49152 以上端口，Hyper-V 等可能再预留区间。 | <https://opencode.ai/docs/cli/web/#over-ssh> |
| 服务发现 | `opencode service status` 打印当前地址。共享服务是用户级常驻进程；`run` 源码声明 autostart:false。 | <https://opencode.ai/docs/cli/web/>；`handlers/run.ts#L10` |
| 权限路径匹配 | 反斜杠归一化为斜杠，Windows 上匹配不区分大小写。 | <https://opencode.ai/docs/permissions/#matching> |
| 系统配置 | `%ProgramData%\opencode`；注册表 `HKLM\SOFTWARE\Policies\opencode`。 | <https://opencode.ai/docs/config/#locations> |
| 堆分析 | 信号触发的 CPU profile Windows 不可用；用 `opencode debug heap-dump`。 | <https://opencode.ai/docs/troubleshooting/> |
| 命令行长度 | 位置参数作为 argv 受 Windows `CreateProcess` 命令行长度上限约束（约 32K 字符，通用平台限制）；长 prompt / 大上下文应走 stdin。 | 通用 Windows 约束；stdin 语义见 `run.ts#L58-L78` |
| stdin 宽限 | 给了位置参数且 stdin 是沉默管道时最多等 1 秒（`PIPED_INPUT_GRACE_MS=1000`）；`cmd.Stdin = nil` 时子进程拿到 NUL，可避免。 | `run.ts#L52,L66-L70` |
| NUL / FIFO | 官方测试把 FIFO 用例标为 POSIX-only（Windows 无 POSIX FIFO）；`--file` 传目录 / 特殊文件 / 超 10 MiB 直接失败。 | `process.test.ts#L125-L150,L194` |

### 7.3 Git Bash 说明

- 运行时由 Go 直接 `CreateProcess` 启动 `opencode.exe`，**不经过 shell**，因此 Git Bash 的路径转换（MSYS 把 `/c/...` 改写为 `C:/...`）不影响运行时调用；它只影响人工在 Git Bash 里手敲命令调试（参数以 `/` 开头时可能被 MSYS 改写，属 Git Bash 通用行为，非 opencode 文档）。
- 在 Git Bash 里 `npm i -g @opencode/cli` 后的 `opencode` 命令可通过 npm 的 sh 垫片正常调用；但**不要据此推断 Go 直接用 `exec.Command("opencode")` 也一定成功**（见 7.1）。
- 给运行时的环境变量（`HOME`、`USERPROFILE`、`APPDATA`、`LOCALAPPDATA`、`XDG_*`、`OPENCODE_*`、`PROGRAMDATA`）不要清空或改写，否则 opencode 会找不到用户已有的数据库与配置。

---

## 8. 已知限制与 open issues

| 限制 | 详情 | 来源 |
| --- | --- | --- |
| `run` 可能收尾挂起（open） | 会话已 idle、最终答案已流式输出后，`background()` 返回空数组 `[]` 被当成真值，`run` 永不退出。2026-12-17 报告，针对 2.6.x，仍 open。**运行时必须有外部超时**。 | <https://github.com/anomalyco/opencode/issues/72070> |
| JSON 不含子代理事件（open） | `--format json` 只输出根会话事件：子代理的 shell、文本、步骤全部丢弃；根会话的 `subagent` 工具调用只在子代理结束后出现一次。V1（1.18）起即存在，2.x 仍在。 | <https://github.com/anomalyco/opencode/issues/62380> |
| JSON 缺少合成事件（open） | `background_wait` 之外的「后台任务完成通知」与已完成的 compaction 事件不会出现在 `--format json`。 | <https://github.com/anomalyco/opencode/issues/64851> |
| 后台等待无时限 | 本次 prompt 启动的后台任务会一直等；没有内置超时。 | <https://github.com/anomalyco/opencode/releases/tag/v2.2.6> |
| 服务 autostart 争议（open） | #55908 报告客户端会自行 detach 拉起 `serve --service` 并留在后台；当前 `run` 处理函数写的是 `autostart: false`，实际是否完全一致待实测。 | <https://github.com/anomalyco/opencode/issues/55908>；`handlers/run.ts#L10` |
| archived 会话的副作用 | `--archived` 的会话仍写入数据库、仍被 `opencode session list` 列出，但 TUI 列表隐藏、`--continue` 跳过。频繁脚本调用会累积会话记录。 | <https://github.com/anomalyco/opencode/releases/tag/v2.2.6>；<https://opencode.ai/docs/cli/commands/> |
| 非交互不能提问 | `question` 被取消；其他表单直接失败；`ask` 权限默认被拒绝（除非 `--auto` 或配置允许）。 | `noninteractive.ts#L97-L141` |
| JSON 提前失败形状 | 进入 prompt 前失败（参数、文件、连接）只输出一行 `error` 对象，可能没有 `step_*`；`error.type` 多为 `"unknown"`。 | `run.ts#L224-L238` |
| V1 文档漂移 | 第三方 cheatsheet 多描述 V1 事件形状；V1 权限 / 凭证 / 配置 schema 与 V2 不兼容。 | <https://opencode.ai/docs/migrate-v1/> |
| 巨大单行 | `--file` 可内联最大 10 MiB 文本；`text` / `tool_use` 单行 JSON 可能很大，解析器不要用默认 64 KiB 上限的 `bufio.Scanner`。 | `run.ts#L52`（`ATTACH_FILE_MAX_BYTES`）及附件逻辑 `run.ts#L163-L215` |

---

## 9. 最小调用示例

### 9.1 人工验证（Git Bash / PowerShell）

```bash
# 版本与登录态（不碰密钥）
opencode --version
opencode auth list --format json
opencode models
opencode debug paths db

# 学习模式：只读规划，不加 --auto；JSON 事件流
opencode run --format json --agent plan "解释这个报错：Invalid call. Nonexistent function 'foo' in base 'Node2D'."

# 长 prompt 走 stdin（省略位置参数，写完即关闭）
printf '%s' "$PROMPT" | opencode run --format json --agent plan

# 脚本化运行（可选归档，避免污染会话列表）
opencode run --format json --agent plan --archived --title "Koharu 报错图示" "…"
```

### 9.2 Go 运行时骨架（示意，未在装有 opencode 的机器上编译运行）

```go
func runOpencode(ctx context.Context, exe, projectDir, prompt string, timeout time.Duration) (lines []string, exitCode int, err error) {
    ctx, cancel := context.WithTimeout(ctx, timeout) // opencode 没有内置超时，必须外部限时
    defer cancel()

    // 只读学习模式：--agent plan，且绝不加 --auto
    cmd := exec.CommandContext(ctx, exe,
        "run",
        "--format", "json",
        "--agent", "plan",
        // "--archived", // 可选：脚本会话不进收件箱/列表，但仍写入数据库
    )
    cmd.Dir = projectDir            // run 以 process.cwd() 为工作目录
    cmd.Stdin = strings.NewReader(prompt) // 无位置参数 → 整段 prompt 走 stdin，避开 Windows argv 长度限制
    cmd.Stderr = &bytes.Buffer{}    // 诊断信息；JSON 模式下 stdout 才是纯事件流
    cmd.WaitDelay = 5 * time.Second // Go 1.20+：取消后给管道收尾的宽限
    stdout, err := cmd.StdoutPipe()
    if err != nil {
        return nil, -1, err
    }
    if err := cmd.Start(); err != nil {
        return nil, -1, err
    }

    // 逐行读取 NDJSON；用 bufio.Reader 而非默认 64K 上限的 bufio.Scanner
    r := bufio.NewReaderSize(stdout, 1<<20)
    var readErr error
    for {
        line, e := r.ReadBytes('\n')
        if len(line) > 0 {
            lines = append(lines, string(line))
            // 解析 {type, ...}：text 为增量 delta；拼 part.id/messageID；
            // 关注 step_finish(cost/tokens)、tool_use(state.status)、retry、background_wait、error。
        }
        if e != nil {
            if e != io.EOF {
                readErr = e
            }
            break
        }
    }
    err = cmd.Wait()
    // ctx.Err() == context.DeadlineExceeded → 归一化为「超时」；Windows 下是硬杀，无 143/130。
    // ExitError.ExitCode(): 0 成功 / 1 失败 / 130 SIGINT / 143 SIGTERM（仅 POSIX）。
    _ = readErr
    if ee, ok := err.(*exec.ExitError); ok {
        exitCode = ee.ExitCode()
        err = nil
    }
    return lines, exitCode, err
}
```

要点：**参数直接以 argv 传给 `opencode.exe`、不拼命令行字符串**（无 shell 注入面；prompt 走 stdin 更彻底）；`--title` / `--model` 仅在需要时传；工作模式（用户明确「帮我做」）才考虑 `--auto`，并应先用户知情同意，且它仍受配置 `deny` 与 `metadata.required` 约束。

---

## 10. 风险清单（针对 Koharu 运行时）

| # | 风险 | 影响 | 缓解 |
| --- | --- | --- | --- |
| R1 | 无内置超时 + 后台任务无限等待 + 已知挂起 bug #72070 | 子进程永不退出，占住运行时槽位 / 用户以为卡死 | 每次调用 `context.WithTimeout`；超时杀进程树；把超时归一化为独立结果；捕获 `error` 事件与 stderr 供诊断 |
| R2 | Windows 无 SIGTERM/SIGINT，硬杀可能遗留子服务 / 后台 shell | 端口占用、孤儿进程 | 杀进程树（`taskkill /T /F` 或 Job Object）；避免默认 `--standalone` 反复拉起服务；在诊断面板提示 `opencode service status`；跟踪 #55908 |
| R3 | `--auto` 被误用为「别弹窗」或「只读」 | 模型可在用户项目里直接改文件 / 跑命令 | 学习模式一律 `--agent plan` 且**不传 `--auto`**；`--auto` 只允许在用户点名「帮我做」的单次动作里显式开启；代码层白名单禁止默认值 |
| R4 | `plan` 并非硬只读：用户配置 / 保存的 `always` 审批可放行 shell | 学习模式意外产生写入或命令执行（如允许的 shell） | 在文档中如实说明；不擅自改写用户 `opencode.jsonc`；把 `tool_use` 中出现的 `shell` / `edit` 记录并回显在可撤销操作序列说明里（Koharu 工作模式本就要求经 `EditorUndoRedoManager`，但 opencode 的 shell 不经过 Godot） |
| R5 | `--format json` 缺子代理事件（#62380）、缺后台完成通知（#64851） | 进度显示不完整、只看到根会话 | 进度只承诺「根会话 + 步级」；子代理期间显示 `background_wait` / 等待态；以退出码与 `error` 事件为准 |
| R6 | 增量 `text` + 收尾 `reconcile` 重发 | 文本重复拼接或顺序错乱 | 按 `part.id` / `messageID` 去重累积；只把 delta 当增量；容忍任意顺序与重复 `step_*` |
| R7 | V1/V2 漂移 | flag / 事件 / 权限全部对不上 | 启动前置检查 `opencode --version`，要求主版本 ≥ 2（V1 登录态 / 事件形状不同）；不认识的 `type` 忽略；`run --help` 作为 feature 探测兜底 |
| R8 | 认证差异（环境变量账号 vs 保存账号；共享服务 env vs standalone env） | 终端可用、Godot 里 401 | 只依赖保存账号；错误归一化时提示用户先在终端 `opencode auth list`；不注入任何密钥；不设置 `--standalone`，除非明确需要隔离 |
| R9 | Windows 可执行文件解析（npm `.cmd` 垫片） | `exec.Command("opencode")` 失败或行为异常 | 解析真实 `opencode.exe` 路径；找不到时给出可操作的安装提示（`npm i -g @opencode/cli` 或 standalone zip） |
| R10 | 会话 / 数据库增长 | 用户会话列表与 DB 变大 | 脚本调用考虑 `--archived`；不替用户删除会话；在设置里给出清理入口（调用 `opencode session delete` 需用户确认） |
| R11 | 等待 stdin 1 秒宽限 | 每次调用多 ~1s 延迟（若 stdin 是沉默管道） | `cmd.Stdin = nil` 或显式用 stdin 传 prompt 并关闭 |
| R12 | 大输出 / 大附件 | 内存与解析压力（单附件上限 10 MiB） | `bufio.Reader` 读取；限制 `--file` 大小；设置单次输出上限并截断保存 |
| R13 | Windows CPU 不满足 SSE4.2/AVX2，或包管理器安装方式不受支持 | 安装 / 启动即失败 | 启动失败时读取 `--version` 输出与退出码，提示用 npm 或对应 zip（无 AVX2 用 baseline） |

---

## 11. 未验证 / 待实测清单

本机 `which opencode` 不存在（`command not found`），以下项目未能实测，均由文档 / 源码推得：

- [ ] 真实二进制在 Windows 上由 npm 安装后的文件名与垫片形态；Go `exec.LookPath("opencode")` 的实际命中结果。
- [ ] 共享后台服务未运行时，`opencode run` 是否真的不遗留后台服务（源码注释 `autostart: false` vs Issue #55908）。
- [ ] Windows 硬杀 `opencode run` 后是否遗留 `serve` 子进程 / 后台任务。
- [ ] `opencode auth list --format json`、`opencode models` 在无服务运行时是否触发服务启动（文档只保证 `opencode debug paths` 不启动服务）。
- [ ] `--standalone` 下由 `opencode service set env …` 写入的环境变量是否对私有服务生效（文档把 `service set env` 描述为共享服务的托管环境）。
- [ ] Windows 上 `opencode debug paths db` / `config` / `state` 的实际解析路径。
- [ ] `--wizard`、`--completions` 在 TS 版 CLI 的实际存在性（仅见于 Rust 仓库的 help fixture）。
- [ ] `--format json` 的真实样本（不同 provider、带工具调用、带 `--thinking`）与本文事件表逐字段对照。
- [ ] `opencode run --agent explore` 是否被接受（`explore` 是 subagent 模式）。

---

## 12. 来源索引

官方文档（opencode.ai，访问日期 2026-12-20；Markdown 版在对应 URL 后加 `.md`）：

- <https://opencode.ai/llms.txt> — 站点与文档索引，声明 opencode.ai 为来源、当前为 V2。
- <https://opencode.ai/docs/> — Intro、安装方式、Windows 包管理器不受支持、系统要求。
- <https://opencode.ai/docs/cli/> — CLI Intro、Automation（`opencode run`）、Background service、`--standalone`/`--server`、`opencode debug paths`、uninstall。
- <https://opencode.ai/docs/cli/commands/> — 命令参考：`run`、`mini`、`session`、`auth`、`models`、`serve`、`service`、`debug` 等。
- <https://opencode.ai/docs/cli/providers/> — CLI 登录方式、Environment 连接、Storage（SQLite、`~/.local/share/opencode/opencode.db`、V1 `auth.json` 迁移）。
- <https://opencode.ai/docs/cli/web/> — `serve` / 后台服务、默认端口（Windows 28894）。
- <https://opencode.ai/docs/permissions/> — V2 `permissions` 规则、默认值、Agents、Approvals、Policies、Matching、Scanner、Directories。
- <https://opencode.ai/docs/policies/> — 策略与优先级（含 Windows 注册表）。
- <https://opencode.ai/docs/agents/> — 内置 agent（`build` / `plan` / `general` / `explore`）与默认选择。
- <https://opencode.ai/docs/config/> — 配置格式、位置（含 Windows `%ProgramData%\opencode`、注册表）、`{env:}` / `{file:}`。
- <https://opencode.ai/docs/troubleshooting/> — 后台服务诊断、service files、Illegal instruction / SIGILL。
- <https://opencode.ai/docs/migrate-v1/> — V1 → V2 破坏性变更。
- <https://opencode.ai/changelog.md> — 变更日志（2026-12 段落）。

源码（`anomalyco/opencode` @ `b31fddf907b2580efa5ad8c6026b1119d94ccb74`）：

- `packages/cli/src/commands/commands.ts#L420-L471` — `run` 参数定义；`#L49-L60` 权限参数（`--auto`、隐藏别名）。
- `packages/cli/src/commands/handlers/run.ts` — `run` 处理器：`ServerConnection.resolve({ autostart:false })`、SIGINT/SIGTERM 中断、`--auto|| --yolo || --dangerously-skip-permissions`。
- `packages/cli/src/run/run.ts` — `run` 主流程：参数校验、stdin 语义（`PIPED_INPUT_GRACE_MS`）、附件限制（10 MiB）、`reportRunError`（exitCode 1 + JSON error）。
- `packages/cli/src/run/noninteractive.ts` — 事件流、权限自动拒绝 / `--auto`、表单取消、后台等待、`finalError` 退出码判定、JSON 渲染器。
- `packages/cli/src/run/ui.ts` — 界面输出写 stderr。
- `packages/cli/src/index.ts` — 信号 → 退出码（130 / 143 / `process.exitCode`）。
- `packages/cli/src/services/shutdown-deadline.ts` — 关闭超时上报（存在截止机制；`server-connection.ts` 读取被敏感内容过滤拦截，未核验）。
- `packages/cli-rs/README.md` — Rust 原生 CLI `opencode-native` “does not ship yet”。
- `packages/cli-rs/crates/cli/tests/fixtures/cli/help/run.txt` — `run` help 文案（与 TS 定义核对一致）。
- `packages/cli/test/run/process.test.ts` — 进程级测试：Windows 无 SIGTERM/SIGINT、143/130 断言、stdin 宽限。
- `packages/cli/test/run/noninteractive.test.ts` — 退出码与事件投影测试。

Release Notes / Issue / 包元数据：

- <https://github.com/anomalyco/opencode/releases/tag/v2.6.6> — 当前最新版（2026-12-20）。
- <https://github.com/anomalyco/opencode/releases/tag/v2.2.6> — `--archived`、`--worktree`、后台任务等待无时限、SIGTERM → 143。
- <https://github.com/anomalyco/opencode/releases/tag/v2.2.0> — `run --format json` 服务器连接错误以 JSON 返回、`--server`/`--standalone` 任意位置。
- <https://github.com/anomalyco/opencode/releases/tag/v2.4.3> — `run`/`mini` 使用 `process.cwd()` 而非 `PWD`。
- <https://github.com/anomalyco/opencode/releases/tag/v2.4.4> — `--auto` 尊重 `metadata.required`；piped stdin 在 abort 时取消等待。
- <https://github.com/anomalyco/opencode/releases/tag/v2.4.5> — 未配默认模型时 `run` 沿用最近会话模型。
- <https://github.com/anomalyco/opencode/releases/tag/v2.6.0> — 修复 `opencode run --session` 等待无关子会话。
- <https://github.com/anomalyco/opencode/releases/tag/v2.6.4> — 退出时静默取消持久 shell。
- <https://github.com/anomalyco/opencode/issues/72070> — `run` 收尾挂起（open）。
- <https://github.com/anomalyco/opencode/issues/62380> — `--format json` 不含子代理事件（open）。
- <https://github.com/anomalyco/opencode/issues/64851> — `--format json` 缺后台完成通知 / compaction（open）。
- <https://github.com/anomalyco/opencode/issues/55908> — 服务未运行时客户端 detach 拉起 `serve --service`（open）。
- <https://www.npmjs.com/package/@opencode/cli/v/2.6.6> — 平台包、`os`/`cpu`、`bin`。
- <https://github.com/sst/opencode> — 重定向到 `anomalyco/opencode`。

Go 标准库（实现参考，非 opencode 文档）：

- <https://pkg.go.dev/os/exec#Cmd> — `CommandContext`、`Cancel`、`WaitDelay`。
