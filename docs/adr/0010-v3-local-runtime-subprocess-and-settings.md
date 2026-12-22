# v3 本地运行时：每个编辑器一个子进程、不设端口配置、设置全入小春设置

v3 需要一个本地 Go 运行时把 Godot 插件接到 opencode 桌面端。决定：每个 Godot 编辑器进程拉起一个专属无窗口 runtime 子进程，只绑 `127.0.0.1`、端口由系统分配（`:0`），不设用户端口配置、不做多编辑器共享；启停由小春设置的 `opencode_enabled` 门控（编辑器 `_ready` 即拉起，不懒启动）。正常退出发 WS 停机请求并等 ≤1 秒后硬杀；编辑器崩溃靠父进程看门狗 / stdin EOF 自退；runtime 自己崩按 0.5 / 1 / 2 秒退避重启，60 秒内最多 3 次后停手提示。日志只写用户数据目录的 `koharu/logs/runtime.log`（1 MiB × 3 份，`info`，只记诊断元数据，永不记 prompt / 回答 / 锚点片段 / 会话 / token）。所有新设置沿用 ADR 0009 的口径，只存本机 `koharu/settings.cfg` 的 `[koharu]` 段（`opencode_enabled`、可选 `runtime_path`、`request_timeout_ms`），不进 `EditorSettings`；「端口在 `EditorSettings` 可配」的口径由本 ADR 作废。

## Considered Options

- **全局单例 runtime，多编辑器共享**：多项目互相干扰，一个编辑器崩溃还可能波及其它项目，且要处理端口与队列争抢。
- **端口在编辑器设置里可配**：把进程内细节变成用户负担，冲突排查成本高；系统分配的 `:0` 已够用。
- **懒启动（第一次发问再拉起）**：首问多一轮握手延迟，且 `opencode_enabled` 语义变模糊。
- **退出时顺带关 opencode 桌面端**：越界，桌面端归用户与 opencode 自己管。

## Consequences

- 同机多开编辑器会有多个 runtime 子进程与多份桥发现文件；opencode 插件按 `project_dir` 匹配自己那个。
- 调试用 `--listen` 只在命令行，不暴露进 UI 与配置。
- 停用接入只停进程不删文件；卸载接入删托管 runtime 目录，不动 `settings.cfg` 与 `notes.json`。
