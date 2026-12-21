# v2 界面手动验收记录

> 对应票 #26「设置、手动验收与 README」；清单口径来自 spec #21 Testing Decisions 的「编辑器内手动验收清单」：overlay 选区框、问句卡输入与快捷条、Enter / Esc、小本子入口与列表、呼吸高亮定位、非模态不抢焦点、深 / 浅主题下的配色、v1 旧记录兼容、提示文案。

- 日期：2026-12-22
- 代码基线：`main` `a3705b7` + #26 测试 / 文档改动（不改运行时行为）
- 环境：Windows、Godot 4.7.stable.mono、Vulkan 真渲染、真实 Godot 编辑器 GUI（2560×1334，编辑器缩放 1.5）
- 方法：临时副本（排除 `.git` / `.godot` / `.workbuddy` / `node_3d`）+ 隔离 `APPDATA` + 临时探针插件；探针在编辑器进程内走真实插件链路（真实快捷键 `Input.parse_input_event`、控件 `_gui_input`、真实 `Logger` 与 `EditorInterface.set_plugin_enabled`），逐张核对编辑器根视口 / 设置窗口截图。深色用默认主题（`interface/theme/color_preset = Default`，`base_color = (0.161, 0.161, 0.161)`）；浅色把同一份 `editor_settings-4.7.tres` 复制到新隔离目录、把 `color_preset` 改成 `Light` 后直接重启编辑器（`base_color = (0.9, 0.9, 0.9)`）。临时副本、隔离 `APPDATA`、探针与截图在验收后删除。
- 自动化兜底：`bash tools/check.sh` → 30 脚本 / 306 测试 / 4197 断言全过；`test_koharu_settings.gd` 与 `test_koharu_settings_panel.gd` 新增两组用例覆盖疑问模式 / 小本子快捷键重绑 → 持久化 → 按键路由（含面板录制与 `changed` 信号）；插件侧即时生效由下方实机探针验证。
- 探针结果：深色 192 / 192 断言通过；浅色 192 / 192 断言通过（`E26 SUMMARY mode=dark pass=192 fail=0` / `mode=light pass=192 fail=0`）。

## 设置：疑问模式与小本子快捷键（`EditorSettings` 口径）

按 ADR 0009，v1 起全部插件设置集中在「项目 → 工具 → 小春设置…」非模态单页窗口，存用户数据目录 `koharu/settings.cfg`；不写回 `EditorSettings`（旧版 `koharu/*` 值与快捷键只在首次启动迁移后清理）。#26 的「把 v2 的快捷键收进 `EditorSettings`」按此口径落地：疑问模式与小本子两条 v2 快捷键与其它动作同一入口录制、同一配置持久化、改完即时生效；默认键位保持 `Ctrl+Alt+K / Q / N / P` 不变（用户 2026-12-22 决定）。

| 项目 | 深色主题 | 浅色主题 | 证据 / 备注 |
|---|---|---|---|
| 设置窗口列出全部 7 条快捷键（含疑问模式 / 小本子）与默认键位 | 通过 | 通过 | 7 个 `Shortcut_*` 按钮；默认 `Ctrl+Alt+K` / `Space` / `R` / `Escape` / `Ctrl+Alt+P` / `Ctrl+Alt+Q` / `Ctrl+Alt+N` |
| 面板内录制疑问模式 → `Ctrl+Alt+W`、小本子 → `Ctrl+Alt+B` | 通过 | 通过 | 按钮即时显示新键位；`settings.cfg` 落盘；新建 `KoharuSettings` 重读仍为新键位；反馈为「已保存快捷键」或内置冲突提示（仍保存） |
| 改键后即时生效 / 旧默认键失效 | 通过 | 通过 | 关闭面板后发送 `Ctrl+Alt+W` 立即出现 overlay；旧 `Ctrl+Alt+Q` 不再触发；`Ctrl+Alt+B` 立即打开小本子、小本子入口 tooltip 同步为新键位、旧 `Ctrl+Alt+N` 不再触发 |
| 设置窗口非模态 | 通过 | 通过 | `exclusive = false`、`transient = true`；（已知视觉限制见 README：浅色主题下窗口外框底色仍为默认暗色） |

## 疑问模式与问句卡

| 项目 | 深色主题 | 浅色主题 | 证据 / 备注 |
|---|---|---|---|
| `Ctrl+Alt+Q` 进入疑问模式：临时全窗口 overlay | 通过 | 通过 | 只在激活期间存在并铺满 base control；`mouse_filter = STOP`、`focus_mode = NONE`，不持有焦点 |
| overlay 选区框外观 | 通过 | 通过 | 拖拽画框：春芽绿焦点角标 + 中性色线框 + 10% 强调色底；深浅两张截图核对清晰可辨、不遮编辑器其它区域 |
| 松手后 overlay 隐藏并移除，弹出非模态问句卡 | 通过 | 通过 | overlay 节点移除；问句卡是 `Control`（非 `Window` / 无 `AcceptDialog` 子节点）、`focus_mode = NONE` |
| 输入框自动聚焦 + 3 个常用问句快捷条 | 通过 | 通过 | 输入框 `has_focus()`；3 条快捷条文案来自 `content/question.json`；点第一条把「这里为什么是灰的？」填入输入框且不抢焦点（快捷条 `focus_mode = NONE`） |
| `Enter` 保存、轻提示、记录写入 | 通过 | 通过 | 真实 Enter 关闭问句卡；底部提示「这个我记下来了，回头一起看。」约 2.6 秒后自动淡出；`notes.json` 记下 `type: question` + 问句 + 自动锚点 + 项目 + UTC 时间；首次写 v2 前生成 `notes.json.bak` 且顶层升级 `version: 2` |
| `Esc` 取消 | 通过 | 通过 | 再次进入疑问模式 → 松手出卡 → Esc 后卡片与 overlay 都移除、记录数不变、不留半条记录 |
| 疑问模式外不监听输入 | 通过 | 通过 | 未进入疑问模式时无 overlay / 问句卡节点；普通鼠标点击编辑器不会打开选区（探针验证） |

## 小本子、呼吸高亮与节拍回放

| 项目 | 深色主题 | 浅色主题 | 证据 / 备注 |
|---|---|---|---|
| `Ctrl+Alt+N` 打开小本子列表 | 通过 | 通过 | 非模态 `Control`（非 `Window`、无 `AcceptDialog` 子节点）；只列当前项目 6 条（刚写的疑问 + 5 条种子，Other 项目记录被过滤）；时间倒序；行 meta 为「记录类型 · 锚点类型 · 时间」；面板与所有按钮 / 行 `focus_mode = NONE` |
| 点击有节拍的记录（记忆锚点 · 脚本） | 通过 | 通过 | 状态「已找到原位置」；摘要「脚本 · res://addons/_probe/sample.gd 第 6 行」；无问句显示「当时没写问句，只记下了这个位置。」；脚本编辑器跳到第 6 行；实线高亮 + 标签「记下的位置 · 脚本」，角标 / 标签矩形有效，`breath_alpha` 30 帧内明显起伏 |
| 只读节拍回放与快捷键 | 通过 | 通过 | 回放图示贴目标展开且避开小本子面板；4 拍、从第 1 拍开始、无「记下这个疑惑」控件（`get_control_rect("note")` 为空）；`Space` 推进到第 2 拍、`R` 回到第 1 拍；`Esc` 先收回收放（小本子保持打开）并显示角落收起句「我在这儿，需要再叫我。 · 已记下 6 条」 |
| 原位置变化（stale）降级 | 通过 | 通过 | 状态标签「原位置已变化」、摘要与问句照常显示、不显示呼吸高亮、不回放（截图核对） |
| 仅 region 记录（partial）与无节拍疑问 | 通过 | 通过 | 状态「只找到附近」；摘要「区域 · 2D 视口」；虚线高亮 + 标签「只找到附近 · 视口」；显示问句、不回放 |
| 无节拍的脚本疑问 | 通过 | 通过 | 状态「已找到原位置」；实线高亮 + 标签「疑问在这里 · 脚本」；显示问句、不回放 |
| v1 旧记录兼容 | 通过 | 通过 | 种子文件为 `version: 1` 且旧记录缺 `type` / `question` / `anchor_type`；读时归一化为 `memory_anchor`；列表显示「记忆锚点 · 报错」；点击后重定位到报错行、高亮标签「记下的位置 · 报错」、以默认便签主题回放保存的 4 拍；两次 `Esc` 先收放再关本子 |
| 非模态不抢焦点 | 通过 | 通过 | 小本子 / 回放 / 高亮子树无 `Window` / `AcceptDialog`，焦点不落入它们；点击后编辑器焦点可能落在脚本编辑器 `CodeEdit`（#24 导航行为，见 README 已知限制），面板与回放自身不持有焦点 |

## 停用清理

| 项目 | 深色主题 | 浅色主题 | 证据 / 备注 |
|---|---|---|---|
| 第一轮（小本子打开 + 高亮 + 回放可见）停用插件 | 通过 | 通过 | `KoharuCorner` / `KoharuNotebookEntry` / `KoharuNotebookPanel` / `KoharuAnchorHighlight` / `KoharuReplayDiagram` / `KoharuQuestionOverlay` / `KoharuQuestionCard` / `KoharuQuestionToast` / `KoharuDiagram` / `KoharuSettingsPanel` 节点全部移除；工具菜单「小春设置…」项移除 |
| 停用后的快捷键与输入监听 | 通过 | 通过 | 再发 `Ctrl+Alt+Q` / `Ctrl+Alt+N` / `Ctrl+Alt+K` 不出现任何小春节点；`push_error` 不触发小春（Logger 已断开）；重新启用后角落与入口重建、菜单项恢复、无残留面板，快捷键恢复可用 |
| 第二轮（疑问模式 overlay 激活中）停用 | 通过 | 通过 | overlay 与全部小春节点移除；重新启用后干净重建，`Esc` 仍可关 overlay |
| 第三轮（设置窗口打开）停用 | 通过 | 通过 | 设置窗口节点移除；重新启用后无设置窗口残留；`settings.cfg` 保留自定义键位（停用不丢设置） |

## 观察与已知限制

- 探针首轮两处 FAIL 都出在断言口径而不是插件：合成快捷键（`Input.parse_input_event`）会清掉编辑器原有焦点，因此「打开 overlay 不抢焦点」改为断言焦点不落入 overlay；`Ctrl+Alt+B` 与编辑器内置快捷键相同时面板提示「注意：与编辑器快捷键…重复」但仍保存（面板既有行为），断言允许保存提示或内置冲突提示。修正后深 / 浅均为 192 / 192。
- 已知视觉限制（已写进 README）：浅色编辑器主题下「小春设置」窗口外框底色仍由 Godot 默认暗色窗口绘制，文字对比度偏低（v1 沿用的窗口实现；不影响设置读写与持久化）。
- 点击小本子记录跳转脚本后，编辑器焦点可能落在脚本编辑器 `CodeEdit`，属 #24 编辑器导航 API 行为；小本子面板 / 回放 / 高亮自身 `focus_mode = NONE`、无子窗口，不持有焦点。
- 环境前提：Windows 全局热键（QQ 锁 `Ctrl+Alt+K` / 截图 `Ctrl+Alt+Q`、微信、网易云音乐 `Ctrl+Alt+P`）会先于编辑器截走真实按键；手动用真实键盘验收前请临时关闭 / 避开冲突全局热键，或在「小春设置」里换键。探针的合成输入绕过系统热键层，测不到这一层。
- 临时副本、隔离 `APPDATA`、探针与截图已清理；未改动 `node_3d/`，未提交 `project.godot`。
