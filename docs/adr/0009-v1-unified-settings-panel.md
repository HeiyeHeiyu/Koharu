# v1 插件设置收拢到一个「小春设置」窗口

v1 的设置原本散在编辑器设置（`koharu/character_visible`、`koharu/diagram_theme`、`koharu/cooldown_seconds`）与「快捷键 → koharu」分组两处，入口隐蔽、找起来累。决定：所有插件设置（显示/隐藏小春、图示主题、出场冷却、浮层大小、五个快捷键）集中到一个非模态单页窗口「小春设置」，入口为编辑器菜单「项目 → 工具 → 小春设置…」；该窗口是唯一入口，编辑器设置里不再显示 `koharu/*` 条目与 koharu 快捷键分组。存储放在本机用户数据目录的 `koharu/settings.cfg`（与 `notes.json` 同目录，不进仓库）：实测 `EditorSettings.set_setting` 即使不注册 property info 也会出现在编辑器设置对话框里，所以继续存在 `EditorSettings` 无法满足「编辑器设置里不再显示 koharu 条目」；首次启动时把旧版 `EditorSettings` 里的 `koharu/*` 值与快捷键注册迁移过来，并把旧条目从编辑器设置里清掉。快捷键由面板内录制并写入同一配置。

> 注：v2 #24 起新增的「小本子」快捷键同样由该面板自动列出并录制（存储在 `settings.cfg`，不进入旧版 `EditorSettings` 迁移）。

## Considered Options

- **常驻侧栏 Dock「小春」**：最容易发现，但长期占一块侧栏，与「可忽略的在场」相悖。
- **继续留在编辑器设置里只做分组**：快捷键仍被 Godot 放在独立的「快捷键」标签页，无法真正集中。
