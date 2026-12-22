# opencode 桌面端（1.18.33）的 UI 扩展与插件加载面调研（票 #46）

> **定位**：`docs/research/` 只收一手来源调研笔记，不承载已裁决的规范。本文对应 wayfinder 研究票 #46（<https://github.com/HeiyeHeiyu/Koharu/issues/46>），为决策票 #43（接入形态重定）与 #42（双端 UI）提供事实，不替决策票拍板。
>
> **调研日期**：2026-12-23。**基线**：维护者本机安装的 `@opencode-ai/desktop` **1.18.33**（Electron；发布 2026-09-28），内嵌 sidecar v1。**对照**：官方当前正式版 `v2.6.7`（2026-12-22）。两者是不同代际：本机是 OpenCode V1 末代 Electron 桌面，官方当前是 V2 Rune 桌面。
>
> **方法**：官方文档 / GitHub Release / `anomalyco/opencode`；只读分析本机 `app.asar`（解包到临时目录）与桌面日志、未认证端点探测；用临时隔离环境（临时 `XDG_*`、`HOME`、`OPENCODE_DB`、独立插件目录）单独启动解包出的 1.18.33 内嵌 server 做插件加载实测。**未读取/输出任何口令、密钥或用户会话内容，未改用户 opencode 配置/数据/安装，未重启或升级 Desktop。** 实测探针用系统 Node 22.23.4 运行 server chunk，不等同于 Electron `utilityProcess` 运行时；涉及 Electron 进程细节处标「待实测」。
>
> 证据标记：**实测** = 本机运行/日志/隔离探针；**源码** = 1.18.33 `app.asar` 静态分析；**文档** = 官方 docs / Release；**推断** = 未直接运行验证。

## 0. 结论（TL;DR）

1. **本机 1.18.33 是 OpenCode V1 桌面**：`package.json` 版本 1.18.33，内嵌 server `InstallationVersion = "1.18.33"`；sidecar 默认走 v1（`OPENCODE_SIDECAR_V2 !== "1"`），在 `utilityProcess` 里加载 `chunks/node-DsgSQ3AS.js` 导出的 V1 `Server`（**源码**）；隔离探针 `/global/health` 返回 `{"healthy":true,"version":"1.18.33"}`（**实测**）。
2. **1.18.33 支持「V1 server 插件」**：全局或项目配置的 `plugin`（单数）数组、`{plugin,plugins}/*.{ts,js}` 自动发现目录、插件默认导出 `{ id, server(input, options) }`（或老的函数导出）。**不支持 V2 的 `plugins`（复数）键、`@opencode/plugin` 的 `Plugin.define` API、GUI 插件（`gui-experimental` / `plugin.toml`）**（**源码 + 实测**）。
3. **B 形态的「server 插件 + Go 桥」在 1.18.33 服务端侧能跑**：隔离探针里插件成功加载，拿到已鉴权的 `client`、`directory`、`serverUrl`、`worktree` 等；插件在 server 进程内可直接用 Node `http` 开本地端口（隔离探针实测 HTTP 可访问；Go 桥以同样方式连接待实测）；`fetch` / `WebSocket` 可用。限制：`input.$` 在桌面端为 `undefined`（非 Bun）；插件与 sidecar 同进程、无沙箱，崩溃/OOM 会拖垮该 sidecar（**实测 + 源码**）。
4. **1.18.33 的 opencode 桌面端侧做不了 GUI 扩展**：renderer 没有 GUI 插件运行时、没有 `Settings > Extensions`、没有第三方 UI 插槽/按钮 API，preload 只暴露固定 IPC 白名单。状态弹层只有一个**只读** Plugins 页签（列出配置里的插件名）。**没有任何官方方式在 1.18.33 上加设置页 / 设置项 / 面板 / chat 内按钮**（**源码 + 实测核对**）。
5. **要做 opencode 桌面端 GUI**：需 Desktop **≥ v2.6.0**（Electron→Rune 重写，`Psychoscript` GUI 插件）——`./gui-experimental` 指向 `plugin.toml`，提供 `AddSettingsPage`、`AddSetting`、`AddPanel`、`AddCommand`（含 slash）、`AddComposerPill`、`AddSlot`、对话框/弹窗/辅助窗口等；当前文档目标契约 **contract `1.22`**，**实验性、可能随版本变化**，需用户按文件 SHA-256 批准能力（`network`/`process`/`server-rpc` 等）（**文档**，v2.6.7 文档）。
6. **从 1.18.33 升级的现实路径**：内置 electron-updater 当前报 404（最新 release v2.6.7 没有它要的 `latest.yml`，**实测日志**）。可选：手动装末代 V1 `v1.19.6`（有 `latest.yml`，Release 说明自带「升级到 OpenCode 2.0」入口，保留会话/项目/设置，但 V1 插件需更新），或直接装当前 V2 `v2.6.7` 安装包（1.18.33 直接迁到 V2 的兼容性**待实测**）。升级代价：V1 插件需按 V2 API 移植；GUI 插件契约是实验性的，随 Desktop 更新需回归验证。
7. **退路排序（不拍板）**：① 留在 1.18.33：B 的 server 插件 + Go 桥可跑，但全部 UI 放 Godot（或 Koharu 自有浏览器面板），桌面侧只有只读 Plugins 列表；② 升级到 ≥ v2.6.x：做 `server + gui-experimental + RPC` 单一插件包，桌面内 Settings Page / Panel / Composer Pill 全可用（实验性）；③ 仅把 opencode 当模型/会话引擎，UI 全在 Godot/Koharu 自有窗口。**A（直连本地服务）在 1.18.33 不可行**：口令为 `randomUUID()` 仅在主进程内存、不落盘，未认证请求全部 401（**实测**）。

## 1. 本机 1.18.33 现状（实测 + 源码）

| 事实 | 证据 |
| --- | --- |
| 安装：`%LOCALAPPDATA%/Programs/@opencode-aidesktop/`，Electron 可执行 `OpenCode.exe` + `resources/app.asar`（146 MB）+ `resources/app.asar.unpacked`（仅原生模块），`resources/` 下**没有** `opencode-cli.exe`。 | 实测文件系统 |
| `app.asar!/package.json`：`name = "@opencode-ai/desktop"`，`version = "1.18.33"`。声明的运行时依赖含 `electron-updater`、`electron-store`、`electron-window-state`、`effect`、`drizzle-orm` 等，无 `@opencode/plugin`/GUI 插件框架。 | 源码 |
| `app.asar!/out/main/sidecar.js`：`utilityProcess` 子进程入口；`import("./chunks/node-DsgSQ3AS.js")` 取 `Server`，`Server.listen({ port, hostname, username: "opencode", password, cors: ["oc://renderer"] })`；设置 `OPENCODE_SERVER_USERNAME`、`OPENCODE_SERVER_PASSWORD`、`XDG_STATE_HOME=userData`。 | 源码 |
| `app.asar!/out/main/index.js`：`spawnLocalServer` 用 `utilityProcess.fork(sidecar.js)`；端口取随机空闲端口（或环境 `OPENCODE_PORT`），口令 `randomUUID()` 只在主进程内存；`preferAppEnv` 注入 `OPENCODE_CLIENT=desktop`、`OPENCODE_EXPERIMENTAL_*`。`SIDECAR_VERSION = process.env.OPENCODE_SIDECAR_V2 === "1" ? "v2" : "v1"`——v2 分支 `startBackgroundCli` 要求 `resources/opencode-cli.exe`（本机不存在），即 1.18.33 实际只能用内嵌 v1 sidecar。 | 源码 |
| 本机运行 Desktop 日志：`app starting { version: '1.18.33', packaged: true }`、`sidecar connection started { version: 'v1' }`、`spawning sidecar { url: 'http://127.0.0.1:12820' }`、`server ready`。 | 实测日志 `%APPDATA%/ai.opencode.desktop/logs/<启动时间>/main.log` |
| 未带凭证访问本地 `http://127.0.0.1:12820` 的 `/api/health`、`/global/health`、`/doc`、`/config`、`/app`、`/plugin` 均返回 401，响应头 `WWW-Authenticate: Basic realm="Secure Area"`。 | 实测 |
| 全局配置 `~/.config/opencode/opencode.jsonc` 顶层键：`$schema`、`model`、`provider`、`mcp`、`disabled_providers`、`shell`；`opencode.json` 顶层键：`$schema`、`provider`。**当前没有 `plugin`/`plugins` 键**；也不存在 `~/.config/opencode/plugin(s)/` 目录。该目录有 `package.json`（依赖 `@opencode-ai/plugin: 1.18.5`）和 `node_modules`（`@opencode-ai/plugin`、`@opencode-ai/sdk` 均 1.18.5，安装于 2026-07-27）。 | 实测（仅看键名） |
| 更新器：`app-update.yml` 为 `provider: github, owner: anomalyco, repo: opencode, channel: latest`；本次启动日志报 `Cannot find latest.yml in the latest release artifacts (…/v2.6.7/latest.yml): HttpError: 404`。`%APPDATA%/ai.opencode.desktop/opencode.updater` 里记录 `ready.version = 1.19.3`。 | 实测 |
| `@opencode-ai/plugin@1.18.5` 包同时导出 `.`（V1 `Plugin`/`Hooks`）、`./tui`、`./v2/effect`、`./v2/promise` 等入口；本机 1.18.33 sidecar 只用其 V1 语义（见 §2）。 | 源码 + 实测包元数据 |

## 2. 1.18.33 的插件加载（V1 server 插件）

### 2.1 放哪、怎么被加载（源码 + 隔离实测）

- **配置键是 `plugin`（单数）**：`plugin: Array<string | [spec, options]>`。`spec` 可为 npm 包名/版本、相对配置文件所在目录的路径（`./plugins/x`）、绝对路径、或 `file://`；本地路径可指向目录或单个文件。数组项可为 `[spec, options]`，`options` 作为第二参数传给 `server(input, options)`（探针传目录，`options` 收到 `{}`）。
- **目录写法**：无 `package.json` 的插件目录按 `index.ts|tsx|js|mjs|cjs` 找入口（`INDEX_FILES`）；有 `package.json` 时走 `exports["./server"]` 或 `main`（否则不会 import 目录）。本项目隔离探针用的是 `plugin/index.mjs` + `default export { id, server }`（**实测可加载**）。V2 文档要求「本地路径必须是目录」，V1 1.18.33 的 `resolvePathPluginTarget` 对非目录路径回退为文件 URL（单文件路径在父目录无干扰 `package.json` 时可加载；**源码推断，未单独实测**）。
- **自动发现目录**：每个配置根目录由 `Service22`/`Config` 的 `directories()` 循环调 `load4` 扫描 `{plugin,plugins}/*.{ts,js}`：全局 `~/.config/opencode/`，项目 `opencode.json(c)` 所在目录的 `.opencode/plugins/`（以及从项目目录/worktree 向上遇到的 `.opencode` 等）。配置目录同时支持 `opencode.json`、`opencode.jsonc` 与 `.opencode/opencode.json(c)`（**源码**）。
- **额外副作用**：配置目录循环里 opencode 会 `ensureGitignore(dir)` 并在后台 `npmSvc.install(dir, { add: [{ name: "@opencode-ai/plugin", version: "1.18.33" }] })`。隔离探针中全局配置目录被自动写入 `.gitignore` 并安装出 `node_modules/@opencode-ai/plugin@1.18.33`（**实测**）。若把插件放进用户项目的 `.opencode/plugins/`，会触发 opencode 在该目录写入 `.gitignore`/依赖（**源码 + 实测副作用**）。
- **环境变量**：server 读 `OPENCODE_CONFIG`、`OPENCODE_CONFIG_CONTENT`、`OPENCODE_CONFIG_DIR`，Desktop 启动 sidecar 时继承主进程环境（`createSidecarEnv()`）；但 GUI 启动的用户机器通常没有这些变量，且这属于改启动环境，不是给普通用户的插件分发机制（**源码**）。
- **无 manifest / 无用户同意 / 无能力声明 / 无开关 UI**：配置里写了或目录里放了就会被加载，失败只记日志/事件；1.18.33 没有批准提示，也没有插件级 enable/disable（**源码 + 实测**）。

### 2.2 模块契约与能力面（源码 + `@opencode-ai/plugin@1.18.5/dist/index.d.ts`）

- 默认导出对象 `{ id?: string, server: (input, options?) => Promise<Hooks> }`（`readV1Plugin`）；路径插件必须导出 `id`。老式导出函数也会被 `getLegacyPlugins` 当作 server 插件收集。`engines.opencode` semver 校验只对 npm 来源插件执行，本地文件/目录插件跳过（**源码**）。
- `input`（探针实测键名）：`client`、`project`、`worktree`、`directory`、`experimental_workspace`（含 `register`）、`serverUrl`、`$`。其中 `client` 是带该目录上下文与 sidecar 鉴权头的 SDK 客户端（`@opencode-ai/sdk` 1.18.5；探针看到 21 个键），`serverUrl` 为本地 sidecar URL；`$` 在 Node/Electron 环境为 `undefined`（Bun 才有）。
- `Hooks`（d.ts 为 `@opencode-ai/plugin@1.18.5`，与服务端 1.18.33 可能存在小版本差异）：`dispose`、`event`、`config`、`tool`（按名注册工具）、`auth`、`provider`、`chat.message`、`chat.params`、`chat.headers`、`permission.ask`、`command.execute.before`、`tool.execute.before`、`tool.execute.after`、`shell.env`、`tool.definition`、`experimental.chat.messages.transform`、`experimental.chat.system.transform`、`experimental.session.compacting`、`experimental.compaction.autocontinue`、`experimental.text.complete`、`experimental.provider.small_model`。源码里还可见 `Plugin.trigger(name, input, output)` 被这些位置调用；`hook.tool` 会被工具注册表收集（**源码**）。
- **没有**：GUI/UI 渲染钩子、本地 HTTP 路由注册 API、权限沙箱、独立进程隔离。插件与 server 同进程，能用 Node 任意 API（文件、子进程、网络）；sidecar 进程环境里带有 `OPENCODE_SERVER_PASSWORD`（`sidecar.js` 设置），插件代码技术上可读，Koharu 插件必须自觉不读、不转发（**源码**）。

### 2.3 隔离实测（不触碰用户数据）

做法：把 `app.asar` 的 `out/`、`package.json`、`node_modules/` 解包到临时目录；在临时 `HOME`/`XDG_*`/`OPENCODE_DB` 下用 Node 22.23.4 导入 `out/main/chunks/node-DsgSQ3AS.js`，调用 `Server.listen(...)`，配置指向临时插件目录（`index.mjs`）。

| 试验 | 结果 |
| --- | --- |
| 无插件：`/global/health` | 200 `{"healthy":true,"version":"1.18.33"}`（**实测**）。 |
| 全局配置 `{"plugin":["<临时目录>/plugin"]}` | `/config` 200（约 0.2 s），插件被加载；`input` 键为 `client,project,worktree,directory,experimental_workspace,serverUrl,$`；`typeof $ = undefined`；`typeof fetch = function`；`typeof WebSocket = function`；Node `v22.23.4`（**实测**）。 |
| 插件内 `node:http` 监听 `127.0.0.1` 随机端口并返回固定文本 | 测试端请求成功返回（**实测**），证明插件侧可自建本地 HTTP/WebSocket 端点供 Go 桥连接。 |
| 全局配置改用 V2 键 `{"plugins":[...]}` | 插件**不加载**；日志出现 `WARN message="configuration compatibility diagnostic" … path=["plugins"] kind=unsupported`；`/config` 200 但不含该路径（**实测**）。V1 的 `lower()` 还把 `plugins`、`providers`、`websearch`、`warming` 列为 unsupported，并对 V2 `permissions` 直接报错要求用 V1 `permission` 或 `opencode2`（**源码**）。 |
| 配置同时放一个开局就 `throw` 的坏插件与一个好插件 | 好插件仍加载、HTTP 桥正常、`/config` 仍 200；日志 `ERROR message="failed to load plugin" ... error="koharu probe: int…"`（**实测**）——**加载阶段**的坏插件不拖垮 server/其他插件。 |

## 3. B 形态（`Godot → Koharu 插件 → Go 桥/runtime → opencode 插件 → 桌面端`）可行性

### 3.1 1.18.33 上能落的部分（server 插件 + Go 桥）

- **通道**：插件跑在 sidecar 内，可 `node:http`（或自带 WS 库）监听本地端口（隔离实测 HTTP 可通），或主动用 `fetch`/`WebSocket` 连 Go 桥（API 可用性实测；实际连接未做端到端测试）。桥的端口/地址可通过配置的 `options`（`[spec, { bridgePort: ... }]`）、插件读环境变量、或插件 spawn Go 桥自身后握手来确定（**设计建议，待实测**）。
- **会话与事件**：`input.client` 是已鉴权的 `@opencode-ai/sdk` 客户端（命名空间含 `session`、`event`、`command`、`tool`、`config`、`tui`、`provider`、`mcp` 等，见 `sdk.gen.d.ts`）；`event` 钩子能收到该实例目录的服务器事件；`chat.message` / `tool.*` / `command.execute.before` 等钩子的入参带 `sessionID`。因此「传会话 id、读/续同一项目会话、流式事件、取消」在机制上有入口（**源码**）；具体每个 SDK 方法与流式/取消/额度错误的实测**待实测**。
- **不碰模型/登录密钥**：插件用的是进程内已带鉴权头的 `client`，不需要读取用户登录凭据或 sidecar 口令；Go 桥只与插件通信，不去直连 `127.0.0.1:<port>`，因此不触碰口令（**源码推断**）。注意 sidecar 环境里有 `OPENCODE_SERVER_PASSWORD`，插件/其子进程必须不读取、不打印、不转发（**源码 + 约束**）。
- **生命周期与风险**：插件随项目实例（`ctx.directory`）初始化而加载，`dispose` 在实例/服务销毁时调用；sidecar 是 Desktop 的 `utilityProcess`，Desktop 退出/被 `kill-sidecar` 时整体结束（**源码**）。插件与 server **同进程**：阻塞事件循环、原生崩溃、OOM、未捕获的异步异常都可能连带杀掉整个 sidecar → 用户当前会话/桌面一起中断（**源码推断，待实测**）。hook 执行处对异常没有逐插件捕获（`Plugin.trigger` 直接 `await` 各 hook），某 hook 抛错可能冒泡到对应聊天/工具操作（**源码推断，待实测**）。加载阶段失败已被实测证明是隔离的（§2.3）。
- **安装/升级/卸载**：随 Koharu 携带一个插件目录；由用户在知情同意下把绝对路径写入全局 `opencode.json(c)` 的 `plugin` 数组，或放到 `~/.config/opencode/plugins/`（后者会被自动发现并触发 opencode 安装 `@opencode-ai/plugin@1.18.33`）。升级/卸载 = 改该目录 + 改配置；1.18.33 **没有**热重载/启用开关 UI，改动后大概率需重启 Desktop 才能生效（**源码推断，待实测**）。项目级 `.opencode/plugins/` 会污染用户项目（写 `.gitignore`、装依赖），不建议作为默认方案。

### 3.2 1.18.33 上落不了的部分：opencode 桌面端 GUI

- renderer（`out/renderer/`）是打包好的 Solid 应用，Electron `BrowserWindow` 通过自定义 `oc://renderer` 协议加载 asar 内文件；`registerIpcHandlers` 是固定白名单（`store-*`、`draft-*`、updater、`open-path`、窗口控制等），没有插件/第三方 IPC 桥（**源码**）。
- 整个 `app.asar` 中检索不到 `gui-experimental`、`plugin.toml`、`@opencode/plugin/gui` 或任何 GUI 插件加载代码（**源码**）；renderer 里也没有 `Extensions` 设置页、slot/panel 注入点或 `window.opencode` 全局 API（**源码**）。
- renderer 唯一与插件相关的 UI：状态弹层（`out/renderer/assets/status-popover-body-*.js`）在 `protocol === "v1"` 时显示 `Plugins` 页签，内容为 `sync().data.config.plugin` 的只读列表，空态文案 `dialog.plugins.empty = "Plugins configured in opencode.json"`（**源码**）。Settings 侧只有 general/shortcuts/agents/commands/mcp/models/providers/permissions 等内置页，没有第三方扩展页（**源码**）。
- 结论：**1.18.33 不能给 opencode 桌面端加任何 GUI 设置/按钮/面板/chat 内入口**；除非修改/重打包用户的 `app.asar`（破坏升级与信任边界，不建议、也不应写进产品方案）。次优路径只有：把 UI 放 Godot、或由 Koharu 用浏览器/自有窗口打开本地 Web 面板（非终端，但不在 opencode 桌面内）。

## 4. opencode 桌面端 GUI 的官方路径（仅 V2 / Rune 桌面）

### 4.1 v2.6.x 的 `gui-experimental`（文档）

- 官方文档 <https://opencode.ai/docs/build/plugins/gui>：GUI 插件是包的 `./gui-experimental` 导出，指向 **`plugin.toml`**（否则忽略）；目录内可放 `init.ts`（window half，`plugin.defineWindow`）和可选的 `app.js`（app half，`plugin.defineApp`）以及 js/ts/jsx/tsx/json/html/css/wgsl、`icons/*.svg`、`locales/`。Desktop 直接剥离类型/转 JSX 加载，无需编译。
- `plugin.toml` 字段：`id`（小写/数字/连字符，命令前缀 `<id>.<cmd>`）、`name`、`version`、`contract = "1.22"`（**当前目标契约，实验性，可能随版本改变**）、`entry`（默认 `init.js`）、可选 `app`、`capabilities`、`os`、`channels`、`[[stores]]`。旧 Electron `.cjs`（`@opencode/plugin/gui`）**已不再加载**，无双宿主模式。
- 可在窗口侧添加的 UI（`ctx.Add*`，共 20 种）：`AddCommand`（含键位与 slash 命令）、`AddPanel`（会话侧栏 tab）、`AddSetting`、**`AddSettingsPage`**、`AddMenuItem`、`AddMenubarItem`、`AddTitlebarItem`、**`AddComposerPill`**、**`AddSlot`**（19 个 slot：`window.*`、`sidebar.*`、`session.header`、`session.panel.end`、`session.message.footer`、`composer.*` 等）、`AddDialog`、`AddPopover`、`AddWindow`（辅助窗口）、`AddCodeBlock`/`AddCodeBlockAction`、`AddFileViewer`、`AddLinkHandler`、`AddTheme`、`AddServerSource`、`AddMcpTool`、`AddMentionProvider`。
- 能力声明（`capabilities`，未声明调用会失败）：`network`（出站 HTTP/WS）、`process`（拉本地进程）、`workspace-write`、`terminal`、`server-write`、`server-rpc`（经 `Server.RpcAsync` 调 server 插件的 RPC 方法）、`servers`、`secrets`、`embeds`、`windows`、`clipboard-read`、`shaders` 等。首次运行前 Desktop 弹批准框，列出插件来源与所需能力，批准与插件文件 SHA-256 绑定。
- 加载来源与运维：全局或当前生效的本地项目 `opencode.json(c)` 的 `plugins`（在 app 自带 server 上）、`~/.config/opencode/plugins`、`<data>/plugins`、共享的 `rune-opencode/plugins`（<https://opencode.ai/docs/plugins/#desktop>）；**Settings > Extensions > Plugins** 列出插件，提供只关 GUI 的开关与 **Reload**；开发期 `opencode-desktop --plugin-dir <folder>` 不弹批准直接跑，`--plugin-index` 打印加载状态，`--plugin-hot` 热重载；用户安装用 `opencode plugin add`（写全局 `plugins`）。
- 对 B 的含义：可做成**一个插件包**，同时带 `server` 部件（V2 `Plugin.define`，跑在 server 内接 Go 桥）与 `gui-experimental`（设置页/面板/composer pill/slash 命令）；GUI 通过 `./rpc` 类型化契约 + `Server.RpcAsync` 调 server 部件，或按 `capabilities=["network"]` 直接访问本机 Go 桥 HTTP。这样「opencode 侧设置页/入口 + Godot 侧设置」有同一份配置来源（插件 `[[stores]]` 或 Go 桥后端）；具体 RPC 细节与契约稳定性仍需按目标版本核对（**文档 + 待实测**）。

### 4.2 版本时间线（决定「升级到哪个版本」）

| 版本 | 日期 | 与本题相关的事实（Release / 文档） |
| --- | --- | --- |
| `v1.18.33` | 2026-09-28 | 本机版本；末段 V1 Electron 桌面；assets 含 `latest.yml`、`opencode-desktop-win-x64.exe`。 |
| `v1.19.6` | 2026-11-17 | 最后一个 V1 release；Desktop 说明：**OpenCode 1 现提供升级到 OpenCode 2.0**，后台下载，用户可选 Restart to upgrade / Upgrade on quit / Later，保留 sessions/projects/settings，**为 OpenCode 1 写的插件需要更新**；仍带 `latest.yml`。 |
| `v2.2.0` | 2026-10-27 | GitHub Releases 中最早的 V2 release；「Create, install and share Desktop plugins (experimental)」——Electron 时代的旧 `@opencode/plugin/gui`（`.cjs`）方案。 |
| `v2.2.6` | 2026-11-06 | GUI 插件新增主题、代码块动作、native settings/menu 组件。 |
| `v2.6.0` | 2026-12-17 | **Desktop/内嵌 Web 从 Electron+SolidJS 改为 Rust Rune**；GUI 插件迁到 **Psychoscript**（`plugin.toml` + 零构建 JS/TS，`./gui-experimental`），旧 Electron/legacy GUI 插件需更新且**不再加载**；`beta` 渠道退役（仅 `latest`/`dev`）；Release 称不再计划改插件运行时、计划尽快把 GUI 插件转正。 |
| `v2.6.6` | 2026-12-20 | GUI 插件扩展到 Web 与 Desktop 远端服务器（按 server 隔离）。 |
| `v2.6.7` | 2026-12-22 | 当前 Latest；assets **没有** `latest.yml`（仅各平台安装包与校验和），1.18.33 的 electron-updater 因此 404；GUI 文档目标 contract `1.22`。 |

**结论**：要 opencode 桌面端内 GUI，目标是 **Desktop ≥ v2.6.0（建议直接 v2.6.7）**；v2.2.0–v2.5.x 的旧 Electron GUI 插件格式已被 v2.6.0 废弃，不值得作为目标。v2.6.0 之后具体每个小版本把 contract 升到哪一版，本文未逐一核对（**待核**）。

## 5. 升级路径、代价与退路（供 #43 / #42）

| 方案 | 做法 | 代价 / 风险 | 事实依据 |
| --- | --- | --- | --- |
| ① 留 1.18.33，B 只做 server 插件 | 随 Koharu 携带 V1 插件目录；经用户同意写入全局 `opencode.json(c)` 的 `plugin` 或放 `~/.config/opencode/plugins/`；Go 桥与插件用本地 HTTP/WS 通信；全部设置/状态 UI 放 Godot。 | Desktop 侧**无 GUI**（仅只读 Plugins 列表）；插件同进程无沙箱；V1 插件 API 绑定 1.18.x，未来若升级 V2 要重写；写全局配置需用户同意；改动后可能需重启 Desktop（待实测）。 | §2、§3、§4.1 |
| ② 升级到 v2.6.x + 单一插件包（server + gui-experimental + RPC） | 先得到 `v1.19.6`（手动装或用带该版本的更新源），再用其应用内「升级到 OpenCode 2」流程；或直接安装 `v2.6.7` Windows 安装包。插件按 V2 API 重写，`plugins` 数组中配置本地目录，带 `plugin.toml`（contract 1.22）。 | 跨大版本：1.18.33 没有 2.0 升级入口（v1.19.6 才有）；内置更新器当前 404；升到 Rune 桌面后 V1 插件不再可用；GUI API 实验性、能力需批准、随版本可能变更；1.18.33 → 2.6.7 直接迁移会话/设置是否无损**待实测**。 | §4.2、v1.19.6/v2.6.0 release、实测更新日志 |
| ③ 不依赖 opencode 桌面 UI，Koharu 自建面板 | Godot 内设置 + 可选由 Go/Koharu 打开本机浏览器面板（非终端/黑框）；opencode Desktop 继续只当模型聊天与会话宿主，Server 插件只做桥。 | 不是「opencode 桌面内」的原生入口，用户需要在两个窗口/应用间切换；浏览器面板的启动/鉴权/生命周期要 Koharu 自己管。 | 产品取舍，非事实推断 |
| ④ A（直连本地服务） | 不推荐。1.18.33 的 sidecar 口令只在 Desktop 主进程内存，无持久 `service.json`；未认证全部 401。 | 要拿到口令就得读主进程内存/改 Desktop，违反不碰密钥红线；也不随版本稳定。 | §1 实测 |

**给 #43 的直接建议（事实层）**：
- 若「opencode Desktop 侧必须有原生 GUI 设置页/入口」是不可让步的硬需求 → **不能在 1.18.33 上落 B 的 UI 部分**；决策需明确要么把「用户升级/安装 Desktop ≥ v2.6.x」作为 B 的前置条件，要么把「Godot 侧 UI + 1.18.33 V1 server 插件桥」定为过渡形态。
- 若选择升级路线 → 插件从第一天就按 **V2 插件包**设计（`plugins` 数组 + `Plugin.define` server 部件 + `./gui-experimental` + `./rpc`），不要为 1.18.33 写一套 V1 长期插件再等重写；V1 `plugin` 方案只适合作为短期验证/过渡。

**给 #42 的直接建议（事实层）**：
- 1.18.33 上唯一确定可做的入口在 **Godot/Koharu 侧**；不要基于 1.18.33 的 renderer 内部结构、IPC 白名单或改 `app.asar` 设计 UI（版本一升级即碎，且破坏信任）。
- 升级到 v2.6.x 后，opencode 侧可放：`AddSettingsPage`/`AddSetting`（专用设置页与单项设置）、`AddPanel`（会话侧栏面板，展示桥/连接状态）、`AddComposerPill`/`AddSlot`（chat/composer 内入口）、`AddCommand`（slash/快捷键）、`AddTitlebarItem`、`AddDialog`。共享状态可用插件 `[[stores]]` 或由 Go 桥/插件 server 部件提供接口；具体双端同步协议属于 #42 设计范围。

## 6. 未验证 / 待实测清单

- [ ] Electron 1.18.33 的 `utilityProcess` 里 sidecar 的 Node 版本与全局 `fetch`/`WebSocket` 是否与系统 Node 22.23.4 一致；插件用 `child_process.spawn` 拉起 Go 桥是否可行、子进程在 Desktop 退出时是否被清理。
- [ ] 真实 Desktop 中加载插件后的插件/会话端到端：`input.client.session` 建会话、发消息、读消息、取消，`event` 钩子与 `chat.message`/`tool.execute.*` 触发、同项目续接同一 session；hook 抛错是否冒泡成聊天/工具错误。
- [ ] 插件改动/增删后 1.18.33 是否需要重启 Desktop（或存在文件监听热重载）；`dispose` 的实际调用时机。
- [ ] 项目级 `.opencode/plugins/` 在 1.18.33 的自动发现与副作用（写 `.gitignore`、安装 `@opencode-ai/plugin@1.18.33`）是否会在用户项目里出现。
- [ ] 升级路径：1.18.33 手动安装 `v1.19.6` → 应用内升级 OpenCode 2 的实际落点版本与迁移结果（会话/项目/设置是否保留）；直接装 `v2.6.7` 从 1.18.33 迁移是否无损。
- [ ] v2.6.x `gui-experimental` 在本机 v2.6.7 上的真实加载、批准弹窗、`AddSettingsPage`/`AddPanel`/`AddComposerPill`/`AddSlot`、`Server.RpcAsync`、`--plugin-dir`/`--plugin-index` 行为；以及 contract 1.22 的兼容窗口与 `plugin.toml` 校验。
- [ ] v2.6.x 中 GUI 插件 + server 插件 + Go 桥的进程/权限模型（Rune app half 的 `process`/`network` 能力边界，`secrets`/keychain 是否与 Go 桥冲突）。
- [ ] `client.event` 的流式事件形状、取消/中断、额度错误的 SDK 方法名与错误体（本文只确认命名空间存在）。

## 7. 来源索引

**官方文档**（2026-12-23 访问）：

- <https://opencode.ai/docs/plugins/> — `plugins` 配置、`.opencode/plugins/` 与 `~/.config/opencode/plugins/` 发现、管理命令、Desktop：`./gui-experimental` → `plugin.toml`，Settings > Extensions > Plugins。
- <https://opencode.ai/docs/build/plugins> — 部件（server/TUI/GUI/RPC）与 `exports`；`@opencode/plugin` 的 `Plugin.define`。
- <https://opencode.ai/docs/build/plugins/gui> — GUI 插件：`plugin.toml`、contract `1.22`（实验性）、`defineWindow`/`defineApp`、20 个 `Add*`、19 个 slot、6 个 menu、capabilities 与 SHA-256 批准、旧 Electron `.cjs` 不再加载、`--plugin-dir`/`--plugin-index`/`--plugin-hot`。
- <https://opencode.ai/docs/build/plugins/migrate-v1> — V1 → V2 插件迁移（既有票 #34 文档已摘要）。

**官方 Release**（GitHub API，`anomalyco/opencode`）：

- `v1.18.33`（2026-09-28，assets 含 `latest.yml`、`opencode-desktop-win-x64.exe`）；`v1.19.6`（2026-11-17，Desktop 段：升级 OpenCode 2.0 入口，V1 插件需更新）；`v2.2.0`（2026-10-27，Desktop plugins experimental）；`v2.2.6`（2026-11-06）；`v2.6.0`（2026-12-17，Electron→Rune、Psychoscript GUI 插件、旧 GUI 插件不再加载）；`v2.6.6`（2026-12-20）；`v2.6.7`（2026-12-22，assets 无 `latest.yml`）。

**本机 1.18.33 安装（只读）**：

- `%LOCALAPPDATA%/Programs/@opencode-aidesktop/resources/app.asar`：`package.json`；`out/main/index.js`（`startBackgroundCli`、`spawnLocalServer`、`registerIpcHandlers`、`preferAppEnv`、`SIDECAR_VERSION`）；`out/main/sidecar.js`；`out/main/chunks/node-DsgSQ3AS.js`（`InstallationVersion = "1.18.33"`、`exports_server4`/`Server.listen`、`Service22`/`Config` 与 `lower()`、`Plugin`/`Service104`、`PluginLoader`、`applyPlugin`、`readV1Plugin`、`load4`/`directories()` 目录与插件扫描、`Npm.install`）；`out/renderer/assets/main--*.js`、`status-popover-body-*.js`；`resources/app.asar.unpacked`（无 `opencode-cli.exe`）。
- `%APPDATA%/ai.opencode.desktop/`：`logs/<启动时间>/main.log`、`opencode.updater`；`app-update.yml`。
- `~/.config/opencode/`：`opencode.jsonc`、`opencode.json`（仅查看键名）、`package.json`、`node_modules/@opencode-ai/plugin@1.18.5/dist/index.d.ts`、`node_modules/@opencode-ai/sdk@1.18.5/dist/gen/sdk.gen.d.ts`。

**隔离探针（临时目录，已清理）**：解包 `app.asar` 的 `out/` + `node_modules/` 到临时目录；临时 `HOME`/`XDG_*`/`OPENCODE_DB`；`node probe.mjs` 启动 1.18.33 `Server.listen`，临时插件 `default export { id: "koharu-probe", server(input, options) }` 写状态文件、开 `node:http` 端口；分别验证 `plugin` 配置加载、`plugins` 被忽略（WARN diagnostic）、坏插件隔离。
