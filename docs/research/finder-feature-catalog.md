# Godot 编辑器功能目录：权威来源、许可与版本差异（票 #63）

- 日期：2026-12-25
- 范围：Godot 4.5-stable / 4.6-stable / 4.7-stable；面向 map #61「找功能」首版目录（名称、用途、别名、入口位置、怎么用）
- 环境：Godot 4.7-stable 控制台 `D:/GodotHub/Godot_v4.7-stable_mono_win64/Godot_v4.7-stable_mono_win64_console.exe`；本地源码 `D:/GodotHub/godot-src-4.7`（tag `4.7-stable`，commit `5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88`）

证据标记：

- 【源码】对照 tag 源码核实（给文件路径与行号；未写 tag 时均为 4.7-stable）
- 【实测】本机 4.7-stable 无头编辑器探针实测，或仓库既有实测（`docs/agents/godot-env.md`）
- 【文档】官方 4.7 文档 / 类参考（`https://docs.godotengine.org/en/4.7/`）
- 【推断】由源码结构推断，未做 GUI 截图逐项核对
- 【待 #62】依赖并行票 #62「Godot 编辑器功能入口定位与界面导航 API 边界」证实

## 结论先行

1. **能自动生成的是「键与默认值」，不是「用途与讲解」**：命令 key、快捷键路径与默认绑定、停靠面板名、编辑器设置键、项目设置键都能从 4.7 源码稳定抽取；一句话用途、中文口语别名、怎么用与注意点必须人工整理。
2. **命令面板与快捷键不是同一张表**：本机 4.7 运行时快捷键共 514 个路径、344 个带默认绑定；但进入命令面板的只有用 `ED_SHORTCUT_AND_COMMAND` / `ED_SHORTCUT_ARRAY_AND_COMMAND` 注册的命令。4.7 源码抽出 75 个命令 key，另有两处 `add_command`（其中一处按编辑器脚本动态注册）。
3. **命令面板没有公开枚举 API**：4.7 的 `EditorCommandPalette` 只绑定 `add_command` / `remove_command`（`editor/settings/editor_command_palette.cpp:156-159`）；本机探针 `has_method("get_actions_list") == false`。命令清单只能从源码抽取，或另做真实 GUI 抓取。
4. **入口路径可以声明式表达**：`菜单层级 / 命令 key / 停靠或底部面板名 / 编辑器设置键 / 项目设置键 / 主屏名 / 默认快捷键` 足以说清「在哪」。但 4.7 `EditorInterface` 公开方法里没有「打开编辑器设置到某页」「打开项目设置」「打开某个停靠面板」「弹出命令面板」的方法（只有 `set_main_screen_editor` 等，见第 4 节）；所有「打开界面」动作统一标【待 #62】。
5. **大量高频功能只能指路、不能代执行**：新建 / 打开 / 保存 / 关闭场景、运行、导出、退出会执行功能本身；2D/3D 视口工具、场景树 / 文件系统右键操作、检查器改属性、打关键帧依赖焦点、选中对象或右键菜单。目录要为它们单列 `guide_only` 与原因，不生成导航步骤。
6. **许可清楚且义务轻**：Godot 源码是 MIT（`LICENSE.txt`）；编辑器中文文案来自 `editor/translations/editor/zh_Hans.po`，PO 头部写明与源码同许可；4.7 文档页脚为 CC BY 3.0。建议仓库放一份 Godot 第三方声明（仿现有 `runtime/THIRD_PARTY_NOTICES.md`），目录每条带 `sources`。
7. **4.5 → 4.6 → 4.7 的差异集中在三处**：4.6 引入 `EditorDock` 统一停靠系统、把底部面板改称 Dock、新增 Signals / Groups 面板、移除 Node 面板，并改动部分命令名与快捷键；4.7 重排 40 多个 `interface/editor/*` 设置键并保留兼容别名，新增 `Reload Current Project` 命令与 `GDExtension` 项目设置页签。目录应按「稳定 id + 版本覆盖表」建模，不拿显示名或键名当身份。
8. **文档必须钉版本**：2026-12-25 访问 `https://docs.godotengine.org/en/stable/` 已是 **Godot Engine 4.8 documentation**；4.7 文档在 `/en/4.7/`，4.5 / 4.6 也有 `/en/4.5/`、`/en/4.6/`。目录来源字段不要写 `stable` 链接。

## 1. 官方来源盘点

### 1.1 总表：各来源能产出什么

| 来源 | 4.7 位置与规模（核实） | 可直接生成的字段 | 需人工整理 / 局限 | 许可 |
| --- | --- | --- | --- | --- |
| 主菜单 | `editor/editor_node.cpp` 的 `_build_file_menu` / `_build_project_menu` / `_build_settings_menu` / `_build_help_menu`（8001-8182）；Debug 菜单在 `editor/debugger/debugger_editor_plugin.cpp:64-100` | 菜单层级、英文菜单名、命令 key、快捷键、分隔与子菜单 | C++ 命令式构建，没有导出的菜单清单；有平台条件（macOS 应用菜单、Android / Web 隐藏项）与动态项（Open Recent、已保存布局）；用途需人工 | MIT |
| 命令面板命令 | 75 个 `ED_SHORTCUT_AND_COMMAND` / `ED_SHORTCUT_ARRAY_AND_COMMAND` 注册键（都在 `editor/` 下，44 个在 `editor_node.cpp`）；另 2 处 `add_command` | 命令 key、命令面板显示名、快捷键文本、分组（key 首段） | 4.7 `EditorCommandPalette` 无公开枚举 API；命令显示名可与菜单名不同（`editor/project_settings` 面板显示 "Project Settings"，菜单是 "Project Settings..."）；`editor/script/editor_script_plugin.cpp:60` 的动态命令抓不到 | MIT |
| 快捷键 | `ED_SHORTCUT*` 调用点；4.7 静态抽出 301 个 `ED_SHORTCUT` 定义（4.5 为 277、4.6 为 286）；运行时 514 个路径、344 个带绑定 | 快捷键路径、默认键、显示名、是否为命令面板命令 | 默认键随平台不同（`ED_SHORTCUT_OVERRIDE`，macOS 覆盖较多）；运行时含 `editor/` 之外模块与内置 action；静态抽取会漏多行宏与动态注册 | MIT |
| 停靠 / 底部面板 | `editor/docks/editor_dock.*`、各面板的 `set_name` + `set_dock_shortcut` + `set_default_slot`；`editor/docks/editor_dock_manager.cpp:198-236` 生成 Editor Docks 菜单 | 面板英文名、面板命令 key、默认快捷键、默认停靠槽位 | 何时可用（需选中节点 / 资源 / 插件启用）由各面板 C++ 逻辑决定；部分专名不译（AnimationTree、TileMap、SpriteFrames 等） | MIT |
| 编辑器设置 | `editor/settings/editor_settings.cpp:403` `_load_defaults`；正则抽出 422 个字面量键；本机 4.7 `get_property_list()` 中带 `/` 的属性 506 项 | 设置键、类型、枚举选项、默认值、是否需重启（`PROPERTY_USAGE_RESTART_IF_CHANGED`） | 设置对话框只有一个 `General` 页签，用分区检查器按属性路径前两段建树（`editor/inspector/editor_sectioned_inspector.cpp:269-298`），没有稳定页签清单；属性显示名自动生成，中文标签需核对；4.7 有 40 多个键被重命名 | MIT |
| 项目设置 | `editor/settings/project_settings_editor.cpp:713-874` 页签；键定义在 `core/config/project_settings.cpp`、`main/main.cpp`、各服务器文件与 `doc/classes/ProjectSettings.xml` | 页签结构、项目设置键、默认值、枚举 | 键总量大；页签与键的对应要人工归纳（General 按分组，其他是独立页签）；4.7 新增 GDExtension 页签 | MIT |
| 翻译文案 | `editor/translations/editor/zh_Hans.po`（39 个语言 PO） | 官方简体中文 UI 名称（如 `Editor Settings` 编辑器设置、`Editor Docks` 编辑器面板、`Inspector` 检查器、`Command Palette...` 命令面板） | 不能当完整同义词库（缺词、专名不译）；口语别名需人工补 | PO 头部写明与 Godot 源码同许可（MIT），版权归贡献者 |
| 官方文档 | 4.7 页面：`tutorials/editor/{customizing_editor, inspector_dock, project_settings, script_editor, game_embedding, external_editor, managing_editor_features}.html`；`tutorials/scripting/debug/{debugger_panel, output_panel, the_profiler}.html`；类参考 `EditorInterface`、`EditorSettings`、`EditorCommandPalette`、`EditorDock`、`EditorPlugin` | 概念、操作路径、注意事项（文档明确写 `Editor > Editor Docks > Inspector`、`Project > Project Settings` 等） | 4.7 没有独立的命令面板或默认快捷键教程页；部分细节滞后于源码（设置键重排、Globals 内层页签） | 文档站 CC BY 3.0；`doc/classes/*.xml` 在源码仓内，MIT |
| 版本差异 | tag `4.5-stable` `876b290332ec6f2e6d173d08162a02aa7e6ca46d`、`4.6-stable` `89cea143987d564363e15d207438530651d943ac`、`4.7-stable` `5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88` | 增删改的命令 key、命令名、快捷键绑定、设置键、页签 | 本轮用脚本按行抽取对比，未逐文件人工 diff；多行宏可能漏计 | MIT |

### 1.2 主菜单（4.7 核实）

- 顶层菜单名：`Scene`（`editor_node.cpp:9040`）、`Project`（9044）、`Debug`（9048）、`Editor`（9052，变量名 `settings_menu`）、`Help`（9056）；macOS 另有系统应用菜单，把 `Editor Settings` 放进应用菜单（8105-8107）。
- `Scene` 菜单（`_build_file_menu`，8001-8054）：New Scene、New Inherited Scene...、Open Scene...、Reopen Closed Scene、Open Recent（子菜单）、Save Scene、Save Scene As...、Save All Scenes、Quick Open...、Quick Open Scene...、Quick Open Script...、Export As...（子菜单）、Undo、Redo、Reload Saved Scene、Close Scene、Close All Scenes（4.6 新增）、Quit。
- `Project` 菜单（`_build_project_menu`，8056-8096）：Project Settings...、Find in Files...、Version Control（子菜单）、Export...、Pack Project as ZIP...、Install Android Build Template...、Open User Data Folder（非 Android）、Tools（子菜单：Orphan Resource Explorer...、Engine Compilation Configuration Editor...、Upgrade Project Files...）、Reload Current Project（4.7 新增）、Quit to Project List。
- `Editor` 菜单（`_build_settings_menu`，8098-8148）：Editor Settings...、Command Palette...、Editor Docks（子菜单，来自 `editor_dock_manager->get_docks_menu()`）、Editor Layout（子菜单）、Take Screenshot、Toggle Fullscreen、打开编辑器数据 / 设置目录（按平台）、Manage Editor Features...、Manage Export Templates...、Configure FBX Importer...（非 Android / Web）。
- `Debug` 菜单（`editor/debugger/debugger_editor_plugin.cpp:64-100`）：Deploy with Remote Debug、Small Deploy with Network Filesystem、Visible Collision Shapes、Visible Paths、Visible Navigation、Visible Avoidance、Debug CanvasItem Redraws、Synchronize Scene Changes、Synchronize Script Changes、Keep Debug Server Open、Customize Run Instances...。
- `Help` 菜单（8149-8182）：Search Help...、Online Documentation、Forum、Community、Copy System Info、Report a Bug、Suggest a Feature、Send Docs Feedback、About Godot...、Support Godot Development。
- 不在菜单里的高频入口：主编辑器右上角运行栏（Run Project / Run Current Scene / Run Specific Scene / Pause / Stop / Movie Maker，`editor/run/editor_run_bar.cpp`）、主编辑器右上角专注模式按钮（`editor_node.cpp:8851-8860`）、顶部主屏按钮。

### 1.3 命令面板与快捷键（4.7 核实）

- 机制：`ED_SHORTCUT_AND_COMMAND(path, name, key, command_name)` 与 `ED_SHORTCUT_ARRAY_AND_COMMAND` 先创建快捷键，再调用 `EditorCommandPalette::add_shortcut_command` 注册命令（`editor/settings/editor_command_palette.cpp:289-297, 358-376`）。快捷键路径作命令唯一 key；`command_name` 可覆盖命令面板显示名（为空则用 `name`）。
- 4.7 静态抽取：75 个命令 key，前缀分布 `editor/` 48、`bottom_panels/` 15、`docks/` 8、`script_text_editor/` 2、`script_editor/` 1、`shader_editor/` 1；其中 44 个来自 `editor_node.cpp`。另有 2 处直接 `add_command`：`editor/script/editor_script_plugin.cpp:60`（遍历编辑器脚本命令，运行期动态注册）与 `editor/translations/localization_editor.cpp:920`（Generate Translation Template，键 `editor/template_generator/generate`）。
- 4.7 本机探针：`EditorSettings.get_shortcut_list()` 返回 514 个路径，其中 344 个有默认绑定。样例：`editor/new_scene`=Ctrl+N、`editor/command_palette`=Ctrl+Shift+P、`editor/editor_settings`=None（Windows 默认无键；源码 macOS 覆盖为 Cmd+,）、`editor/project_settings`=None、`editor/run_project`=F5、`editor/quick_open`=Alt+Shift+O、`docks/open_filesystem`=Alt+F、`docks/open_scene`=None、`bottom_panels/toggle_output_bottom_panel`=Alt+O、`bottom_panels/toggle_debugger_bottom_panel`=Alt+D、`editor/editor_2d/3d/script`=Ctrl+F1/F2/F3、`editor/distraction_free_mode`=Ctrl+Shift+F11、`editor/toggle_last_opened_bottom_panel`=Ctrl+J。
- 快捷键页签分组：`Editor Settings > Shortcuts` 按快捷键路径首段分组，另设 Common（内置 action）区（`editor/settings/editor_settings_dialog.cpp:595-707`）。
- 注意：`editor/command_palette` 用 `ED_SHORTCUT` 而非 `AND_COMMAND` 注册（`editor_node.cpp:8978`），所以「打开命令面板」本身不出现在命令面板列表里；`editor/editor_settings`、`editor/project_settings`、`editor/export` 是命令面板命令，而 `layout/save`、`layout/delete`、`layout/default`、`ui_undo`、`ui_redo` 等只是快捷键 / 菜单快捷键。

### 1.4 停靠面板与底部面板（4.7 核实）

- 4.7 所有侧边停靠与底部面板都继承 `EditorDock`（4.6 引入；`doc/classes/EditorDock.xml` 在 4.5 不存在，4.6 起存在）。每块面板在构造处设置 `set_name`（显示名）、`set_dock_shortcut(ED_SHORTCUT_AND_COMMAND(...))`（同时成为命令面板命令）、`set_default_slot`（默认槽位）。
- `Editor > Editor Docks` 子菜单动态列出全部 dock；有快捷键的项复用该 dock 的快捷键，文字取 `get_display_title()`（`editor/docks/editor_dock_manager.cpp:198-236`）。
- 默认布局（`editor_node.cpp:9202-9225`；槽位枚举见 `editor/docks/editor_dock.h:52-65`）：`dock_3`（LEFT_UR）= Scene + Import；`dock_4`（LEFT_BR）= FileSystem + History；`dock_5`（RIGHT_UL）= Inspector + Signals + Groups；底部默认槽为 `DOCK_SLOT_BOTTOM`。Version Control 的 Commit dock 默认在 RIGHT_UL、初始隐藏（`version_control_editor_plugin.cpp:1215-1219`）。
- 底部 dock 一览（均 `set_default_slot(DOCK_SLOT_BOTTOM)`）：Output（`editor_log.cpp:488-491`）、Debugger（`editor_debugger_node.cpp:70-74`）、Animation（`animation_player_editor_plugin.cpp:2077-2080`）、AnimationTree（`animation_tree_editor_plugin.cpp:517-520`）、Audio（`editor_audio_buses.cpp:1522-1525`）、TileMap（`tile_map_layer_editor.cpp:4515-4518`）、TileSet（`tile_set_editor.cpp:827-830`）、Polygon（`polygon_2d_editor_plugin.cpp:1344-1347`）、Theme（`theme_editor_plugin.cpp:3985-3988`）、Shader Editor（`shader_editor_plugin.cpp:866-869`）、ShaderFile（`shader_file_editor_plugin.cpp:248-251`）、ResourcePreloader（`resource_preloader_editor_plugin.cpp:366-369`）、SpriteFrames（`sprite_frames_editor_plugin.cpp:2161-2164`）、Search Results（`find_in_files.cpp:1485-1488`）、Version Control（`version_control_editor_plugin.cpp:1558-1561`）；另有 MeshLibrary 等插件面板。
- Debugger 内置页签（`editor/debugger/script_editor_debugger.cpp`）：Stack Trace（2123）、Errors（2281）、Evaluator（2345）、Profiler（2352）、Visual Profiler（2360）、Video RAM（2423）、Misc（2455）；运行期还可能出现对象 / 性能分析、多人游戏、Game View 等插件页签（`modules/objectdb_profiler`、`modules/multiplayer`、`editor/run/game_view_plugin.cpp:1754` 注册 `EditorDebuggerPlugin`）。

### 1.5 编辑器设置（4.7 核实）

- 设置对话框只有两个顶层页签：`General` 与 `Shortcuts`（`editor_settings_dialog.cpp:976, 1044`；4.5 / 4.6 同结构，各自源码 889 / 951 与 939 / 1005 行）。`General` 顶部有筛选框和 `Advanced Settings` 开关（989）；属性树由 `SectionedInspector` 生成：按属性路径前两段建两层层级（例如 `interface/editor/...` 都落在 `Interface > Editor`），属性显示名由 `EditorPropertyNameProcessor` 转换（`editor/inspector/editor_sectioned_inspector.cpp:269-298`）。因此「设置页签路径」实际是「General > 一级段 > 二级段 + 属性键」；【推断】未做逐项 GUI 截图，官方文档也按 `Interface > Editor > ...` 描述（`customizing_editor.html`）。
- 设置键规模：`editor_settings.cpp` 正则抽出 422 个字面量键（`PROPERTY_USAGE_RESTART_IF_CHANGED` 可一并解析）；本机全新探针 `get_property_list()` 中带 `/` 的属性为 506 项【实测】，大于静态值，差集未逐项对账（多行宏、模块 / 插件追加、不同条件分支等）。
- 4.7 重命名示例（完整表在 `_handle_setting_compatibility()`，`editor_settings.cpp:1273-1333`）：`interface/editor/display_scale` → `interface/editor/appearance/display_scale`；`interface/editor/editor_language` → `interface/editor/localization/editor_language`；`interface/editor/main_font_size` → `interface/editor/fonts/main_font_size`；`interface/editor/dock_tab_style` → `interface/editor/docks/dock_tab_style`；`interface/editor/vsync_mode` → `interface/editor/display/vsync_mode`；`asset_library/use_threads` → `asset_store/use_threads`。
- 兼容别名机制：`_rename_setting` 把旧名到新名的映射记入 `compat_map`，`_set` / `_get` 在 `#ifndef DISABLE_DEPRECATED` 下转发（`editor_settings.cpp:74-80, 166-172, 1331-1340`）；本机探针确认 4.7 官方构建仍能读写 `interface/editor/display_scale`、`interface/editor/main_font_size` 等旧键【实测】。但带 `DISABLE_DEPRECATED` 的构建没有这层别名，所以目录规范键必须用 4.7 新路径，旧路径只作 4.5 / 4.6 与兼容注记。
- 带 `PROPERTY_USAGE_RESTART_IF_CHANGED` 的属性：`editor_language`、`display_scale`、`custom_display_scale`、`editor_screen`、`expand_to_title` 等（`editor_settings.cpp:451-508`）；主题预设 `interface/theme/color_preset` 源码未带该标记，但仓库既有实测 `Light` 需重启生效（`docs/agents/godot-env.md`）。主题键历史：4.5 是 `interface/theme/preset`；4.6 改用 `interface/theme/color_preset` 并 `erase("interface/theme/preset")`（4.6 `editor_settings.cpp:1225`），同时新增 `interface/theme/style`、`interface/theme/draw_relationship_lines` 等；4.7 的清理表仍会 erase `interface/theme/preset`。

### 1.6 项目设置（4.7 核实）

- 页签（`editor/settings/project_settings_editor.cpp:699-874`）：`General`（分区检查器 + Advanced Settings 开关）、`Input Map`、`Localization`、`Globals`（内层页签 `Autoload`、`Shader Globals`、`Groups`）、`Plugins`、`GDExtension`（4.7 新增）、`Import Defaults`。官方 4.7 文档只概述 Input Map、Localization、Globals、Plugins、Import Defaults（`project_settings.html`），未提 GDExtension 与内层页签，以源码为准。
- 打开路径官方原文：`Project > Project Settings`（`project_settings.html`）；高级设置开关的说明也在同一页。
- 高频键例（已核到定义或类参考）：`application/run/main_scene`（`core/config/project_settings.cpp:1696`）；`application/config/name`（1691）、`application/config/version`（1694）；`display/window/size/viewport_width` / `viewport_height`（1719-1720）、`window_width_override` / `window_height_override`（1740 起）、`display/window/size/mode`（1722）、`display/window/stretch/mode`（1787）、`display/window/stretch/aspect`（1788）；`rendering/renderer/rendering_method`（`main/main.cpp:2642`）与 `.mobile`（`doc/classes/ProjectSettings.xml:3279, 3287`）；`physics/2d/default_gravity`（`servers/physics_2d/physics_server_2d.cpp:907`）、`physics/common/physics_ticks_per_second`（`main/main.cpp:2247`）；`editor/movie_writer/movie_file`（由 `editor/run/editor_run_bar.cpp:302` 与 `editor/run/editor_run.cpp:108` 使用）。

### 1.7 官方文档现状（2026-12-25 核实）

- `https://docs.godotengine.org/en/4.7/` 标题为 "Godot Engine 4.7 documentation"，页脚为 `© Copyright 2014-present Juan Linietsky, Ariel Manzur and the Godot community (CC BY 3.0).`（4.7 首页与教程页均抓到）。
- `/en/stable/` 当前标题是 "Godot Engine 4.8 documentation"（已不是 4.7）。
- 4.7 可用的编辑器 / 调试文档页（均返回 200）：`tutorials/editor/{index, customizing_editor, inspector_dock, project_settings, script_editor, game_embedding, external_editor, managing_editor_features}.html`、`tutorials/scripting/debug/{debugger_panel, output_panel, the_profiler}.html`、`classes/{class_editorinterface, class_editorsettings, class_editorcommandpalette, class_editordock, class_editorplugin}.html`。4.5 / 4.6 的 `tutorials/editor/index.html` 与 `customizing_editor.html` 也可达。
- 4.7 文档没有专门的命令面板或默认快捷键教程页（解析 4.7 `objects.inv` 与 `tutorials/editor/index.html` 均无）；命令面板只有类参考 `EditorCommandPalette`（描述写 `Editor > Command Palette` 菜单）。
- 文档与源码的已知偏差：`customizing_editor.html` 写 "Interface > Editor > Editor Language"，而 4.7 源码键已带 `localization` 段；`output_panel.html` 描述运行后自动打开输出由 "Run > Bottom Panel > Action on Play" 控制，对应源码键 `run/bottom_panel/action_on_play` 在 4.5–4.7 都存在。目录的入口描述以源码键为准，文档用作操作说明素材。

### 1.8 本机无头探针结果

- 临时项目与隔离 `APPDATA` 都在仓库外（`D:/BlaziumProject/Koharu-research-finder-catalog-probe/godot_probe`）；`--headless --editor` 启动只读探针插件，枚举 `EditorSettings` / `EditorInterface` 后退出。
- 结果：`4.7-stable (official)`；快捷键 514 个路径、344 个带绑定；`get_property_list()` 共 531 项，其中带 `/` 的键 506 项；`interface/theme/color_preset` 默认 `Default`、`interface/editor/appearance/display_scale` 默认 0、`interface/editor/localization/editor_language` 默认 `auto`；`run/window_placement/game_embed_mode` 存在（值 0）；旧键 `interface/editor/display_scale`、`interface/editor/editor_language`、`interface/editor/code_font_size`、`interface/editor/use_embedded_menu`、`interface/editor/vsync_mode` 等 `has_setting == true`；`get_command_palette().has_method("get_actions_list") == false`，方法表里没有命令枚举方法。
- 同一探针核实 `editor/editor_settings` 在 Windows 默认绑定为 `None`（`get_as_text()` 输出 `None`）；源码里存在 macOS 覆盖 `META | COMMA`（`editor_node.cpp:8961`）。

## 2. 许可与署名

| 使用对象 | 许可与权利人 | 义务 | 建议做法 |
| --- | --- | --- | --- |
| Godot 源码（编辑器菜单文案、快捷键名、由源码抽取的 fixture 数据） | MIT；`LICENSE.txt`：Copyright (c) 2014-present Godot Engine contributors (see AUTHORS.md)；Copyright (c) 2007-2014 Juan Linietsky, Ariel Manzur | 在副本或实质部分中保留版权与许可声明 | 在目录 / 分发物中附 Godot MIT 原文与上述版权行；数据文件 `sources` 记录 `godotengine/godot`、tag、commit 与路径 |
| 简中 UI 翻译 `editor/translations/editor/zh_Hans.po` | PO 头部：与 Godot 源码同许可（MIT）；版权归 Godot Engine contributors 与译者（头部列有译者名单） | 保留许可与版权声明；大量拷贝译文时保留译者 credits | 只取短 UI 名称时在 Godot 声明里一并注明来源；不要复制整份 PO |
| 官方文档文本（`docs.godotengine.org/en/4.7/...`） | CC BY 3.0；页脚：© Copyright 2014-present Juan Linietsky, Ariel Manzur and the Godot community (CC BY 3.0) | 署名、附许可链接、注明是否修改、不得暗示官方背书 | 首版把 `purpose` / `how_to` 写成自己的话；确需引用原句时在条目与 NOTICE 中写作者、链接与 "CC BY 3.0，已改写"；不捆绑 Godot 徽标或图标 |
| 类参考 XML（`doc/classes/*.xml`） | 位于 Godot 源码仓，随仓库 MIT | 同 MIT | 用于校验，不整段搬进产品文案 |

落地建议（与现有仓库风格对齐）：

1. 新增 `addons/koharu/content/THIRD_PARTY_NOTICES.md` 或扩展根级声明（现有先例：`runtime/THIRD_PARTY_NOTICES.md`），内容至少含 Godot MIT 全文与版权行、文档 CC BY 3.0 署名与链接、PO 来源说明。
2. 目录 JSON 每个条目带 `sources`（如 `{kind: "source"|"docs"|"translation", tag: "4.7-stable", ref: "editor/editor_node.cpp:8007"}` 或 `url`）；若 `purpose` 改写自文档，再带 `derived_from_docs: true`。
3. 快捷键 / 设置键 / 命令 key 属事实性数据；即便不主张版权，也保留 `sources` 与 NOTICE，避免后续维护者不明来源。

## 3. 版本差异（4.5 / 4.6 / 4.7）

对照对象：GitHub tag 4.5-stable `876b2903...`、4.6-stable `89cea143...`、4.7-stable `5b4e0cb0...`（`git ls-remote` 核实）。方法：从 4.5 / 4.6 tag 源码包解出 `editor/`，与本地 4.7-stable 源码用同一脚本抽取命令注册、`ED_SHORTCUT`、`EDITOR_SETTING` / `_initial_set` 后做差集。计数为脚本抽取的近似值（会漏多行宏），增删以 key 为准。

### 3.1 主菜单 / 命令显示名变化

- 4.6：`Scene > Close All Scenes` 新增（命令 `editor/close_all_scenes`，无默认键）；命令面板名 "Open 2D Editor" → "Open 2D Workspace"、"Open 3D Editor" → "Open 3D Workspace"。
- 4.7：`editor/reload_current_project` 命令与 `Project > Reload Current Project` 新增；`editor/editor_assetlib` 命令名 "Open Asset Library" → "Open Asset Store"（顶部主屏按钮也从 `AssetLib` 改为 `Asset Store`）。
- 4.6 / 4.7 文件菜单结构和项目菜单结构无移除项；4.7 的 `Editor` 菜单与 4.6 相同。

### 3.2 命令面板命令增删与改名（已核实）

停靠 / 底部面板命令变化（4.5 → 4.6 → 4.7）：

| 类别 | 4.5 | 4.6 | 4.7 |
| --- | --- | --- | --- |
| 右侧信号类面板 | `docks/open_node`（"Open Node Dock"，NodeDock，即信号连接面板） | 移除；新增 `docks/open_signals`（"Open Signals Dock"）、`docks/open_groups`（"Open Groups Dock"） | 同 4.6 |
| 底部面板命名 | 全部叫 "Toggle X Bottom Panel" | 多数改为 "Toggle X Dock"（Animation、AnimationTree、Audio、Debugger、Output、ResourcePreloader、Shader Editor、ShaderFile、Theme）；TileMap / TileSet / SpriteFrames 改为 "Open ... Dock"；新增 "Toggle Polygon Dock" | 同 4.6；Version Control 从 "Toggle Version Control Bottom Panel" 改为 "Toggle Version Control Dock" |
| 2D / 3D 工作区 | "Open 2D Editor" / "Open 3D Editor" | "Open 2D Workspace" / "Open 3D Workspace" | 同 4.6 |
| 资源库 | `editor/editor_assetlib` "Open Asset Library" | "Open Asset Library" | "Open Asset Store" |
| 其他新增 | — | `editor/close_all_scenes` | `editor/reload_current_project` |

数量概览：命令 key 4.5 = 71、4.6 = 74、4.7 = 75（本轮抽取；4.7 的 75 个全部来自 `ED_SHORTCUT_*AND_COMMAND`，另有 2 处直接 `add_command`）。

### 3.3 快捷键变更（已核实，摘与高频相关）

| 快捷键路径 | 4.5 | 4.6 | 4.7 | 变更 | 说明 |
| --- | --- | --- | --- | --- | --- |
| `script_text_editor/goto_line` | Ctrl+L | Ctrl+G | Ctrl+G | 4.6 起改键 | 「转到行」；`filesystem_dock/focus_path` 4.6 起用 Ctrl+L |
| `spatial_editor/tool_select` | Q | V | V | 4.6 起改键 | 3D 选择模式；Q 让给 `tool_transform`（Transform Mode，4.6 新增） |
| `canvas_item_editor/show_helpers` | H | H | Shift+H | 4.7 改键 | 2D 视口 Show Helpers |
| `debugger/step_out` | 无 | Alt+F11 | Alt+F11 | 4.6 新增 | 调试单步跳出 |
| `editor/show_opened_scenes_list` | 无 | Alt+T | Alt+T | 4.6 新增 | 打开的场景列表 |
| `canvas_item_editor/use_local_space`、`spatial_editor/local_coords` | 无 | T | T | 4.6 新增 | 局部坐标系 |
| `spatial_editor/trackball`、`vertex_snap`、`preserve_children_transform` | 无 | 无 | U、B、P | 4.7 新增 | 3D 视口：Trackball 旋转、顶点吸附、保留子节点变换 |
| `scene_tree/open_scene_in_editor`、`paste_node_as_replacement` | 无 | 无 | `/` 与 Shift+`:`、Alt+V | 4.7 新增 | 在编辑器中打开场景；粘贴为替换节点 |
| `script_text_editor/join_lines`、`show_tooltip` | 无 | 无 | Ctrl+Shift+J、Alt+/ | 4.7 新增 | 合并行；显示提示 |
| `shader_text_editor/toggle_shader_preview` 等 | 无 | 无 | F9 等 | 4.7 新增 | 着色器预览快捷键组 |
| `canvas_item_editor/scene_paint_mode` 等 | 无 | 无 | B，以及 I / P / O | 4.7 新增 | 场景绘制模式及配套快捷操作 |
| `editor/copy_output` | 有 | 有 | 移除 | 4.7 移除 | 复制选中的输出文本 |

4.6 还新增了一批文件系统 / 场景树 / SpriteFrames 快捷键（如 `filesystem_dock/focus_path` Ctrl+L，`new_folder` / `new_script` 等无默认键，`sprite_frames/play_animation` D 等），并移除了旧 `file_dialog/*` 一组快捷键（未逐项核实替代位置）。

### 3.4 编辑器设置键变更（已核实）

- 4.5 → 4.6：新增 15 个键（如 `interface/theme/color_preset`、`interface/theme/style`、`interface/theme/draw_relationship_lines`、`interface/editor/bottom_dock_tab_style`、`interface/editor/dragging_hover_wait_seconds`、`interface/inspector/integer_drag_speed`、`interface/scene_tabs/auto_select_current_scene_file`），移除 2 个（`interface/theme/preset` 被直接 `erase`，`editors/grid_map/palette_min_width` 消失）。`interface/theme/preset` 没有改名映射，属于硬切。
- 4.6 → 4.7：抽取到新增 72 个、移除 46 个；其中 40 多个移除项是 `interface/editor/*` 被迁到 `interface/editor/{appearance,behavior,display,docks,fonts,input,localization,timers}/*`，并在 `_handle_setting_compatibility()` 有 old → new 的 `_rename_setting` 映射与 `compat_map` 运行时别名（`#ifndef DISABLE_DEPRECATED`）。其他改名：`asset_library/use_threads` → `asset_store/use_threads`、`asset_library/available_urls` → `asset_store/available_urls`；新增 `docks/filesystem/ask_before_moving_files`、`docks/filesystem/automatically_open_created_scripts`、`network/language_server/*`（5 个）、`interface/theme/use_monospace_font_for_editor_symbols`、`text_editor/appearance/drag_and_drop_info/show_drag_and_drop_info` 等；弃用并 `erase`：`interface/theme/preset`、`network/connection/engine_version_update_mode`、`run/output/always_open_output_on_play`、`run/output/always_close_output_on_stop`、`text_editor/theme/line_spacing`、`interface/editors/show_scene_tree_root_selection`、`asset_library/available_urls`。
- 4.7 运行时兼容实测：旧键在官方 4.7 构建里 `has_setting` 为 true（走 `compat_map`），但 `DISABLE_DEPRECATED` 构建不保证；目录不要把旧键当 4.7 规范键。

### 3.5 其他结构差异

- 4.5 没有 `EditorDock` 类与 `editor/docks/editor_dock.*`，用 `editor_dock_manager->add_dock(NodeDock::get_singleton(), TTRC("Node"), ..., ED_SHORTCUT_AND_COMMAND("docks/open_node", ...))` 注册 Node 面板（4.5 `editor/editor_node.cpp:8395`）；`editor/docks/node_dock.cpp` 在 4.6 被删除，由 `signals_dock.cpp`、`groups_dock.cpp` 取代。
- 4.6 的 `EditorSettings` 没有 4.7 那套 `_handle_setting_compatibility()` 重命名框架，只有直接 `erase` 弃用键（4.6 `editor_settings.cpp:1225-1229`）。
- 4.7 项目设置新增 `GDExtension` 页签（`project_settings_editor.cpp:852`）；`Globals` 内层页签 Autoload、Shader Globals、Groups 在 4.5 / 4.6 / 4.7 都存在（4.6 页签行 701-857，4.5 页签行 700-854）。
- 主屏仍是 2D / 3D / Script / Game / 资源库；Game 主屏 4.5 已存在（4.5 `editor/run/game_view_plugin.h` 中 `get_plugin_name()` 返回 `TTRC("Game")`），4.7 资源库按钮与命令名改为 `Asset Store`（4.5 / 4.6 为 `AssetLib` / "Asset Library"）。

### 3.6 怎样给目录条目标注适用版本

- 每条固定 `applies_to`（首版可默认 `["4.5","4.6","4.7"]` 或按支持范围），并把「4.7 规范形态」写成主字段（`command`、`shortcut_path`、`default_binding`、`setting_key`、`dock`）；有差异时填版本覆盖表，例如：
  - `display_scale`：4.7 `setting_key = interface/editor/appearance/display_scale`；覆盖 `4.5 / 4.6 = interface/editor/display_scale`。
  - 动画面板命令：4.5 与 4.6 / 4.7 的 key 都是 `bottom_panels/toggle_animation_bottom_panel`，但显示名 4.5 是 "Toggle Animation Bottom Panel"、4.6 / 4.7 是 "Toggle Animation Dock"；覆盖放在显示名层。
  - `signals` / `groups` 面板：`introduced = "4.6"`；4.5 对应旧 `docks/open_node` 只作别名 / 历史注记，不进 4.7 recipe。
  - `goto_line` 快捷键：4.7 默认 Ctrl+G；覆盖 4.5 = Ctrl+L。
  - 缺省即继承：只有与规范值不同的版本才写覆盖，避免三份重复。
- 校验时对每个受支持版本检查「条目是否至少有一种可用入口形态」；若某版本被移除或入口不存在，必须写 `unavailable_reason`，或把该版本移出 `applies_to`。

## 4. 入口路径可表达性与导航分层

### 4.1 重在「在哪」的声明式表达

| 入口形态 | 建议字段 | 数据来自 | 打开 / 定位难度 | 证据 |
| --- | --- | --- | --- | --- |
| 菜单路径 | `menu: ["Scene", "Save Scene"]` | `editor_node.cpp`、`debugger_editor_plugin.cpp` | 需能弹主菜单并选中项；未见公开 API；【待 #62】 | 源码 |
| 命令面板命令 | `command_key`、`palette_name` | `ED_SHORTCUT_*AND_COMMAND` / `add_command` | 可发送对应快捷键（若有）或走命令面板搜索；弹命令面板本身无公开 API | 源码 + 实测 |
| 快捷键 | `shortcut_path` + `default_binding` | `ED_SHORTCUT*`、`ED_SHORTCUT_OVERRIDE` | 可合成按键注入，但受焦点与平台覆盖影响 | 源码 + 实测 |
| 停靠 / 底部面板 | `dock`（显示名）、`dock_command`、`slot` | 各 dock 的 `set_name` / `set_dock_shortcut` / `set_default_slot` | 4.7 `EditorInterface` 没有 open_dock；能否经 base control 或菜单触发【待 #62】 | 源码 |
| 编辑器设置 | `setting_key` + `section`（路径前两段）+ `restart_required` | `editor_settings.cpp`、`SectionedInspector` 规则 | `EditorInterface.get_editor_settings()` 可读写值，但不能打开设置窗口到某页；【待 #62】 | 源码 + 实测 |
| 项目设置 | `setting_key` + `tab` | `project_settings_editor.cpp`、`ProjectSettings.xml` | 打开窗口与跳页签均未见公开 API；`ProjectSettingsEditor::set_general_page` 是内部方法 | 源码 |
| 主屏 | `main_screen`（2D / 3D / Script / Game / Asset Store） | 各主屏插件 `get_plugin_name()` | `EditorInterface.set_main_screen_editor(name)` 存在（`doc/classes/EditorInterface.xml:499`）；实际表现【待 #62】 | 文档 + 源码 |
| 仅指路 | `guide_only_reason` + `how_to` 文字 | 人工 | 不导航；只展示入口位置 / 快捷键与讲解 | 决策 |

补充（4.7 公开 API 现状，不等于「无法做到」）：`EditorInterface` 公开方法（`doc/classes/EditorInterface.xml` 方法表）包括 `set_main_screen_editor`、`open_scene_from_path`、`select_file`、`edit_node`、`edit_script`、`get_editor_settings`、`get_command_palette`、`get_inspector`、`popup_dialog*`、`popup_quick_open`、`popup_node_selector`、`popup_property_selector`、`popup_method_selector`、`play_*`、`save_*` 等，但没有「打开编辑器设置 / 项目设置 / 命令面板 / 停靠面板」的方法；`EditorCommandPalette` 只绑定 `add_command` / `remove_command`；`EditorPlugin` 的 `add_control_to_dock` / `add_dock` 是给插件注册自己的面板，不是打开既有面板。能否通过内部节点、菜单输入或合成快捷键实现，交 #62 判断。

### 4.2 三层分类（给 #64 / #66 直接使用）

1. **可考虑「打开界面」（`open_ui`）**：打开编辑器设置 / 项目设置窗口并定位分组、打开停靠 / 底部面板、切主屏、打开命令面板或帮助搜索、打开管理对话框（Manage Editor Features、Manage Export Templates）、打开布局子菜单。目录里标 `navigation: "open_ui"` 且 `api_verified` 默认 false，待 #62 回填；不能按模型自由生成的步骤执行。
2. **只能「指路 + 讲解」（`guide_only`，原因 `execute`）**：会改动项目 / 编辑器状态或启动进程的动作——新建 / 打开 / 保存 / 关闭 / 重载场景、运行 / 暂停 / 停止 / 运行特定场景、导出与打包、退出 / 重载当前项目、返回项目管理器、保存或删除布局、截屏等。首版最多展示菜单路径、快捷键、入口位置并高亮，不能代按。
3. **只能「指路 + 讲解」（`guide_only`，原因 `context`）**：
   - 视口内操作：2D / 3D 变换工具、吸附、平移缩放、相机预览等（依赖视口焦点与已有选中，且是连续交互，不是「打开一个界面」）。
   - 右键上下文菜单：场景树、文件系统、检查器、Output、脚本标签页等右键菜单。
   - 依赖选中对象 / 资源 / 编辑上下文：检查器属性（需选中节点或资源）、Signals / Groups / Import / History、Animation（需 AnimationPlayer 处于编辑）、AnimationTree、TileMap / TileSet、Theme、Shader Editor（需 Shader 或 `.gdshader`）、SpriteFrames / ResourcePreloader / Polygon 等插件面板。
   - 依赖焦点 / 当前编辑器：脚本编辑器查找替换、跳行、运行脚本，场景树与文件系统的快捷键（需对应面板获得焦点）。

与 #64 的对应：若采用「仅用户确认后允许纯导航」，建议 `navigation` 只对第 1 层为 true，第 2、3 层一律只指路；第 2 层要特别防止把 `editor/run_project`、`editor/export`、`editor/new_scene`、`editor/file_quit` 当导航动作执行。

## 5. 首版候选清单（供 #66 裁剪）

说明：共 61 条，按 6 类分组，组内大致按「用户想到某件事却找不到入口」的痛感排序。`导航类型`：`开界面`（4.7 可考虑打开对应界面，待 #62）、`设置页`（打开设置窗口定位，待 #62）、`执行`（会执行动作，首版只指路）、`上下文`（依赖选中 / 焦点 / 右键 / 视口，只指路）。`核实`：`src` = 4.7 源码；`实测` = 本机 4.7 无头探针；`doc` = 4.7 官方文档；`infer` = 推断。快捷键未注明时为本机 Windows 默认值（探针或源码），macOS 覆盖另注。

### 5.1 主菜单与全局（A）

| id（建议） | 功能（英文 UI / 官方简中） | 用户想做什么 / 候选别名 | 入口位置 / 打开思路（4.7） | 4.7 快捷键 / 命令 key | 导航类型 | 核实 |
| --- | --- | --- | --- | --- | --- | --- |
| `scene.new` | New Scene / 新建场景 | 新建空场景；别名：新场景、创建场景、新建关卡 | Scene > New Scene（`editor_node.cpp:8007`） | `editor/new_scene`；Ctrl+N | 执行 | src |
| `scene.open` | Open Scene... / 打开场景... | 打开已有场景文件；别名：载入场景、打开关卡 | Scene > Open Scene...（8009） | `editor/open_scene`；Ctrl+O | 执行 | src |
| `scene.save` | Save Scene / 保存场景 | 保存当前 / 另存 / 全部保存；别名：存盘、保存全部 | Scene > Save Scene / Save Scene As... / Save All Scenes（8019-8021） | `editor/save_scene` Ctrl+S；`editor/save_scene_as` Ctrl+Shift+S；`editor/save_all_scenes` Ctrl+Alt+Shift+S | 执行 | src |
| `scene.quick_open` | Quick Open... / 快速打开... | 搜索并打开场景或脚本；别名：快速切换文件、Ctrl+P 打开 | Scene > Quick Open... / Quick Open Scene... / Quick Open Script...（8024-8026） | `editor/quick_open` Alt+Shift+O 或 Ctrl+P；`editor/quick_open_scene` Ctrl+Shift+O；`editor/quick_open_script` Ctrl+Alt+O | 开界面 | src；实测 Alt+Shift+O |
| `scene.close` | Close Scene / 关闭场景 | 关闭 / 重载已保存场景；别名：关掉场景、撤销关闭 | Scene > Reload Saved Scene / Close Scene / Close All Scenes（8041-8043） | `editor/close_scene` Ctrl+Shift+W；`editor/reload_saved_scene` 无；`editor/close_all_scenes` 无（4.6+） | 执行 | src |
| `run.project` | Run Project / 运行项目 | 运行项目 / 当前场景 / 指定场景；别名：启动游戏、测试、F5 | 主编辑器右上角运行栏播放按钮组（`editor_run_bar.cpp:621-689`） | `editor/run_project` F5；`editor/run_current_scene` F6；`editor/run_specific_scene` Ctrl+Shift+F5；暂停 F7 / 停止 F8 仅快捷键 | 执行 | src |
| `project.export` | Export... / 导出... | 导出 / 打包项目；别名：打包、发布、出安装包 | Project > Export...（`editor_node.cpp:8076`）；另有 Pack Project as ZIP... | `editor/export` 无默认键；命令面板显示名 "Export" | 执行 | src |
| `project.settings` | Project Settings... / 项目设置... | 项目级设置总入口（主场景、窗口、渲染等）；别名：项目配置、工程设置 | Project > Project Settings...（8062）；官方文档同路径 | `editor/project_settings` 无默认键；命令面板显示名 "Project Settings" | 设置页 | src；实测；doc |
| `editor.settings` | Editor Settings... / 编辑器设置... | 编辑器级设置总入口（语言、缩放、主题、快捷键）；别名：编辑器偏好、首选项 | Editor > Editor Settings...（8107-8110；macOS 在应用菜单） | `editor/editor_settings` Windows/Linux 无默认键（实测 None）；macOS 覆盖为 Cmd+,（8961） | 设置页 | src；实测；doc |
| `editor.command_palette` | Command Palette... / 命令面板... | 搜索并执行任意命令；别名：命令面板、动作搜索、命令搜索 | Editor > Command Palette...（8112） | `editor/command_palette` Ctrl+Shift+P（快捷键，不在面板自身列表） | 开界面 | src；实测；doc |
| `project.find_in_files` | Find in Files... / 在文件中查找... | 全项目搜索 / 替换；别名：全局搜索、搜索内容 | Project > Find in Files...（8063）；结果到 Search Results 底部面板 | `editor/find_in_files` Ctrl+Shift+F | 开界面 | src |
| `editor.docks_menu` | Editor Docks / 编辑器面板 | 找不到某个面板或面板被关掉；别名：恢复面板、显示检查器、面板列表 | Editor > Editor Docks > [面板名]（8115；子菜单动态生成） | 子项复用各 dock 快捷键（见 C 组） | 开界面 | src；doc |
| `editor.layout` | Editor Layout / 编辑器布局 | 布局乱了要重置 / 保存布局；别名：重置布局、窗口布局、工作区布局 | Editor > Editor Layout > Save Layout... / Delete Layout... / Default / 已保存布局（`_update_layouts_menu`，6626-6650） | `layout/save`、`layout/delete`、`layout/default` 无默认键 | 执行 | src |
| `editor.screenshot` | Take Screenshot / 截取屏幕截图 | 保存编辑器截图；别名：截图、保存界面图 | Editor > Take Screenshot（8124；提示存到 `user://`） | `editor/take_screenshot` Ctrl+F12 | 执行 | src |
| `editor.fullscreen` | Toggle Fullscreen / 切换全屏；Distraction Free Mode / 专注模式 | 全屏或隐藏面板专注；别名：全屏、纯净模式、专注 | Editor > Toggle Fullscreen；专注模式是主编辑器右上角图标按钮（`editor_node.cpp:8851-8860`） | `editor/fullscreen_mode` Shift+F11；`editor/distraction_free_mode` Ctrl+Shift+F11 | 执行 | src |
| `editor.help_search` | Search Help... / 搜索帮助... | 搜类参考 / 离线 API 文档；别名：查文档、类参考、F1 帮助 | Help > Search Help...（8161） | `editor/editor_help` F1（macOS Alt+Space） | 开界面 | src |
| `editor.manage_features` | Manage Editor Features... / 管理编辑器功能... | 启用 / 禁用 2D、3D 等功能；别名：关闭 3D 编辑器、功能配置 | Editor > Manage Editor Features...（8142）；文档 managing_editor_features | 无快捷键 | 开界面 | src；doc |
| `editor.manage_export_templates` | Manage Export Templates... / 管理导出模板... | 安装 / 管理导出模板；别名：安装导出模板、不能导出 | Editor > Manage Export Templates...（8143） | 无快捷键 | 开界面 | src |
| `editor.movie_maker` | Movie Maker Mode / 影片制作模式 | 录制游戏画面；别名：录屏、录制视频、Movie Maker | 主编辑器右上角运行栏 Movie Maker 按钮；先设 Project Settings 的 `editor/movie_writer/movie_file`（`editor_run_bar.cpp:717-725, 302`） | 无快捷键；按钮菜单含 "Enable Movie Maker Mode"、"Open Movie Maker Settings..." | 执行 | src |

### 5.2 主屏切换（B）

| id（建议） | 功能（英文 UI / 官方简中） | 用户想做什么 / 候选别名 | 入口位置 / 打开思路（4.7） | 4.7 快捷键 / 命令 key | 导航类型 | 核实 |
| --- | --- | --- | --- | --- | --- | --- |
| `main_screen.workspace` | 2D / 3D / Script / Game | 切到 2D / 3D 工作区、脚本编辑器、游戏视图；别名：切视图、切工作区、2D/3D 切换 | 顶部主屏按钮（按钮名 2D、3D、Script、Game；插件名见 `canvas_item_editor_plugin.h:645`、`node_3d_editor_plugin.h:1065`、`script_editor_plugin.h:485`、`game_view_plugin.h:315`） | `editor/editor_2d` Ctrl+F1；`editor/editor_3d` Ctrl+F2；`editor/editor_script` Ctrl+F3；`editor/editor_game` Ctrl+F4；命令面板名 "Open 2D Workspace" / "Open 3D Workspace" / "Open Script Editor" / "Open Game View"；macOS 覆盖为 Cmd+Ctrl+1..4 | 开界面 | src；实测 |
| `main_screen.asset_store` | Asset Store / 资源商店（4.5/4.6 按钮名 AssetLib） | 打开资源商店下载素材 / 插件；别名：资产库、资源库、商店 | 顶部主屏按钮（4.7 "Asset Store"，4.5/4.6 "AssetLib"；`asset_library_editor_plugin.h:415`） | `editor/editor_assetlib` Ctrl+F5；4.5/4.6 命令面板名 "Open Asset Library"，4.7 "Open Asset Store" | 开界面 | src；实测 |

### 5.3 停靠面板与底部面板（C）

| id（建议） | 功能（英文 UI / 官方简中） | 用户想做什么 / 候选别名 | 入口位置 / 打开思路（4.7） | 4.7 快捷键 / 命令 key | 导航类型 | 核实 |
| --- | --- | --- | --- | --- | --- | --- |
| `dock.scene` | Scene / 场景 | 节点树、添加 / 删除 / 重命名节点；别名：场景树、节点面板、层级 | Editor > Editor Docks > Scene；默认左上组（与 Import 同组，`editor_node.cpp:9208`） | `docks/open_scene` 无默认键；面板内快捷键见 `guide.scene_tree_ops` | 开界面 / 上下文 | src；实测 |
| `dock.filesystem` | FileSystem / 文件系统 | 浏览 / 创建 / 导入项目文件；别名：资源面板、文件浏览器、文件管理器 | Editor > Editor Docks > FileSystem；默认左下组（与 History 同组，9214） | `docks/open_filesystem` Alt+F；聚焦过滤框 `editor/filter_files` Ctrl+Alt+P（`editor_node.cpp:8937`） | 开界面 | src；实测 |
| `dock.inspector` | Inspector / 检查器 | 查看 / 修改所选节点或资源属性；别名：属性面板、属性栏 | Editor > Editor Docks > Inspector（官方 inspector_dock 文档同路径）；默认右上组（Inspector + Signals + Groups，9221） | `docks/open_inspector` 无默认键 | 开界面 / 上下文 | src；doc；实测 |
| `dock.import` | Import / 导入 | 配置导入资源选项；别名：导入设置、资源导入 | Editor > Editor Docks > Import；随 FileSystem 选中资源出现；默认左上组 | `docks/open_import` 无默认键 | 上下文 | src |
| `dock.signals` | Signals / 信号（4.6+） | 给选中节点连接信号；别名：信号连接、绑定信号（4.5 叫 Node 面板） | Editor > Editor Docks > Signals；默认右上组 | `docks/open_signals` 无默认键；4.5 对应 `docks/open_node`（Open Node Dock，已移除） | 上下文 | src |
| `dock.groups` | Groups / 分组（4.6+） | 管理节点组；别名：分组、组、节点组 | Editor > Editor Docks > Groups；默认右上组 | `docks/open_groups` 无默认键 | 上下文 | src |
| `dock.history` | History / 历史记录 | 查看撤销 / 重做历史；别名：撤销记录、操作历史 | Editor > Editor Docks > History；默认左下组 | `docks/open_history` 无默认键 | 开界面 | src |
| `panel.output` | Output / 输出 | 看 print / 报错 / 警告；别名：日志、控制台、打印信息 | 底部面板标签 Output；运行后是否自动打开由设置键控制（见 `settings.editor.run_output`） | `bottom_panels/toggle_output_bottom_panel` Alt+O | 开界面 | src；实测；doc |
| `panel.debugger` | Debugger / 调试器 | 断点、调用栈、错误、性能分析；别名：调试面板、断点、分析器 | 底部面板标签 Debugger；页签 Stack Trace、Errors、Evaluator、Profiler、Visual Profiler、Video RAM、Misc（`script_editor_debugger.cpp:2123-2455`） | `bottom_panels/toggle_debugger_bottom_panel` Alt+D | 开界面 | src；实测；doc |
| `panel.animation` | Animation / 动画 | 动画帧 / 轨道编辑；别名：动画面板、关键帧面板 | 底部面板 Animation（需编辑 AnimationPlayer） | `bottom_panels/toggle_animation_bottom_panel` Alt+N（4.5 显示名 "Toggle Animation Bottom Panel"） | 上下文 | src |
| `panel.animation_tree` | AnimationTree / AnimationTree | 动画状态机 / 混合树编辑；别名：动画树 | 底部面板 AnimationTree（需 AnimationTree） | `bottom_panels/toggle_animation_tree_bottom_panel` 无默认键 | 上下文 | src |
| `panel.audio` | Audio / 音频 | 音频总线 / 布局；别名：声音、总线、混音器 | 底部面板 Audio | `bottom_panels/toggle_audio_bottom_panel` Alt+A | 开界面 | src；实测 |
| `panel.shader_editor` | Shader Editor / 着色器编辑器 | 写着色器；别名：shader 编辑器、shader 代码 | 底部面板 Shader Editor（打开 `.gdshader` 或 Shader 资源时） | `bottom_panels/toggle_shader_editor_bottom_panel` Alt+S | 上下文 | src |
| `panel.theme_editor` | Theme / 主题 | 编辑 Theme 资源样式 / 颜色 / 字体；别名：UI 主题、换肤 | 底部面板 Theme（需选中 Theme 资源） | `bottom_panels/toggle_theme_bottom_panel` 无默认键 | 上下文 | src |
| `panel.tilemap` | TileMap / TileSet | 瓦片地图绘制与瓦片集；别名：瓦片地图、图块、地块 | 底部面板 TileMap / TileSet（需编辑 TileMapLayer / TileSet） | `bottom_panels/toggle_tile_map_bottom_panel`、`bottom_panels/toggle_tile_set_bottom_panel` 均无默认键 | 上下文 | src |
| `panel.search_results` | Search Results / 搜索结果 | 看 Find in Files / Replace in Files 结果；别名：查找结果、搜索列表 | 底部面板 Search Results（Find in Files 打开） | `bottom_panels/toggle_search_results_bottom_panel` 无默认键 | 开界面 | src |
| `panel.version_control` | Version Control / Commit / 版本控制 | Git 等改动、暂存与提交；别名：Git 面板、提交、版本管理 | 底部面板 Version Control + 右侧 Commit 面板（启用版本控制插件后；`version_control_editor_plugin.cpp:1215, 1558`） | `bottom_panels/toggle_version_control_bottom_panel`、`docks/open_version_control` 均无默认键 | 上下文 | src |

### 5.4 编辑器设置（D）

| id（建议） | 功能（英文 UI / 官方简中） | 用户想做什么 / 候选别名 | 入口位置 / 打开思路（4.7） | 设置键 / 4.7 实测 | 导航类型 | 核实 |
| --- | --- | --- | --- | --- | --- | --- |
| `settings.editor.language` | Editor Language / 编辑器语言 | 改编辑器界面语言；别名：英文界面、切成中文、汉化 | Editor > Editor Settings... > 常规(General) > Interface > Editor 分组下 Editor Language（官方文档写作 Interface > Editor > Editor Language） | `interface/editor/localization/editor_language`（默认 `auto`；4.5/4.6：`interface/editor/editor_language`）；带 RESTART 标记，需重启 | 设置页 | src；实测；doc |
| `settings.editor.display_scale` | Display Scale / 显示缩放 | 放大 / 缩小编辑器界面；别名：界面太小、UI 缩放、界面太大 | Editor Settings > General > Interface > Editor 分组下 Display Scale / Custom Display Scale | `interface/editor/appearance/display_scale`（默认 0）、`interface/editor/appearance/custom_display_scale`（默认 1.0）；4.5/4.6：`interface/editor/display_scale`、`interface/editor/custom_display_scale`；需重启 | 设置页 | src；实测 |
| `settings.editor.font_size` | Main Font Size / Code Font Size | 编辑器 UI 与代码字体大小；别名：字太小、代码字体、界面字体 | Editor Settings > General > Interface > Editor > Fonts 下 Main Font Size / Code Font Size | `interface/editor/fonts/main_font_size`（默认 14）、`interface/editor/fonts/code_font_size`（默认 14）；4.5/4.6：`interface/editor/main_font_size`、`interface/editor/code_font_size` | 设置页 | src；实测 |
| `settings.editor.theme` | Color Preset / Editor Theme | 深 / 浅色主题与样式；别名：浅色模式、亮色、暗色、换主题 | Editor Settings > General > Interface > Theme 分组下 Color Preset / Style；可在筛选框搜 "theme" | `interface/theme/color_preset`（默认 `Default`，可选 `Light` 等；4.5 是 `interface/theme/preset`）；4.6+ `interface/theme/style`（`Modern` / `Classic`）、`interface/theme/follow_system_theme`；仓库既有实测：`Light` 重启生效 | 设置页 | src；实测 |
| `settings.editor.shortcuts` | Shortcuts / 快捷键 | 改快捷键、查冲突；别名：改键位、快捷键设置、快捷键冲突 | Editor > Editor Settings... > Shortcuts 页签；可筛选、按快捷键路径首段分组 | 数据源 `EditorSettings.get_shortcut_list()`；4.7 实测 514 个路径、344 个带默认绑定；插件可通过 `add_shortcut` 追加 | 设置页 | src；实测 |
| `settings.editor.external_editor` | External Editor | 用 VSCode 等外部编辑器编辑脚本；别名：外部编辑器、VS Code、编辑器集成 | Editor Settings > General 搜 "external"（Text Editor > External 分组） | `text_editor/external/use_external_editor`、`text_editor/external/exec_path`、`text_editor/external/exec_flags`（`editor_settings.cpp:858-859, 876-877`） | 设置页 | src；doc |
| `settings.editor.run_output` | Action on Play / Action on Stop | 运行后自动开 Output 还是 Debugger；别名：运行后不弹输出、自动切调试器 | Editor Settings > General > Run > Bottom Panel 下 Action on Play / Action on Stop（官方 output_panel 文档有描述） | `run/bottom_panel/action_on_play`（Do Nothing / Open Output / Open Debugger）、`run/bottom_panel/action_on_stop`（`editor_settings.cpp:1115-1116`，4.5/4.6 同键） | 设置页 | src；doc |
| `settings.editor.game_embed` | Game Embed Mode | 游戏嵌在编辑器里还是独立窗口；别名：游戏窗口嵌入、内嵌运行 | 两条路：Game 主屏右上角下拉（Embed Game on Next Play / Make Game Workspace Floating on Next Play）；或 Editor Settings 搜 "embed" | `run/window_placement/game_embed_mode`（实测存在，默认 0；选项 Disabled / Use Per-Project Configuration / Embed Game / Make Game Workspace Floating；`editor_settings.cpp:1100-1109`）；4.5/4.6 同在（1048 / 1068 行） | 设置页 / 按钮 | src；doc；实测 |

### 5.5 项目设置（E）

| id（建议） | 功能（英文 UI / 官方简中） | 用户想做什么 / 候选别名 | 入口位置 / 打开思路（4.7） | 项目设置键 / 默认值 | 导航类型 | 核实 |
| --- | --- | --- | --- | --- | --- | --- |
| `settings.project.main_scene` | Run > Main Scene | 指定 F5 运行的主场景；别名：启动场景、默认场景、运行找不到主场景 | Project > Project Settings... > General > Application > Run > Main Scene（General 顶部分组，可搜 "main scene"） | `application/run/main_scene`（默认空字符串；`core/config/project_settings.cpp:1696`） | 设置页 | src；doc |
| `settings.project.window` | Display > Window | 改窗口分辨率、拉伸模式、全屏；别名：改窗口大小、像素风拉伸、画面拉伸 | Project Settings > General > Display > Window（Size / Stretch 分组，搜 "viewport" / "stretch"） | `display/window/size/viewport_width`（1152）、`viewport_height`（648）、`window_width_override` / `window_height_override`（默认 0）、`display/window/size/mode`、`display/window/stretch/mode`（disabled / canvas_items / viewport）、`display/window/stretch/aspect`（`project_settings.cpp:1719-1788`） | 设置页 | src；doc |
| `settings.project.renderer` | Rendering Method | 切 Forward+ / Mobile / Compatibility；别名：渲染器、兼容模式、黑屏、跑不动 | Project Settings > General > Rendering > Renderer > Rendering Method（搜 "rendering method"） | `rendering/renderer/rendering_method`（`main/main.cpp:2642`）、`rendering/renderer/rendering_method.mobile`（`ProjectSettings.xml:3279, 3287`） | 设置页 | src |
| `settings.project.input_map` | Input Map / 输入映射 | 添加输入动作与按键绑定；别名：改键位、按键设置、输入动作、InputMap | Project Settings > Input Map 页签 | 页签（`project_settings_editor.cpp:814`；官方 project_settings 文档列出） | 设置页 | src；doc |
| `settings.project.autoload` | Autoload / 自动加载 | 注册全局单例脚本 / 场景；别名：全局脚本、单例、Autoload | Project Settings > Globals > Autoload 页签（4.7 内层页签还有 Shader Globals、Groups） | 页签（`project_settings_editor.cpp:829-843`） | 设置页 | src |
| `settings.project.localization` | Localization / 本地化 | 添加翻译 / 语言；别名：多语言、翻译、i18n | Project Settings > Localization 页签 | 页签（823）；官方 project_settings 文档列出 | 设置页 | src；doc |
| `settings.project.plugins` | Plugins / 插件 | 启用 / 禁用 / 安装项目插件；别名：插件管理、开启插件 | Project Settings > Plugins 页签 | 页签（848）；官方 project_settings 文档列出 | 设置页 | src；doc |
| `settings.project.physics` | Physics / 物理 | 调重力、物理帧率；别名：重力、下落太快、物理速度、tick | Project Settings > General > Physics（2D > Default Gravity；Common > Physics Ticks Per Second，搜 "gravity"） | `physics/2d/default_gravity`（默认 980，`physics_server_2d.cpp:907`）、`physics/common/physics_ticks_per_second`（默认 60，`main.cpp:2247`） | 设置页 | src |

### 5.6 只能指路的上下文功能（F）

| id（建议） | 功能（英文 UI / 官方简中） | 用户想做什么 / 候选别名 | 入口位置 / 打开思路（4.7） | 4.7 快捷键 / 命令 key | 导航类型 | 核实 |
| --- | --- | --- | --- | --- | --- | --- |
| `guide.viewport_2d` | 2D 视口工具 | 2D 选择 / 移动 / 旋转 / 缩放、吸附、网格；别名：2D 移动工具、旋转快捷键、对齐网格 | 2D 主屏视口工具栏与视口内快捷键（需 2D 视口焦点） | `canvas_item_editor/select_mode` Q、`move_mode` W、`rotate_mode` E、`scale_mode` R、`show_helpers` Shift+H（4.5/4.6 为 H）、`use_grid_snap` Shift+G、`toggle_grid` Ctrl+'、`frame_selection` Shift+F、`center_selection` F、`pan_view` Space、`ruler_mode` M、`use_local_space` T | 上下文 | src |
| `guide.viewport_3d` | 3D 视口工具 | 3D 选择 / 移动 / 旋转 / 缩放、吸附、视角；别名：3D 操作杆、变换模式、Blender 键位、相机预览 | 3D 主屏视口工具栏与视口内快捷键；官方文档 "Using Blender-style transform shortcuts"（introduction_to_3d） | `spatial_editor/tool_select` V（4.5 为 Q）、`tool_move` W、`tool_rotate` E、`tool_scale` R、`tool_transform` Q（4.6+）、`local_coords` T、`snap` Y、`focus_selection` F、`toggle_camera_preview` Ctrl+P、`freelook_toggle` Shift+F、`trackball` U（4.7+）、`vertex_snap` B（4.7+） | 上下文 | src |
| `guide.script_editor` | 脚本编辑器操作 | 脚本内查找替换、跳行、运行脚本；别名：跳转到行、查找、运行脚本、脚本快捷键 | 主屏 Script 或双击脚本后，在脚本编辑区 / 脚本菜单 / 文件菜单操作 | `script_text_editor/find` Ctrl+F、`replace` Ctrl+R、`goto_line` Ctrl+G（4.5 为 Ctrl+L）、`script_editor/find_next` F3、`run_file` Ctrl+Shift+X、`script_editor/new` Ctrl+N、`toggle_files_panel` Ctrl+\、`next_script` Ctrl+Shift+.、`prev_script` Ctrl+Shift+, | 上下文 | src |
| `guide.scene_tree_ops` | 场景树节点操作 | 加子节点、实例化场景、重命名、复制粘贴、删除、上下移动；别名：加节点、删节点、Ctrl+A 加节点、实例化 | 场景面板内选中节点后按快捷键或右键菜单 | `scene_tree/add_child_node` Ctrl+A、`instantiate_scene` Ctrl+Shift+A、`rename` F2、`duplicate` Ctrl+D、`delete` Delete、`paste_node` Ctrl+V、`paste_node_as_sibling` Ctrl+Shift+V、`move_up` / `move_down` Ctrl+Up/Down（4.7 另有 `paste_node_as_replacement` Alt+V、`open_scene_in_editor` `/`） | 上下文 | src |
| `guide.filesystem_ops` | 文件系统操作 | 新建脚本 / 场景 / 文件夹、重命名、复制路径、在文件夹打开；别名：新建脚本文件、重命名文件、资源管理器 | 文件系统面板内右键或选中文件后操作 | `filesystem_dock/rename` F2、`delete` Delete、`duplicate` Ctrl+D、`copy_path` Ctrl+Shift+C、`focus_path` Ctrl+L、`show_in_explorer` Ctrl+Alt+R；`new_script` / `new_scene` / `new_folder` 等无默认键 | 上下文 | src |
| `guide.inspector_edit` | 检查器改属性 | 选中节点 / 资源后在检查器改属性、挂脚本 / 资源；别名：改属性、给节点挂脚本、加碰撞体 | 先选中场景节点或文件系统资源，再到 Inspector 面板（或 FileSystem 右键 Open in Inspector） | 无统一快捷键（官方 inspector_dock 文档） | 上下文 | src；doc |
| `guide.animation_key` | 插入关键帧 | 给节点 / 属性打关键帧；别名：K 关键帧、打帧、动画关键帧 | 需 AnimationPlayer 正在编辑对应轨道，再在 2D 视口 / 检查器属性旁点关键帧或按快捷键 | `canvas_item_editor/anim_insert_key` Insert（2D）；`spatial_editor/insert_anim_key` K（3D） | 上下文 | src |

### 5.7 若首版只收约 35 条的建议裁剪（供 #66 参考，不是决议）

- 建议保留 34 条：A 组 `scene.new`、`scene.open`、`scene.save`、`scene.quick_open`、`run.project`、`project.settings`、`editor.settings`、`editor.command_palette`、`project.find_in_files`、`editor.docks_menu`、`editor.help_search`；B 组 `main_screen.workspace`；C 组 `dock.scene`、`dock.filesystem`、`dock.inspector`、`panel.output`、`panel.debugger`、`panel.audio`、`panel.animation`、`panel.search_results`；D 组 `settings.editor.language`、`settings.editor.display_scale`、`settings.editor.font_size`、`settings.editor.theme`、`settings.editor.shortcuts`；E 组 `settings.project.main_scene`、`settings.project.window`、`settings.project.renderer`、`settings.project.input_map`、`settings.project.autoload`、`settings.project.physics`；F 组 `guide.viewport_2d`、`guide.viewport_3d`、`guide.script_editor`。
- 裁剪原则：优先收「有明确打开路径或明确设置键」的入口类与高频设置；执行类只作指路，上下文类首版可只保留视口与脚本编辑器三条，其余放第二批；`editor.screenshot`、`editor.layout`、`editor.movie_maker`、`settings.editor.external_editor`、`guide.scene_tree_ops`、`guide.filesystem_ops` 等可按交互容量决定去留。

## 6. 维护与校验建议

### 6.1 建议字段（概念级，字段名留给 #66 / 规格）

`id`、`name_en`（4.7 UI 名）、`name_zh`（官方 PO 名或人工名）、`aliases`（中文口语 / 英文别名）、`category`、`purpose`（一句话用途）、`how_to`（操作说明 / 注意点）、`entry`（声明式入口：`kind` + 各形态字段）、`shortcuts`（`path` + 默认键 + 平台）、`versions`（`applies_to` + 覆盖表）、`navigation`（`open_ui` / `guide_only` + 原因 + `api_verified`）、`sources`（tag/path/line 或 URL）、`verification`（`source` / `runtime` / `inferred`）、`license`。

### 6.2 校验规则（建议写进 GUT 测试，不联网）

1. **id 唯一**：`^[a-z][a-z0-9_]*(\.[a-z0-9_]+)*$`，全局唯一；id 永不改名（改名走别名 + 弃用流程）。
2. **必填与枚举**：`name_en`、`name_zh`、`category`、`purpose`、`how_to`、`entry.kind`、`versions.applies_to`、`sources`、`verification`、`navigation` 非空；`category` / `entry.kind` / `navigation` / `verification` 在枚举内。
3. **名称 / 别名规范化与冲突**：NFKC + 小写 + 去空白与标点后比较；`name_en`、`name_zh`、`aliases` 各自集合内部及彼此不得有重复归一化值（一个词只命中一个条目；有歧义的词放 `keywords` 或给权重，不能放硬别名）。
4. **入口路径合法（对照版本快照 fixture）**：
   - `command_key` 在对应版本的「命令 key 集合」中（来源：`ED_SHORTCUT_*AND_COMMAND` 抽取 + 人工列出两处 `add_command`）；`menu` 每段在该版本菜单清单中；`dock` 标题 + `dock_command` 在该版本清单中；`setting_key` 在对应版本「编辑器设置键集合」中；`project_setting_key` 在 `ProjectSettings` 清单中；`shortcut_path` 在快捷键集合中且 `default_binding` 与抽取一致。
   - 有 4.5 / 4.6 覆盖时，覆盖后的值也必须分别通过对应版本 fixture；不允许只写 4.7 值却在 `applies_to` 里声称支持 4.5。
   - `navigation == open_ui` 的条目必须给 `api_verified` 或 `pending_ticket: "#62"`；`guide_only` 条目不得携带可执行 recipe 步骤（防止把执行类误当导航）。
5. **版本完整性**：`versions.applies_to` 是 `["4.5","4.6","4.7"]` 的非空子集；被覆盖的版本键必须都在 `applies_to` 内；每个版本至少有一种入口形态可用，否则写 `unavailable_reason`。
6. **来源与许可**：每条至少 1 条 `sources`（`godot-4.7-stable:<path>:<line>` 或 `https://docs.godotengine.org/en/4.7/...`）；`verification == runtime` 必须附实测记录（日期、Godot 版本、探针输出摘要）；若 `purpose` / `how_to` 改写自文档，必须带 `derived_from_docs`，且仓库的第三方声明文件存在 Godot / CC BY 条目。
7. **不漂移**：fixture 记录每个 tag 的 commit SHA（4.5 `876b2903...`、4.6 `89cea143...`、4.7 `5b4e0cb0...`）；CI 不联网也能跑；升级版本时先更新 fixture，再更新目录。

### 6.3 低成本建立与更新流程

1. **一次性抽取**：临时脚本（本轮在仓库外 `D:/BlaziumProject/Koharu-research-finder-catalog-probe/extract.py`，可整理后进 `tools/` 供维护者复跑）按 tag 抽取五类键：命令（key / 名称 / 默认键 / 源文件行）、全部快捷键（path / 名称 / 默认键 / 平台覆盖）、停靠与底部面板（名称 / 命令 / 槽位）、编辑器设置键（含重启标记）、项目设置键；每版本输出 JSON，作为 `tests/fixtures/` 下的能力快照（放哪由 #66 / #67 定）。
2. **首版人工整理**：从第 5 节候选清单选出约 35 条，人工写 `purpose`、`how_to`（含需重启 / 上下文前提）、中文口语 `aliases`；`name_zh` 先查 `zh_Hans.po`，缺词再人工写并标 `name_zh_source`。
3. **自动化校验**：GUT 纯逻辑测试读目录 + fixture，跑 6.2 的规则；不加网络依赖。
4. **版本更新节奏**：Godot 新 minor（例如 4.8；本日 `/en/stable/` 已指向 4.8）发布时，下载新 tag 源码到仓库外，用同一脚本生成新 fixture，查看命令 / 快捷键 / 设置键 / 面板的增删改名 diff，更新 `versions` 覆盖与新增条目，再更新 NOTICE 与文档引用版本号；文档 URL 永远钉 `/en/<minor>/`。
5. **人工复核**：`navigation == open_ui` 的条目每版本做一次真实编辑器 e2e（临时副本 + 隔离 APPDATA，沿用 `docs/agents/editor-e2e.md` 配方）；`guide_only` 只核对文案与入口描述，不驱动危险动作。`api_verified` 只能由一次通过的实测（记录日期 / 版本 / 输出摘要）从 pending 改为 true。

## 7. 对 #65 / #66 / #67 的建议

### 7.1 对 #65（交互流程、讲解形态、失败降级）

- 候选卡分两态：`可带路`（仅 `navigation == open_ui` 且 `api_verified == true`）与 `只能指路`；后者卡片直接展示「入口位置 + 快捷键 / 怎么用」，不出现「带我过去」按钮，避免用户点了不动的按钮。
- 讲解文案可由目录字段拼装：`名称` + `purpose`（一句话）+ `入口`（菜单路径 / 设置窗口分组 + 键）+ `how_to`（怎么用 + 注意点，例如「修改后需重启编辑器生效」）。中文界面名优先用 `zh_Hans.po` 官方译名（编辑器设置、编辑器面板、检查器、命令面板、项目设置）。
- 对「找不到某个开关」类问题，讲解里给出设置窗口筛选词（如 "theme" / "display scale" / "main scene"），并提醒 General 页的 `Advanced Settings` 开关会隐藏部分项（`project_settings.html`、`editor_settings_dialog.cpp:989`）；这是低成本的兜底指引，不依赖导航 API。
- `执行` 类（运行、导出、新建 / 保存场景）首版不要做「帮我按一下」，失败降级统一为「给你位置和快捷键，你来按」；`上下文` 类（动画、TileMap、主题、检查器改属性）要说明前提（先选中什么 / 处于哪个主屏），减少「带到了但没用」的落差。
- 首版可优先展示第 5.7 节的 34 条建议清单里的讲解文案；`guide_only` 条目的卡片布局应与可带路卡片区分开。

### 7.2 对 #66（数据形状、匹配规则、首版覆盖清单）

- 数据形状：稳定 `id` 与显示字段分离；`entry` 用判别联合（第 4.1 节 7 种形态），导航 recipe 只引用键（`command_key` / `setting_key` / `dock` / `main_screen`）而不是英文显示名；`navigation` 与 `api_verified` 显式建模，避免把「能描述」当成「能打开」。
- 版本字段：首版若只承诺 4.7（当前仓库环境），`applies_to` 可先只写 `["4.7"]`，把 4.5 / 4.6 差异留在覆盖表或注记；若承诺 4.5–4.7，则 `display_scale`、`editor_language`、`font_size`、`signals` / `groups` 面板、`asset_store` 命名、`goto_line` 等至少 10 条需要覆盖。不要按显示名做匹配键。
- 首版清单：从第 5 节 61 条中先取 30–40 条；优先 A / C / D / E 中入口明确、可验证的条目；F 组与依赖选中对象的 C 组面板是否进首版建议 #66 明确决定（若进，只作 `guide_only` 讲解条目）。同义词要收用户口语（例如 `scene.quick_open` 的 "Ctrl+P"、`settings.project.window` 的 "改窗口大小 / 像素风拉伸"、`settings.project.physics` 的 "重力 / 下落太快"、`settings.project.input_map` 的 "改按键 / 输入映射"、`settings.editor.theme` 的 "浅色主题"、`editor.command_palette` 的 "命令面板 / 动作搜索"）。
- 来源字段随条目存（tag + path:line 或 4.7 docs URL），`purpose` 自己写；中文名对照 PO，别名不要收未译专名（如 `AnimationTree`）的生硬直译。
- 设置类条目建议存「设置键 + 所属分组（路径前两段）+ `restart_required`」三件套，不把翻译后的属性显示名当主键；打开设置页的 recipe 待 #62 定后再从「键 + 分组」翻译成动作。

### 7.3 对 #67（测试接缝与验收）

- 纯逻辑 / 目录完整性：在 GUT 用表驱动测试覆盖 6.2 的规则；fixture 放仓库内，生成脚本可复跑，但不在 `check.sh` 里做网络下载。
- 导航解释器与 API 隔离：`navigation` 只作为声明式数据进测试；用假导航器验证「`guide_only` 条目不会产生导航步骤」「`open_ui` 条目缺 `api_verified` 时被拒绝执行」「执行类命令 key 永不出现在执行步骤中」；真实导航实现按 #62 结论单列。
- 真实编辑器 e2e（#62 定下 API 后）：优先选 3–5 个代表性 `open_ui` 条目（打开 Editor Settings、打开 Project Settings 并定位分组、打开一个 dock、切主屏、打开 Search Results 或 Output 面板），沿用临时副本 + 隔离 APPDATA 配方；断言目标窗口 / 面板可见、焦点与 Esc 行为符合 #64、带路前后 `project.godot` 与隔离 `settings.cfg` 字节不变。注意 `editor/editor_settings` 在 Windows 无默认快捷键（实测 None），e2e 不能假设 Ctrl+,。
- 不驱动执行类：`run.project`、`project.export`、`scene.new` 等 `执行` 类条目只做「目录校验 + 文案断言」，不做真实触发；测试里显式黑名单这些 command key。
- 回归信号：命令名 / 快捷键变化（例如 `goto_line`、`show_helpers`、`tool_select`）最容易让目录过期；fixture 更新 diff 应作为升级 Godot 版本时的必看输出。

## 8. 未解决 / 待核实事项

1. **命令面板实时清单未做 GUI 抓取**：只做了源码抽取（75 + 2 处）与快捷键运行时枚举（514 / 344）；命令面板实际显示顺序、历史与插件命令（如 `editor_scripts/*`）未实测。
2. **设置窗口分组路径是推断**：`Interface > Editor > ...` 来自 `SectionedInspector` 前两段规则与 4.7 文档写法；逐项 GUI 标签（尤其 4.7 新增子段如 `Localization > Editor Language`、`Appearance > Display Scale`）未截图核对；中文属性标签是否都由 PO 提供未逐项核对。
3. **静态 / 运行时设置键数量差异**（422 vs 506）未逐项对账；静态抽取可能漏多行宏或模块追加键。
4. **4.5 / 4.6 的编辑器设置对话框分区细节**未逐项核对（只确认页签同为 General / Shortcuts 及两版本键集合）。
5. **导航可行性全部待 #62**：`EditorInterface` 无直接打开设置 / 面板 / 命令面板的公开方法只是 4.7 API 事实；内部节点、菜单输入或合成快捷键是否可行由 #62 定论，本文所有 `开界面` / `设置页` 建议均附此前置。
6. **4.7 默认 dock 布局未在真实编辑器截图核对**：默认槽位由 `editor_node.cpp:9202-9225` 与各 dock `set_default_slot` 推得；无头探针未能列出 dock 标题列表。
7. **版本差异是脚本按行抽取的近似集合**：多行宏、条件编译分支（Android / Web / macOS）与模块（`modules/`）快捷键未全部纳入；未对照官方 release notes 逐条确认。
8. **文档许可**：CC BY 3.0 页脚在 4.7 页面核实；4.5 / 4.6 文档页可达，但页脚许可文本未逐页核对（同站同主题，推断一致）。
9. **Godot 商标 / 徽标使用政策**未核实；建议目录只做文字指称，不打包官方图标与徽标。

## 9. 来源清单

### 9.1 Godot 源码（tag 与链接）

- `4.7-stable`（`5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88`），本地 `D:/GodotHub/godot-src-4.7`：
  - `editor/editor_node.cpp`（主菜单 8001-8182、默认布局 9202-9225、快捷键与命令 8851-9013、顶层菜单 9040-9056）
  - `editor/settings/editor_command_palette.cpp`（绑定 156-159；`add_command` 220-234；`add_shortcut_command` 289-297；命令宏 358-376）
  - `editor/settings/editor_settings.cpp`（`_load_defaults` 403；旧键转发 74-80 / 166-172；`_handle_setting_compatibility` 1273-1333；`_rename_setting` 1331-1341；`init_shortcuts` 1454；`add_shortcut` 2068；`has_setting` 1582）
  - `editor/settings/editor_settings_dialog.cpp`（General 976、Shortcuts 1044、`Advanced Settings` 989；快捷键分组 595-707）
  - `editor/settings/project_settings_editor.cpp`（页签 699-874）
  - `editor/inspector/editor_sectioned_inspector.cpp`（分组树 223-310）
  - `editor/docks/editor_dock.h`（槽位枚举 52-65）、`editor/docks/editor_dock.cpp`、`editor/docks/editor_dock_manager.cpp`（Editor Docks 菜单 198-236）
  - 各停靠 / 面板：`editor/docks/{filesystem_dock,inspector_dock,import_dock,scene_tree_dock,signals_dock,groups_dock,history_dock}.cpp`、`editor/editor_log.cpp`、`editor/debugger/editor_debugger_node.cpp`、`editor/debugger/script_editor_debugger.cpp`、`editor/animation/animation_player_editor_plugin.cpp`、`editor/animation/animation_tree_editor_plugin.cpp`、`editor/audio/editor_audio_buses.cpp`、`editor/scene/2d/tiles/tile_map_layer_editor.cpp`、`editor/scene/2d/tiles/tile_set_editor.cpp`、`editor/scene/gui/theme_editor_plugin.cpp`、`editor/shader/shader_editor_plugin.cpp`、`editor/shader/shader_file_editor_plugin.cpp`、`editor/script/find_in_files.cpp`、`editor/run/editor_run_bar.cpp`、`editor/version_control/version_control_editor_plugin.cpp`
  - `editor/debugger/debugger_editor_plugin.cpp`（48-100 Debug 菜单与调试快捷键）
  - `editor/translations/editor/zh_Hans.po`（头部许可与版权；5533、5653、5680、16225 行等词条）
  - `LICENSE.txt`（MIT 全文与版权行）
  - 源码链接前缀：`https://github.com/godotengine/godot/blob/4.7-stable/`
- `4.6-stable`（`89cea143987d564363e15d207438530651d943ac`）与 `4.5-stable`（`876b290332ec6f2e6d173d08162a02aa7e6ca46d`）：从 `https://codeload.github.com/godotengine/godot/tar.gz/refs/tags/<tag>` 下载并解出 `editor/`、`doc/classes/Editor*.xml`、`LICENSE.txt`，放在仓库外 `D:/BlaziumProject/Koharu-research-finder-catalog-probe/tags/`；源码链接前缀 `https://github.com/godotengine/godot/blob/<tag>/`。
- 仓库既有实测：`docs/agents/godot-env.md`（4.7 主题预设 `interface/theme/color_preset`、`Light` 重启生效等）。

### 9.2 官方文档（均为 `/en/4.7/`，2026-12-25 访问）

- 首页与页脚许可：`https://docs.godotengine.org/en/4.7/`；`/en/stable/` 当前为 4.8 documentation。
- `https://docs.godotengine.org/en/4.7/tutorials/editor/customizing_editor.html`
- `https://docs.godotengine.org/en/4.7/tutorials/editor/inspector_dock.html`
- `https://docs.godotengine.org/en/4.7/tutorials/editor/project_settings.html`
- `https://docs.godotengine.org/en/4.7/tutorials/editor/script_editor.html`
- `https://docs.godotengine.org/en/4.7/tutorials/editor/game_embedding.html`
- `https://docs.godotengine.org/en/4.7/tutorials/editor/external_editor.html`
- `https://docs.godotengine.org/en/4.7/tutorials/editor/managing_editor_features.html`
- `https://docs.godotengine.org/en/4.7/tutorials/scripting/debug/debugger_panel.html`
- `https://docs.godotengine.org/en/4.7/tutorials/scripting/debug/output_panel.html`
- `https://docs.godotengine.org/en/4.7/tutorials/scripting/debug/the_profiler.html`
- 类参考：`https://docs.godotengine.org/en/4.7/classes/{class_editorinterface, class_editorsettings, class_editorcommandpalette, class_editordock, class_editorplugin}.html`（源码 XML 在 `doc/classes/*.xml`，属 MIT）。
- 4.5 / 4.6 文档同路径可达性抽查：`https://docs.godotengine.org/en/4.5/tutorials/editor/index.html`、`/en/4.6/tutorials/editor/index.html`、`/en/4.5/tutorials/editor/customizing_editor.html`、`/en/4.6/tutorials/editor/customizing_editor.html` 均 200。
- 官网许可说明：`https://godotengine.org/license/`（MIT，版权行与 `LICENSE.txt` 一致）。

### 9.3 仓库外临时证据（未入库）

- 探针项目：`D:/BlaziumProject/Koharu-research-finder-catalog-probe/godot_probe/`（最小 `project.godot` + `addons/_probe` 只读探针；隔离 `APPDATA` 在同一目录 `_appdata`）。
- 抽取脚本与中间数据：`D:/BlaziumProject/Koharu-research-finder-catalog-probe/extract.py`、`cmd_<tag>.json`、`settings_<tag>.json`、`all_shortcuts.json`、`tags/<tag>-src/`、`doc_*.html`、`objects_47.inv`。
- 说明：以上均在仓库外，未改动 worktree 正式文件与 `project.godot`；本文不提交这些临时产物。

