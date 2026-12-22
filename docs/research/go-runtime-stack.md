# Go 本地运行时的技术底座与 Windows 进程收尾（票 #33）

> **本目录用途**：`docs/research/` 收纳支撑 ADR 与实现决策的一手来源调研笔记，不承载已裁决的规范；结论在被对应票据裁决前只作参考。本文对应 wayfinder 研究票 #33（<https://github.com/HeiyeHeiyu/Koharu/issues/33>），服务于决策票 #37（本地运行时的形态、交付与启停配置）、#42（opencode 适配器的调用契约与容错）、#44（v3 的测试接缝与验收方式），并与 #32（Godot WebSocket 客户端）、#38（协议落地细节）相邻。
>
> **调研日期**：2026-12-23。**基线**：本机 `go1.27.1 windows/amd64`（`go env`：`CGO_ENABLED=0`、`GOPROXY=https://goproxy.cn,direct`）；依赖版本以当日 `go list -m -json <mod>@latest` 与 GitHub API 为准。
>
> **来源与标注**：只采用 Go 官方文档 / 本机 GOROOT 源码、库 README / 源码 / release、Microsoft Learn 文档，以及本机临时目录里的小型验证程序。每条结论标注「实测 / 文档 / 源码推断 / 待实测」。**未调用真实 opencode**（由 #36 负责），也未在插件进程里拉起运行时。

## 0. 结论（TL;DR）

1. **模块与目录**：`runtime/` 作为独立 Go 模块，路径 `github.com/HeiyeHeiyu/koharu/runtime`，`go.mod` 的 `go` 指令定 `1.26.0`（下限由 coder/websocket 的 `go 1.26` 决定，Go 官方只支持最近两个主版本 1.26 / 1.27），入口放 `runtime/cmd/koharu-runtime/`。本机 `go mod init` 默认写 `go 1.27.1`，需手动下调。（实测／文档）
2. **依赖**：无法全纯标准库（标准库没有 WebSocket 服务端，也没有 Job Object 封装）。最小组合 = 标准库 + `github.com/coder/websocket`（1 个直接依赖、0 传递依赖）；若要 Windows Job Object 再加 `golang.org/x/sys`（1 个模块）。`go.sum` 仅 2 行，vendor 后 33 个文件约 191 KiB。（实测）
3. **WebSocket 库选 coder/websocket v1.8.17**（2026-12-18，ISC，零依赖，要求 Go 1.26，近一周仍有提交）；gorilla/websocket v1.5.3 停留在 2024-06、最后 push 2025-03，可作备选但不优先；gobwas/ws 偏底层、golang.org/x/net/websocket 已弃用；不建议自写。**默认读上限 32 KiB**、默认不压缩、默认校验 Origin（无 Origin 放行、跨源 403）——必须显式 `SetReadLimit`。（文档／源码／实测）
4. **Windows 杀进程树**：`exec.CommandContext` 默认只杀直接子进程；孙进程会存活，而且只要孙进程握着 stdout 管道，`Wait` 会一直挂到它退出（实测 7.1 s，ctx 1 s 超时）。推荐 **Job Object**（`KILL_ON_JOB_CLOSE` + 自定义 `Cancel` 调 `TerminateJobObject`，实测约 1.0 s 连树清理；关闭最后一个句柄也会连树终止，实测 0.6 s）；不用 x/sys 时 `taskkill /T /F /PID` 可行（实测约 1.4 s）但保障弱一些。**始终设 `WaitDelay`**（实测 400 ms 到点返回 `ErrWaitDelay` 并关管道，但只杀直接子进程、孙进程仍存活）。（实测／文档／源码）
5. **Windows 上的优雅停机**：`os.Process.Signal` 在 Windows 只支持 `Kill`（`TerminateProcess`），`Interrupt` 返回 `EWINDOWS`；Git Bash 里对后台 Go 进程发 `kill -INT` 也没能让它退出（实测）。运行时不能依赖外部信号优雅退出，需要自带停机契约（WS 停机请求 / stdin EOF 自退 / 父进程生命周期绑定等，形态留 #37）；`http.Server.Shutdown` 不会关闭也不等待被劫持的 WebSocket 连接，必须自己跟踪并先关连接。（源码／实测）
6. **构建与分发**：`CGO_ENABLED=0` + `-trimpath -ldflags "-s -w"` 可交叉编译六个目标；Windows amd64 空壳约 7.15 MB（不裁剪 10.38 MB），Linux/macOS 6.4–7.1 MB；进程内 6–11 ms 就绪，从拉起进程到 TCP 可连接 74–129 ms，`--version` 90–193 ms；`--version` 可用 ldflags 加 `debug.ReadBuildInfo()` 的 `vcs.revision`（实测）。vendor 后空模块缓存 + `GOPROXY=off` 仍可构建与测试（实测）。（实测）
7. **Godot 互操作**：Godot 4.7 `WebSocketPeer` 连接 coder/websocket 不带 Origin，默认校验下正常握手；但两端都有大小闸门——服务端默认 32 KiB 读上限、Godot 默认 `inbound/outbound_buffer_size = 65535`，100 KB 消息在 Godot 默认缓冲下发送即失败（`ERR_OUT_OF_MEMORY`，err=6），两端都调到 1 MiB 后 100 KB 往返成功并 1000 正常关闭。（实测）
8. **测试与 check.sh**：Go 侧用纯函数夹具 + 接口假实现 + 「测试二进制自重新执行」假 adapter；`go test ./...` 热跑约 3.6–4.2 s、强制 `-count=1` 约 3.9 s、冷缓存首跑约 26 s，Git Bash 直接可用，适合作为 `tools/check.sh` 第 5 步；`go vet` 首跑约 17 s，不建议塞进钩子。（实测）

---

## 1. 模块、目录与 Go 版本（服务 #37 / #44）

| 事项 | 结论与依据 | 标注 |
| --- | --- | --- |
| 模块路径 | `github.com/HeiyeHeiyu/koharu/runtime`：与仓库地址加子目录一致，小写、无下划线。`runtime/go.mod` 是嵌套模块，仓库根没有 `go.mod`，根目录 `go build ./...` 不会涉及它，命令要在 `runtime/`（或 `go -C runtime`）里跑。 | 文档（Go 模块布局） |
| 目录布局 | `runtime/cmd/koharu-runtime/main.go`（入口）、`runtime/internal/...`（协议/适配器/进程管理）、`runtime/go.mod`、`runtime/LICENSE`、`runtime/THIRD_PARTY_NOTICES.md`（建议）。`go build ./cmd/koharu-runtime` 输出名取目录名：Windows 自动加 `.exe`，Linux/macOS 无后缀（实测）。 | 实测 |
| Go 版本下限 | `go 1.26.0`：coder/websocket v1.8.17 的 `go.mod` 写 `go 1.26`（实测模块元数据），x/sys v0.51.0 写 `go 1.26.0`。Go 官方政策「每个主版本支持到再出两个新主版本为止」，2026-12 时点受支持的是 1.27 与 1.26（1.27 发布于 2026-08-19，1.26 发布于 2026-02-10）。 | 文档（Go Release Policy） |
| 本机实测 | 本机 `go1.27.1`；在模块里写 `go 1.26.0` 后直接 `go build` / `go test`，没有触发 toolchain 下载（`GOTOOLCHAIN=auto`）。`go mod init` 在 1.27.1 上默认写 `go 1.27.1`，需要手动改。 | 实测 |
| 发布工具链 | 官方最新补丁为 go1.27.5 与 go1.26.12（均 2026-12-08），其中 1.27.2–1.27.5 多次修 `net/http`、`encoding/json` 安全问题；本机 1.27.1（2026-09-01）落后 4 个补丁。发版构建应升级到最新补丁并复核。（本机未升级验证） | 文档／待实测 |
| 仓库已有准备 | 根 `.gitignore` 已有 `runtime/build/`、`*.exe`、`*.test`、`*.out`；README「许可证」写明本地运行时落地后计划 Apache-2.0、届时在 `runtime/` 下补充声明；`tools/check.sh` 只扫 `addons/koharu`、`character_packs`、`tests`，不会误扫 `runtime/`。 | 源码 |
| 换行符 | 仓库配置 `core.autocrlf=true`（实测），提交 `.go` / `vendor` 时 git 会提示 LF→CRLF（不影响 Go 编译）；建议加 `.gitattributes` 固定 `*.go text eol=lf`，避免 diff 噪音。 | 实测／建议 |

## 2. WebSocket 服务端选型

| 候选 | 最新版（2026-12 时点） | 许可证 | 传递依赖 | Go 要求 | 维护状态 | 评价 |
| --- | --- | --- | --- | --- | --- | --- |
| `github.com/coder/websocket`（原 nhooyr） | v1.8.17（2026-12-18） | ISC | 0（`go.mod` 只有 module 与 go 两行） | 1.26 | 活跃：最近提交 2026-12-22，2026 年 6 月、12 月均有 release；star 约 5.6k | **推荐**：API 简洁、全量 `context.Context`、支持并发写、`wsjson` 辅助、自带 Origin 校验；Coder 接手维护。 |
| `github.com/gorilla/websocket` | v1.5.3（2024-06-14） | BSD-2-Clause | 0 | 1.12 | 低速：最后 push 2025-03-19，近两年无新 release；star 约 24.9k，README 称 API 稳定 | 备选：成熟、生态大；但需要自己处理并发写、关闭握手、pong 回调，且维护节奏慢。 |
| `github.com/gobwas/ws` | v1.6.1（2026-12-14） | MIT | 至少直接依赖 `github.com/gobwas/httphead` | 1.26 | 活跃 | 不选：低层事件驱动、面向极致性能，对本地 JSON 小流量是额外复杂度。 |
| `golang.org/x/net/websocket` | — | BSD-3-Clause | — | — | 已弃用（coder/websocket README 明示） | 不选。 |
| 自写 | — | — | — | — | — | 不建议：RFC 6455 帧、掩码、分片、控制帧、关闭握手与 Autobahn 兼容性都是坑，coder/websocket 已完整通过 Autobahn。 |

**选定 coder/websocket 后必须知道的行为（源码 + 实测）**

- **Origin 校验**：`Accept` 默认校验 `Origin`；`Origin` 为空放行，与 `Host` 相同放行，跨源返回 403（`authenticateOrigin` 源码；实测跨源 Dial 得 403）。浏览器页面可以连本机端口（CSWSH 风险），默认校验能挡住跨源浏览器；Godot 的 `WebSocketPeer` 不发 Origin（实测握手成功），不受影响。不要用 `InsecureSkipVerify` 或 `*` 通配去关掉它；是否再加每次启动的随机 token 留给 #37。
- **读上限默认 32768 字节**：超出时 `Read` 返回包裹 `ErrMessageTooBig` 的错误、以 1009 关闭（源码；实测 40 KiB 被拒，报 `read limited at 32769 bytes`）。协议消息上限确定后必须 `conn.SetReadLimit(n)`（骨架设 4 MiB 后 40 KiB 与 100 KB 均通过）。
- **压缩默认关闭**（`AcceptOptions.CompressionMode` 默认 `CompressionDisabled`，源码）；本地回环不需要 permessage-deflate。
- **并发**：README 称支持并发写；实践上仍建议每个连接一个写者（或加锁），读循环单独一个 goroutine。`Close` 走关闭握手，`CloseNow` 直接断开，收尾用 `CloseNow` 兜底（README 示例）。
- **Accept 失败已自行写回 HTTP 错误**（源码注释与实现）；业务侧只需记录日志并返回。
- **绑定与端口**：用 `net.Listen("tcp", "127.0.0.1:<port>")`，不要 `":<port>"`（会绑所有网卡）或 `"localhost"`（可能解析到 `::1`，行为不一致）；测试用 `"127.0.0.1:0"` 让系统分临时端口，再从 `ln.Addr()` 读实际端口。普通 GET 打到 `/ws` 返回 426 Upgrade Required（实测）。
- **优雅关闭**：`http.Server.Shutdown` 文档原文明确「不尝试关闭也不等待被劫持的连接，例如 WebSocket」，调用方需自行通知并等待这些长连接（源码）。做法：维护活跃连接集合，收到停机请求后先逐条取消读 ctx 并 `Close(StatusGoingAway, ...)`，再带超时 `Shutdown` 与 `CloseNow` 兜底（骨架按此写，但 Windows 下的触发路径见 §3.3，未完成端到端实测）。

## 3. 子进程管理（opencode 适配器，#42）

### 3.1 Windows 杀进程树：五种做法实测

验证程序在临时目录：父进程用 `os/exec` 启动「中间进程」，中间进程再启动「孙进程」（孙进程继承 stdout/stderr 并睡 7–15 s）。测试程序用 `OpenProcess(SYNCHRONIZE|PROCESS_QUERY_LIMITED_INFORMATION)` + `WaitForSingleObject(h, 0)` 判断进程存活。

| 场景 | 做法 | 结果（实测） | 结论 |
| --- | --- | --- | --- |
| 默认 `CommandContext` | ctx 1 s 超时；`Cancel` 用默认 `Process.Kill`；`WaitDelay=0` | 1 s 时中间进程死；2.2 s 时**孙进程仍存活**；`Wait` 到 **7.1 s**（孙进程退出、管道释放）才返回 | 只杀直接子进程；孙进程占用 stdout 管道会把 `Wait` 一起拖住 |
| `WaitDelay` | 中间进程把孙进程拉起后自己立刻退出，孙进程占管道 5 s；分别设 `WaitDelay=0` / `400ms` | 0：2.5 s 时 `Wait` 仍阻塞；400 ms：**约 0.5 s 返回 `exec: WaitDelay expired before I/O complete`，孙进程仍存活** | `WaitDelay` 只管关管道/终止直接子进程，不清理孤孙进程；但它能避免 `Wait` 永久挂死 |
| `taskkill /T /F /PID` | 自定义 `Cancel` 执行 `taskkill /T /F /PID <中间进程 pid>`，`WaitDelay=2s` | ctx 1 s 后 **1.4 s** 返回；中间与孙进程都已不在 | 无需额外依赖的可行方案；代价是每次取消起一个系统进程，且 `/T` 按「该进程启动的子进程」找树 |
| Job Object + `TerminateJobObject` | 启动前 `CreateJobObject`，`JOBOBJECT_EXTENDED_LIMIT_INFORMATION.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`；`Start` 后 `AssignProcessToJobObject`；`Cancel = TerminateJobObject(job, 1)` | ctx 1 s 后 **1.0 s** 返回；中间与孙进程都已不在 | **推荐主方案**：响应快、能覆盖后代进程，可在 runtime 异常退出时兜底 |
| Job Object + `KILL_ON_JOB_CLOSE` | 同上但把中间进程延迟 300 ms 再拉孙进程；0.6 s 时直接 `CloseHandle(job)` | 关句柄即 **600 ms 时两者都已不在**，`Wait` 随即返回（本例 err=nil） | runtime 崩溃或被硬杀时，只要句柄随进程关闭，系统会清掉整棵树（文档 + 实测） |

**取舍与坑（源码推断 / 文档）**

- `os.Process.Kill` 文档原文：「只杀进程本身，不杀它启动的其他进程」；`CommandContext` 默认把 `Cancel` 设为 `Kill`、`WaitDelay` 留空（GOROOT `os/exec/exec.go`、`os/exec.go`）。所以直接用 `exec.CommandContext` 不足以收尾 opencode 的子孙进程。
- **Assign 竞态**：`os/exec` 的 `Start` 成功时进程已经在跑，之后才 `AssignProcessToJobObject`；若子进程在这条缝里拉起孙进程，孙进程不在 Job 里。本实验靠让中间进程延迟 300–400 ms 规避；真实 opencode 启动后多久拉起子进程未知。彻底消除要在 `CREATE_SUSPENDED` 状态下先 Assign 再 `ResumeThread`，但 `os/exec` 不暴露主线程句柄，需要改用 x/sys 的 `CreateProcess` 自行拼命令行（两条均源码推断，**未实测**）。务实的折中是：立即 Assign + 取消时再补一次 `taskkill /T /F` 兜底。
- **嵌套 Job**：Windows 8 起支持嵌套 Job（文档引用原文：Windows 8 之前一个进程只能属于一个 Job、不能嵌套）；本机 Assign 成功（实测，环境是否已有外层 Job 未单独探测）。若外层 Job 设了 UI 限制或不允许 breakaway，Assign 可能失败，需要错误分支（待实测）。
- **x/sys 成本**：`golang.org/x/sys` v0.51.0（2026-12-02，BSD-3-Clause，`go 1.26.0`），只 vendor `windows` 包时 27 个文件约 1.58 MiB（实测，含 LICENSE、PATENTS），对二进制体积影响很小。只用标准库手写 `syscall.NewLazyDLL` 也能调，但结构体与常量容易写错，不建议。
- **taskkill 的边界**：文档定义 `/t` 为「结束指定进程以及由它启动的任何子进程」，`/f` 强制结束；因此父进程先退出（子进程被重新挂走）后再 `/T` 就找不到后代；它还会起一个控制台子进程，建议加隐藏窗口选项。它不能替代 Job 的「崩溃自清理」。
- **隐藏控制台窗口**：`syscall.SysProcAttr` 在 Windows 有 `HideWindow bool` 与 `CreationFlags uint32`（GOROOT 源码；`CREATE_NO_WINDOW = 0x08000000` 在 x/sys 常量里）。从 Godot 这类 GUI 进程拉起子进程时建议设置，避免闪黑框（效果待实机验证）。
- 若最终只用标准库：`taskkill` 作为 `Cancel` 是可行的最小实现；若接受再加一个依赖，优先 Job Object（建议，归 #42 决策）。

### 3.2 管道、stdin、环境变量与 NDJSON

- **`WaitDelay` 的两类保护**（官方文档）：ctx 结束后子进程不退出、或子进程已退出但 I/O 管道没关（被孙进程继承）。到点后它会杀子进程并关管道；若是管道因 `WaitDelay` 被关导致成功退出，`Wait` 返回 `ErrWaitDelay`。建议值从秒级（如 2 s）起步，随 #42 的超时契约定。
- **`cmd.Stdout = writer` 与 `StdoutPipe`**：前者由 `exec` 起 goroutine 拷贝，`Wait` 等拷贝结束，所以孙进程占管道会拖住 `Wait`（实测同 §3.1）；用 `StdoutPipe` 时文档明确「在所有读取完成前调用 `Wait` 是错的」，要先在 goroutine 里读完再 `Wait`。两种方式都应配合 Job 清理或 `WaitDelay`。
- **NDJSON 按行读**：`bufio.Scanner` 默认单 token 上限 64 KiB（`MaxScanTokenSize`，GOROOT 源码），opencode 的大段文本事件可能超限并返回 `bufio.ErrTooLong`。用 `Scanner.Buffer(make([]byte, 64*1024), N)` 扩大上限（按协议消息上限取 1–4 MiB）或改 `bufio.Reader.ReadBytes('\n')` 自行限长；逐行 `json.Unmarshal` 到 `json.RawMessage`/事件结构，解析失败的行跳过并计数、写诊断日志，不要中断整条流。
- **stderr 必须持续读**：否则子进程写满 stderr 管道会阻塞。用环形缓冲保留最后若干 KB 作为失败诊断，不要与 stdout 的 NDJSON 混在一起解析。
- **stdin**：opencode 无位置参数时从 stdin 读到 EOF（#16 调研）。`cmd.Stdin = strings.NewReader(prompt)` 可行：`exec` 用 goroutine 拷贝，读完关闭管道即 EOF，`Wait` 会等拷贝 goroutine 结束（文档）；或 `StdinPipe()` 写入后立刻 `Close()`。超时/取消时要记得关掉 stdin 管道，否则写 goroutine 可能卡住。长 prompt 不要走命令行参数（#16 已定走 stdin）。
- **环境变量**：`Cmd.Env == nil` 时继承当前进程环境（文档）；需要调整时用 `append(os.Environ(), "K=V")` 追加或去重覆盖，**不要清空重建**，尤其不要删 `USERPROFILE`、`APPDATA`（opencode 的登录态与配置在这些目录，#16）。Windows 环境变量名不区分大小写，追加覆盖同名键时注意大小写重复（源码推断）。不传任何密钥。
- 查找 `opencode` 用 `exec.LookPath`；真实可执行入口（独立 exe 还是 `.cmd` 包装）以 #36 实测为准，本票未验证 `.cmd` 直接 `exec` 的行为（待实测）。

### 3.3 运行时自身的停机信号（Windows 事实，供 #37）

- GOROOT `os/exec_windows.go`：`Process.Signal` 只支持 `Kill`（内部 `TerminateProcess(handle, 1)`），其余信号返回 `syscall.EWINDOWS`，`Interrupt` 处留着 `TODO`。也就是说在 Windows 上从插件向运行时投递「优雅停止」信号不可行（与 #16 对 opencode 的结论同向）。
- **实测**：Git Bash 里后台启动骨架服务，`kill -INT <pid>` 没能让它退出（循环等待超时，最后由任务清理硬杀）；同一二进制进程内 6–11 ms 就能监听就绪。即「拉起」很容易，「请它自己体面退出」需要一个应用层约定。
- 可选停机路径（供 #37 权衡，本票不拍板）：WS 上发停机请求、stdin 读到 EOF 时自退（插件以管道拉起时）、监控父进程存活、或由插件直接硬杀后靠 Job 的 `KILL_ON_JOB_CLOSE` 连树清理。无论哪种，`signal.NotifyContext(ctx, os.Interrupt, syscall.SIGTERM)` 仍应保留（POSIX 有效；Windows 控制台 Ctrl+C 有效，但由 GUI 编辑器拉起时基本用不上）（源码推断）。

## 4. 单二进制构建、分发与 `--version`（服务 #37）

**交叉编译与体积**（临时骨架 = `net/http` + coder/websocket + 优雅关闭 + `--version`，`CGO_ENABLED=0`、`-trimpath -ldflags "-s -w"`，实测）：

| 目标 | 产物 | 体积 |
| --- | --- | --- |
| windows/amd64 | `koharu-runtime.exe` | 7,149,568 字节（约 6.82 MiB） |
| windows/arm64 | `koharu-runtime.exe` | 6,470,656 字节 |
| linux/amd64 | `koharu-runtime` | 6,946,976 字节 |
| linux/arm64 | `koharu-runtime` | 6,422,688 字节 |
| darwin/amd64 | `koharu-runtime` | 7,111,168 字节 |
| darwin/arm64 | `koharu-runtime` | 6,588,466 字节 |

- 不裁剪的 Windows amd64 为 10,382,336 字节；`-s -w` 减约 31%，`-trimpath` 去掉本机构建路径（`go version -m` 可见 `-trimpath=true`，实测）。六目标均为交叉编译成功（实测）；Linux/macOS 产物未在对应系统运行（待实测）。真实运行时加入适配器、schema 校验后会再大一些。
- **启动耗时**（本机、单次测量、未签名新 exe）：`main` 到监听就绪 6–11 ms（进程内计时）；从 Go 父进程 `Start` 到 TCP 可连接 74–129 ms（5 次）；`--version` 进程墙钟 90–193 ms（3 次，首次偏慢）。可能受杀软扫描影响，未在别的机器复核（实测量级，待复测）。
- **`--version` 自述**：用 `-ldflags "-X main.version=0.1.0-dev"` 注入语义化版本，再用 `debug.ReadBuildInfo()` 读 `vcs.revision`；在临时 git 仓库实测输出 `koharu-runtime dev (c011a9fd3207)`（该哈希来自临时验证仓库）。`go version -m <exe>` 能查到模块版本、`vcs.revision`、`vcs.time`、`vcs.modified`、`-trimpath`（实测）；工作区脏时 `vcs.modified=true`，发版应保证干净。建议 `--version` 同时打印 `runtime.Version()`（如 go1.27.5）与模块版本，便于用户报障时定位（建议）。
- **分发建议**（惯例/建议，非官方强制）：每个版本一个 GitHub Release，按平台打包 `koharu-runtime_<version>_<os>_<arch>.zip`（仅 Windows 需要 `.exe` 后缀，Mac/Linux 可用 `.tar.gz` 或同样 zip）；zip 内放二进制、`LICENSE`、`THIRD_PARTY_NOTICES.md`、简短的 README；附 `CHECKSUMS.txt`（`sha256sum`）；tag 可用 `runtime/v0.1.0` 以区分插件版本（惯例）。不要用安装器，解压即用。
- **零依赖口径**：`CGO_ENABLED=0` 产物不依赖 VC++ 运行库或 Go 安装（实测产物在本机直接运行，本机装有 Go 但二进制不依赖它）；用户侧体验是下载 zip、解压、由插件拉起或手动运行。未签名的 exe 首次运行可能被 SmartScreen/杀软拦一下（推断，待实测）；插件具体如何找到/启动它归 #37。

## 5. 测试接缝与 `tools/check.sh`（服务 #44）

**建议的测试分层**

| 层 | 测什么 | 怎么做 | 是否进 check.sh |
| --- | --- | --- | --- |
| 1. 纯函数 / 事件归一化 | NDJSON 事件 → 内部事件/结果的映射、失败/退出码/非法行处理 | 把录制或手写的 NDJSON 行做成夹具，直接喂给解析函数或 `io.Reader`；不启子进程、不联网 | 是 |
| 2. 适配器契约 | opencode 参数（`run --format json --agent plan`、不加 `--auto`、超时、取消）、请求组装 | `AgentAdapter` 接口 + 可替换的命令运行器接口（或构造函数注入 `runner`），断言参数与返回；假实现直接返回事件序列 | 是 |
| 3. 进程级（Windows 重点） | 超时杀树、`WaitDelay`、stdin EOF、stderr 大量输出、并行/单飞 | 测试二进制自重新执行：`exec.Command(os.Args[0], ...)` 加环境变量守门（如 `GO_WANT_FAKE_ADAPTER=1`），假 adapter 按环境变量扮演「正常输出 NDJSON / 卡住不退 / 拉起孙进程占管道 / 写满 stderr」。本票 §3.1 的验证程序正是「同一可执行文件按参数自重新执行」充当父/中/孙进程（实测可行），不必额外编译假 exe | 是（用短超时控制耗时） |
| 4. 真实 opencode 集成 | 版本门槛、真实事件流、登录态 | 手动或专用任务（#36）跑；需要本机已登录 opencode，不进日常闸门 | 否 |

**接入 `tools/check.sh` 的要点**

- 建议新增 `== 5/5 go test ==`：`(cd "$ROOT/runtime" && go test ./...)`；先 `command -v go` 探测，缺 Go 时给明确失败信息（是否在无 Go 机器上跳过留给 #44）。
- 耗时（实测，本机 Git Bash）：`go test ./...` 热跑墙钟 3.6–4.2 s（测试本身 0.09–0.12 s，其余是 Go 命令与链接开销）；`-count=1` 约 3.9 s；冷编译首跑约 26 s；`go build` 热约 4.0 s；`go version` 0.26 s、`go env` 0.49 s。`go vet ./...` 首跑 16.9 s（热耗时未单独测），不建议放进 pre-commit，放 CI 或按需跑更合适。
- 离线与确定性：提交 `vendor/` 后，实测在**空 `GOMODCACHE` + `GOPROXY=off`** 下 `go build` 与 `go test -count=1` 均通过（vendor 自动生效）；vendor 含 coder/websocket 的 `LICENSE.txt`（实测）。check.sh 里不必改全局 `GOFLAGS`，也不要 `go env -w`。
- 隔离：测试一律用 `t.TempDir()`；子进程 `Env` 从 `os.Environ()` 追加标记变量，不覆盖真实 `USERPROFILE`/`APPDATA`，不读写 opencode 的数据目录；进程测试设硬超时，避免挂住钩子。
- 风格区分：Go 侧遵守 `gofmt` / `go vet`、标准库 `testing`、不引测试框架、包名小写、接口在消费方定义、错误用 `%w` 包装；代码放 `runtime/`，不混入 `addons/` 与 GDScript 约定。`tools/check.sh` 现有的 `find addons/koharu character_packs tests` 不会扫到 Go 文件（源码事实）。

## 6. 许可证（Apache-2.0 与根 MIT 并存）

- **放置**：仓库根 `LICENSE` 保持 MIT 原文不动（`Copyright (c) 2026 HeiyeHeiyu`）；`runtime/LICENSE` 放 Apache License 2.0 全文，版权行建议同样写 `Copyright 2026 HeiyeHeiyu`（或「Koharu Authors」）；在 `runtime/README.md` 与根 README「许可证」节注明「`runtime/` 目录适用 Apache-2.0，其余内容适用 MIT」（README:177 已承诺在 `runtime/` 下补声明）。GitHub 一般只识别根 `LICENSE`，所以文字说明不能省（建议）。
- **Apache-2.0 义务**（文档）：分发时附许可证副本；保留版权、专利、商标与归属声明；修改过的文件需显著标注；若附 `NOTICE` 文件需一并保留（可不建，建了就按规矩来）。
- **第三方**：coder/websocket 是 ISC，要求版权与许可声明出现在所有副本中；若用 x/sys 是 BSD-3-Clause，同理。纯源码分发靠 `vendor/` 自带的许可文件即可（实测自动保留），但编译后的二进制不会内嵌许可文本，发布 zip 里应附 `THIRD_PARTY_NOTICES.md`（列出组件、版本、许可证全文或链接），或在 zip 内附各组件许可文件（建议）。仅用 coder/websocket 时第三方清单只有它一项（ISC，Copyright (c) 2025 Coder）。
- 以上是工程层面的合规整理，不构成法律意见；正式发布前可再用 `go-licenses` 之类工具复核（未安装、未实测）。

## 7. 待实测清单

1. 用 Go 1.27.5（或发布时最新补丁）重建并复测 §4 的体积与耗时；本机目前只有 1.27.1。
2. Job Object 的真实 opencode 场景：不延迟直接启动时孙进程是否逃出 Job；`CREATE_SUSPENDED` + `CreateProcess` + `ResumeThread` 无竞态方案的可行性；存在外层 Job 时 `AssignProcessToJobObject` 的失败分支。
3. 从 Godot 编辑器进程拉起运行时与 `opencode` 时，`HideWindow`/`CREATE_NO_WINDOW` 是否无黑框；编辑器退出/崩溃时 Job 或 stdin EOF 能否带走运行时与子进程。
4. 运行时优雅停机的实际触发路径（WS 停机请求 / stdin EOF / 父进程监控）在 Windows 上端到端验证；本票只测了「`kill -INT` 不行」。
5. 未签名 exe 首次启动的 SmartScreen/杀软实际表现与对启动耗时的影响。
6. 插件侧对大于 64 KiB 的运行时消息：Godot `WebSocketPeer` 默认 65535 缓冲会发送失败/收包受限，需在 #32/#38 明确消息上限与缓冲设置（本票只在临时探针里实测了 100 KB 场景）。
7. Windows 上 `opencode` 的实际可执行入口（独立 exe 或 `.cmd` 包装）能否被 `os/exec` 直接拉起（连同 #36 一起看）。
8. 完整运行时的空闲内存/CPU 占用（本票未测）。

## 8. 来源索引

Go 官方与标准库（本机 go1.27.1）：

- <https://go.dev/doc/devel/release> — Go 1.26 / 1.27 发布日期、最新补丁（1.27.5 / 1.26.12，2026-12-08）、两主版本支持政策。
- <https://go.dev/doc/modules/layout>、<https://go.dev/ref/mod> — 模块路径、`cmd/` 布局惯例。
- <https://pkg.go.dev/os/exec#Cmd> — `CommandContext`、`Cancel`、`WaitDelay`、`Stdin`、`StdoutPipe` 语义；本机 `$(go env GOROOT)/src/os/exec/exec.go`。
- <https://pkg.go.dev/os#Process.Kill>、<https://pkg.go.dev/os#Process.Signal> — Windows 只支持 `Kill`；本机 `$(go env GOROOT)/src/os/exec.go`、`exec_windows.go`。
- <https://pkg.go.dev/net/http#Server.Shutdown> — 不关闭/不等待被劫持连接；本机 `$(go env GOROOT)/src/net/http/server.go`。
- <https://pkg.go.dev/bufio#Scanner> — `MaxScanTokenSize = 64 * 1024`、`ErrTooLong`；本机 `$(go env GOROOT)/src/bufio/scan.go`。
- <https://pkg.go.dev/runtime/debug#ReadBuildInfo> — 读取 `vcs.revision` 等构建信息。

WebSocket 库：

- <https://github.com/coder/websocket>、<https://pkg.go.dev/github.com/coder/websocket> — README、特性与对比、`Accept`/Origin/`SetReadLimit`/`CloseNow`/`wsjson`；`accept.go`、`read.go`、`compress.go`、`dial.go`（v1.8.17）。
- <https://github.com/coder/websocket/releases/tag/v1.8.17> — 2026-12-18 发布。
- <https://github.com/gorilla/websocket>、<https://github.com/gorilla/websocket/releases/tag/v1.5.3> — 状态、API 稳定性、最新 release。
- <https://github.com/gobwas/ws>、<https://github.com/gobwas/ws/releases/tag/v1.6.1> — 最近 release 与定位。
- GitHub API：`repos/coder/websocket`、`repos/gorilla/websocket`、`repos/gobwas/ws`、`repos/golang/sys` — 许可证、star、最近 push、最近提交（2026-12-22 抓取）。

Windows 进程与 Job Object：

- <https://learn.microsoft.com/en-us/windows/win32/procthread/job-objects> — Job Object、`KILL_ON_JOB_CLOSE`、`TerminateJobObject`、嵌套 Job（Windows 8 起）。
- <https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/taskkill> — `/T`（该进程及其启动的子进程）、`/F`。
- <https://pkg.go.dev/golang.org/x/sys/windows> — `CreateJobObject`、`AssignProcessToJobObject`、`SetInformationJobObject`、`TerminateJobObject`、`JOBOBJECT_EXTENDED_LIMIT_INFORMATION`、`CREATE_NO_WINDOW`（v0.51.0 源码核对）。

许可与项目内参照：

- <https://www.apache.org/licenses/LICENSE-2.0> — Apache-2.0 义务（附副本、保留声明、标注修改、NOTICE）。
- 仓库内：`README.md`（许可证节）、`.gitignore`（`runtime/build/` 等）、`tools/check.sh`、`docs/design/06-runtime-agent-and-work-mode.md`、#16 调研 `research/opencode-cli` 分支 `docs/research/opencode-cli.md`。

本机验证（临时目录，未入库）：进程树与 `WaitDelay` 五场景、最小 WebSocket 服务骨架（含 `--version`）、`go test` 读上限/Origin 用例、Godot 4.7 `WebSocketPeer` 往返探针、vendor 离线构建、交叉编译体积与启动耗时。
