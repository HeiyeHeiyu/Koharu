# v1 报错闭环：输入、默认露出与疑惑落点

v1 只捕获运行时报错（`EditorDebuggerPlugin` 收到的运行中项目的脚本/引擎错误与 `push_error`），不覆盖编辑器静态解析错误，也不做手动入口。报错后默认只露第一拍——角落的小春轻动 + 一行极短手写字，完整图示由快捷键展开。「记下这个疑惑」落在用户编辑器数据目录的本地 JSON（`EditorPaths.get_data_dir()/koharu/notes.json`），带项目与锚点上下文，不默认上传，后续升级 SQLite 时按此迁移。
