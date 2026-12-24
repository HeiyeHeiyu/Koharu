# Godot 4.7 开发环境与冒烟配方

> 给在这个仓库干活的 agent 查的参考，不是每次都要读。命令都在仓库根、Git Bash 下执行。

## 引擎与检查命令

- 引擎控制台：`D:/GodotHub/Godot_v4.7-stable_mono_win64/Godot_v4.7-stable_mono_win64_console.exe`（可用 `GODOT=` 覆盖）。
- **每次提交前跑**：`bash tools/check.sh`（约 25 秒）——`--import` → 全部 `.gd` 的 `--check-only` 语法校验 → 静态守卫（`Color("` 字面量红线 + 代码 / 数据里禁止 `mentor` 前缀标识符）→ 全量 GUT 并拦截「静默跳过测试」。`--import` 用隔离的 `APPDATA`（`.godot/check-appdata`）运行，不碰用户真实编辑器设置；只忽略个人手写测试空间 `node_3d/` 下的脚本报错（该目录已 gitignore），其它目录的报错照常失败。
  - 只跑部分：`bash tools/check.sh -gselect=test_koharu_theme`。
  - 已启用的 pre-commit hook（`.githooks/pre-commit`）会自动调它；新克隆要启用一次：`git config core.hooksPath .githooks`。
- 新增/改名带 `class_name` 的脚本后必须先 `--headless --path . --import`，否则其他脚本会报 `Nonexistent function ... in base 'GDScript'`（`tools/check.sh` 已包含这一步）。
- 单独语法检查一个文件：`"$GODOT" --headless --path . --check-only -s <相对路径.gd>`（语法错退出码 1）。
- GUT 9.6.1 已 vendor 在 `addons/gut/`。**不要只信 GUT 的 `All tests passed!`**：测试脚本解析失败或没继承 `GutTest` 时 GUT 只打一条 `Ignoring script` 并照样退出 0（本会话踩过两次），所以走 `tools/check.sh`。

## Godot 4.7 API 坑（本机实测）

- `EditorSettings` / `EditorPaths` 不是全局单例：走 `EditorInterface.get_editor_settings()` / `EditorInterface.get_editor_paths()`；`settings.set_initial_value(name, value, update_current)` 要 3 个参数；自定义设置先 `set_initial_value` + `set_setting` 再 `add_property_info`。
- 插件里被编辑器加载/调用的脚本全部要 `@tool`（包括 `Resource` 子类），否则编辑器里是 placeholder 实例、调方法会报 `Check if the script is in tool mode`。
- `AnimationPlayer.pause()` 会清空 `current_animation`；低帧驱动用 `play(name)` + `speed_scale = 0.0` + 自己 `seek(t, true)`。
- `AnimationPlayer.seek()` 返回 void；`Color` 没有 `desaturated()`（用 `lerp` 到自身亮度灰）；`SubViewport.UPDATE_*` 常量在 `SubViewport` 上；`StyleBoxFlat` 边框宽度是 int（要 1.5px 描边用手绘 polyline）。
- 角色舞台：几何体 `layers` 要与相机 `cull_mask`、灯光 `layers/light_cull_mask` 同层，否则灯光照不到角色；`transparent_bg`、`own_world_3d`、`msaa_3d`、`scaling_3d_mode = BILINEAR`、`Environment.tonemap_mode = LINEAR` 都显式设在 `SubViewport` / `Environment` 上。
- 4.7 保存的 `.tscn` 会在 `[node ...]` 写 `unique_id=...`，为了 4.5 兼容提交前剥掉：`sed -i -E 's/ unique_id=[0-9]+//g' file.tscn`。
- `Logger._log_error` 可能来自其他线程：回调内只加锁入队，不打印、不发信号；主线程 `_process` 里 `drain()`。warning 的 `error_type == 1` 在边界丢弃。一次脚本重载会来两条回调：`GDScript::reload`（`error_type=2`，file/line 指向脚本）和 `load` 包装（`error_type=0`，`modules/gdscript/gdscript_resource_format.cpp:46`）。
- `EditorInterface.get_base_control()` 在无头编辑器里有尺寸（实测 1024×600）；无脚本编辑器打开时 `KoharuScriptLineLocator` 会按设计回退到角落小春旁。
- 临时文件清理：本机安全删除钩子拒绝带盘符绝对路径的 `rm` 参数；先 `cd` 进目录再删相对路径，例如 `(cd "$TEMP" && rm -rf koharu_e2e)`、`(cd "C:/Users/<user>/AppData/Roaming/Godot/app_userdata/Koharu 小春" && rm -f *.png)`。
- **编辑器插件 API 实测坑（#30 踩过）**：
  - `EditorSettings.set_setting(name, value)` 即使不 `add_property_info`，该键也会出现在编辑器设置对话框（`get_property_list` 可见）；要「编辑器设置里不再显示插件条目」就别把设置存 EditorSettings（Koharu 存 `EditorPaths.get_data_dir()/koharu/settings.cfg`）。`EditorSettings.erase(name)` 可移除自定义键并移出属性列表；`remove_shortcut(path)` 可移除 `add_shortcut` 注册。
  - `add_shortcut(path, shortcut)` 的条目出现在「设置 → 快捷键」并按路径首段分组，显示名是 `Shortcut.resource_name`（不持久化，需每次启动回填）；Koharu 现在只把它用于旧版迁移。
  - 编辑器主题预设键是 `interface/theme/color_preset`（`Default` / `Light` / `Solarized (Light)` 等，重启生效，`Light` 会把 `base_color` 变成约 `(0.9, 0.9, 0.9)`）；没有 `interface/theme/preset`。
  - `EditorInterface.get_editor_scale()` 返回编辑器显示缩放（本机 2K 屏默认 **1.5**）；`is_plugin_enabled()` / `set_plugin_enabled()` 参数要用插件路径 `res://addons/<name>/plugin.cfg`，不是插件名。
  - `Control.scale` 缩放自绘文字即使 `oversampling_with_scale = true` 仍发虚（截图对比无差别）；要清晰就在布局/绘制阶段按缩放后的字号与度量重排（见 ADR 0008）。
  - 编辑器里 `Window.popup_centered()` 打开的是独立窗口，根视口截图不含它；截窗口内容用 `window.get_texture().get_image()`。
  - `Input.parse_input_event` 的合成键进不了另一个 subwindow 的 `_input`（如设置窗口录制），且会清掉编辑器原焦点控件（非插件行为）；测录制逻辑直接调面板的 `handle_record_key(event)`。
  - `SpinBox` 会把 `value` 吸附到 `step` 网格（12.5 配 `step=1` 变 13.0）；保留小数用 `step=0.1` + `custom_arrow_step=1.0` + `rounded=false`。
  - `ConfigFile.erase_section_key` 对不存在的键会报错，先 `has_section_key`。
  - 直接在仓库根跑 `--import` 会加载已启用插件并写真实 `%APPDATA%` 编辑器设置（还可能触发插件启动 / 迁移）；`tools/check.sh` 已隔离，手工跑时注意。
- **UI / 树 / 绘制实测坑（#24 踩过）**：
  - `CanvasItem.draw_dashed_line(from, to, color, width=-1.0, dash=2.0, aligned=true, antialiased=false)` 没有 gap 参数；多塞一个 float 当 bool 会在解析/运行时出错，虚线间隔靠 `dash` 与分段实现。
  - `Tree.get_item_area_rect(item, column, button_index=-1)` 返回 Tree 本地坐标矩形，需乘 `tree.get_global_transform()` 再转 base 坐标；先让目标行可见（`tree.scroll_to_item(item, false/true)` 等 2 帧）再取，否则可能得到零矩形。场景树用 `SceneTreeDock` 类名找，文件系统用 `EditorInterface.get_file_system_dock()` / `FileSystemDock`。
  - `EditorInterface.open_scene_from_path(path, set_inherited=false)` 第二参有默认值；`EditorInterface.edit_script(script, line, column, grab_focus)` 的 `line` 是 0-based，定位用 `line - 1` 且传 `grab_focus = false` 才不抢焦点。
  - `SystemFont` / `Font.get_height(font_size)` / `get_string_size(..., font_size)` 可直接算行高与省略宽度；自绘行需要省略号时按字符二分裁短再补内容数据里的省略号（不依赖字体回退）。
  - 静态类型窄化后再判兄弟类会 parse error：`var card := _find(...) as Control` 后再写 `card is Window` 报 `Expression is of type "Control" so it can't be of type "Window"`（`Control` 与 `Window` 是兄弟类）。保留 `Node` 先判 `is Window` / `is Control` 再转 `Control` 使用；`--import` 日志会给出文件行号（#26 探针踩过）。
- **解析 / 锚点 / 脚本编辑器实测坑（#22/#23 踩过）**：
  - `plugin.gd` 成员字段直接声明接口基类类型（如 `var _store: KoharuMemoryStore`）会让 `--check-only` 偶发崩溃；字段用具体实现类型，接口类型只放在函数内局部变量声明里（见 #22 `6febbf1`）。
  - 控件命中遍历 `base_control` 子树时还要跳过隐藏的 `Window`：`Window` 不是 `CanvasItem`，不会被 `CanvasItem.visible` 挡住，隐藏子树（如编辑器隐藏的 `CreateDialog`）的 `get_global_rect()` 仍可能命中。
  - `ResourceLoader.get_resource_type()` 不存在；取资源类型用 `ResourceLoader.load(path).get_class()`。
  - `EditorUndoRedoManager.get_history_undo_redo(id)` 对未创建 id 会打 `ERROR: Condition "!history_map.has(p_idx)"` 并返回 null；全局 id `0` 总是存在，场景历史 id 用 `get_object_history_id(root)`，`INVALID_HISTORY = -99` 要跳过。
  - 检查器：`EditorInspector.get_selected_path()` 只有选中过属性才有值；悬停属性只能从命中的 `EditorProperty` 行沿父链 `get_edited_property()` 取（近似来源）；多选时 `get_edited_object()` 可能是内部 `MultiNodeEdit`（用 `get_class()` 识别，不能强转 Node/Resource）。
  - 脚本编辑器：`EditorInterface.edit_script(...)` 返回 void，单独调用不一定让编辑器可见；实机先 `EditorInterface.set_main_screen_editor("Script")` 等 ~15 帧再 `edit_script` 等 ~30 帧，`get_script_editor().get_current_editor().get_base_editor()` 才是可见 `CodeEdit`。`TextEdit.get_line_column_at_pos(pos)` 返回 `Vector2i(x=列, y=行)`（0-based，与 `get_rect_at_line_column(line, column)` 一致）。

- **子进程与管道（#51 实测）——`OS.execute_with_pipe(path, args, false)`**：
  - 返回 `{"stdio": FileAccess, "stderr": FileAccess, "pid": int}`，`stdio` 不是 `StreamPeer`；非阻塞读 stdout 用 `get_length()`（取当前可用字节数）→ `get_buffer(n)`，不要用阻塞的 `get_line()` / `get_as_text()`。
  - 子进程退出或管道关闭后再调 `get_length()` 会打印引擎 `ERROR: Condition "!PeekNamedPipe(...)"`；每次读前先 `OS.is_process_running(pid)`，退出后不再碰管道；`OS.kill(pid)` 硬杀。
  - 关闭 `stdio`（`FileAccess.close()`）等于给子进程 stdin 发 EOF：`--watch-stdin` 的 runtime 会据此干净退出（#51 停用/退出兜底）；`get_process_exit_code(pid)` 被杀后可能返回 -1，别依赖它判成功。
  - 拉起前先校验目标：不存在的路径或非可执行文件调用 `execute_with_pipe` 会打印引擎 `ERROR: Could not create child process` 并返回空 dict；`KoharuRuntimeHost.is_executable_file` 用文件头（PE `MZ` / ELF / Mach-O）+ 非 Windows 执行位（`FileAccess.get_unix_permissions(path) & 0x49`）预检。
  - **无按子进程传环境的参数**：`OS.set_environment` 是进程全局的，拉起前写入白名单 + token、拉起后恢复原值，但子进程仍会继承编辑器其余环境变量（无法从插件侧剥离；#51 已知限制，见 `koharu_runtime_spawner.gd` 注释）。
  - **`JSON.parse_string` 失败会打印引擎 `ERROR: Parse JSON failed...`**（GUT 日志闸门会拦）：解析入站 / 不可信文本用 `JSON.new().parse(text) == OK`（见 `KoharuBridgeClient.parse_json`）；`FileAccess.get_file_as_string` 读运行时仍持有可能为空/不完整，等进程退出后再读。
  - **`EditorPaths.get_data_dir()`（隔离 `APPDATA` 下）= `%APPDATA%/Godot`**：`koharu/settings.cfg`、`koharu/notes.json`、`koharu/logs/`、托管运行时 `koharu/runtime/<semver>/koharu-runtime(.exe)` 都在这里；`user://` 则是 `Godot/app_userdata/<项目名>/`（GUT 临时输出、截图 PNG 在这里），别把两处混用。

## 配方：无头编辑器实机冒烟（Logger / 快捷键 / 图示生命周期）

不改主仓库，复制到临时目录插一个临时 probe 插件：

1. 用 Python/脚本把仓库复制到 `%TEMP%/koharu_e2e`（排除 `.git`、`.godot`、`.workbuddy`、`tests`、`docs`、`Koharu 小春项目启始文档`、`prototype`、`README.md`、`GLOSSARY.md`、`AGENTS.md`、`LICENSE`、`protocol`、`.gutconfig.json`）。
2. 在副本 `project.godot` 的 `[editor_plugins] enabled` 里追加 `"res://addons/_probe/plugin.cfg"`；新建 `addons/_probe/plugin.cfg` + `plugin.gd`（`@tool extends EditorPlugin`，`_enter_tree` 里 `call_deferred`，用 `await get_tree().create_timer(...)` 等几帧再 `ResourceLoader.load("res://_probe/broken.gd", "", ResourceLoader.CACHE_MODE_IGNORE)` 触发解析错、`push_warning` / `push_error`、`Input.parse_input_event` 发快捷键：`InputEventKey` 同时设 `keycode` 与 `physical_keycode`，发按下+抬起）。
3. 在副本 `addons/koharu/plugin.gd` 的目标函数里加 `print("KOHARU_E2E_...")` 标记（只改副本）。
4. 先 `--headless --path . --import`，再 `--headless --editor --path . --quit-after 450 2>&1 | grep -E "KOHARU_E2E|SCRIPT ERROR"`。`--quit-after` 太小会在定时器跑完前退出（60 帧 ≈ 1 秒），用 400+。
5. 清理：`(cd "$TEMP" && rm -rf koharu_e2e)`。

## 配方：真实编辑器 GUI 验收 / 旧设置迁移 e2e

见 `docs/agents/editor-e2e.md`（临时副本 + 隔离 `APPDATA` + 探针插件、窗口截图、旧 `editor_settings-4.7.tres` 注入配方）。

## 配方：真实渲染截图（深/浅主题观感）

1. 在 `%TEMP%/koharu_probe/shot.gd` 写一个 `extends SceneTree` 脚本：`_initialize()` 里起 coroutine，建 `ColorRect` 底色 + 目标控件（`KoharuCorner` / `KoharuDiagramView`），`await create_timer(...)` 等渲染，然后 `get_root().get_texture().get_image().save_png(ProjectSettings.globalize_path("user://xxx.png"))`，`quit()`。
2. 运行（**不要** `--headless`，走 Vulkan 真渲染）：`"$GODOT" --path . -s "$TEMP/koharu_probe/shot.gd"`。
3. 用 ViewImage 看 `C:/Users/<user>/AppData/Roaming/Godot/app_userdata/Koharu 小春/xxx.png`，核对完删掉 PNG 与 `%TEMP%/koharu_probe`。

## 公共仓库卫生

- 提交作者只用 `HeiyeHeiyu <HeiyeHeiyu@users.noreply.github.com>`；推送公开仓库前看一眼 `git log -1 --format='%an <%ae>'`。
- `.workbuddy/` 不进仓库；本地正式角色包 `character_packs/koharu/` 已 gitignore；个人手写测试空间 `node_3d/` 已 gitignore（保留在工作区，不要删改）；编辑器自动改写的 `project.godot` 不入库。
