# opencode 插件 / 扩展点与已有安装（含服务与鉴权）复用路径调研（票 #34）

> **定位**：`docs/research/` 只收一手来源调研笔记，不承载已裁决的规范。本文对应 wayfinder 研究票 #34（<https://github.com/HeiyeHeiyu/Koharu/issues/34>），为「agent 接入物的形态」与「opencode 适配器的调用契约」两张决策票提供事实与候选，不替决策票拍板。
>
> **调研日期**：2026-12-23。**基线**：OpenCode v2.6.6（票面基线）；调研时最新正式版为 `v2.6.7`（2026-12-22 发布），`dev` 分支 2026-12-22 提交 `3e1fc6144d7259b9b1e4669fd8cc4b202b88d537`。**源码行号 / 事实固定在该提交**（`dev` 为移动分支）。CLI 调用事实（`opencode run` 参数、NDJSON 事件、退出码、超时、权限姿态等）见 `research/opencode-cli` 分支的 `docs/research/opencode-cli.md`（票 #16），本文不重抄。
>
> **来源限定**：opencode.ai 官方文档、`github.com/anomalyco/opencode` 源码 / Release / docs 源文件。**只做案头调研，未在装有 opencode 的机器上实测**；未直接见于文档或源码的推断均标「未实测 / 待实测」。

## 0. 结论（TL;DR）

1. **V2 有第一方插件机制**，文档完整（`/docs/plugins/`、`/docs/build/plugins/*`、`/docs/cli/plugins/`、`/docs/build/plugins/migrate-v1`）。插件是一个包，可有 server / TUI / GUI / RPC 四类部件；最强的是 **server 部件**：在 OpenCode server 进程内加载，可用 hooks / transforms / 工具 / commands / agents / provider / MCP / skills / 事件订阅等几乎全部扩展面。
2. **插件是 opencode 专属、随 server 版本走、且不做沙箱**：导入 `@opencode/plugin`，API 与 OpenCode 版本绑定；Policies 文档写明策略不隔离插件代码（插件运行在 server 进程内，能力等同该进程）。V1 插件实现代码在 V2 **不能直接运行**（需移植），与票面 #16 所述一致；V1 配置键 `plugin` → V2 `plugins` 可自动规范化。
3. **插件从「服务端读到的配置」加载**：`opencode.json(c)` 的 `plugins` 数组（支持 npm 包、版本/范围/Git、**绝对或相对路径目录**、`file://`）或自动发现 `<项目>/.opencode/plugins/`、`<全局配置目录>/plugins/`。`opencode plugin add/remove` 写的是**全局配置**；要临时带插件，机制上可把插件目录与一个临时配置（`OPENCODE_CONFIG_CONTENT` 内联 JSON 或 `OPENCODE_CONFIG` 额外文件、`OPENCODE_CONFIG_DIR` 改全局配置目录）交给 opencode，**但见第 4 条的环境变量生效范围**。
4. **临时注入的边界条件（关键）**：配置由 **server 进程**读取。
   - `opencode run` 的源码（`handlers/run.ts`、`server-connection.ts`）：共享后台服务已健康时直接连它；`autostart:false` 且发现不到服务时，**当场起一个仅本次命令存活的私有 server**（`serve --stdio --port 0`，stdin EOF 即退出）。也就是说 `run` **不保证走用户已在运行的共享服务**。
   - 因此：对「已在运行的共享服务」设置环境变量注入配置/插件是否生效、还是被忽略（服务环境在它自己启动时已定），**待实测**；以 `--standalone` 起的一次性私有 server 会继承调用方环境（且强制覆盖 `OPENCODE_PASSWORD`），该路径下临时注入机制上成立，但它不是共享服务。
5. **Desktop 不是 CLI**：仓库 `dev` 的 `packages/desktop` 是用 Rust（Rune）重写的 Desktop（README：没 Electron、没 DOM）；稳定渠道已安装的 Desktop 可能仍是 Electron 版（源码保留了官方 Electron Desktop 的 userData 与暂存/捆绑 CLI 回退路径）。两版都靠自己解析或暂存的真正 CLI 可执行文件 `opencode-cli[.exe]`（由 `@opencode/cli-<os>-<cpu>` 改名而来）来跑 `opencode serve --service`，或直接接管已运行的共享服务。Windows 官方 Desktop 的捆绑位置在源码里是 `%LOCALAPPDATA%\Programs\OpenCode\resources\opencode-cli.exe`（Beta / Dev 同理），暂存副本在 Electron `userData\cli\<版本>\opencode-cli.exe`。**本机 `@opencode-aidesktop` 的 `OpenCode.exe` 是哪种布局、是否带 `opencode-cli.exe`，未实测**。
6. **服务与鉴权**：每用户共享一个后台服务；注册文件（状态目录 `service.json`）含 `{id, version, url, pid, password}`，password 为首次启动生成的随机值（32 字节 base64url），并保存在私有服务配置 `service.json` 里；HTTP 鉴权为 **Basic，用户名 `opencode`、密码为上述 password**（或配对链接签发的会话 token）。外部 runtime 要直连共享服务就必须**读含密码的注册文件**，触犯「运行时不碰密钥」红线；合规复用路径是**让用户已有的 `opencode` CLI 自己完成服务发现与鉴权**（即 #16 的 `opencode run` 路线），或由用户显式配置受支持的接入面。
7. **为什么「改服务」会演变成另起独立服务 / 重复安装**：客户端与 Desktop 都以注册文件里的 `version / url / pid / password` 识别并**接管或替换**服务；版本不匹配的会被要求重启/替换。自行改鉴权、自己起 `serve`、或打包一份不同版本的二进制，都会产生第二个服务、端口/版本竞争或再一份安装。受支持的复用面只有：CLI 自身（`run` / `serve --service` / `service` 系列命令）、共享服务注册与 Basic 鉴权、以及配置里的扩展声明。

## 1. 插件系统（V2 官方机制）

### 1.1 配置与发现

| 事实 | 来源 |
| --- | --- |
| 在 `opencode.json(c)` 中用 `plugins` 数组声明：npm 名、`name@版本/范围/标签`、`@scope/name`、相对路径（从所在配置文件解析）、`../shared/plugin`、绝对路径、`file://`、或 `{ "package": "...", "options": {...} }`；**配置的本地路径必须是目录，单文件路径会被跳过**。多层配置的 `plugins` 数组按「低 → 高」优先级**叠加**而非整组替换。 | <https://opencode.ai/docs/plugins/> |
| 自动发现：每个已发现的 `.opencode/plugins/` 目录里的直接 `.ts` / `.js` 文件与一级插件包目录；全局为 `<配置目录>/plugins/`（常规 `~/.config/opencode/plugins/`）。项目根 `opencode.json(c)` 旁的 `plugins/` 目录**不会**自动发现，需显式声明或挪到 `.opencode/` 下。V2 同时认旧 `.opencode/plugin/`，新文件应放 `.opencode/plugins/`。 | 同上；<https://opencode.ai/docs/build/plugins/migrate-v1> |
| 顺序生效的启用/禁用：前缀 `-` 禁用单个 ID 或通配（`*`、`.*` 前缀），后出现的 ID 可重新启用。内置 `opencode.config.policy` 与 `opencode.provider.opencode` **忽略移除**，仓库不能借此关掉策略执行。 | <https://opencode.ai/docs/plugins/#control> |
| CLI 管理：`opencode plugin add <包> / list [--builtin] / check / update [包] / remove <包>`；`add/remove` 改全局配置。`name@latest`、版本范围、Git 分支、Git `semver:` 范围会启动时及每 24h 检查更新并重载；裸名 / 精确版本 / 完整 commit 固定不动。新版本加载失败则保留旧版本。 | 同上 `#manage`；`packages/cli/src/commands/commands.ts` `Spec.make("plugin", ...)` |
| 重载：被监视的配置目录内改动自动重载；server 启动先加载缓存包插件，再后台安装缺失包并检查未固定版本的更新；未被监视的本地依赖改动可能仍需 `opencode service restart`。 | <https://opencode.ai/docs/plugins/#reload> |
| TUI 专属插件单独配在 `cli.json` 的 `plugins`；带 TUI 部件的包在 `opencode.json(c)` 里配一次即可，CLI 从所连 server 获取活动插件列表。Desktop GUI 部件（`./gui-experimental` 指向 `plugin.toml`）从全局或已批准的项目 `opencode.json(c)` 及本地插件文件夹加载；**Settings > Extensions > Plugins** 列出（仅当选中应用自带 server 时），可按插件关桌面 UI 或 Reload。 | <https://opencode.ai/docs/cli/plugins/>；<https://opencode.ai/docs/plugins/#desktop>；<https://opencode.ai/docs/cli/config/#plugins> |

### 1.2 包结构与入口

- 包导出（`package.json` 的 `exports`）：`.` 或 `./server`（server 部件，用 `@opencode/plugin`）、`./tui`（`@opencode/plugin/tui`）、`./gui-experimental`（`plugin.toml`）、`./rpc`（类型化契约）。一条配置项加载该包所有部件。
- 入口：`import { Plugin } from "@opencode/plugin"; export default Plugin.define({ id, setup(ctx) {...} })`；`setup` 在加载时运行，可返回 cleanup。插件 `id` 来自 server 部件的 `Plugin.define`；无 server 部件时取包名 / 目录名；TUI、GUI 各自声明 `id`。本地插件无 `package.json` 的 `name`/`exports` 时按根文件名（`server` 否则 `index`、`tui`、`rpc`，扩展名 `.ts`/`.tsx`/`.js`）及 `plugin.toml` 解析。
- 版本策略：官方要求用与目标 OpenCode 版本兼容的 `@opencode/plugin`，并测试**实际安装的包**而非 workspace link；采用更新 API 契约时需发布兼容更新。未见独立的插件 ABI 版本号字段（`id` 用于存储作用域与诊断，不是版本协商）。

来源：<https://opencode.ai/docs/build/plugins>（Overview / Load / Publish）。

### 1.3 能扩展什么（server 部件）

插件 `ctx` 既是插件 API 也是 OpenCode server client；除读/执行方法外提供 **transforms**（对领域状态的同步、可重放编辑，可 `reload()`）、**hooks**、**event 订阅**、`ctx.storage`、`ctx.options`、`ctx.location`（插件实例加载位置）。

- **Hooks（摘要，非全表）**：
  - `ctx.session.hook(...)`：`prompt`（用户输入进入持久 inbox **之前**拦截、改写 text/附件/agent mentions/skills/delivery；不能改 sessionID/messageID；非 exactly-once）、`context`（每次主 agent 模型请求前改 system/messages/tools/options）、`compaction`、`generate`、`title`、`model.request`、`http.request` / `http.response`、`retry`、`experimental.model.resolve`、`experimental.ws.*`。
  - `ctx.tool.hook("execute.before" | "execute.after")`、`ctx.permission.hook("evaluate")`（显式 `deny` 为最终，不调用 hook）、`ctx.shell.hook("create.before")`、`ctx.experimental.push.hook("send")`。
- **Transforms / 注册**：`ctx.tool`（注册/替换工具，命名空间与命名规则，freeform 输入、Code Mode）、`ctx.command`（自定义 slash command 及执行器）、`ctx.agent`（新增/改 agent，含默认 agent）、`ctx.skill`、`ctx.provider` / `ctx.model`、`ctx.mcp`（增删改 MCP server 配置）、`ctx.reference`、`ctx.integration` / `ctx.credential`、`ctx.vcs`、`ctx.worktree`、`ctx.websearch`。
- **Client 域方法**：`ctx.session`（创建、prompt、command、interrupt、wait、form、instructions 条目等）、`ctx.permission`（评估/应答）、`ctx.event.subscribe`（公共事件流；插件在 server 内，收不到 `server.connected`）。
- **`ctx.experimental.generate`**：不建 session、不调工具的一次性文本/图像/决策/转写生成；`ctx.generate.text` 已弃用。
- **V1 迁移**：V1 hook 名 → V2 API 有对照表（如 `chat.message` → `session.hook("prompt")`、`chat.params` → `session.hook("context")`、`tool.execute.before` → `tool.hook("execute.before")`、`shell.env` → `shell.hook("create.before")`、`event` → `event.subscribe()`、`tool` map → `ctx.tool.transform`、`dispose` → `setup` 返回的 cleanup），但**不是逐一改名**，部分 V1 experimental hook 无对应（需按 V2 API 重写）。同一包可在同一默认导出里同时带 `Plugin.define(...)`（V2）与 `server()`（V1）做过渡；V1 对象形式自 OpenCode `1.18.29` 起支持，更旧版本可能要求函数导出。

来源：<https://opencode.ai/docs/build/plugins/server>；<https://opencode.ai/docs/build/plugins/migrate-v1>。

### 1.4 维护、权限与安全模型

- **无沙箱**：Policies 文档明确「They also do not sandbox plugin code」；server 插件运行在 OpenCode server 进程内（官方 overview 的定位），按此推断其能力等同该进程（文件、子进程、网络等取决于插件代码；未实测具体运行时限制）。安装第三方插件等于授予其本机用户级代码执行。
- **策略可拦截加载**：机构/托管策略 `policies` 中 `{ "action": "plugin.use", "resource": "<包名或绝对路径>", "effect": "deny" }` 会让插件**不加载**，无论配置来自哪里；资源匹配规则（Git/URL 需精确、本地按绝对路径）见 Policies 文档。策略只收紧、不授予；`plugin.use` 需客户端 ≥ 2.2.3。注意策略不能限制已加载插件的代码行为。
- **权限模型 ≠ 插件权限**：`permissions` 管的是模型可用的工具动作（`read/edit/shell/subagent/skill/...`，含插件注册的工具与命令引入的行为）；插件自己可用 `ctx.permission.assert(...)` 走用户权限提示，也可写 session 级规则，但这是插件自觉，不是平台对插件的约束。
- **维护面**：官方插件文档、`@opencode/plugin` 包与迁移指南存在；但 API 存在标注 experimental 的部分；V2 初期仍有 V1→V2 断代；Desktop GUI 插件标 `gui-experimental`。

来源：<https://opencode.ai/docs/policies/>；<https://opencode.ai/docs/build/plugins/server>。

## 2. 其他扩展点与「可临时注入」程度

| 扩展点 | 形态与位置 | 能否外部临时注入（不写用户全局/项目文件） | 备注 |
| --- | --- | --- | --- |
| 自定义 agent | Markdown：`~/.config/opencode/agents/<name>.md`、`<项目>/.opencode/agents/<name>.md`（嵌套路径成为 ID，如 `team/reviewer`）；或 `opencode.jsonc` 的 `agents` 对象。支持 `description`、`mode`（`primary` / `subagent` / `all`）、`model`、`system`、`permissions`、`steps`、`hidden`、`color`、`disabled`。CLI `--agent <name>` 选择；内置 `build`、`plan`、`general`、`explore`（隐藏 `compaction/title/summary`）。 | 机制上可：经 `OPENCODE_CONFIG_CONTENT` / `OPENCODE_CONFIG` 的 `agents` 对象内联；或 `OPENCODE_CONFIG_DIR` 指向临时目录放置 `agents/`。**是否被已运行共享服务读取待实测**（同 §0-4）。 | 只能改变 prompt / 模型 / 权限姿态，不提供结构化输出或外部协议通道。 |
| skills | `SKILL.md` + 可选 `scripts/`、`references/`。自动发现：`~/.config/opencode/skills`、`~/.claude/skills`、`~/.agents/skills`（全局）；`.opencode/skills`、`.claude/skills`、`.agents/skills`（项目，从当前目录向上到根）。配置 `skills: [...]` 可加本地目录、`~/`、绝对路径或 HTTP catalog（`index.json` + 同源文件）。模型按 `description` 发现，用 `skill` 工具按 ID 加载；用户可用 `@skill-id` 提及。权限动作 `skill`，资源为 skill ID；`metadata.opencode/autoinvoke: false` 或 `disable-model-invocation: true` 隐藏自动推荐。 | 同上，`skills` 数组可写在临时配置内联 JSON 中，并可指向临时目录 / 绝对路径 / HTTP catalog。 | 格式与 `.claude/skills`、`.agents/skills` 兼容，是最接近「agent 无关」的一层；但内容只是按需加载的指令，不是可执行契约。 |
| commands | `.md`：`~/.config/opencode/commands/`、`.opencode/commands/`（嵌套成 `/team/review`；旧单数 `command/` 也认）；或配置 `commands`（`template/description/agent/model/subagent`）。`$ARGUMENTS`、`$1..$N`；正文里的 `` !`shell` `` 块在提交前执行（**在模型工具权限流之外**，只对信任来源使用）。 | 同 agents：可内联进临时配置或临时配置目录的 `commands/`。 | 适合把可复用工作流写成 prompt 模板；不是插件级 hook。 |
| instructions / AGENTS.md | `instructions` 配置项可声明额外文件、glob 或 HTTP(S) URL，与自动发现的 `AGENTS.md` 一同加载（<https://opencode.ai/docs/config/>、<https://opencode.ai/docs/instructions/>）。本次未深查 `instructions` 的全部发现路径。 | 可内联 `instructions`；指向临时文件 / URL 的可行性未逐项核验。 | 跨 agent 通用（AGENTS.md 已是多工具约定）。 |
| MCP | `opencode.json(c)` 的 `mcp.servers.<name>`：`type: "local"`（`command` + 可选 `cwd`、`environment`）或 `"remote"`（`url`、`headers`、`oauth`），可选 `disabled`、`codemode`、`timeout`、`protocol`、`pool`；工具暴露为 `<server>_<tool>`，默认 Code Mode；权限按该名匹配；MCP skills 以 `<server>:<skill>` 接入。CLI `opencode mcp add ...` 默认写项目配置，`--global` 写全局。 | 机制上可把 `mcp.servers` 写进临时配置内联/额外文件；共享服务下的生效问题同 §0-4。 | 协议与工具定义是 agent 无关的（MCP），但这份配置是 opencode 自己的；它让 opencode 获得外部工具，不等于让外部 runtime 驱动 opencode。 |
| 插件 | 见 §1 | 见 §1.1 与 §0-4；绝对路径目录可指向随 runtime 分发的只读目录，**无需**写用户全局/项目文件，前提是临时配置送到实际运行的 server。 | 最深、也最 opencode 专属；需随 OpenCode 版本维护。 |

- **插件与工具 / MCP 的协作**：server 插件通过 `ctx.tool.transform` 注册或改写工具，通过 `ctx.tool.hook("execute.before" | "execute.after")` 包裹工具执行，工具调用再受 `permissions` 与 `policies.tool.use` 约束；MCP 工具以 `<server>_<tool>` 出现在同一工具面，并可被 `permissions` 按名拒绝。插件也能用 `ctx.mcp.transform` 增删 MCP server 配置，或用 `ctx.session.hook("context")` 给每次模型请求注入/裁剪 system、messages、tools 与请求选项。

### 2.1 必须写用户文件 / 改用户配置的入口（按票面：不可接受或需用户同意）

- `opencode plugin add/remove`：写**全局** `opencode.json(c)`；`opencode plugin update` 也会更新全局配置 / 已装包缓存。
- `opencode mcp add` 默认写**项目**配置，`--global` 写全局；Desktop 的 **Settings > Extensions > Plugins** 读取全局或**已获用户批准**的项目配置，并在全局配置目录加载本地 GUI 插件文件夹（如 `~/.config/opencode/plugins`）。
- `opencode auth login`、`/connect`、`opencode mcp auth`：把凭证写入服务端 SQLite 数据库，属用户账号动作。
- `opencode service set env|password|cors` / `service restart`：修改用户私有服务配置并停止运行中的共享服务，下次启动生效。
- 项目 `.opencode/` 下的 `agents/`、`skills/`、`commands/`、`plugins/` 由 opencode 自动发现；runtime 若往用户项目目录写这些文件，属于改用户项目，需用户同意。

### 2.2 配置分层与环境变量（与注入相关）

- **文件层**（低 → 高）：`~/.config/opencode/opencode.json(c)` → 从远到近各目录的 `opencode.json(c)` → 各目录 `.opencode/opencode.json(c)`（后者覆盖前者，且每层 `.opencode` 覆盖同层直接文件）→ 系统目录（`/etc/opencode`、`/Library/Application Support/opencode`、Windows `%ProgramData%\opencode`）→ MDM / Windows 注册表 `HKLM\SOFTWARE\Policies\opencode` 的 `Config`。系统目录同构加载 `agents/`、`commands/`、`skills/`、`plugins/`。策略（`policies`）按相反方向评估，托管策略最优先。多个 `skills`、`plugins` 数组合并而非替换。（<https://opencode.ai/docs/config/>、<https://opencode.ai/docs/policies/#precedence>）
- **环境变量**（`packages/cli/src/server-process.ts#L123-L140` 映射进 Config；`packages/cli/src/env.ts`）：

| 变量 | 作用 | 备注 |
| --- | --- | --- |
| `OPENCODE_CONFIG_CONTENT` | 内联 JSON 配置文本（`source: "OPENCODE_CONFIG_CONTENT"`，经变量替换后并入配置文档）。 | 适合 runtime 生成一次性配置（如 `{"plugins":["/abs/path"]}`）；是否对已运行共享服务生效待实测。 |
| `OPENCODE_CONFIG` | 额外配置文件路径（`file`），作为 `explicit` 来源并入配置。 | 同上。 |
| `OPENCODE_CONFIG_DIR` | 替换全局配置目录（Service config 路径与 `<配置目录>/plugins` 发现都随之改变）。 | 改它会让用户全局 `opencode.json` 与全局插件“消失”，但数据库/登录态在 data/state 目录，不受影响（据 `util/global.ts` 仅 config 用此变量）。 |
| `OPENCODE_CONFIG_PROJECT_DISABLE` / `OPENCODE_DISABLE_PROJECT_CONFIG` | 关闭项目级配置发现（`project: false`）。 | 若不想让 `.opencode` 影响调用可用；对共享服务同样是启动时环境。 |
| `OPENCODE_DISABLE_CLAUDE_CODE_SKILLS`、`OPENCODE_DISABLE_CLAUDE_CODE_PROMPT`（及 `OPENCODE_DISABLE_CLAUDE_CODE` 总开关） | 不读 `.claude` 的 skills / prompt 来源。 | 可能连带影响用户惯用的 `.claude/skills`。 |
| `OPENCODE_PASSWORD`（遗留名 `OPENCODE_SERVER_PASSWORD`） | 客户端连显式 `--server` 时发送的密码；手动运行 / standalone 的 server 会采用它（managed 共享服务改为取私有服务配置里的 `password`，没有则首次监听时生成并持久化）。 | **属凭证**；runtime 不应设置、读取或转发。被管理的共享服务启动后会把这两个变量从自身环境删除，避免工具子进程继承。 |
| `OPENCODE_CLI_CONFIG_CONTENT`（仅 CLI 设置） | 内联 CLI/TUI 设置（`cli.json` 的内容），只影响终端客户端，不参与 server 配置或插件加载。 | 见 <https://opencode.ai/docs/cli/config/#inline-config>。 |
| `OPENCODE_DB` | 覆盖数据库位置。 | — |

- **重要限制**：以上配置/环境由 **server 进程**解析。对已经运行的共享后台服务，调用 `opencode run ...` 的客户端进程新设的变量是否被 server 看到，文档与源码都没有给出路径；只有被本次命令拉起的私有 server（`--standalone` 或共享服务缺失时 `run` 的自动回退）明确继承调用方环境。**需在实测票验证**：共享服务在跑时设 `OPENCODE_CONFIG_CONTENT`（如加一个临时 plugin / agent）是否对 `opencode run` 生效；`opencode service set env ...` 写入的是共享服务的托管环境（会先停服务、下次启动生效，属修改用户服务配置，需用户同意）。

## 3. Desktop（Windows 上的 `OpenCode.exe`）

| 事实 | 来源 |
| --- | --- |
| 仓库 `dev` 的 `packages/desktop` 用 Rust（Rune）自研引擎重写（README 写「No Electron, no DOM, no Chromium at startup」）；同时保留官方 Electron Desktop 的 userData / 暂存 CLI 兼容逻辑，说明稳定渠道用户装的仍可能是 Electron 版 Desktop。内置浏览器、Office 预览等是**按需下载的 sidecar**，与「opencode 服务端 CLI」不是一回事。 | `packages/desktop/README.md`、`packages/desktop/ARCHITECTURE.md`、`apps/desktop/src/workspace/system/dirs.rs` @ `3e1fc614` |
| Desktop 自己**不是 CLI**：`workspace/servers/sidecar/mod.rs` 描述它启动时先探测注册的共享服务（`service.json`），兼容则直接接管；否则通过 `service::ensure` 以 `opencode serve --service` 拉起后台服务；每个窗口共享同一次连接尝试，服务变更时自动切换 origin / 密码。 | `packages/desktop/apps/desktop/src/workspace/servers/sidecar/mod.rs` |
| Desktop 解析的 CLI 是可执行文件 `opencode-cli[.exe]`（由官方 `@opencode/cli-<os>-<cpu>` 二进制改名并附 `opencode-cli.version`，`scripts/fetch-cli.mjs`）。解析顺序：`OPENCODE_DESKTOP_CLI_DEV`（仅开发构建）→ 随 app 捆绑的 `opencode-cli[.exe]`（Windows 为 exe 同目录；macOS 为 `Contents/Resources`）→ 用户系统安装（PATH 里的 `opencode.exe`，Windows 退回 `opencode.cmd`/`opencode.bat` 经 `cmd.exe /c`；以及 `~/.opencode/bin`、`~/.bun/bin`、`~/.local/bin`）→ 官方 OpenCode Desktop 暂存 CLI → 官方 OpenCode Desktop 应用内捆绑 CLI（Windows：`%LOCALAPPDATA%\Programs\OpenCode\resources\opencode-cli.exe`，以及 `OpenCode Beta`、`OpenCode Dev`）。 | `packages/desktop/apps/desktop/src/workspace/servers/sidecar/cli.rs` |
| 「官方 OpenCode Desktop 暂存 CLI」在 Electron `userData/cli/<最新>/opencode-cli[.exe]` 查找；桌面端代码把官方 Electron userData 记作 `ai.opencode.desktop`（stable）、`ai.opencode.desktop.beta`、`ai.opencode.desktop.dev`（Windows 对应 `%APPDATA%\ai.opencode.desktop*`，据 `workspace/system/dirs.rs` 注释）。Rune 打包版也把捆绑 CLI 暂存到 `<data>/cli/<version>-<arch>-<fingerprint>/opencode-cli[.exe]`；`cli.rs` 头注释写明「Until release packaging bundles opencode-cli, resolution falls back…」，即 Rune 发行包当前是否随包附带 CLI 以实际安装为准。 | 同上；`workspace/system/dirs.rs`；`scripts/fetch-cli.mjs` |
| Desktop 与 CLI 共用同一个每用户共享后台服务与 `service.json` 注册（Desktop 的客户端基于 `service.json` 发现并携带对应密码）。桌面端 `Install CLI…`（仅 macOS）把 `/usr/local/bin/opencode` 链到应用内 `Contents/Resources/opencode-cli`。 | `crates/opencode-kit`；`workspace/system/install_cli.rs` |
| 本机所见的是名为 `@opencode-aidesktop` 的 `OpenCode.exe`、PATH 无 `opencode`。该名称不符合 npm 公开作用域包命名（`@scope/name`），来源与真实布局**未实测**：它可能是旧 Electron 官方 Desktop 的本地重命名/拷贝，也可能不含 `opencode-cli.exe`。实测时应直接查：exe 同目录与 `resources\` 是否有 `opencode-cli.exe`、`%APPDATA%\ai.opencode.desktop*\cli\` 或 `%APPDATA%\rune-opencode*\` 下的暂存副本、以及 `OpenCode.exe --version` 的输出。 | 票面背景；上述源码推断 |

**给「复用用户已有安装」的事实**：若用户装的是带捆绑 CLI 的官方 Desktop，本机**其实已有一份真正的 `opencode-cli.exe`**（只是不在 PATH、名字也不叫 `opencode`）；把它当作 CLI 调用或让 runtime 显式配置该路径，在机制上可复用同一套服务与登录态，不需要再下载第二份 opencode。是否与 Desktop 的版本策略冲突（Desktop 发现服务版本不匹配会重启/替换共享服务）**待实测**。

## 4. 服务、启动与鉴权

| 主题 | 事实 | 来源 |
| --- | --- | --- |
| 架构 | client-server；默认每用户发现或启动**一个**共享后台服务（拥有 sessions、配置、集成、权限、工具执行）；`--standalone` 用私有 server，`--server <url>` 连指定 server。`opencode service set disabled true` 可禁用共享服务（同时停掉正在运行的服务）。 | <https://opencode.ai/docs/cli/#background-service> |
| `serve` | `opencode serve` 启动 v2 API 与 web 服务，参数 `--hostname`、`--port`（0–65535）、`--cors <origin>`（可重复）、`--service`、`--stdio`。 | `packages/cli/src/commands/commands.ts` `Spec.make("serve", ...)` |
| 注册文件 | 共享服务在状态目录注册：文档给 `~/.local/state/opencode/service.json`（Linux 路径；Windows 实际位置待 `opencode debug paths state` 实测）。写入内容 `{ id, version, url, pid, password }`，原子写临时文件后 rename，POSIX 模式 `0o600`（Windows 的 ACL 效果未实测）；服务每 5 秒校验注册仍归自己，被替换则自行关闭。文件名随渠道变化（stable/dev/beta/next 为 `service.json`）。 | `packages/cli/src/services/service-registration.ts`、`service-config.ts`；<https://opencode.ai/docs/troubleshooting/#service-files> |
| 私有服务配置 | `~/.config/opencode/service.json`（全局配置目录）保存 `disabled`、`hostname`、`port`、`password`、`cors`、`env`、`remote` 等；`opencode service get` 会隐藏 `password` 与 remote 路由；`opencode service set/unset`（`cors`、`env`、`password` 等键） 会停止运行中的服务，下次启动生效。 | `packages/cli/src/services/service-config.ts`；<https://opencode.ai/docs/troubleshooting/> |
| 随机密码 | `ServiceConfig.password`：无参数时若已有密码则复用，否则 `randomBytes(32).toString("base64url")` 生成并持久化到私有服务配置；注释说明目的是让已发现的客户端在服务重启后无需暴露密码参数或环境变量即可重连。用户可 `opencode service set password <值>` 自定义。 | `packages/cli/src/services/service-config.ts`（`password` 函数） |
| 鉴权 | server 有密码时校验 HTTP Basic：用户名固定 `opencode`，密码为该密码，或校验由密码派生的带时间戳 HMAC 会话 token（配对链接签发，轮换密码即全部失效）；`?auth_token=`、PTY/MCP 连接票据、文件票据、配对链接为特定豁免。普通请求未带凭证返回 401（非浏览器/导航请求附带 `WWW-Authenticate: Basic realm="Secure Area"`）。未配置密码时 `ServerAuth.required()` 为假，**不启用鉴权**。 | `packages/server/src/auth.ts`、`packages/server/src/middleware/authorization.ts` |
| 密码来源（进程） | 手动运行或 standalone 的 server 采用环境 `OPENCODE_PASSWORD`（遗留 `OPENCODE_SERVER_PASSWORD`）；standalone 每次运行生成随机 32 字节密码，经该变量显式传给 `serve --stdio --port 0` 子进程，并**覆盖**继承自用户环境的值；`ServerConnection.resolve` 对 `--server` 与 `--standalone` 互斥报错。 | `packages/cli/src/env.ts`、`packages/cli/src/services/standalone.ts`、`packages/cli/src/services/server-connection.ts` |
| `run` 选哪个服务 | `run` 处理器调用 `ServerConnection.resolve({ autostart: false })`：共享服务发现到则用之；发现不到则 `start()` 起一个本次命令专属的私有 server。注释原文：「A one-off run uses the background service when it is already up, but never leaves a new one running.」 | `packages/cli/src/commands/handlers/run.ts`、`server-connection.ts` |
| 端口 | 渠道默认端口：stable/dev/beta/next 为 `0xC0DE`（49374）；在 win32 上若端口 ≥ `0x8000` 会映射为 `0x7000` 与 `(port & 0xfff)` 按位或，即 `0x70DE` = **28894**（避开 Windows 保留端口段与 WSL 镜像网络保留块）。 | `packages/cli/src/services/service-config.ts` |
| 客户端发现 | `@opencode/client` 的 `Service.discover()` 只读已注册且健康的服务、不启动进程；`Service.ensure()` 在需要时启动（默认命令 `opencode serve --service`）；`Service.headers(endpoint)` 构造鉴权头；也支持自定义 `file`、版本谓词、服务命令（如 `serve --service`）。`opencode api`（OpenAPI 操作 ID，或 `方法 路径`） 走本地发现与鉴权，可能启动后台服务；`opencode debug heap-dump` 只用已运行服务，`--server` 时读 `OPENCODE_PASSWORD`。 | <https://opencode.ai/docs/build/client/#local-background-service>；<https://opencode.ai/docs/troubleshooting/> |

**对「不碰密钥」红线的直接含义**：runtime 若自行 `GET /api/info` 或调 API 连共享服务，就需要从注册文件（或配对/会话）取 `password` 并构造 Basic 头——这是在读用户凭证文件。合规替代：
1. 只调用 `opencode` CLI（`run` 等），由 CLI 读自己服务注册文件、自己鉴权，runtime 不接触密码与 `service.json`（与 #16 一致）；
2. 由用户主动提供受支持的配置（例如用户在 `opencode.json(c)` 里声明接入物、或显式同意 runtime 用临时配置/`service set env`），runtime 不私自改服务。

**为什么不要改服务 / 另起服务**：服务注册带 `id/version/url/pid/password`，官方客户端（CLI、Desktop）会按版本决定接管、替换或重启；不同版本还会触发 `version-mismatch` 停机/升级。自己起第二份 `serve` 或另改鉴权会：端口冲突或占错端口、两个服务各持一份 sessions/插件状态、Desktop 或 CLI 接管其中一个时杀掉另一个、并让「用户原有的登录态（在 SQLite 数据库里）」与插件/配置看起来时有时无。复用已有安装应只走上面两条受支持路径。

## 5. 可维护、可迁移的接入形态：候选与取舍（只列事实，不拍板）

| 候选 | 形态与如何落地 | 优点（据事实） | 代价 / 风险（据事实） |
| --- | --- | --- | --- |
| A. opencode 官方 server 插件（本地目录，随 runtime 携带） | 一个 `Plugin.define({id, setup})` 包（可 npm 发布，或随 runtime 分发的只读目录）；经临时配置 `plugins: ["<绝对路径>"]` 或用户同意后的 `opencode plugin add` 加载。 | 能拿到 prompt/context/tool/permission/事件/commands/agents 等完整扩展面；可把 Koharu 侧能力注册为工具、或在 `prompt`/`context` hook 注入上下文；安装/更新/禁用机制齐全（`plugin list/update`、`-id`、policy `plugin.use`）。 | 最 opencode 专属：API 绑定 `@opencode/plugin` 与 OpenCode 大版本，V1→V2 已实证会断代；在 server 进程内无沙箱运行；需要 server 愿意加载（共享服务下的临时注入生效性待实测；用户全局/项目配置属污染或需用户同意）；Desktop GUI 部件仍是 experimental。 |
| B. 自定义 agent + skills + commands（Markdown 资产包） | 一套 `SKILL.md`、agent `.md`、command `.md` 或等价的 `agents/skills/commands` 配置片段；经临时配置/临时 `OPENCODE_CONFIG_DIR` 注入，或以 `--agent` 选择。 | 纯文本、易审阅、易版本化；skills 兼容 `.claude/skills`、`.agents/skills`，agent 指令与 AGENTS.md 思路可迁移到其他 agent；能约束提示词、模型、权限姿态（如只读 subagent）。 | 没有硬协议输出与 hook 能力；`permissions` 只是工具规则，不改变调用端契约；仍依赖 opencode 自己的 frontmatter/config 细节（可迁移性靠「约定」而非标准）。 |
| C. 内置 prompt + 结构化输出（纯调用契约） | 不改 opencode 任何配置，只由 runtime 通过 `opencode run --format json` 传固定 prompt/schema 并要求 JSON 输出。 | 对用户文件零写入、对版本最不敏感（只依赖 CLI 契约）；完全 agent 无关（同样的 prompt/schema 可给别的 CLI agent）。 | 能力受限于模型是否遵守输出格式；拿不到工具级/权限级 hook；事件流已知缺陷仍在外层（见 #16 的风险清单）。 |
| D. MCP 桥 | 若要让 opencode 使用 Koharu 侧能力：在配置里加 `mcp.servers.<name>`（local stdio 或 remote HTTP）；或反过来让另一 agent 以 MCP 连到开放工具的一侧。 | 协议层 agent 无关（MCP 标准，含 tools/prompts/resources/skills、OAuth）；工具命名与权限有明确规则；配置片段小。 | 仍是「给 opencode 加工具」，不是「让外部 runtime 操控 opencode」；要写进实际运行服务的配置（同上生效性问题）；stdio 本地 server 的生命周期由 opencode 管。 |
| E. 纯 CLI 子进程（#16 的默认路线） | runtime 以子进程调用用户已有 CLI（`opencode run`、`--agent plan`、NDJSON），复用其登录态与服务。 | 不需要用户再装一份（CLI 安装或 Desktop 捆绑 CLI 均可）；鉴权由 opencode 自己处理，runtime 不碰密钥；不改服务。 | 依赖服务模型：共享服务在跑时用共享的，否则起一次性私有 server；事件形状/插件不参与，仅靠 CLI 契约；Windows 无优雅信号（见 #16）。 |

**哪些抽象是 agent 无关的**：AGENTS.md / `instructions` 文本、`SKILL.md` 资产格式（多 agent 目录兼容）、MCP 协议与工具描述、结构化 prompt + JSON 输出 schema、以及「把 agent 当子进程调用并解析事件」的 runtime 接口。**哪些是 opencode 专属的**：`@opencode/plugin` 的 `Plugin.define` / `ctx.*` hooks 与 transforms、`opencode.json(c)` 的 `plugins/agents/skills/commands/mcp/permissions/policies` 结构与优先级、`opencode run --format json` 的事件形状、`service.json` 发现与 Basic 鉴权。若决策票希望「可迁移给其他 agent」，A 需要一层适配器/能力探测（检测 `opencode --version` 与插件加载支持），B/C/D 的资产或协议部分更容易复用。

## 6. 未验证 / 待实测清单（交实测 task）

- [ ] **共享服务在跑时临时配置是否生效**：在已有共享服务运行时，分别以 `OPENCODE_CONFIG_CONTENT='{"agents":{...}}'`、`OPENCODE_CONFIG=<临时文件>`、`OPENCODE_CONFIG_DIR=<临时目录>` 调 `opencode run`，确认服务端是否看到新 agent / 插件 / 命令；再与 `--standalone`、以及先 `opencode service stop` 后调用对比。
- [ ] 共享服务的实际环境（由 `service.json` 所在服务拉起的进程）能否通过 `opencode service set env` 注入配置类变量；这属于修改用户服务配置，需用户同意后再测。
- [ ] 用 `OPENCODE_CONFIG_CONTENT` 或 `OPENCODE_CONFIG` 声明 `plugins: ["<绝对路径的临时插件目录>"]` 后，插件是否真的加载（`opencode plugin list`、`opencode api get /api/...` 或日志确认）；本地插件目录缺少 `package.json` 时按根文件名的回退是否可用。
- [ ] 本机 `@opencode-aidesktop` 的 `OpenCode.exe`：所在目录、是否带 `opencode-cli.exe` / `resources\opencode-cli.exe`、是否存在 `%APPDATA%\ai.opencode.desktop*\cli\*\opencode-cli.exe` 或 `rune-opencode*\cli` 暂存目录、`OpenCode.exe --version` 与（若找到）`opencode-cli.exe --version` 的输出；该名称来源。
- [ ] Windows 上 `opencode debug paths state/config/data` 的真实解析路径（`service.json` 注册文件与私有配置实际位置），以及注册文件的 Windows ACL / 是否可被同用户其他进程读取。
- [ ] 共享服务与 Desktop（或已装 CLI）并存时，版本不一致的替换行为；Desktop 接管的服务被外部 `opencode run` 使用时是否稳定。
- [ ] 显式 `--server http://127.0.0.1:<port>` 能否用用户已有服务（需要密码时 runtime 需从何处取得——不应由 runtime 读凭证文件，验证 `opencode` CLI 走发现路径即可工作）。
- [ ] `policies` 里 `plugin.use` deny 的实测效果（含客户端版本 < 2.2.3 的差异），以及 `opencode plugin list --builtin` 的输出。

## 7. 来源索引

官方文档（opencode.ai，访问日期 2026-12-23）：

- <https://opencode.ai/llms.txt> — 站点索引；当前为 OpenCode v2。
- <https://opencode.ai/docs/plugins/> — 声明、发现、控制、CLI 管理、更新重载、Desktop / TUI 配置。
- <https://opencode.ai/docs/build/plugins> — 四类部件、包导出、加载规则、发布要求。
- <https://opencode.ai/docs/build/plugins/server> — Server 插件 `Plugin.define`、transforms、hooks（session / tool / permission / shell / push）、domains（tool/command/agent/skill/provider/model/mcp/integration/vcs/worktree/websearch 等）。
- <https://opencode.ai/docs/build/plugins/migrate-v1> — V1→V2 插件配置与实现迁移、hook 对照表、同包双支持。
- <https://opencode.ai/docs/cli/plugins/> — CLI/TUI 插件与 `cli.json`。
- <https://opencode.ai/docs/agents/> — agent 文件位置、frontmatter、模式、内置 agent、合并与权限。
- <https://opencode.ai/docs/skills/> — `SKILL.md`、发现路径、catalog、frontmatter、优先级、skill 权限、MCP skills。
- <https://opencode.ai/docs/commands/> — 命令文件位置、字段、参数、shell 块、加载优先级。
- <https://opencode.ai/docs/mcp-servers/> — `mcp.servers` 键、local/remote、工具命名、Code Mode、权限、OAuth 与协议。
- <https://opencode.ai/docs/config/> — 配置格式、位置与层级、系统/托管配置、变量替换（`{env:}`、`{file:}`）。
- <https://opencode.ai/docs/policies/> — 策略动作（含 `plugin.use`、`skill.use`、`mcp.use`）、优先级、不沙箱插件代码的说明。
- <https://opencode.ai/docs/cli/> — 后台服务、`--standalone`/`--server`、`service set disabled`、`debug paths`。
- <https://opencode.ai/docs/cli/config/> — CLI 设置 `cli.json`、内联 `OPENCODE_CLI_CONFIG_CONTENT`、TUI 插件配置。
- <https://opencode.ai/docs/build/client/> — `@opencode/client`、`Service.discover/ensure/headers`、鉴权头。
- <https://opencode.ai/docs/troubleshooting/> — 服务诊断、service files 路径、导出日志。
- <https://opencode.ai/desktop>（`desktop.md`）— Desktop 下载、更新日志（含 GUI 插件、sidecar 等条目）。

源码（`anomalyco/opencode` @ `3e1fc6144d7259b9b1e4669fd8cc4b202b88d537`）：

- `packages/cli/src/commands/commands.ts` — `plugin`、`serve`、`api`、`debug`、`service` 等命令定义。
- `packages/cli/src/commands/handlers/run.ts` — `run` 用 `ServerConnection.resolve({ autostart: false })`。
- `packages/cli/src/services/server-connection.ts` — 共享服务 / standalone / `--server` 解析；`autostart:false` 且无服务时走 `start()`。
- `packages/cli/src/services/standalone.ts` — 私有 server：`serve --stdio --port 0`、随机密码经 `OPENCODE_PASSWORD` 传入、stdin EOF 结束。
- `packages/cli/src/services/service-config.ts` — 私有服务配置字段、渠道端口 `0xC0DE`/win32 `0x70DE`、随机密码生成与持久化。
- `packages/cli/src/services/service-registration.ts` — 注册文件写入 `{id, version, url, pid, password}`、`0o600`、归属校验。
- `packages/cli/src/env.ts`、`packages/cli/src/server-process.ts` — CLI 环境变量清单与 Config 来源映射。
- `packages/cli/src/index.ts`、`packages/util/src/global.ts` — `OPENCODE_CONFIG_DIR` 对全局配置目录的覆盖。
- `packages/core/src/config.ts` — 配置文档加载、`OPENCODE_CONFIG_CONTENT`、托管来源顺序。
- `packages/server/src/auth.ts`、`packages/server/src/middleware/authorization.ts` — Basic 鉴权、HMAC 会话与票据、401 行为。
- `packages/client/src/promise/service.ts` — 服务发现 / ensure / 停止；默认命令 `opencode serve --service`。
- `packages/desktop/README.md`、`packages/desktop/ARCHITECTURE.md` — Rune 重写、无 Electron、sidecar 说明。
- `packages/desktop/apps/desktop/src/workspace/servers/sidecar/mod.rs`、`sidecar/cli.rs`、`adapter/sidecar.rs`、`workspace/system/dirs.rs`、`workspace/system/install_cli.rs` — Desktop 的共享服务接管、`opencode-cli` 解析与暂存、官方 Desktop CLI 位置、`Install CLI…`。
- `packages/desktop/scripts/fetch-cli.mjs`、`packages/desktop/docs/releasing.md` — 桌面端下载 `@opencode/cli-<os>-<cpu>` 为 `opencode-cli[.exe]`、发行说明。

其他：

- <https://github.com/anomalyco/opencode/releases/latest> — 调研时最新正式版 `v2.6.7`（2026-12-22；票面基线 `v2.6.6` 为 2026-12-20）。
- `research/opencode-cli:docs/research/opencode-cli.md` — `opencode run` 参数 / NDJSON / 退出码 / 超时 / 权限姿态（票 #16）。
