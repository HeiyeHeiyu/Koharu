# v1 报错闭环：输入、默认露出与疑惑落点

v1 只捕获编辑器进程内的 error 级脚本/引擎错误（`Logger` + `OS.add_logger`，Godot 4.5+；含脚本解析/编译错误与引擎错误，带文件与行号），不主动接 warning，不捕获运行中游戏的报错（按 Godot 4.7 源码，`EditorDebuggerPlugin._capture()` 收不到内置 `error`/`output` 消息，运行时报错留待将来游戏侧上报通道），也不做手动入口。报错后默认只露第一拍——角落的小春轻动 + 一行极短手写字，完整图示由快捷键展开。「记下这个疑惑」落在用户编辑器数据目录的本地 JSON（`EditorPaths.get_data_dir()/koharu/notes.json`），带项目与锚点上下文，不默认上传，后续升级 SQLite 时按此迁移。

依据：`research/selection-anchor-apis` 分支 `docs/research/selection-anchor-apis.md` §7、§0。
