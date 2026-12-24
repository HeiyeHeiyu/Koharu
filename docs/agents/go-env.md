# Go 运行时开发环境（`runtime/`）

实现 / 审查 `runtime/` Go 模块（v3 本地运行时）时要查的事实与先例。Godot 侧见 `godot-env.md`、`editor-e2e.md`；跨票契约见 `protocol/README.md` 与 `docs/adr/0010`、`0011`。

## 工具链

- 本机实装 Go 1.27.1；模块 `runtime/go.mod` 下限 `go 1.26.0`（`coder/websocket v1.8.17` 的 `go.mod` 要求 1.26）。`tools/check.sh` 第 5 步与 `tools/build-runtime.sh` 共用 `tools/go-version.sh` 的 `require_go_126`，缺 Go 或低于 1.26 硬失败。
- 唯一依赖 `github.com/coder/websocket v1.8.17`（ISC、零传递依赖；`runtime/vendor/` 入库）。离线验证命令（在 `runtime/` 下跑；`check.sh` 第 5 步就是这两条 + 日志）：
  ```bash
  GOFLAGS=-mod=vendor GOTOOLCHAIN=local GOPROXY=off go vet ./...
  GOFLAGS=-mod=vendor GOTOOLCHAIN=local GOPROXY=off go test -count=1 ./...
  ```
  测试稳态约 4–5 秒；冷编译或杀软扫描新 exe 时单个包可能显示 8–10 秒，但 `-v` 下各用例总和通常远小于 1 秒（先看 `-v` 再怀疑挂住）。
- 改依赖：在 `runtime/` 跑 `GOFLAGS=-mod=mod GOPROXY=off go mod tidy && go mod vendor`（模块缓存在 `$(go env GOMODCACHE)`，离线可解析已缓存版本）。`.gitattributes` 固定 Go 文件 LF。

## coder/websocket v1.8.17 必知行为

- `websocket.Accept(w, r, nil)` 默认校验 Origin（无 Origin 放行、与 Host 同源放行、跨源 403）；不要用 `InsecureSkipVerify` 或通配关掉。
- 默认读上限 32 KiB，必须 `SetReadLimit`；超限 `Read` 返回包装 `websocket.ErrMessageTooBig` 的错误，库自动以 1009 关闭（服务端日志 `message_too_large`）。协议两端上限都是 1 MiB。
- `Close(code, reason)` 走关闭握手并最多等对方 5 秒；`CloseNow()` 会 `waitGoroutines` 等同连接上的其它 goroutine 收尾——停机路径不要同步干等 `Close`。`server` 包封了 `closeWithTimeout`（发起 close、最多等 `closeWait = 200ms`，随后由处理器退出时的 `CloseNow` 兜底）。
- 写支持并发，但服务端用单写锁串行化 `hello_ok` / `pong` / 终态；每条连接一个读循环，`dispatch` 另起 goroutine。
- `Dial` 不带 Origin（测跨源要手造 HTTP Upgrade 请求或显式 header）。
- `http.Server.Shutdown` 不管被劫持的 WebSocket 连接：先自己按 1001 关连接再 `Shutdown`。

## 测试先例（#48 已落）

- 纯逻辑：`internal/protocol`、`internal/logging` 用 table-driven + 假时钟（`Logger.SetClock`）。
- 传输 / 状态机：`internal/server` 用 `httptest.NewServer(srv.Handler())` + 真 WebSocket（loopback），`adapterFunc` 注入假 adapter；短超时（30–50 ms）与 channel 同步，不靠 sleep 等超时。
- 进程级：`cmd/koharu-runtime/main_test.go` 用「同一测试二进制按环境变量 `KOHARU_TEST_HELPER_PROCESS` 自重新执行」跑真实 `app.Run`（`-test.run=^TestHelperProcess$ -- <args>`）；覆盖缺 token 退出码 2、`--version`、就绪行 / hello / dispatch / shutdown ≤1 秒、`--watch-stdin` EOF、`--listen` 非回环拒绝与 `--log-file` 脱敏。
- 握手超时用 `server.Config.HelloTimeout` 缩短（生产 5 秒缺省）；超时 / 取消用 `options.timeout_ms` 短值。
- `internal/app` 只做装配（参数、门票、日志、监听、就绪行、停机），由进程测试覆盖，不写镜像内部状态的单测。

## 运行时进程接口（供 #51 接线）

- 拉起参数：`--log-file <EditorPaths.get_data_dir()>/koharu/logs/runtime.log`、`--watch-stdin`（父进程管道 EOF 自退）；`--listen` 仅内部调试且只允许回环地址。
- 环境变量：`KOHARU_RUNTIME_TOKEN` 必填（缺失退出 2、stdout 空）、`KOHARU_PROJECT_DIR`（#50 起）；其余系统性变量走白名单。
- stdout 只有一行 `KOHARU_READY {"port","runtime","protocol"}`；诊断走 `--log-file` / stderr（1 MiB × 3 轮转、只记元数据）。
- `hello.payload.runtime` 是插件要求的最低运行时版本（运行时检查自身不低于它）；缺 token 回 `unauthorized`，缺 protocol / runtime 或版本不符回 `protocol_incompatible`。
- `error.payload.message` 只取 `ErrorCode.DefaultMessage()` 的安全文案，不带用户内容。

## `/bridge` 与发现文件（#50 已落）

- 同端口双路径：`/ws`（`protocol: 1`）与 `/bridge`（`bridge: 1`）都在 `srv.Handler()` 上；`main.go` 与测试默认传 `Adapter: nil`，`server.New` 会把缺省 adapter 装配成桥适配器（桥未就绪回 `unavailable`）。
- 发现文件：`app.Run` 在打印 `KOHARU_READY` 前按平台写 `koharu/bridge/runtime-<pid>.json`（`LOCALAPPDATA` / `HOME` / `XDG_STATE_HOME` 解析见 `BridgeDiscoveryDir`；`XDG_STATE_HOME` 已加进 Godot 侧 `KoharuRuntimeHost.ENV_WHITELIST`），正常退出删除，且**发现文件生命周期不打日志**（`project_dir`、桥 token 都不进日志）。`KOHARU_PROJECT_DIR` 非空而发现文件写失败时不发 `KOHARU_READY`、以退出码 1 退出（stderr 固定短句，不带路径）。进程测试用 `helperCommand` 把 `LOCALAPPDATA` / `HOME` / `XDG_STATE_HOME` 指到 `t.TempDir()`，绝不写真实用户目录。
- 心跳兼容：runtime 每 `BridgeHeartbeatInterval`（缺省 15s）发 `ping`，同时响应桥的 `ping` 回 `pong`；收到 `ping` 或 `pong` 都刷新存活时间，`BridgeHeartbeatTimeout`（缺省 30s）无任何心跳则关桥并标未就绪（#56 插件「收 ping 回 pong」与 #42 旧文「插件发 ping」两种实现都能保活）。
- 会话分工：`ask` 的存在性判断 / 项目最新 / 新建由 #56 插件在一次 `ask` 内完成（#56 票面口径）；runtime 缓存 `project_dir → session_id`（来自 `answer.session_id` 与 `session_changed`，`project_dir` 用 `NormalizeProjectDir` 归一化），随 `ask.session_id` 下发；若桥仍回 `error.code ∈ {session_not_found, session_invalid, session_expired, session_missing, invalid_session}`，runtime 清缓存并在同一 Godot `dispatch` 内换一个新 `request_id` 不带 `session_id` 重发一次，再败回 `agent_failed`。
- 终态顺序缝：`runFlight`（由 `dispatch` 与 `find` 共用，旧名 `runDispatch`）先发完 Godot 的 `timeout` / `cancelled` 并释放 `/ws` 单飞后，再调可选接口 `FlightCanceller.CancelFlight` 向桥发 `cancel` 并移除在飞 `request_id`（迟到 `answer` 因此在 `routeBridgeReply` 里查不到即忽略）；桥 `cancel` 写锁先于下一笔 `ask` 写入，保证桥先收旧取消再收新提问。
- `-race` 在本机跑不了：默认 `CGO_ENABLED=0`，开 cgo 又缺 `gcc`；以 `go vet ./...` + 并发场景测试（多 Godot 连接单飞、超时/取消/断桥重连）验证。

## 找功能 `find`（#74 已落）

- `/ws` 新消息 `find`（`protocol.TypeFind`）由 `protocol.ParseFind` 校验（`query` 原文不截断、`entries ≥ 1`、白名单字段进 `FinderEntry` 结构体、未知字段宽容忽略、`options.timeout_ms` 缺省 `DefaultTimeoutMS` = 60000）。
- `internal/finder` 包：`BuildPrompt` 只序列化 `FinderEntry` 白名单（关闭 HTML 转义 `SetEscapeHTML(false)`，grounding 预算按真实 UTF-8 字节 `ceil(字节/3) ≤ 4500` ⟺ 字节 ≤ 13500，裁剪序 `aliases → notes → how_to 首句 → purpose` 二分截断，绝不丢条目）；`ParseCandidates` 做 catalog id 校验/名称覆盖、model 去 id、explain 五块补空、uncertain 布尔（false 缺省省略不写，true 显式输出）、≤5 截断，失败回 `ErrInvalidAnswer`（桥层映射 `agent_failed`；`candidates: []` 是合法无匹配）。
- `bridgeHub` 同时实现 `Adapter`（`Dispatch`）与 `server.Finder`（`Find`），两者共用 `runAsk`（桥 `h.sem` 单飞兜底、`innerCancels`/`byGodot` 取消表、会话缓存与会话失效重试一次）与 `sendAsk` / `awaitBridgeReply`；`/ws` 层 `dispatch` 与 `find` 共用 `conn.active` 单飞槽、`admitRequest` / `installFlight` / `runFlight`。自定义测试 adapter 若只实现 `Adapter` 不实现 `Finder`，收到 `find` 回 `unavailable`。
- `protocol.Output.AnchorRef` 带 `omitempty`：finder 输出 `AnchorRef` 留空即不带 `anchor_ref` 键，dispatch 的 explain/steps/hint 仍恒带。双端 fixture 在 `protocol/fixtures/finder_protocol.json`。

## `koharu-stub` 与发布构建

- `koharu-stub` 不随 Release 分发：`KOHARU_STUB_MODE=explain|steps|hint|error:<code>|hang`、`KOHARU_STUB_DELAY_MS`、`KOHARU_STUB_IGNORE_CANCEL=1`。`hang` 或长 delay 的首条在飞时再发 `dispatch` 会得到 `busy`；超时 / 取消由运行时先回终态，即使 stub 忽略 ctx。
- 六平台发布包：`bash tools/build-runtime.sh [version]` 产出到 `runtime/build/`（已 gitignore）的 zip + `CHECKSUMS.txt`，Windows 目标 `-H=windowsgui`。Git Bash 通常没有 `zip` 命令：脚本优先 `zip`，否则用 `python3`/`python` 的 `zipfile` 兜底；暂存目录在 `runtime/build/.stage-<pid>`，退出自动清理。实跑后 `cd runtime/build && sha256sum -c CHECKSUMS.txt` 核对。
- 背景事实与研究来源：`research/go-runtime-stack` 分支的 `docs/research/go-runtime-stack.md`（选型、Windows 进程收尾、交叉编译体积等）；本文件只留日常要查的。
