# Koharu 本地运行时（`runtime/`）

Koharu v3 的本地 Go 运行时：由 Godot 插件按编辑器拉起，只绑 `127.0.0.1`，经 WebSocket `/ws` 接收 `dispatch` 并回传终态；v3 起经本机桥接 opencode 桌面端专有插件（桥协议见 `protocol/README.md`）。本目录是独立 Go 模块 `github.com/HeiyeHeiyu/koharu/runtime`（Go 1.26.0 下限），依赖只有 `github.com/coder/websocket v1.8.17`，`vendor/` 已入库，可离线构建与测试。

## 构建与发布包

```bash
bash tools/build-runtime.sh            # 缺省用 internal/version 的 Version（当前 0.1.0）
bash tools/build-runtime.sh 0.1.1      # 指定语义化版本
```

产物在 `runtime/build/`（已 gitignore，不入库）：六个目标 `koharu-runtime_<version>_<os>_<arch>.zip`（windows / linux / darwin × amd64 / arm64；Windows 目标用 `-H=windowsgui` 不弹控制台）与 `CHECKSUMS.txt`（`sha256sum` 格式）。每个 zip 内含二进制 `koharu-runtime(.exe)`、`LICENSE`、`THIRD_PARTY_NOTICES.md` 与这份 `README.md`。构建参数：`CGO_ENABLED=0 -trimpath -ldflags "-s -w"` + 注入 `Version`。

## 运行

```text
koharu-runtime [--version] [--listen addr] [--log-file path] [--watch-stdin]
```

| 项 | 说明 |
|---|---|
| `--version` | 打印 `koharu-runtime <semver> (<短 hash>, go<版本>)` 后退出；不需要门票 |
| 环境变量 `KOHARU_RUNTIME_TOKEN` | 必填访问门票（每次拉起由插件生成 32 字节随机 hex）；读不到就拒启（退出码 2），不写 stdout |
| 就绪行 | 监听成功后向 stdout 输出唯一一行 `KOHARU_READY {"port":54321,"runtime":"0.1.0","protocol":1}`；其余诊断只走 `--log-file` / stderr |
| `--listen addr` | 内部调试用，缺省 `127.0.0.1:0`（系统分配端口）；只接受回环地址（`127.0.0.1` / `::1`），不暴露进 UI 与配置 |
| `--log-file path` | 写入 1 MiB × 3 份轮转的诊断日志（当前 + `.1` + `.2`）；缺省写 stderr。Godot 插件接线时传入 `EditorPaths.get_data_dir()/koharu/logs/runtime.log`。日志只记生命周期 / 握手 / 请求耗时 / 错误码等元数据，永不记 token、问句、回答、代码片段或会话正文 |
| `--watch-stdin` | 父进程以管道拉起时开启：stdin 到 EOF 即自退（编辑器崩溃兜底）；无头手动运行不要开 |

退出：收到 WS `shutdown` 后中止在飞请求、以 1001 关闭连接、≤1 秒退出；`SIGINT` / `SIGTERM` 同样触发停机。

## 协议（`protocol: 1`）

消息、信封、握手、`dispatch` 字段、8 个错误码与超时 / 取消口径以 `protocol/README.md` 与 `protocol/koharu.schema.json` 为准。本票（#48）底座阶段：`/ws` 的 `hello` / `hello_ok` / `ping` / `pong` / `shutdown` / `dispatch` / `cancel` 与单飞、超时、取消终态都已就位；还没有 opencode 桥，所以真实 `dispatch` 回 `unavailable`（桥接在 `#50` 接入）。每条连接单飞，在飞时再来 `dispatch` 回 `busy{active_id}`；每个 `dispatch` id 恰好一个终态，迟到 / 重复 / 未知 id 忽略并记日志。消息上限 1 MiB（读上限 `1 << 20`，入站超限以 1009 关闭）。保留默认 Origin 校验。

## 测试

```bash
cd runtime && go vet ./... && go test -count=1 ./...
```

`tools/check.sh` 第 5 步会以 `GOFLAGS=-mod=vendor GOTOOLCHAIN=local GOPROXY=off` 离线跑 `go vet` 与 `go test`；缺 Go 或低于 1.26 直接失败。测试只用标准库 + `coder/websocket`，用进程内 loopback、自重新执行假进程、短超时与 `t.TempDir()`，不联网、不写用户目录。

## `koharu-stub`（测试用脚本化进程，不随 Release 分发）

与运行时同一套 `app.Run` / `/ws` 协议，按环境变量回答：

| 环境变量 | 值 | 行为 |
|---|---|---|
| `KOHARU_STUB_MODE` | `explain`（缺省）/ `steps` / `hint` / `error:<code>` / `hang` | 固定五段式 + 3 / 4 拍回答、单拍纯文本、指定错误码、或永不回应 |
| `KOHARU_STUB_DELAY_MS` | 毫秒正整数 | 回答前延迟；延迟期间若客户端 `cancel` 则回 `cancelled`（除非 `KOHARU_STUB_IGNORE_CANCEL=1`） |
| `KOHARU_STUB_IGNORE_CANCEL` | `1` | 延迟期间忽略取消 / 超时，用来测插件侧守卫超时 |

首条在飞未结束时再发 `dispatch` 会自然得到 `busy`（单飞由服务端统一处理）。

## 许可证

`runtime/` 目录适用 Apache License 2.0（见 `runtime/LICENSE`，Copyright 2026 HeiyeHeiyu）；仓库其余内容适用根目录 MIT 许可证。第三方组件声明见 `runtime/THIRD_PARTY_NOTICES.md`。
