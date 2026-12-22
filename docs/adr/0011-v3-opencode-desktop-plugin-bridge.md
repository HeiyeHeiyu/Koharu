# v3 接入形态：本地运行时 + opencode 桌面端专有插件（B 路线），双通道双协议号

v3 的首个 AI 能力（疑问的自由回答）要复用用户日常打开的 opencode 桌面端会话。桌面端本地服务的口令只在主进程内存（旧版）、直连会碰到「运行时不读密钥、另起 / 改用户服务」的红线，用户也不用命令行。决定：B 为唯一主路线——`Godot 插件 → 本地运行时 → opencode 专有单包插件（server + gui-experimental + RPC）→ opencode 桌面端 ≥ v2.6.0`；A（直读本地服务直连）不投入，只作文档级兜底。运行时在同一个 `127.0.0.1:0` 端口上开两条 WebSocket 路径：Godot 插件走 `/ws`（协议号 `protocol: 1`），opencode 插件作 WS 客户端走 `/bridge`（协议号 `bridge: 1`），两套消息、握手与错误码互不复用版本号。单飞在运行时、超时由运行时计时（默认 60 秒）；学习模式只读（`mode = "learn"`、桥固定 `plan` agent、绝不自动批准、不返 `undoable_actions`）；不做流式 `progress`。

## Considered Options

- **A：运行时直连桌面端本地服务**：旧版口令只在主进程内存、无受支持路径；新版虽可读 `service.json`，但读口令直连触碰密钥红线且进不了桌面端会话列表。
- **命令行 / `opencode run` 子进程**：用户明确不接受黑框与命令行路径，旧 NDJSON 输出前提作废。
- **V1 插件 + 1.18.x 兼容分支**：1.18.x 没有 GUI 扩展面；只维护 ≥ v2.6.0 的一套 V2 插件，旧桌面提示升级，v1 / v2 离线功能照常。
- **桥层 permission deny hook**：难区分 Koharu 发起与用户手动提问，共享会话会误伤；只读靠协议闸、`plan` agent、prompt 声明与不自动批准，残留风险写进 README 与设置。

## Consequences

- opencode 插件装进用户 opencode 配置（用户确认后只合并 `plugins` 一条本地路径）；不写项目 `.opencode/`。
- `gui-experimental`（contract 1.22）是实验性接口，跟 Desktop 2.6.x 回归；插件异常必须隔离，不能拖垮 Desktop 会话。
- `notes.json` 记 `answer` 与 `session` 引用（`notes_file.version` 仍 2），不落盘 prompt、上下文、凭证。
