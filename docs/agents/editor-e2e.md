# 真实编辑器 GUI 验收与旧设置迁移 e2e 配方

> 给需要「在真实 Godot 编辑器里跑插件、截真实界面、或验证旧设置迁移」的 agent 查的参考。命令都在仓库根、Git Bash 下执行。临时副本、探针与隔离数据目录都不入库，验收后删掉。

## 基本骨架：临时副本 + 隔离 `APPDATA` + 探针插件

1. 用 Python 把仓库复制到 `%TEMP%/koharu_gui`，排除 `.git`、`.godot`、`.workbuddy`、`node_3d`（别把用户的手写测试空间带进去）。
2. 在副本 `project.godot` 的 `[editor_plugins] enabled` 里加上 `"res://addons/_probe/plugin.cfg"`；新建 `addons/_probe/plugin.cfg`（`name="Probe"`、`script="plugin.gd"`）与 `plugin.gd`：
   ```gdscript
   @tool
   extends EditorPlugin

   var _ran := false

   func _enter_tree() -> void:
       if _ran:
           return
       _ran = true
       call_deferred("_run")

   func _wait(frames: int) -> void:
       for i in frames:
           await get_tree().process_frame

   func _base() -> Control:
       return EditorInterface.get_base_control()

   func _run() -> void:
       await _wait(90)   # 等编辑器启动与插件 _enter_tree 完成
       # ... 断言、发键、截图 ...
       get_tree().quit(0)
   ```
3. 所有命令都带 `APPDATA="$TEMP/koharu_appdata"`（Linux 再加 `XDG_DATA_HOME="$TEMP/koharu_appdata"`），先清空该目录再 `--headless --path . --import`。
4. 真实 GUI 跑（**不要** `--headless`，走 Vulkan 真渲染）：`APPDATA=... timeout 150 "$GODOT" --editor --path . --quit-after 5000 2>&1 | grep -E "标记前缀|SCRIPT ERROR"`；`--quit-after` 用大一点（探针自己 `quit(0)`）。
5. 探针输出统一加前缀（如 `E30 ...`）便于 grep；截图存 `user://`（隔离目录下 `Godot/app_userdata/<项目名>/`），用 ViewImage 核对后清理 `(cd "$TEMP" && rm -rf koharu_gui koharu_appdata koharu_probe)`。

## 常用操作与坑

- **发快捷键**：`InputEventKey` 同时设 `keycode` 与 `physical_keycode`，按下 + 抬起各发一次，中间 `await _wait(2)`；`Input.parse_input_event` 走根视口，窗口（`Window.popup_centered`）内的控件 `_input` 收不到合成键——测面板录制逻辑直接调它的 `handle_record_key(event)`；合成键会清掉编辑器原焦点控件，属正常现象。
- **真实按键 vs 合成输入**：`Input.parse_input_event` 绕过 Windows 系统级全局热键；QQ（如锁 `Ctrl+Alt+K` / 截图 `Ctrl+Alt+Q`）、微信、网易云（暂停 `Ctrl+Alt+P`）等全局热键会先于编辑器截走按键。手动验收真实按键前先临时关闭 / 改掉冲突的全局热键，或把该项记为环境前提；合成键探针测不到这一层。
- **找插件实例**：`base.get_tree().root.find_children("*", "", true, false)` 里找 `has_method("_open_settings_panel")` 的节点，可直接调插件方法（如打开设置窗口）。检查工具菜单项：遍历 `find_children("*", "PopupMenu", true, false)` 找文本 `"小春设置…"`。
- **截图**：编辑器根视口 `get_viewport().get_texture().get_image()`（2560×1334，含角落角色与图示）；设置窗口是独立 `Window`，用 `panel.get_texture().get_image()` 截（尺寸 = 窗口大小）。按 `base.size` 坐标裁剪局部图（本机 scale=1.0）。
- **插件启停**：`EditorInterface.set_plugin_enabled("res://addons/koharu/plugin.cfg", false/true)`（用插件路径，不是插件名）；停用后等 15 帧、启用后等 30 帧再断言节点。
- **触发报错**：`push_error('Identifier "Pot" not declared in the current scope.')`；解析错用 `ResourceLoader.load("res://addons/_probe/broken.gd", "", ResourceLoader.CACHE_MODE_IGNORE)`（文件内容 `func _ready(:`，不同文件 / 不同行号 = 不同出场预算键）。
- **显示缩放**：本机 2K 屏隔离默认 `EditorInterface.get_editor_scale()` 返回 **1.5**；浅色主题把 `interface/theme/color_preset` 设为 `"Light"` 后重启编辑器（`base_color` 变约 `(0.9,0.9,0.9)`）。

## 探针：脚本编辑器 / 检查器属性行 / 场景树 / 文件系统 / 视口（#23 实测）

- **脚本行**：`EditorInterface.set_main_screen_editor("Script")` → 等 ~15 帧 → `EditorInterface.edit_script(load("res://x.gd") as Script, line, column, true)`（返回 void）→ 等 ~30 帧；`get_script_editor().get_current_editor().get_base_editor()` 应为 `is_visible_in_tree()` 且 `size > 0` 的 `TextEdit/CodeEdit`。选点用 `te.get_rect_at_line_column(line_idx, col_idx)`（0-based）取局部矩形中心，转全局 `te.get_global_transform() * local`，再转 base 局部 `base.get_global_transform().affine_inverse() * global`；`get_line_column_at_pos(Vector2i(local), true, true)` 返回 `Vector2i(x=列, y=行)`。
- **检查器属性行**：`EditorInterface.edit_node(node)` → 等 ~15 帧；`EditorInterface.get_inspector().find_children("*", "EditorProperty", true, false)` 里取 `is_visible_in_tree()`、`get_global_rect().size.y >= 8` 且 `get_edited_property()` 非空的行，用行中心点作选区；`get_selected_path()` 未点选时为空，属性路径靠命中控件沿父链取 `get_edited_property()`（近似 → `property.hovered: true`）。
- **场景树 / 文件系统 / 视口**：`SceneTreeDock` 是类名（节点名可能叫 `Scene`），用 `find_children("*", "SceneTreeDock", true, false)`；选中节点用 `EditorInterface.get_selection()` 的 `clear()`（先 `has_method("clear")`）+ `add_node(node)`；文件资源用 `EditorInterface.select_file("res://data.tres")` 后看 `get_selected_paths()`；视口点可在 `get_editor_main_screen().get_global_rect()` 内用 `KoharuQuestionRegion.snapshot_at(base, global_point, [])` 扫出 `viewport_2d/3d` 再拖。
- **写临时 `.gd` / 探针脚本**：统一用 Write 工具直接落盘；需要脚本拼内容时用 `chr(10).join([...])`。Bash heredoc + Python 字符串里的 `\n` / `\t`（连双引号字符串也一样）会被转成字面量 `/n` `/t`，导致 `Parse Error: Expected statement, found "/"`。
- 探针断言统一打 `E23 PASS/FAIL` 前缀并在末尾打汇总行，从 `stdout+stderr` grep；结束后清理 `%TEMP%/koharu_verify*` 与临时 `_appdata`。

## 旧版 `EditorSettings` 迁移的种子配方

`--import` 会加载插件并可能提前触发迁移；`get_tree().quit()` 也不一定把 `add_shortcut` 落盘。最稳的写法：

1. 副本里先**只启用探针插件**（不启用 koharu），`--import` 后正常退出（`--quit-after 200`，探针只等待不 `quit`）生成 `%TEMP%/koharu_appdata/Godot/editor_settings-4.7.tres`。
2. 用 Python 直接改这个 tres：
   - 在 `shortcuts = [{` 前插入旧键：`koharu/character_visible = true`、`koharu/diagram_theme = 1`、`koharu/cooldown_seconds = 12.5`、`koharu/overlay_size = 1`；
   - 在 `[resource]` 前插入 `[sub_resource type="InputEventKey" id="InputEventKey_koharuj"]`（`keycode = 74`、`physical_keycode = 74`、`ctrl_pressed = true`、`alt_pressed = true`）；
   - 在 `shortcuts` 数组追加 `{ "name": "koharu/toggle_diagram", "shortcuts": [SubResource("InputEventKey_koharuj")] }`。
3. 删掉 `%TEMP%/koharu_appdata/Godot/koharu/settings.cfg`（若有），把 koharu 加回 `[editor_plugins] enabled`，**不要再跑 `--import`**，直接启动编辑器跑验证探针。
4. 断言：`settings.cfg` 出现迁移值（theme=1 / cooldown=12.5 / overlay=1 / shortcuts.toggle=J），`EditorSettings` 的 `has_setting("koharu/*")` 为 false、`get_property_list()` 与 `get_shortcut_list()` 里 koharu 计数为 0，面板显示对应状态。

## 实测补充（#24 小本子 / 重定位 / 高亮 e2e）

- **副本重导入**：把仓库复制到临时副本并改动探针后，只要新增了带 `class_name` 的脚本（如 #24 的 `KoharuPathUtil`），先在副本用隔离 `APPDATA` 跑 `--headless --path . --import` 刷新类缓存，再启动真实 GUI；否则 `plugin.gd` 里引用新类会失败。
- **复验前同步改动**：临时副本是快照；审查修复等改完 `addons/koharu` 后，复验前把改动的插件目录重新同步进副本并再跑一次 `--headless --path . --import`，否则实机仍运行旧插件脚本。
- **探针造数据**：启动后直接 `KoharuNotesStore.new(EditorInterface.get_editor_paths().get_data_dir()).save(records)` 写测试记录即可（插件每次打开列表都重新 `list_by_project` 读盘）。测 v1 旧记录就故意省掉 `type` / `question` / `anchor_type`；测陈旧就写错误 `line_text_hash`。不用猜 `%APPDATA%/Godot/app_userdata/<项目名>/koharu/notes.json` 路径。
- **驱动交互**：打开小本子用真实快捷键 `Ctrl+Alt+N`（`Input.parse_input_event`，keycode + physical_keycode，按下/抬起各一次 + 等几帧）；点行用 `row.call("_gui_input", InputEventMouseButton)` 左键；自绘控件没有公共 getter 时，探针可 `row.get("_title")` / `highlight.get("_label_text")` 读副本内部值做断言（只限临时探针，不入库）。
- **浅色主题种子**：先跑一遍深色生成的隔离 `APPDATA/Godot/editor_settings-4.7.tres`，复制到新的隔离 `APPDATA`（如 `koharu_e2e_light_appdata`），把 `interface/theme/color_preset = "Default"` 改成 `"Light"` 后直接重启编辑器；`base_color` 会在启动时变浅，截图核对浅色面板 / 标签 / 高亮。
- **截图裁剪**：整屏 2560×1334 直接缩看不足以核对小字时可 `ffmpeg -y -i shot.png -vf "crop=w:h:x:y" crop.png` 裁出面板 / 角落 / 高亮局部再用 ViewImage 看；核对完删裁剪图。
- **已知偶发**：Godot 4.7 真实编辑器偶发 Rust accesskit panic（`TreeUpdate includes duplicate child`）直接退出进程，与插件代码无关；日志确认是 panic 后重跑一次即可，不要据此改业务代码。

## 实测补充（#25 节拍回放只读 e2e）

- **焦点断言口径**：点击小本子记录后 `KoharuNotebookLocator` 切脚本主屏 + `edit_script(..., grab_focus=false)` 可能把编辑器焦点落到 `CodeEdit`（#24 导航行为）；断言“不抢焦点”应查「面板 / 回放子树不持有焦点（`is_ancestor_of`）+ 控件 `_gui_input` 点击后焦点不变」，不要直接比较点击前后的 `gui_get_focus_owner()`（否则会误报 FAIL）。
- **只读不变断言**：回放前后用 `FileAccess.get_file_as_string(KoharuNotesStore.notes_path_for(data_dir))` 字节相等 + `store.load().size()` 断言 `notes.json` 未被写回。

## 实测补充（#26 设置改键与 v2 验收探针）

- **纯 ASCII 探针**：在临时副本插纯 ASCII 探针插件；预期文案用 `KoharuQuestionCopy.new()` / `KoharuNotebookCopy.new()` / `KoharuSettings.new(data_dir).copy(...)` / `KoharuErrorClassifier` 读取，不要硬编码中文——既免手抄，也能用「探针文件无任何非 ASCII 字符」的扫描及时发现串码。探针较大时分批写入并先跑 `--headless --import`，解析错会直接出现在 import 日志。
- **合成快捷键与焦点**：`Input.parse_input_event` 发快捷键会清掉编辑器原焦点持有者；断言「overlay / 面板不抢焦点」用操作后「焦点不落入 overlay / 面板子树 + `focus_mode = NONE`」，不要比较操作前后 `gui_get_focus_owner()` 相等（#26 首轮误报 FAIL）。点击小本子记录后的脚本焦点沿用 #25 口径。
- **内置快捷键冲突反馈**：面板录制到与 Godot 内置重复的组合键（如 `Ctrl+Alt+B`）仍保存新键位，但反馈是「注意：与编辑器快捷键…重复」而不是「已保存快捷键」；断言接受两种反馈，持久化与路由另断言。
- **浅色主题设置窗口**：用 `window.get_texture().get_image()` 单独截窗口；浅色种子只改编辑器主主题，自定义 `KoharuSettingsPanel` 的外框底色仍按 Godot 默认暗色绘制（给 `Window.theme` 或根节点 `root.theme` 设 editor theme 不会改变外框），此项已列 README 已知限制，别为它改代码或反复重试配色。窗口内按钮 / 文案仍跟随 editor theme。
- **首轮 FAIL 先分口径**：#26 首轮 `FAIL`（焦点断言、内置冲突提示）都是探针口径不是插件缺陷；修探针在干净隔离 `APPDATA` 复跑出 192/192 后再判回归，并保留首轮失败说明在验收记录里。

## 实测补充（#51 进程托管 / 运行时 e2e）

- **数据目录与 `user://` 分开**：隔离 `APPDATA` 下 `EditorInterface.get_editor_paths().get_data_dir()` 是 `%APPDATA%/Godot`——`koharu/settings.cfg`、`koharu/notes.json`、`koharu/logs/runtime.log` 与托管运行时 fixture `koharu/runtime/<semver>/koharu-runtime(.exe)` 都在这里；`user://` 文件（GUT 临时输出、探针保存的截图 PNG）在 `%APPDATA%/Godot/app_userdata/Koharu 小春/`。fixture 放错层会表现为「未安装运行时」。
- **托管 fixture 用真构建**：从 `runtime/` 构建 `koharu-runtime.exe`（加 `-H=windowsgui` 也照常被 `execute_with_pipe` 拉起并输出 stdout 就绪行）放到上述托管路径；假 runtime fixture 也要带合法可执行文件头（PE / ELF / Mach-O），#51 起托管副本会做文件头与 Unix 执行位预检。
- **探针入口加环境变量门控**（如 `KOHARU_E51_RUN=1` 才执行断言）：否则 `--headless --import` 也会加载探针并进入帧等待 / `quit()`，干扰导入；真实 GUI 运行再开门控。探针内可读 `plugin.get("_runtime_host")` / `_config` 等内部引用做状态断言（仅限临时探针，不入库）。
- **等待按条件轮询**：真实编辑器未聚焦时帧率可能很低，固定 600 帧的循环能拖到 40 秒以上；用「条件 `await` + 短上限（如 240 帧）+ 失败快速汇总 `quit(1)`」，整体 `timeout` 留余量。
- **运行日志断言放停用后**：Go 运行时仍持有 `runtime.log` 时，Godot `FileAccess.get_file_as_string()` 可能读到空 / 滞后内容；等取消接入、子进程退出后再读日志校验 `event=ready` / `event=handshake_ok` / `event=stop` 与「token 不落日志」。

## 不写进自动化测试的部分

SubViewport 透明背景、光照融合、自绘像素外观、真实焦点 / 鼠标穿透、设置窗口布局——靠上面的真实编辑器截图核对；GUT 只测行为与布局查询。
