# Godot 编辑器功能入口定位与界面导航 API 边界

> **用途**：回答 wayfinder 研究票 #62「Godot 编辑器功能入口定位与界面导航 API 边界」，为「找功能」首版（找到 → 替用户把功能界面带到眼前 → 高亮 → 讲解）以及后续决策票 #64（同意 / 不变量）、#65（交互）、#66（目录 recipe）、#67（测试验收）划定能力上限与不可逾越的边界。`docs/research/` 沿用 `research/selection-anchor-apis` 分支的约定存放调研记录。

- **基线**：本机 Godot 4.7-stable（mono，控制台 exe）。源码引用均指 godotengine/godot `4.7-stable` 标签的 commit [`5b4e0cb0fd27`][s-4.7]（本机 `D:/GodotHub/godot-src-4.7` 就是该 tag 的检出）；类参考引用 [docs.godotengine.org/en/4.7][d-docs-47]。4.5 / 4.6 的差异用对应 tag 的 `doc/classes/*.xml` 与 `editor/` 源码逐项比对，**未在 4.5 / 4.6 实机运行**。
- **判定**：✅ 公开且稳定（文档与源码一致，4.7 已实测）｜🟡 可用但脆 / 受控（依赖内部节点、内部信号或版本耦合的常量）｜❌ 没有公开入口或不可用。
- **口径**：只采信一手来源（Godot 4.7 类参考、godotengine/godot 源码）与**本地探针实测**。每条结论标注 `【已实测】` / `【源码】`（仅源码推断） / `【待实测】`。
- **本地探针（已清理）**：在仓库外 `D:/BlaziumProject/Koharu-research-finder-api-probe` 建最小工程 + 纯 ASCII 探针插件（独立 `APPDATA`、不改仓库任何文件），在 2026-12-25 跑了三次 4.7：
  1. `--headless --editor --language en`：嵌入单窗口模式（`display=headless`、`multi_window=false`、`embed_subwindows=true`、`scale=1.0`、`base.size=1024×600`）。
  2. `--headless --editor`（中文界面）：验证本地化影响（`EditorInterface.get_editor_language()==zh_Hans`）。
  3. 真实 GUI（`--editor`，Vulkan，隔离 `APPDATA`）：`display=Windows`、`scale=1.5`、`multi_window=true`、`embed_subwindows=false`（设置/项目设置/命令面板都是非嵌入的独立 `Window`）。首轮撞到 `docs/agents/editor-e2e.md` 已记录的 accesskit panic（`TreeUpdate includes duplicate child`），重跑成功。
  - 探针目录与输出已按仓库卫生要求删除；复现命令与断言点见 §10。

## 0. 结论速览

| 能力 | 可用 API / 受控路径 | 4.5 | 4.6 | 4.7 | 判定 |
| --- | --- | --- | --- | --- | --- |
| 切主屏 2D / 3D / Script / Game / Asset Store | `EditorInterface.set_main_screen_editor(name)`（名字是按钮标题，英文固定不随界面语言变） | ✅ | ✅ | ✅ | ✅ 已实测 |
| 读当前主屏 | 无 getter；`EditorPlugin.main_screen_changed` 信号；只能读内部 `EditorMainScreenButtons` 的 `button_pressed` | 🟡 | 🟡 | 🟡 | 🟡 已实测 |
| 打开 / 聚焦内置停靠面板（Scene、FileSystem、Inspector、History 等） | 4.6+ 按类名找 `EditorDock` 节点 → `make_visible()`（`open` / `close` 同） | ❌ | ✅ | ✅ | ✅ 4.6+ 已实测 |
| 打开 / 聚焦内置底部面板（Output、Debugger、Audio 等） | 4.6+ 同上：`EditorLog` / `EditorDebuggerNode` / `EditorAudioBuses` 是 `EditorDock` → `make_visible()`；`EditorPlugin.hide_bottom_panel()` | ❌ | ✅ | ✅ | ✅ 4.6+ 已实测 |
| 打开插件自己的 dock / 底部面板 | 4.6+ `add_dock` / `remove_dock`；4.5–4.7 `add_control_to_dock` / `add_control_to_bottom_panel` + `make_bottom_panel_item_visible` | ✅ | ✅ | ✅ | ✅（后两者 4.6+ 文档标 deprecated，仍可用） |
| 打开编辑器设置 | ❌ 无公开 API。受控：找 `Editor` 菜单 `PopupMenu` 的 `Editor Settings...` 项 → `emit_signal("id_pressed", id)`（内部菜单 id，4.5=33，4.6/4.7=35） | 🟡 | 🟡 | 🟡 | 🟡 已实测（4.7） |
| 打开编辑器设置并定位页签 / 分区 | 对话框内 `TabContainer.current_tab`（General / Shortcuts）；General 页的 `SectionedInspector/Tree` 选中 meta（如 `interface/theme`）+ `emit_signal("cell_selected")` | 🟡 待实测 | 🟡 待实测 | 🟡 | 🟡 已实测（4.7） |
| 打开项目设置 | 同上：`Project` 菜单 `Project Settings...` 项 `id_pressed`（4.5=18，4.6/4.7=20）；内部 `ProjectSettingsEditor` | 🟡 | 🟡 | 🟡 | 🟡 已实测（4.7） |
| 项目设置定位页签 / 分区 | 主 `TabContainer.current_tab`（4.7 有 7 个页签）；General 页 `SectionedInspector/Tree` 选中 meta（如 `application/run`）+ `cell_selected` | 🟡 待实测 | 🟡 待实测 | 🟡 | 🟡 已实测（4.7） |
| 枚举主菜单条目 | `MenuBar` 子节点 `PopupMenu` 的公开 getter（`get_item_count/text/id/shortcut/submenu_node`） | ✅ 只读 | ✅ 只读 | ✅ 只读 | 🟡 已实测（只读枚举可靠；id 跨版本会变） |
| 触发菜单项 / 弹指定菜单 | 对菜单 `PopupMenu` `emit_signal("id_pressed", id)` 可触发编辑器动作（不显示菜单）；没有公开 API 列出或打开右键菜单；`popup()` 视觉弹出未测 | 🟡 | 🟡 | 🟡 | 🟡 已实测（触发） |
| 枚举 / 打开 / 执行命令面板条目 | `EditorInterface.get_command_palette()` 只绑定 `add_command` / `remove_command`；无枚举、`open_popup`、`execute_command` | ❌ | ❌ | ❌ | ❌ 已实测；只能用 Ctrl+Shift+P 打开后读 UI Tree |
| 公开的编辑器对话框 | `EditorInterface.popup_quick_open` / `popup_node_selector` / `popup_property_selector` / `popup_method_selector` / `popup_create_dialog`（experimental）；`popup_dialog*` 包 `Window.popup_exclusive` | ✅ | ✅ | ✅ | 🟡 已实测 quick open：全部是 `exclusive=true` 的模态窗口 |
| 聚焦控件 | `Control.grab_focus()` | ✅ | ✅ | ✅ | ✅（会抢键盘焦点） |
| 聚焦 / 选中检查器属性行 | `EditorProperty.select()`（默认 `focusable=-1` 不抢焦点）→ 设 `is_selected` 与 `EditorInspector.get_selected_path()`；行在折叠的 section 里时 4.7 先 `EditorInspector.expand_all_folding()` | ✅ select | ✅ select / ❌ expand | ✅ | 🟡 已实测（4.7） |
| 选中 / 编辑节点、资源 | `EditorInterface.edit_node()`（同时选中并进检查器）、`edit_resource()`、`inspect_object()`、`get_selection().add_node()`；`select_file()` / `FileSystemDock.navigate_to_path()` | ✅ | ✅ | ✅ | ✅ 已实测（`inspect_object` 的 `for_property` 不选属性，见 §2.5） |
| 输入模拟（键 / 鼠标） | `Input.parse_input_event()`；`Viewport.push_input()` | ✅ | ✅ | ✅ | 🟡 已实测：嵌入模式基本可用；GUI 多窗口下合成 Esc 关不掉原生对话框、模态期间事件被丢弃；鼠标点击会改状态和焦点 |
| 高亮覆盖层盖到弹出菜单 / 对话框内部 | 现有 `base_control` 上的 overlay `Control` 盖不到 `PopupMenu` / 设置对话框（都是 `Window`，独立 Viewport / 原生窗口） | — | — | — | ❌ 已实测（`embedded=false` / `embed_subwindows=true` 事实） |

## 1. 功能入口发现

### 1.1 主菜单栏（`MenuBar` + `PopupMenu`）【已实测 + 源码】🟡

- 编辑器启动时在 `EditorTitleBar` 下放 `MenuBar`（完整菜单模式）或一个 `MenuButton`（紧凑模式）。默认桌面配置（`interface/editor/appearance/use_embedded_menu=false`、`collapse_main_menu` 在桌面为 false）走 `MenuBar`；菜单类型由 `_update_main_menu_type()` 决定并在切换时重建。[editor_node.cpp:8189-8286][s-en-menu-type]
- 五个主菜单 `Scene` / `Project` / `Debug` / `Editor` / `Help` 都是 `PopupMenu`（`memnew(PopupMenu)`，名字通过 `_add_to_main_menu()` → `set_name()` 设置）。[editor_node.cpp:9037-9056][s-en-menus]｜[editor_node.cpp:8184-8187][s-en-menu-add] 其中 Project 菜单含 `Tools` 子菜单（`add_submenu_node_item`）[editor_node.cpp:8091][s-en-project-menu]；Editor 菜单含 `Editor Settings...`、`Command Palette...`、`Editor Docks` 子菜单（真实 `PopupMenu` 节点，12 项）、`Editor Layout` 子菜单。[editor_node.cpp:8098-8152][s-en-settings-menu]
- **实测（4.7 headless，英文/中文界面一致）**：`base_control.find_children("*", "MenuBar", true, false)` 得 1 个；其 5 个 `PopupMenu` 子节点条目数 24 / 14 / 15 / 14 / 13，可用公开 getter 逐项读出 `text`、`id`、`shortcut.resource_name`、`keys`（`Shortcut.events[0].as_text()`）与 `get_item_submenu_node(i)`。全树 `PopupMenu` 节点总数 491（绝大多数是 `OptionButton` 等的内部弹窗），说明「拿到菜单节点」必须从 `MenuBar` 或按已知菜单名向下找，不能全树泛搜。
- 菜单文本来自 `Shortcut.resource_name`（`PopupMenu.add_shortcut` 的 item text = `p_shortcut->get_name()`）[popup_menu.cpp:1908-1916][s-popup-shortcut]；而 `TTRC()` 在 4.5/4.6/4.7 都是空宏 `(m_value)` [ustring.h:749][s-ttrc]，所以主菜单标题、主屏按钮标题、菜单条目默认都是**英文固定串**（探针在 `zh_Hans` 界面下确认 `Script`、`Editor Settings...`、`Project Settings...` 仍是英文；只有设置分区等用 `TTR()` 的显示文本是中文）。
- **版本 / 结构注意**：菜单项 `id` 是 `EditorNode::MenuOptions` 内部枚举。实测 4.7 里 `Project Settings...` = 20、`Editor Settings...` = 35；按 tag 枚举顺序数得 4.6 相同（20 / 35），4.5 是 18 / 33。[editor_node.h:143-228][s-en-enum]｜[4.6 editor_node.h:161-189][s46-enum]｜[4.5 editor_node.h:158-186][s45-enum] 因此 **不要跨小版本硬编码 id**，用「菜单名 + 条目文本 / shortcut 名字」匹配，或运行时用文本在 `PopupMenu` 里查 index 再取 id。
- **已知边界**：插件可以往主菜单加东西（`add_tool_menu_item` / `add_submenu_item` → Project → Tools；`get_export_as_menu()` → Scene → Export As；Debug 菜单由 DebuggerEditorPlugin 组装），所以条目应运行时枚举，不要离线写死。macOS 原生全局菜单 / `collapse_main_menu=true` 时结构变成 `MenuButton` 弹窗套子菜单，本次未在实机验证【待实测】。

### 1.2 面板菜单 / 右键菜单【源码】❌（发现 / 打开）

- 场景树、文件系统、脚本编辑器、检查器等的右键菜单是**按需创建/弹出的临时 `PopupMenu`**，没有公开常驻引用，也没有「列出某区域的右键菜单」或「打开某区域右键菜单」的 API。
- 公开的只有扩展方向：`EditorPlugin.add_context_menu_plugin(EditorContextMenuPlugin)` 往编辑器已有上下文菜单追加条目。[EditorPlugin 文档][d-ep] 这是「写」不是「读 / 触发」。[EditorContextMenuPlugin 文档][d-ctx]
- 故首版目录不应收录「右键菜单里的某项」作为可自动带到的入口；最多讲解「在场景树右键某节点」并用 overlay 高亮区域 + 文字说明（模拟右键见 §3，不建议）。

### 1.3 命令面板 `EditorCommandPalette`【已实测 + 源码】❌（枚举 / 打开 / 执行）

- `EditorInterface.get_command_palette()` 是公开方法，返回 `EditorCommandPalette`（继承 `ConfirmationDialog`）。[editor_interface.cpp:82-84][s-ei-palette]｜[EditorInterface 文档][d-ei]｜[EditorCommandPalette 文档][d-cp]
- 绑定给脚本的方法**只有** `add_command` 与 `remove_command`；`open_popup()`、`get_actions_list()`、`execute_command()` 都只是 C++ 方法，不在 `_bind_methods()` 里。[editor_command_palette.cpp:156-159][s-palette-bind]｜[editor_command_palette.cpp:194-206][s-palette-open]｜[editor_command_palette.cpp:208-212][s-palette-list]｜[editor_command_palette.cpp:253-270][s-palette-exec]｜[editor_command_palette.h:78-100][s-palette-h]
- **实测（4.7）**：`cp.has_method("open_popup") == false`、`has_get_actions_list == false`、`has_execute_command == false`、`has_add_command/has_remove_command == true`。用 Ctrl+Shift+P（`editor/command_palette` 默认快捷键）可打开面板：headless 与 GUI 都成功；命令列表只存在于打开后的内部 `Tree` 里——探针读到 7 个分区、79 条命令（`Editor` 49、`Script Editor` 1 等），每条带显示文本与 key（如 `editor/about`）。
- 结论：命令面板**只能作为「用户自己开的搜索入口」**（且首版决策已明确不做命令面板入口）；插件无法用公开 API 枚举或按 key 执行命令，靠打开后读 UI Tree 文本枚举属于 ❌ 不推荐的脆弱路径。打开面板后 `open_popup()` 内部会 `grab_focus()` 到搜索框并清空文本 [editor_command_palette.cpp:194-206][s-palette-open]，面板是 `exclusive` 窗口（见 §4）。

### 1.4 停靠面板与底部面板【已实测（4.7）+ 4.5 源码】✅（4.6+）/ ❌（4.5 内置）

- **4.6 起所有内置面板都是 `EditorDock`**（已注册类，继承 `MarginContainer`）：`EditorDock` 绑定 `open()` / `make_visible()` / `close()` 与 `title` / `layout_key` / `default_slot` 等属性与 `opened` / `closed` 信号。[editor_dock.cpp:70-127][s-dock-bind]｜[EditorDock 文档][d-dock] 4.7 源码中内置面板类全部 `public EditorDock`：`SceneTreeDock`、`FileSystemDock`、`InspectorDock`、`GroupsDock`、`SignalsDock`、`HistoryDock`、`ImportDock`、`EditorLog`、`EditorDebuggerNode`、`EditorAudioBuses`、`AnimationPlayerEditor`、`ThemeEditor`、`TileMapLayerEditor` 等。[4.7 各 dock 头文件示例][s-dock-classes]｜[editor_node.cpp:9169-9191][s-en-docks]｜[editor_node.cpp:9244-9251][s-en-bottom]
- **实测（4.7 headless 与 GUI）**：`base.find_children("*", "EditorDock", true, false)` 在空工程启动后拿到 **25** 个实例：12 个常驻槽位面板（Scene、Import、FileSystem、History、Output、Debugger、Audio、Animation、Shader Editor、Inspector、Signals、Groups）+ 13 个挂在内部隐藏容器 `@Control@66` 下的上下文面板（Search Results、AnimationTree、MeshLibrary、ResourcePreloader、ShaderFile、SpriteFrames、Theme、Polygon、TileSet、TileMap、Replication、MSBuild、GridMap）。数量与内部容器名都不是稳定契约，**按类名查**才是稳的。
- 内置面板的 `title` 属性为空串，节点 `name` 是英文标题（如 `Output`、`Inspector`，`TTRC` 空宏所以中文界面也不变）；路径形如 `@VBoxContainer@15/.../DockSlotLeftUR/Scene`、`@EditorBottomPanel@8114/Output`，包含自动生成的 `@类@编号`，**跨版本/加载顺序会变**，不要存内部节点路径。
- **4.5 没有 `EditorDock` 类**（4.5 tag 中 `editor/docks/editor_dock.h` 不存在；`EditorPlugin.add_dock` / `remove_dock` 也不存在，二者是 4.6 新增）。4.5 的内置面板直接是 `VBoxContainer` / `HBoxContainer`：`SceneTreeDock : VBoxContainer`、`FileSystemDock : VBoxContainer`、`InspectorDock : VBoxContainer`、`EditorLog : HBoxContainer`。[4.5 scene_tree_dock.h:47][s45-scenetree]｜[4.5 filesystem_dock.h:81][s45-fs]｜[4.5 inspector_dock.h:46][s45-insp]｜[4.5 editor_log.h:41][s45-log] 4.5 的内部 `EditorDockManager` 没有 `make_visible` 公开入口，所以 **4.5 无法用公开 API 打开内置 dock / 底部面板**（只能快捷键，如 `Ctrl+J` 切换上次底部面板 `editor/toggle_last_opened_bottom_panel` [editor_node.cpp:8855][s-en-toggle-panel]）。
- 插件自己的面板：`EditorPlugin.add_dock(EditorDock)` / `remove_dock()`（4.6+；[editor_plugin.cpp:132-138][s-ep-adddock]｜[EditorPlugin 文档][d-ep]）；旧接口 `add_control_to_dock` / `add_control_to_bottom_panel` 在 4.5–4.7 都存在，但 4.6+ 文档标 deprecated（4.6/4.7 内部会把控制节点包进一个新 `EditorDock` 底部面板 [editor_bottom_panel.cpp:241-260][s-bottom-add]）。`EditorPlugin.make_bottom_panel_item_visible(control)` / `hide_bottom_panel()` 在 4.5–4.7 都可用。[editor_plugin.cpp:576-582][s-ep-bind]｜[4.5 editor_plugin.cpp:538-544][s45-plugin]

### 1.5 设置页签、检查器与弹窗【已实测（4.7）+ 源码】

- **检查器**：`EditorInterface.get_inspector()` 返回已注册类 `EditorInspector`；公开方法 `edit(object)`、`get_edited_object()`、`get_selected_path()` 以及 4.7 新增的 `expand_all_folding()` / `collapse_all_folding()` / `expand_revertable()`。[editor_inspector.cpp:6222-6243][s-insp-bind]｜[EditorInspector 文档][d-insp] `EditorProperty` 是已注册类，公开 `select(focusable=-1)` / `deselect()` / `is_selected()` / `get_edited_property()` / `get_edited_object()`。[editor_inspector.cpp:1611-1632][s-insp-prop-bind]
- **编辑器设置**：内部 `EditorSettingsDialog`（继承 `AcceptDialog`，未出现在 `register_editor_types.cpp`，但 `GDCLASS` 在首次实例化时会自动注册类与 `_bind_methods` 里绑定的方法 [object.h:292-313][s-object-init]）。节点名是自动生成的 `@EditorSettingsDialog@1023`（实测），只能按类名 `find_children("*", "EditorSettingsDialog", true, false)` 找。结构：`TabContainer`（2 页：`General`、`Shortcuts`；页签标题英文）[editor_settings_dialog.cpp:962-1044][s-esd-ctor]；General 页是 `SectionedInspector`（`HSplitContainer`，内部左侧 `Tree` + 右侧 `EditorInspector`）。**实测** sections：12 个顶级分区，metadata 稳定为英文 key：`interface`（7 个子项，含 `interface/theme` 等）、`asset_store`、`network`、`filesystem`、`text_editor`、`editors`、`run`、`debugger`、`version_control`、`input`、`project_manager`、`export`；显示文本在中文界面会本地化（`界面`、`网络`、`文本编辑器`…），所以**按 metadata 定位、不要按显示文本**。
- **项目设置**：内部 `ProjectSettingsEditor`（继承 `AcceptDialog`，自动名 `@ProjectSettingsEditor@2605`；`EditorSettingsDialog` 与 `ProjectSettingsEditor` 都在 `EditorNode` 构造时 `add_child` 到 `gui_base` [editor_node.cpp:8891-8896][s-en-dialogs]）。**实测**主 `TabContainer` 在 4.7 有 7 页：`General`、`Input Map`、`Localization`、`Globals`、`Plugins`、`GDExtension`、`Import Defaults`（局部页内还有子 `TabContainer`）；General 页的 `SectionedInspector` 顶级 metadata 14 个（`application`、`application/run` 等）。
- **内部方法不可从脚本调用**：`EditorSettingsDialog` 只绑定了 `_update_shortcuts` / `_settings_changed`（4.6 起多一个 `restart_requested` 信号）[editor_settings_dialog.cpp:955-960][s-esd-bind]；`ProjectSettingsEditor` 只绑定了 `queue_save` 与 `_update_action_map_editor`[project_settings_editor.cpp:691-695][s-psd-bind]。所以 `popup_edit_settings`、`set_current_section`（4.7 C++ 内部方法，4.5/4.6 连包装都没有）、`popup_project_settings`、`set_general_page`、`set_filter` 都**不在 ClassDB 方法表里**：探针 `has_method(...)` 全部为 `false`（`Object.callp` 只查 `ClassDB::get_method(get_class_name(), p_method)` [object.cpp:820-826][s-object-call]），只有继承自 `AcceptDialog`/`Window` 的 `popup_centered`、`hide` 等可用。4.5 / 4.6 的绑定情况相同。[4.5 editor_settings_dialog.cpp:871-874][s45-esd-bind]｜[4.6 editor_settings_dialog.cpp:918-923][s46-esd-bind]｜[4.5 project_settings_editor.cpp:679-683][s45-psd-bind]｜[4.6 project_settings_editor.cpp:679-683][s46-psd-bind]
- **弹窗**：`EditorSettingsDialog`、`ProjectSettingsEditor`、`EditorCommandPalette`、`EditorQuickOpenDialog`、`EditorFileDialog` 等全部是 `Window` 子类（`AcceptDialog` 构造时 `set_transient(true)`、`set_exclusive(true)`、`set_clamp_to_embedder(true)` [dialogs.cpp:468-475][s-dialog-ctor]）。它们在场景树里挂在 `gui_base`（即 `base_control`）下面，但**不是 `CanvasItem`**，是独立 `Window`（嵌入模式也有自己的 `Viewport`；GUI 多窗口模式下 `is_embedded()==false`，是独立原生窗口）。`Window` 总数在探针工程启动后约 1183–1185 个（大量来自 `OptionButton`/`Tree` 的隐藏弹窗与 `AcceptDialog`），所以也不应全树乱搜，按已知类名查。

## 2. 导航能力

### 2.1 切主屏（✅ 公开、4.4–4.7 都在）

- API：`EditorInterface.set_main_screen_editor(name)`，实现是 `EditorMainScreen::select_by_name(name)` → 在 `EditorMainScreenButtons` 的按钮里找 `get_text() == p_name` 的按钮并 `select(i)`；找不到会 `ERR_FAIL_MSG` 并保持原状。[editor_interface.cpp:431-433][s-ei-ms]｜[editor_main_screen.cpp:157-206][s-ms-select]｜[EditorInterface 文档][d-ei]
- 按钮标题（也是 `name` 合法值）：`2D`、`3D`、`Script`、`Game`、`Asset Store`（内置主屏插件 `get_plugin_name()` 返回 `TTRC("...")`；`TTRC` 为空宏 → 永远英文，中文界面实测同样接受这五个名字）。[editor_main_screen.cpp:262-280][s-ms-add]｜[canvas_item_editor_plugin.h:645][s-ms-2d]｜[node_3d_editor_plugin.h:1065][s-ms-3d]｜[script_editor_plugin.h:485][s-ms-script]｜[game_view_plugin.h:315][s-ms-game]｜[asset_library_editor_plugin.h:415][s-ms-asset]｜[ustring.h:749][s-ttrc]
- **实测（4.7，headless 英文 / headless 中文 / GUI）**：五个名字逐个切换均成功；切到 `Game` 只是切主屏视图，不会启动游戏；被 feature profile 隐藏的主屏会在 `select()` 里直接返回（源码 `!buttons[p_index]->is_visible()`）；传入非法名字会报错且不切换。【源码 + 实测】
- **读当前主屏没有公开 getter**（沿用 `selection-anchor-apis` 结论）。实测可用：在 `EditorMainScreenButtons` 的直接子 `Button` 里读 `button_pressed`；或听 `EditorPlugin.main_screen_changed(screen_name)`（名字为英文主屏名）。这是内部节点读取，🟡。
- 主屏内容容器：`EditorInterface.get_editor_main_screen()` 返回 `VBoxContainer`（实测路径 `.../@EditorMainScreen@160/MainScreen`，5 个主屏子节点）；`get_base_control()` 是编辑器根 `Panel`（`gui_base`）。二者可用来定位主屏区域与叠 overlay。[editor_interface.cpp:410-416][s-ei-base]
- 快捷键兜底：`Ctrl+F1`–`F5`（`editor/editor_2d`…`editor/editor_assetlib`）[editor_node.cpp:9000-9004][s-en-mainscreen-keys]；合成键在 4.7 两种模式下都实测能切主屏（见 §3）。另有 `editor/editor_next/prev`。

### 2.2 打开 / 聚焦停靠面板与底部面板

- **4.6+ 推荐**：`base_control.find_children("*", "<内部类名>", true, false)` 拿节点，`dock.make_visible()`（等价 `EditorDockManager::open_dock(dock, true)`）[editor_dock.cpp:151-168][s-dock-api]｜[editor_dock_manager.cpp:655-732][s-dockmgr-open]。
  - `make_visible()` 对已打开的 dock 只切到该 tab（`_make_dock_visible(p_dock, false)`，不会 `grab_focus` 到 tab bar；注意内部 `focus_dock()` 才会 `grab_focus` 到 tab bar）；对已关闭的 dock 会 `open_dock(this, true)` 并 `set_tab_index(..., p_set_current)`。[editor_dock_manager.cpp:655-716][s-dockmgr-open][s-dockmgr-visible]
  - **实测（4.7 headless 与 GUI）**：对 `ImportDock`、`HistoryDock`、`SignalsDock`、`GroupsDock`（初始 `vis=false` 或被别的 tab 盖住）调用 `make_visible()` 后均 `is_visible_in_tree()==true`；对底部 `EditorLog`、`EditorDebuggerNode` 同样打开成功；`EditorPlugin.hide_bottom_panel()` 把 Output 隐藏后 `EditorLog.make_visible()` 又能打开；全过程键盘焦点持有者不变（headless 是主屏按钮 `Script`，GUI 也是 `Script`）。【已实测】
  - 常用内部类名（4.7）：`SceneTreeDock`（Scene）、`FileSystemDock`（FileSystem，也有 `EditorInterface.get_file_system_dock()`）、`InspectorDock`（Inspector，也有 `get_inspector()`）、`HistoryDock`、`ImportDock`、`SignalsDock`、`GroupsDock`、`EditorLog`（Output）、`EditorDebuggerNode`（Debugger）、`EditorAudioBuses`（Audio）、`AnimationPlayerEditor`（Animation）。这些类名是 C++ 内部类（未写进类参考，但 `EditorDock` 是注册类，`find_children` 按 `is_class()` 可匹配）。
- **4.5**：内置面板没有 `EditorDock`，也就没有 `make_visible()`；只能靠快捷键（例如 `Ctrl+J` 的 `editor/toggle_last_opened_bottom_panel` 切换上次底部面板；`Ctrl+Alt+P` 的 `editor/filter_files` 是聚焦文件系统过滤框，不是打开面板）。**首版若必须支持 4.5，内置 dock 自动带路应降级为「讲解 + 高亮区域 / 提示快捷键」，或在 4.5 上禁用 dock 类 recipe。**【源码 + 4.5 无实机】
- **底部面板**：4.6+ 用 `EditorDock.make_visible()`；4.5–4.7 通用的是插件自己面板的 `EditorPlugin.make_bottom_panel_item_visible(control)` / `hide_bottom_panel()`。[editor_plugin.cpp:576-582][s-ep-bind]

### 2.3 打开编辑器设置 / 项目设置并定位【已实测（4.7）】🟡

没有 `EditorInterface.open_editor_settings()` 之类的公开入口；受控路径是「主菜单 `PopupMenu` → 触发对应菜单项」：

1. 在 `MenuBar` 的子 `PopupMenu` 里按条目文本（`Editor Settings...` / `Project Settings...`）或 `shortcut.resource_name` 找 index；`var id := menu.get_item_id(index)`；`menu.emit_signal("id_pressed", id)`。这走 `EditorNode::_menu_option` → `_menu_option_confirm` 的真实分支：`EDITOR_OPEN_SETTINGS` 调 `editor_settings_dialog->popup_edit_settings()`，`PROJECT_OPEN_SETTINGS` 调 `project_settings_editor->popup_project_settings()`。[editor_node.cpp:3861-3863][s-en-open-esd]｜[editor_node.cpp:3670-3672][s-en-open-psd]｜[editor_node.cpp:2065-2067][s-en-menuopt]
   - `id` 是内部枚举，4.5 与 4.6/4.7 不同（见 §1.1）；**文本 / shortcut 名匹配**更稳，因为 `TTRC` 空宏让文本固定为英文。
   - **实测**：headless（嵌入）与 GUI 均成功打开对话框（`visible=true`）；默认焦点落在对话框自己的搜索 `LineEdit`（`focus_owner=@EditorSettingsDialog.../LineEdit`）；`popup_edit_settings` / `popup_project_settings` 会 `_focus_current_search_box()` 聚焦搜索框并恢复上次窗口尺寸。[editor_settings_dialog.cpp:213-247][s-esd-popup]｜[project_settings_editor.cpp:54-78][s-psd-popup]
2. 页签：对话框内 `TabContainer`（General / Shortcuts）。实测直接设 `tc.current_tab = 1` 成功切到 Shortcuts（`current_tab==1`），无需模拟点击。
3. 分区（General 页）：`SectionedInspector` 的 `Tree`。C++ 里 `_section_selected` 连在 Tree 的 `cell_selected` 信号上，读取 `get_selected()` 的 metadata 作为分区 key，然后更新右侧 inspector 的过滤前缀与行。[editor_sectioned_inspector.cpp:149-158][s-sec-sel]｜[editor_sectioned_inspector.cpp:385][s-sec-conn]｜[editor_sectioned_inspector.cpp:269-300][s-sec-meta]
   - **实测（headless 与 GUI）**：递归找到 metadata 为 `interface/theme` 的 `TreeItem`，`item.select(0)` + `tree.emit_signal("cell_selected")`，6–8 帧后右侧 `EditorInspector` 行从 38 行（全部分区）变为 18 行，前几项变为 `follow_system_theme`、`style`、`color_preset` 等 → 分区真的切过去了。项目设置同理：General 页 tree 递归找到 `application/run` 选中并 emit → `tr.get_selected().get_metadata(0)=="application/run"`；主 `TabContainer.current_tab = 1` 切到 `Input Map` 成功。
   - （C++ 里 `SectionedInspector::set_current_section` 只负责选中 item + 滚动，不直接更新过滤，且与 `EditorSettingsDialog::set_current_section` 一样未绑定给脚本。[editor_sectioned_inspector.cpp:161-167][s-sec-set]）这是**内部 UI 结构 + 公开 `Tree` API + 内部信号名**的组合（🟡 脆）：树结构、metadata key、信号名跨版本需要回归；4.5/4.6 源码里 `SectionedInspector` 与 `EditorSettingsDialog` 结构一致但未实机验证【待实测】。
4. **模态代价**：这两个对话框都是 `AcceptDialog`（`exclusive=true`）[dialogs.cpp:468-475][s-dialog-ctor]，打开期间编辑器主窗口被阻塞（见 §4）。且同时只能存在一个独占子窗口：探针曾因设置对话框没关就开项目设置，打印 `Attempting to make child window exclusive, but the parent window already has another exclusive child...` [window.cpp:1155-1167][s-win-exclusive-err]。所以插件在打开前应检查（例如已知对话框节点 `visible`，或 `Window.get_focused_window()`（4.5+）），打开后不可再串联第二个模态对话框。

### 2.4 弹菜单 / 对话框

- **弹出主菜单本体**：主菜单就是 `PopupMenu` 节点（`Window` 子类），源码里它们由 `MenuBar` 管理。探针只验证了「枚举」与「`emit_signal("id_pressed", id)` 触发动作（不显示菜单）」。若要让菜单真的在屏幕上弹出来，需要自行算菜单栏按钮矩形并 `menu.popup(rect)`（公开方法），本次未测【待实测】；且即使弹出，`PopupMenu` 是独立 `Window/Viewport`，`base_control` 上的高亮画不到菜单项上（§4.3）。
- **公开的编辑器对话框 API**（4.4–4.7 都有，[EditorInterface 文档][d-ei]）：
  - `popup_quick_open(callback, base_types)`：打开 `EditorQuickOpenDialog`（快速打开资源），只接受 `Resource` 派生类型。[editor_interface.cpp:550-566][s-ei-quick]｜[editor_node.cpp:9540-9541][s-en-quickopen] 实测：`vis=true`、`exclusive=true`、默认聚焦搜索框；headless 为嵌入（`embedded=true`），GUI 为独立原生窗口（`embedded=false`）；`hide()` 可关闭。
  - `popup_node_selector(callback, valid_types, current_value)`、`popup_property_selector`、`popup_method_selector`、`popup_create_dialog`（experimental）：都是编辑器自带选择/创建对话框，需要回调接收结果，会**要求用户在对话框里做选择**（不是纯导航）。
  - `popup_dialog(dialog, rect)` / `popup_dialog_centered*`：内部调用 `Window.popup_exclusive*` [editor_interface.cpp:471-489][s-ei-popup]，专门把调用者的对话框以**独占模态**方式挂到编辑器；`EditorQuickOpenDialog` 等 AcceptDialog 即使自己调 `popup_centered_clamped` 也因 `AcceptDialog` 默认 `exclusive=true` 而模态。
  - 结论：公开弹窗 API 全部是模态窗口（阻塞编辑器输入直到关闭），适合「用户主动确认打开某功能对话框」但不适合「非阻塞带路」；首版若要守「不阻塞输入」，要么跳过这些对话框类功能，要么在同意模型里单列「会打开编辑器模态窗口」并提示用户 Esc 关闭。

### 2.5 聚焦控件、属性行，选中 / 展开节点与资源

- **通用控件**：`Control.grab_focus()` 公开可用，但会改键盘焦点（抢焦点）。非模态替代是插件自己的 overlay 画高亮框（不改焦点/不点）。【文档 + 实测】
- **节点**：`EditorInterface.edit_node(node)` → `EditorNode::push_item(node)`，会进检查器并在节点属于当前场景时**同时选中**。实测：`open_scene_from_path("res://probe_scene.tscn")` 后 `edit_node(root)`，`get_selection().get_selected_nodes()==[ProbeRoot]`、`get_inspector().get_edited_object()==ProbeRoot`。选择本身也可用 `EditorSelection.add_node/clear`。[EditorSelection 文档][d-sel][editor_interface.cpp:691-693][s-ei-editnode]｜[editor_node.cpp:1728-1730][s-en-editnode]｜[editor_node.cpp:3018-3030][s-en-push]｜[EditorInterface 文档][d-ei]
- **场景树展开**：`EditorSettings` 的 `docks/scene_tree/auto_expand_to_selected` 默认 `true` [editor_settings.cpp:709][s-settings-autoexpand]，开启时选中节点会触发场景树自动展开到该项（`SceneTreeDock::set_auto_expand_selected`，本次探针未单独断言展开）；但把某个场景节点映射到场景树里的 `TreeItem` 没有公开 API（`SceneTreeDock` 内部 Tree 是私有成员）。首版若要「展开某节点」，依赖 `edit_node`/`EditorSelection.add_node` + 默认自动展开即可，逐项自行展开属内部操作（🟡 未测）。
- **资源**：`EditorInterface.edit_resource(res)` 在检查器编辑资源（实测 `ProbeRes` 进入 inspector）；`EditorInterface.select_file("res://data.tres")` 实测在文件系统选中（`get_selected_paths()==["res://data.tres"]`，`get_current_path()==res://data.tres`）。`FileSystemDock.navigate_to_path(path)` 是公开方法（4.4–4.7）。[editor_interface.cpp:661-663][s-ei-selectfile]｜[editor_interface.cpp:687-689][s-ei-editnode]｜[filesystem_dock.cpp:874-878][s-fsd-nav]｜[filesystem_dock.cpp:3809-3810][s-fsd-select]｜[FileSystemDock 文档][d-fsd]
- **脚本行**：`EditorInterface.edit_script(script, line, column, grab_focus)`（4.4–4.7；line 0-based；若用户配置了外部脚本编辑器，会由外部编辑器接管打开；本项目 #23/#25 已实测 `set_main_screen_editor("Script")` + `edit_script(..., grab_focus=false)` 不抢焦点 [docs/agents/editor-e2e.md:47-51]）。[editor_interface.cpp:695-697][s-ei-editnode]｜[EditorInterface 文档][d-ei]
- **检查器属性行**（重点）：
  - `EditorInterface.inspect_object(obj, for_property, inspector_only)` 文档写「Shows the given property ... in the Inspector dock」，但**实测并没有选中/定位属性行**：清空后 `inspect_object(root, "position", true)` 只把对象放进 inspector，`get_selected_path()` 仍为空串；源码里 `p_property` 只被存进 `editor_history`，`_edit_current()` 不会用它选行。[editor_node.cpp:3018-3030][s-en-push]｜[editor_node.cpp:3096-3112][s-en-history]
  - 可行路径：遍历 `EditorInterface.get_inspector().find_children("*", "EditorProperty", true, false)`，按 `get_edited_property()` 找到行，再调 **`EditorProperty.select()`**（默认 `focusable=-1` → 只设 `selected=true` 并 `queue_redraw` + 发 `selected` 信号，不 `grab_focus`；`select(i>=0)` 才会让子控件抢焦点）。[editor_inspector.cpp:1089-1112][s-insp-prop-select]
  - **实测（4.7 headless 与 GUI）**：对 `Node2D` 的 `position` 行调用 `select()` → `is_selected()==true`、`EditorInspector.get_selected_path()=="position"`、键盘焦点持有者不变（仍是 `Script` 主屏按钮或场景过滤框）。但刚 `edit_node` 后 28 个属性行的 `is_visible_in_tree()` 都是 `false`：行在折叠的 `EditorInspectorSection` 里（父 `VBoxContainer` `visible=false`）；先调 4.7 新增的 `EditorInspector.expand_all_folding()` 后 28 行全部可见，`select()` 才作用在可见行上。[editor_inspector.cpp:5403-5413][s-insp-expand] 4.5/4.6 没有 `expand_all_folding`（4.7 新增，见 §6），如何展开 section 只能点标题/改设置或内部调用【待实测】。
  - 即：**选行可做（4.7 验证），跨 4.5/4.6 与折叠状态需降级**（行不可见时 `select()` 仍会改 `get_selected_path()`，但用户看不到高亮，需要 overlay 自己画或提示）。

## 3. 点击与事件模拟

### 3.1 机制与源码事实【源码】

- `Input.parse_input_event(event)`（文档：向引擎喂一个输入事件，可人工触发输入；也生成 `Node._input` 调用 [Input 文档][d-input]）：把事件放进输入缓冲/派发（`Input::_parse_input_event_impl` 末尾调平台 `event_dispatch_function`）。[input.cpp:1519-1558][s-input-parse]｜[input.cpp:1045-1049][s-input-dispatch] 桌面 Windows 下 `DisplayServerWindows::_dispatch_input_event` 按当前活动原生窗口 / popup 列表转发事件；[display_server_windows.cpp:5131-5150][s-dsw-dispatch]；headless 只有 `input_event_callback` 直接交给主窗口。[display_server_headless.cpp:44-52][s-dsh-dispatch]
- `Viewport.push_input(event, in_local_coords=false)`：直接把事件注入指定 Viewport，按 `_input` → Control `_gui_input` → `_shortcut_input` → `_unhandled_key_input` → `_unhandled_input` 传播；不按项目设置重映射。[Viewport 文档][d-vp]｜[viewport.cpp:3489-3551][s-vp-push] 在嵌入子窗口模式下，主窗口收到事件后若命中 `subwindow_focused` 会整体转给嵌入窗口并 `return`。[viewport.cpp:3526-3530][s-vp-subwin]
- 快捷键：按键进入 Viewport 后先过 `_input` 组和 GUI；未被消费则进入 `_push_shortcut_input_internal` → `_shortcut_input` 组（`EditorNode::shortcut_input` 在这里处理 `editor/editor_command_palette`、`editor/editor_2d/3d/...` 等）。[viewport.cpp:3583-3615][s-vp-shortcut]｜[editor_node.cpp:409-466][s-en-shortcut]
- 鼠标点击：`Viewport::_gui_input_event` 在左键按下时对命中的可聚焦 `Control` 调 `control->grab_focus(true)`（**会改键盘焦点**），然后派发 `_gui_input`。[viewport.cpp:1974-1993][s-vp-gui-focus]
- 独占窗口阻塞：如果主窗口存在 `exclusive_child`，`Window::_can_consume_input_events()` 返回 `false`，主窗口 `push_input` 直接不消费输入（`_window_input` 在非嵌入模式下也会提前 return）。[window.cpp:2000-2031][s-win-consume][s-win-input]

### 3.2 实测矩阵（4.7-stable，2026-12-25）

| 场景 | headless 嵌入单窗口 | 真实 GUI（多窗口） |
| --- | --- | --- |
| `Ctrl+F2` / `Ctrl+F1` 切 3D/2D 主屏 | ✅ 切屏成功；焦点持有者（过滤 `LineEdit`）**不变** | ✅ 切屏成功；焦点**不变**（需无模态窗口打开时） |
| `Ctrl+Shift+P` 打开命令面板 | ✅ 面板可见 | ✅ 面板可见（无模态打开时） |
| 合成 `Esc` 关闭 Editor Settings / Project Settings / 命令面板 | ✅ 全部关掉（`visible=false`；对话框是嵌入子窗口，事件被转发进去） | ❌ 全部仍 `visible=true`：对话框是 `exclusive` 独立窗口，`Input.parse_input_event` 进了主窗口且被挡住/没送到对话框原生窗口 |
| `dlg.hide()` 关闭对话框 | ✅ | ✅（之后事件恢复） |
| 开着一个独占对话框时发快捷键 / 点主屏按钮 | —（设置窗开着时后续验证在 headless 没串测） | ❌ 全部无效（`Ctrl+F2` 不切屏、点击不切屏、`Ctrl+Shift+P` 无效），直到 `hide()` 对话框 |
| `Input.parse_input_event` 合成鼠标左键点主屏 `Script` 按钮 | ✅ 切到 Script | ✅ 切到 Script（无模态时） |
| 鼠标点击后焦点 | 变为被点的 `Button`（`Script`） | 同样变为被点的 `Button`（`Script`） |
| `EditorQuickOpenDialog`（公开 API） | 打开：`embedded=true`、`exclusive=true`、有焦点；可 `hide()` | 打开：`embedded=false`、`exclusive=true`、有焦点；可 `hide()` |

结论：

1. **能用直接 API 就不要模拟输入**。主屏、dock、脚本行、节点/资源选择、属性行选择、设置分区都有直接 API 或受控节点 API（§2）；模拟输入只在「确实没有直接入口」时才有意义，而这类入口（右键菜单、命令面板搜索、任意菜单项点击）恰好也是最脆、最容易被模态/多窗口破坏的。
2. **模拟鼠标点击风险明显高于键盘快捷键**：会改状态（按钮切换主屏、执行动作）也会改焦点；且点击位置依赖布局/缩放（headless 1024×600 vs GUI 1.5 倍缩放），跨主题/版本易漂。
3. **模拟键盘同样有状态风险**：编辑器快捷键会直接执行动作（如 Ctrl+Shift+P 打开模态面板）；模态对话框打开时合成键在 GUI 多窗口下收不到、在嵌入模式下会直接操作对话框（例如 Esc 关掉它）。若用，必须先确认当前无独占对话框（可用 `Window.get_focused_window()`（4.5+）或检查已知对话框节点 `visible`）并只发白名单快捷键。
4. **合成输入与真实按键的已知差异**（沿用仓库已有实测）：会绕过 Windows 系统级全局热键；真实按键可能被 QQ/微信等全局热键截走（详见 `docs/agents/editor-e2e.md`）。另外本项目此前记录「合成快捷键会清掉编辑器原焦点控件」，本次 4.7 探针在 headless 与 GUI 的 `LineEdit` 聚焦场景下**未复现**（`focus_is_ctl=true`）；可视为场景相关（例如焦点在弹出窗口/内嵌子窗口里时），仍建议不依赖这一点。

## 4. 焦点、模态与不变量

### 4.1 哪些动作是模态 / 抢焦点

- **模态（exclusive）**：所有 `AcceptDialog` 默认 `exclusive=true`、`transient=true`、`set_clamp_to_embedder(true)` [dialogs.cpp:468-475][s-dialog-ctor]｜[AcceptDialog 文档][d-accept]。因此：
  - 打开编辑器设置 / 项目设置（经菜单项触发其 `popup_edit_settings` / `popup_project_settings`，内部用 `popup_centered_clamped`，对话框本身 exclusive）→ **模态**，打开期间编辑器主窗口输入被阻塞。实测 headless 与 GUI 都是 `exclusive=true`。
  - 命令面板、快速打开（`EditorInterface.popup_quick_open`）、节点/属性/方法选择器、`EditorInterface.popup_dialog*` → **模态**（`popup_exclusive` 或 AcceptDialog 默认）。
  - 同一时刻只能有一个独占子窗口（重复打开会报错，见 §2.3）。
  - 注意：这是**编辑器自带 UI 的性质**，不是插件造成的；只要「替用户打开设置 / 弹窗」就必然短暂阻塞，需要决策票明确同意模型（§8 #64）。
- **非模态、不抢键盘焦点（实测）**：
  - `EditorInterface.set_main_screen_editor()`（不改 `gui_get_focus_owner()`；但 GUI 里切换主屏后编辑器可能按自己的逻辑把焦点给当前主屏 viewport，例如 `CanvasItemEditorViewport`——这是编辑器自身行为，探针在切 3D/2D 快捷键后焦点仍在原控件，开场景后焦点落到 2D 视口）。
  - `EditorDock.make_visible()`（headless 与 GUI 均未改焦点；它**不**调用 `focus_dock` 的 `grab_focus`）。
  - `EditorInterface.edit_node` / `edit_resource` / `EditorInspector.edit`（进检查器但不改键盘焦点；`edit_node` 会改选择集合，属导航效果）。
  - `EditorProperty.select()`（默认参数不抢焦点；`select(i>=0)` 会抢）。
  - `EditorInterface.select_file` / `FileSystemDock.navigate_to_path`（改文件系统选择，不改键盘焦点；未测焦点变化为常态）。
- **会抢焦点**：任何 `Control.grab_focus()`；`EditorProperty.select(i>=0)`；模拟鼠标点击（命中可聚焦控件时）；打开 AcceptDialog（焦点进入对话框的搜索框 / 默认按钮，例如设置对话框打开后 `focus_owner` 是对话框内搜索 `LineEdit`）；`EditorDockManager::focus_dock()`（C++ 内部，`make_visible` 不走它）。
- **`base` 主 Viewport 的键盘焦点**：实测打开设置/项目设置前后 `base.get_viewport().gui_get_focus_owner()` 都保持原控件（`focus_restored=true`）——因为 `AcceptDialog` 是在自己的 Viewport 里聚焦，不主动清空主 Viewport 的 key focus；关键是**模态期间输入根本进不来**。
- **窗口类型差异**：headless 默认 `multi_window=false`、`embed_subwindows=true`、`scale=1.0`；真实 GUI（`interface/multi_window/enable` 默认 `true` [editor_settings.cpp:652][s-settings-multiwin]）是 `multi_window=true`、`embed_subwindows=false`、`scale=1.5`，设置/项目设置/命令面板/快速打开都是 `is_embedded()==false` 的独立窗口。界面行为、Esc、事件路由、几何坐标都要以 GUI 为准。

### 4.2 Esc 退出、关闭与恢复

- 真实用户按 Esc：`AcceptDialog::_input_from_window` 监听 `ui_close_dialog` 动作（默认绑定 Esc；macOS Cmd+W）→ `_cancel_pressed()` → 隐藏。[dialogs.cpp:39-46][s-dialog-esc]｜[AcceptDialog 文档][d-accept]。
- 合成 Esc（`Input.parse_input_event`）：**只在嵌入单窗口（headless / `--single-window`）成立**；GUI 多窗口下实测不关（§3.2）。GUI 多窗口下插件要关闭自己打开的编辑器对话框只能 `hide()`（实测有效）或依赖用户真实按键。`hide()` 是否等价于 `cancel_pressed` 的清理未单独验证；`EditorSettingsDialog::_notification(NOTIFICATION_VISIBILITY_CHANGED)` 会在不可见时保存窗口 bounds 并 `set_process_shortcut_input(false)`，`hide()` 会触发 visibility 变化，从源码看应当同样收尾【源码推断 / 待实测】。
- 焦点归还：实测键盘焦点持有者（`LineEdit` 等）在打开/关闭对话框后保持不变；GUI 多窗口下 OS 窗口焦点在对话框关闭后是否自动回到编辑器窗口未直接测量（`Window.get_focused_window()` 可测）【待实测】。`EditorDock.make_visible` 与 `set_main_screen_editor` 不抢焦点。
- 打开设置/项目设置时若已有另一个独占窗口，会直接报错且新窗口无法成为 exclusive child（探针实测），新窗口仍可能显示但不可交互/状态异常——**插件必须在打开前做单模态检查**。

### 4.3 高亮覆盖层的边界

- 现有 `KoharuAnchorHighlight` 是挂在 `EditorInterface.get_base_control()` 下的自绘 `Control`（仓库实现）。它能盖住 `base_control` 子树里的普通 `Control`（主屏容器、dock 内容、标题栏、菜单栏本身），但**盖不到 `PopupMenu` 和对话框窗口内部**：
  - `EditorSettingsDialog` / `ProjectSettingsEditor` / `EditorCommandPalette` / `EditorQuickOpenDialog` 在场景树里是 `base` 的子节点，但类继承 `Window` 而非 `CanvasItem`（`Window extends Viewport`）；嵌入模式下它们有独立 `Viewport`，GUI 多窗口下是独立原生窗口（探针 `embedded=false`）。overlay 画不到它们内部控件上。
  - `PopupMenu` 同样是 `Window`（独立 Viewport / 原生弹出层）；弹出后菜单项不在 `base` 的绘制树里。
  - 坐标也不同：`dlg` 内控件的 `get_global_rect()` 是相对其自身 Viewport/窗口的坐标，不能直接当 `base` 坐标用。
- 可行的高亮范围因此是：主屏视口区域、停靠面板/底部面板本体与 tab 栏（`EditorDock.get_global_rect()`）、标题栏主屏按钮、`MenuBar`（菜单栏按钮区域，而非弹开的菜单项）、检查器属性行（`EditorProperty.get_global_rect()`，需行可见/已展开）。若必须在设置对话框内部高亮某个设置行，需要把 overlay `Control` 临时挂到该 `Window` 里（独立窗口内坐标）——这是往编辑器自带窗口加子节点，涉及清理与跨版本风险【待实测】；更稳妥是只打开对话框并靠对话框自己的搜索框/选中分区让用户看到目标（或在讲解面板里写清位置）。
- `set_force_draw_over_forwarding_enabled()` 的 2D/3D 视口覆盖层同样只覆盖 2D/3D 主屏视口，不覆盖 dock、菜单、对话框（见 `selection-anchor-apis` §8）。

### 4.4 插件停用 / 异常恢复

- 插件自己创建的 overlay / 面板节点：`_exit_tree()` 需移除并 `queue_free`（现有插件已有此模式）。
- 插件通过编辑器菜单打开的编辑器自带对话框（Editor Settings / Project Settings 等）**不是插件拥有的节点**，插件停用不会自动关；若插件在打开后异常/被停用，对话框可能仍开着。建议（实现阶段）：打开前记录目标对话框节点（按类名查）与 `visible` 状态；关闭/停用流程里若 `visible` 且是插件打开的，调用 `hide()`；不要 `queue_free` 或 `remove_child` 编辑器自带窗口。
- 不要强行把编辑器对话框的 `exclusive` 改成 `false` 或改其父节点——会改变编辑器自身语义（未测、不建议）。
- 插件报错中断（GDScript 运行时错误）只会中止当前协程，不会回滚已经执行的主屏切换/面板打开/对话框弹出；实现上应把「导航步骤」做成幂等、可重入且带状态清理（失败时 hide 自己持有的 overlay；编辑器对话框按上述策略处理）。

## 5. 可测性

### 5.1 GUT 无头（游戏主循环，不是编辑器）

- `tools/check.sh` 里 GUT 以 `"$GODOT" --headless --path "$ROOT" -s addons/gut/gut_cmdln.gd -gexit` 运行（`tools/check.sh:152`），是**运行项目**而不是运行编辑器；`EditorInterface` / 编辑器节点树 / dock / 对话框 / 菜单都不存在。现有测试正是把编辑器相关逻辑拆成纯函数或接口再注入假数据（如 `tests/test_koharu_anchor_collector.gd` 用假 selection/state 驱动 `KoharuAnchorCollector`）。
- 可覆盖：功能目录数据校验（字段完整性、动作类型合法、版本门槛标注、id 唯一）、关键词 / 别名匹配与排序、动作 recipe → 适配器调用的参数拼装（用 fake 适配器断言调用）、同意模型状态机、降级策略选择（4.5 禁用 dock 动作等）。
- 不能覆盖：真实编辑器节点查找、菜单项枚举与 `id_pressed`、`EditorDock.make_visible`、设置树切换、`EditorProperty.select`、模态/焦点/多窗口。

### 5.2 无头编辑器探针（`--headless --editor` + 临时副本 + 隔离 `APPDATA`）

沿用 `docs/agents/editor-e2e.md` 配方：仓库外最小工程或仓库副本 + `addons/_probe/plugin.gd`，`--headless --path . --import` 后 `--headless --editor --path . --quit-after N`。本次已实测它能断言：

- 主屏切换：读 `EditorMainScreenButtons` 子按钮 `button_pressed`（或监听 `main_screen_changed`）；`set_main_screen_editor("Script")` 等后等 6 帧断言。
- dock / 底部面板：按类名 `find_children("*","EditorDock")` / 具体类名找节点，`make_visible()` 后等 8 帧断言 `is_visible_in_tree()==true`；`hide_bottom_panel()` 后断言 `EditorLog` 不可见；再 `make_visible()` 恢复。
- 设置 / 项目设置：对主菜单 `emit_signal("id_pressed", ...)` 后等 30 帧断言对话框 `visible==true`；断言 `TabContainer.current_tab`；断言分区 Tree 选中 metadata 与右侧 `EditorProperty` 行集合变化；合成 Esc 后断言 `visible==false`（仅 headless 嵌入模式成立）。
- 检查器：`edit_node(root)` 后断言 `get_selection().get_selected_nodes()`、`get_inspector().get_edited_object()`；`expand_all_folding()` 后断言 `EditorProperty.is_visible_in_tree()`；`select()` 后断言 `is_selected()` 与 `get_selected_path()`。
- 资源：`select_file("res://data.tres")` 后断言 `get_selected_paths()`。
- 焦点：断言 `base.get_viewport().gui_get_focus_owner()` 在非点击动作前后仍为同一控件。
- **无头局限**：`multi_window=false`、`embed_subwindows=true`；合成 Esc 会关对话框（与 GUI 相反）；对话框尺寸被 1024×600 窗口挤压（设置窗 `523×167`、项目设置 `523×225`，GUI 为 `1350×1050` / `1800×1050`）——**不能在无头断言窗口尺寸/布局/高亮像素**；不能测原生窗口焦点与真实 Esc。

### 5.3 真实 GUI e2e（`--editor`，Vulkan，隔离 `APPDATA`）

- 本次探针证明可在真实 GUI 跑同一脚本并 `get_tree().quit(0)`（`--quit-after 6000` 兜底，注意 accesskit panic 偶发，重跑即可）。
- 能断言而 headless 测不到的：
  - 环境：`is_multi_window_enabled()==true`、`base.get_viewport().gui_embed_subwindows==false`、`EditorInterface.get_editor_scale()==1.5`（本机 2K）。
  - 对话框：`EditorSettingsDialog.is_embedded()==false`、`exclusive==true`；合成 Esc **不会**关闭（断言 `visible==true`），随后 `hide()` 后 `visible==false`；模态期间发快捷键/点击无效，关闭后恢复。
  - 真实键盘 Esc / 真实点击（人工或系统级工具）验证关闭与焦点归还（见 §9）。
  - 截图验收高亮位置：编辑器根视口 `get_viewport().get_texture().get_image()`；对话框若独立窗口用 `window.get_texture().get_image()`（`docs/agents/editor-e2e.md` 配方）；注意 `base` 坐标与对话框窗口坐标不同。
- 断言「到达」建议以状态为准、截图为辅：主屏按钮 pressed、dock `is_visible_in_tree()`、对话框 `visible` + `TabContainer.current_tab` + 分区 Tree 选中 metadata/右侧属性行变化、`EditorProperty.is_selected()` + `get_selected_path()`、`get_selected_paths()`；高亮用截图/像素差分核对矩形与屏幕缩放。

### 5.4 断言配方表（建议给 #67）

| 动作 | 断言（无头编辑器探针 / GUI e2e） |
| --- | --- |
| 切主屏 | 目标按钮 `button_pressed==true`（内部 `EditorMainScreenButtons`）；或收到 `main_screen_changed` 文本为英文主屏名 |
| 打开 dock / 底部面板 | 目标 `EditorDock` `is_visible_in_tree()==true`；若同槽多个 tab，父 `TabContainer.current_tab` 指向该 dock；焦点持有者不变 |
| 打开编辑器设置 | `EditorSettingsDialog.visible==true`；`TabContainer.current_tab` 符合期望；设置分区 Tree 选中项 metadata == 目标 key；右侧 `EditorInspector` 可见行集合变化 |
| 打开项目设置 | `ProjectSettingsEditor.visible==true`；主 Tab 标题 == 目标 tab；General 页 Tree 选中 metadata == 目标 section |
| 关闭对话框 | 无头：合成 Esc 后 `visible==false`；GUI：`hide()` 后 `visible==false`（或人工真实 Esc） |
| 选中属性行 | `EditorProperty.is_selected()==true` 且 `EditorInspector.get_selected_path()==目标属性`；行 `is_visible_in_tree()`（必要时先 `expand_all_folding()`） |
| 选中节点 / 资源 | `get_selection().get_selected_nodes()` 含目标；`get_inspector().get_edited_object()==目标`；`get_selected_paths()==[目标路径]` |
| 不变量 | 上述非点击动作前后 `base.get_viewport().gui_get_focus_owner()` 不变；无 `EditorSettingsDialog/ProjectSettingsEditor.visible==true` 残留 |

## 6. 版本差异：4.5 / 4.6 / 4.7

对照 4.4/4.5/4.6/4.7 四个 tag 的类参考 XML 与源码：

| 项 | 4.5 | 4.6 | 4.7 | 来源 |
| --- | --- | --- | --- | --- |
| `EditorDock` 类、`EditorPlugin.add_dock/remove_dock`、dock 的 `open/make_visible/close` | ❌（无该类；内置 dock 为 `VBoxContainer`/`HBoxContainer`） | ✅ | ✅ | [4.6 EditorDock 文档][d-dock46]｜[4.6 editor_plugin.cpp:125-130][s46-plugin]｜[4.5 头文件][s45-scenetree][s45-fs][s45-insp][s45-log] |
| 内置 dock / 底部面板程序化打开 | ❌ 只能快捷键 | ✅ `make_visible()` | ✅ | 同上 + 4.7 探针 |
| `EditorPlugin.add_control_to_dock` / `add_control_to_bottom_panel` | ✅ | ✅（文档标 deprecated，仍绑定可用） | ✅（同上） | [EditorPlugin 4.7 文档][d-ep]｜[4.5 editor_plugin.cpp:610-611][s45-plugin] |
| `make_bottom_panel_item_visible` / `hide_bottom_panel` | ✅ | ✅ | ✅ | [editor_plugin.cpp:576-582,653-654][s-ep-bind] |
| `EditorInterface.set_main_screen_editor` / `popup_quick_open` / `popup_dialog*` / `get_command_palette` / `select_file` / `edit_node` / `edit_script` / `inspect_object` | ✅ | ✅ | ✅ | 4.4–4.7 `doc/classes/EditorInterface.xml` 差分（4.5 起仅新增 `close_scene`、`get_open_scene_roots`；4.6 新增 3D snap / `set_object_edited` 等；4.7 新增 `get_unsaved_scenes`）[4.7 XML][s-ei-xml] |
| `EditorCommandPalette` 绑定方法 | 只有 `add_command` / `remove_command` | 同 | 同 | [4.5 cpp:156-157][s45-palette]｜[4.7 cpp:156-159][s-palette-bind] |
| `EditorProperty.select/deselect/is_selected/get_edited_property` | ✅ | ✅ | ✅ | 4.4–4.7 `doc/classes/EditorProperty.xml` 差分；[4.7 XML][s-prop-xml]｜[文档][d-prop] |
| `EditorInspector.expand_all_folding` / `collapse_all_folding` / `expand_revertable` | ❌ | ❌ | ✅ | 4.4–4.7 `EditorInspector.xml` 差分；[4.7 cpp:5403-5413][s-insp-expand] |
| `EditorSettingsDialog::set_current_section`（C++ 内部，未绑定） | ❌（无包装） | ❌ | 有（仍不可脚本调用） | 4.5/4.6/4.7 头文件对比；[4.7 cpp:249-251][s-esd-setsec] |
| 设置 / 项目设置内部结构（TabContainer + SectionedInspector） | 同构（`SectionedInspector` 已有 `set_current_section` 内部方法） | 同构 | 同构 | 4.5/4.6/4.7 源码；[4.5 SectionedInspector 头][s45-sec] |
| 设置 / 项目设置菜单项内部 id | Editor=33，Project=18 | Editor=35，Project=20 | Editor=35，Project=20 | 由 `editor_node.h` 的 `MenuOptions` 枚举计数 [4.5][s45-enum]｜[4.6][s46-enum]｜[4.7][s-en-enum] |
| `EditorSettingsDialog` 的 `restart_requested` 信号 | ❌ | ✅ | ✅ | [4.5 cpp:871-874][s45-esd-bind]｜[4.6 cpp:918-923][s46-esd-bind]｜[4.7 cpp:955-960][s-esd-bind] |
| `TTRC()` 是否翻译 | 否（空宏） | 否 | 否 | [4.5 ustring.h:730][s45-ustring]｜[4.6 ustring.h:751][s46-ustring]｜[4.7 ustring.h:749][s-ttrc] |
| `Window.get_focused_window()`（检测当前聚焦窗口，静态） | ✅（4.5 新增） | ✅ | ✅ | 4.4→4.5 `Window.xml` 差分；[4.7 Window 文档][d-win] |
| 独占窗口冲突报错 | 同样存在（源码 4.7 已核对；4.5/4.6 未逐行） | — | ✅ 实测 | [window.cpp:1155-1167][s-win-exclusive-err] |

**首版版本建议**：

- 若可把首版运行基线定在 **4.6+**，dock / 底部面板的程序化打开与聚焦才成立；4.5 只保留「主屏、脚本行、节点/资源、检查器属性行、设置/项目设置（经菜单项）」这些子集，或对 dock 类功能降级为「高亮 + 讲解 + 提示快捷键」。
- 4.5 / 4.6 未实机跑过（本机只有 4.7-stable），**不要仅凭源码就承诺 4.5/4.6 的设置分区树切换可用**；若首版要宣称支持 4.5，至少要在 4.5 上跑一遍同一探针（待实测）。

## 7. 已知坑与风险清单

1. **内部节点路径全部带 `@类@编号`**（如 `@VBoxContainer@15`、`@EditorSettingsDialog@1023`、`@EditorBottomPanel@8114`），跨版本/加载顺序不稳定；一律按类名 `find_children` 或 `EditorInterface` 公开 getter 取引用，不要存路径。
2. **`EditorSettingsDialog` / `ProjectSettingsEditor` / `EditorCommandPalette` 都不是 `CanvasItem`**：`is_visible_in_tree()` 不存在，要用 `Window.visible`；`get_global_rect()` 不适用，用 `position/size`；overlay 画不到它们内部。
3. **内部对话框的 C++ 方法未绑定**：`popup_edit_settings`、`set_current_section`、`popup_project_settings`、`set_general_page`、`set_filter`、`open_popup`、`execute_command` 等在脚本里 `has_method==false`；`GDCLASS` 自动注册只让 `_bind_methods` 里显式绑定的方法和继承自注册基类的方法可调。
4. **菜单项 id 跨版本会变**（4.5 vs 4.6/4.7）；用文本 `Editor Settings...` / `Project Settings...` 或 `shortcut.resource_name` 匹配，再取 `get_item_id()`。同理不要用 `EditorNode.MenuOptions` 的其它 id 做通用分发。
5. **主菜单 / 主屏标题是英文固定串**（`TTRC` 空宏），切换主屏、匹配菜单项、匹配 dock 节点名时不要按翻译后的中文文本；反过来，设置分区 / 项目设置的**显示文本会本地化**，要用 metadata key（`interface/theme`、`application/run`）。
6. **`AcceptDialog` 默认 `exclusive=true`**：设置、项目设置、命令面板、快速打开、各类选择器全部模态；模态期间 GUI 多窗口下合成键/点击送不到，且同一时刻只能有一个独占对话框（重复打开会报错）。
7. **合成 Esc 不能关 GUI 多窗口下的编辑器对话框/命令面板**（headless 嵌入模式能）；GUI 里要关闭只能 `hide()` 或真实按键 Esc。
8. **模拟鼠标点击会改状态并移动键盘焦点**（`Viewport::_gui_input_event` 对可聚焦控件 `grab_focus(true)`）；主屏按钮点击还会真的切主屏。能直接调 API 就别点。
9. **合成快捷键在默认 GUI 下可用但会执行真实动作**；有模态窗口时无效；真实按键还会被系统全局热键截走。需要先确认无独占窗口。
10. **4.5 没有 `EditorDock`**：不要对 4.5 调 `add_dock` / 找 `EditorDock` 节点；`make_visible` 不存在；内置 dock 只能快捷键。
11. **dock 数量与可见集合随工程/布局/插件变**（空工程启动即有 25 个 `EditorDock`，13 个在隐藏容器里）；不要按数量或顺序索引，可用「类名/标题 key」定位。内置 dock 的 `title` 属性为空串，显示名回退到 `name`。
12. **`EditorInterface.inspect_object(obj, for_property, ...)` 不会选中属性行**（实测 `get_selected_path()` 仍为空）；选属性行要自己遍历 `EditorProperty` 并 `select()`。
13. **`EditorProperty.select()` 对折叠 section 里的行无效感**：行已存在但 `is_visible_in_tree()==false`，`select()` 仍会改 `get_selected_path()` 但看不到；4.7 需先 `EditorInspector.expand_all_folding()`（或 `expand_revertable` / 点 section），4.5/4.6 无公开折叠 API（待实测替代）。
14. **`EditorInterface.edit_script()` 返回 void 且受外部编辑器 / 主屏时序影响**（本项目 #23/#25 已记录：先 `set_main_screen_editor("Script")` 等 ~15 帧再 `edit_script(..., grab_focus=false)` 等 ~30 帧）；`edit_node` 会改场景选择集合。
15. **无头与 GUI 的配置差异**（`multi_window`、`embed_subwindows`、`scale`、对话框是否嵌入、窗口尺寸）会让「无头通过」的测试在真实 GUI 下失效；涉及对话框/焦点/Esc/高亮的验收必须走真实 GUI e2e。
16. **GUI e2e 有已知偶发 accesskit panic**（`TreeUpdate includes duplicate child`，日志确认后重跑即可，不要当插件 bug）；真实按键可能被系统全局热键截走（`docs/agents/editor-e2e.md`）。
17. **高亮覆盖层的可见范围**：`base_control` overlay 盖不到 `PopupMenu` 与任何 `Window` 对话框内部；若高亮目标是菜单项/设置行，需要降级为「高亮入口区域 + 讲解」或把 overlay 挂进目标窗口（后者待实测、需清理）。
18. **`EditorNode::trigger_menu_option` 等不在脚本可见范围**：能触发的只有 `PopupMenu.id_pressed` 这种信号层；触发 `id_pressed` 前应限制白名单（只允许 `Editor Settings...`、`Project Settings...` 等安全项），切勿误触 Save/Reload/Quit 类菜单项。

## 8. 对后续决策票的具体建议

### #64（同意 / 不变量）

- **必须承认设置 / 项目设置 / 命令面板 / 快速打开是模态窗口**：`AcceptDialog` 默认 `exclusive=true`，打开即阻塞编辑器输入直到用户关闭；在「后台默认态不弹模态、不阻塞输入」的原不变量下，这类动作不能算非阻塞导航。建议：要么首版把这些功能列在「带路但只讲解 + 高亮入口，不自动打开」，要么在单次授权模型里明确同意「本次导航会打开编辑器自带的模态设置窗口（Esc 可关闭）」，并把「一次只开一个模态窗、绝不串联第二个」写成不变量。
- **可安全列入「单次授权导航」的非模态动作**：切主屏（`set_main_screen_editor`）、打开/切 dock 与底部面板（4.6+ `make_visible`，不抢焦点）、选中/展开节点与文件（会改选择集合，不改键盘焦点）、编辑检查器对象并选中属性行（`edit_resource`/`edit_node` + `EditorProperty.select()`（默认不抢焦点））、打开脚本到指定行（`edit_script(..., grab_focus=false)`）。这些都会改编辑器状态（主屏、当前 tab、选择、检查器对象），属于「带路」而非「执行功能」，建议在同意文案里明示。
- **禁止**：模拟鼠标点击（会改焦点+执行真实动作）；把 `exclusive` 改回非模态或挪动编辑器自带窗口；用 `id_pressed` 触发保存/重载/退出等会写盘或重启的菜单项。

### #65（交互）

- 「到达」动作按 #66 的原语分层：**直达**（主屏、dock、脚本行、资源/节点选择、属性行）与 **开模态窗**（编辑器设置、项目设置，需单独提示「将打开设置窗口」并在到达后定位页签/分区）。不可直达的入口（右键菜单、命令面板里的条目、任意菜单项）走「高亮入口 + 讲解」，不要自动点击。
- 到达高亮：普通控件/面板/主屏区域用现有 base overlay 即可；菜单入口高亮菜单栏上的菜单按钮区域（而不是弹开的菜单项）；设置/项目设置若要求高亮到具体行，需决定「不画 overlay、只切分区 + 讲解」还是「在编辑器对话框窗口内挂临时 overlay」（后者需实机验证与清理策略）。
- Esc/退出语义：非模态动作不需要抢 Esc；若打开了模态设置窗，提示用户 Esc 或关闭按钮退出；插件自身不绑 Esc 以免和对话框 `ui_close_dialog` 冲突（合成 Esc 在 GUI 下也关不掉对话框）。面板/高亮应由插件自己的关闭键或下次交互收起（沿用现有小本子高亮行为）。

### #66（目录 recipe）

- 目录条目建议存「动作原语 + 参数 + 适用版本 + 是否模态」，不要存内部节点路径 / 菜单 id。建议原语（与探针验证过的 API 一一对应）：
  - `main_screen`：`{"name": "2D"|"3D"|"Script"|"Game"|"Asset Store"}`（4.5–4.7）。
  - `dock` / `bottom_panel`：`{"dock_class": "SceneTreeDock"|"FileSystemDock"|"InspectorDock"|"HistoryDock"|"ImportDock"|"EditorLog"|"EditorDebuggerNode"|"EditorAudioBuses"|...}`（**仅 4.6+**；4.5 降级为讲解 + 高亮 dock 区域/快捷键提示）。
  - `editor_settings`：`{"tab": "General"|"Shortcuts", "section": "interface/theme"}`（模态；General 页分区走 Tree metadata；4.5/4.6 标待验证）。
  - `project_settings`：`{"tab": "Input Map"|"General"|..., "section": "application/run"}`（模态）。
  - `menu_entry`：`{"menu": "Scene"|"Project"|"Debug"|"Editor"|"Help", "item_text": "Editor Settings..."}` —— 用于「高亮菜单栏入口 + 讲解菜单路径」；是否允许触发打开仅限白名单（设置/项目设置）。
  - `script_line`：`{"script": "res://x.gd", "line": N}`；`scene_node`：`{"scene": "res://x.tscn", "node_path": "A/B"}`；`resource_file`：`{"path": "res://x.tres"}`；`inspector_property`：`{"object": "...", "property": "position"}`（属性行需可见/展开，4.7 `expand_all_folding`）。
  - 不收录：右键菜单项、命令面板条目、画面坐标点击。
- 每个 recipe 的入口发现来源应是「运行时目录校验脚本 + 人工验收」：用探针在 4.7 上核对菜单文本存在、dock 类存在、分区 metadata 存在、属性行存在；目录里显式标注 `min_version` 与 `modal: true/false`，4.5 运行时按版本降级。

### #67（测试验收）

- **分层**：(1) GUT 无头测目录数据、匹配排序、适配器参数拼装、同意模型与降级规则（用 fake 适配器，不碰 `EditorInterface`）；(2) 4.7 无头编辑器探针（临时副本 + 隔离 `APPDATA`）按 §5.2 断言状态（主屏 pressed、dock visible、对话框 visible + tab + 分区 metadata + 属性行、`EditorProperty.select`、`select_file`、非点击动作焦点不变、嵌入模式下合成 Esc 可关）；(3) 真实 GUI e2e 断言多窗口下对话框 `is_embedded()==false`/`exclusive==true`、合成 Esc 不关、`hide()` 可关、模态期间事件无效、结束后高亮截图与 `get_scale()==1.5` 下的矩形对齐；(4) 人工验收真实 Esc、真实点击、系统全局热键冲突。
- 需要把「无头探针能过、GUI 多窗口不能过」的差异（Esc 关闭、模态阻塞、`embedded`、scale/dialog size）写成显式测试矩阵，避免误把无头结果当 GUI 结论。
- 回归建议：每次升 Godot（4.8+）先跑菜单/dock 类/设置分区 metadata/对话框绑定方法清单的探针，更新受影响的 recipe；4.5/4.6 若仍要支持，补对应 tag 的二进制探针。

## 9. 未实测 / 待验证

- **4.5 / 4.6 实机**：本机只有 4.7-stable；4.5 没有 `EditorDock`、菜单 id 不同、设置对话框结构是否同构（`SectionedInspector` 有 `set_current_section` 但 `EditorSettingsDialog` 无包装）、4.6 dock 行为等均来自源码/文档比对，未在本机运行。若首版要覆盖 4.5/4.6，需要各跑一次探针。
- **4.5/4.6 属性行折叠展开**：没有 `EditorInspector.expand_all_folding()`；需要验证点 section 标题 / 改 `interface/inspector/disable_folding` 设置 / 内部调用哪个可行（且不能改用户设置的话如何展开）。
- **真实键盘 Esc 在 GUI 多窗口下关闭设置/项目设置/命令面板并归还 OS 焦点**：源码（`AcceptDialog::_input_from_window` + `ui_close_dialog`）与 headless 合成 Esc 已证；GUI 需要真实按键或系统级自动化确认。
- **真实鼠标点击弹出菜单、点菜单项、点 dock tab**：本次只验证了合成点击主屏按钮；`PopupMenu.popup(rect)` 视觉弹出、点菜单项、点 dock tab、点右键菜单等均未测。
- **`Viewport.push_input(event, true)` 直接注入主 Viewport**：本次鼠标点击用 `Input.parse_input_event` 已生效，未实际走 push_input 分支（仅源码分析其传播顺序与风险）。
- **在设置/项目设置对话框窗口内挂 overlay 高亮某一行**：未测；涉及往编辑器自带窗口加子节点、坐标换算、关闭时清理。
- **`EditorSettingsDialog` 在 GUI 多窗口下 `hide()` 是否完整触发 `cancel_pressed` / 窗口 bounds 保存**：只验证 `visible==false` 与焦点保持；`_notification` 源码推断会保存 bounds。
- **命令面板里的具体命令是否包含设置/项目设置入口并可按文本搜索执行**：未逐个验证（且按首版决策不依赖命令面板）。
- **紧凑菜单模式 / macOS 原生全局菜单 / 其它平台**：未测，主菜单节点结构会变（`MenuButton` 套 `PopupMenu`）。
- **`EditorInterface.popup_node_selector` / `popup_property_selector` / `popup_method_selector` / `popup_create_dialog` 的模态行为与回调时序**：仅从源码确认它们用编辑器对话框（`AcceptDialog` 派生 / 内部 exclusive），未逐个实机跑。
- **插件停用/异常时编辑器自带模态对话框的残留与清理**：未实测；建议按 §4.4 在实现阶段加断言（停用后 `visible==false`）。

## 10. 探针记录（复现要点）

临时工程：`project.godot`（仅 `config/name="NavProbe"`、启用 `res://addons/_probe/plugin.cfg`）、`data.tres`、`probe_scene.tscn`（根节点 `ProbeRoot : Node2D`）与 `addons/_probe/plugin.gd`（`@tool extends EditorPlugin`，`_enter_tree` 里 `call_deferred`，`await get_tree().process_frame` 若干帧等编辑器就绪；全部输出 `NAV ...` 前缀）。运行（隔离 `APPDATA`，不碰真实编辑器设置）：

```bash
export APPDATA="$TEMP/koharu_nav_appdata"   # 每次先清空
GODOT="D:/GodotHub/Godot_v4.7-stable_mono_win64/Godot_v4.7-stable_mono_win64_console.exe"
"$GODOT" --headless --path . --import
"$GODOT" --headless --editor --path . --language en --quit-after 4000   # headless 嵌入模式
"$GODOT" --editor --path . --language en --quit-after 6000              # 真实 GUI（Vulkan）
```

探针按顺序做了：环境/树摘要 → 主菜单枚举 → dock 枚举 → 主屏五个名字与按钮标题逐一 `set_main_screen_editor` → 聚焦控件 → 菜单项 `id_pressed` 打开编辑器设置（读 tab/section/Tree/inspector 行并切 `interface/theme`）→ 合成 Esc 与 `hide()` → 项目设置（切 tab、切 `application/run`、Esc/hide）→ Ctrl+Shift+P 打开命令面板读 Tree 计数 → 聚焦控件后合成 `Ctrl+F2`/`Ctrl+F1` → 合成鼠标点主屏 `Script` 按钮 → `popup_quick_open` → `open_scene_from_path` + `edit_node` + `EditorProperty.select()` + `expand_all_folding` + `inspect_object` → `select_file` → 各 dock `make_visible()` 与 `hide_bottom_panel()` → 内部方法 `has_method` / `get_method_list` 清单。结束后 `get_tree().quit(0)`，并已删除探针工程与隔离 `APPDATA`。

## 来源

Godot 4.7 类参考（`docs.godotengine.org/en/4.7/classes/` 页面）：

[d-docs-47]: https://docs.godotengine.org/en/4.7/
[d-ei]: https://docs.godotengine.org/en/4.7/classes/class_editorinterface.html
[d-ep]: https://docs.godotengine.org/en/4.7/classes/class_editorplugin.html
[d-cp]: https://docs.godotengine.org/en/4.7/classes/class_editorcommandpalette.html
[d-dock]: https://docs.godotengine.org/en/4.7/classes/class_editordock.html
[d-insp]: https://docs.godotengine.org/en/4.7/classes/class_editorinspector.html
[d-prop]: https://docs.godotengine.org/en/4.7/classes/class_editorproperty.html
[d-sel]: https://docs.godotengine.org/en/4.7/classes/class_editorselection.html
[d-fsd]: https://docs.godotengine.org/en/4.7/classes/class_filesystemdock.html
[d-se]: https://docs.godotengine.org/en/4.7/classes/class_scripteditor.html
[d-ctx]: https://docs.godotengine.org/en/4.7/classes/class_editorcontextmenuplugin.html
[d-input]: https://docs.godotengine.org/en/4.7/classes/class_input.html
[d-vp]: https://docs.godotengine.org/en/4.7/classes/class_viewport.html
[d-win]: https://docs.godotengine.org/en/4.7/classes/class_window.html
[d-popup]: https://docs.godotengine.org/en/4.7/classes/class_popupmenu.html
[d-accept]: https://docs.godotengine.org/en/4.7/classes/class_acceptdialog.html
[d-ctrl]: https://docs.godotengine.org/en/4.7/classes/class_control.html
[d-node]: https://docs.godotengine.org/en/4.7/classes/class_node.html

godotengine/godot `4.7-stable`（commit `5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88`）：

[s-4.7]: https://github.com/godotengine/godot/tree/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88
[s-ei-xml]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/doc/classes/EditorInterface.xml
[s-prop-xml]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/doc/classes/EditorProperty.xml
[s-ei-palette]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_interface.cpp#L82-L84
[s-ei-base]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_interface.cpp#L410-L412
[s-ei-main]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_interface.cpp#L414-L416
[s-ei-ms]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_interface.cpp#L431-L433
[s-ei-popup]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_interface.cpp#L471-L489
[s-ei-quick]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_interface.cpp#L550-L566
[s-ei-selectfile]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_interface.cpp#L661-L663
[s-ei-inspect]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_interface.cpp#L683-L697
[s-ei-editnode]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_interface.cpp#L687-L697
[s-en-menu-add]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_node.cpp#L8184-L8187
[s-en-menu-type]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_node.cpp#L8189-L8286
[s-en-menus]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_node.cpp#L9037-L9056
[s-en-settings-menu]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_node.cpp#L8098-L8152
[s-en-project-menu]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_node.cpp#L8056-L8096
[s-en-shortcuts]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_node.cpp#L8931-L9004
[s-en-mainscreen-keys]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_node.cpp#L9000-L9004
[s-en-toggle-panel]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_node.cpp#L8855
[s-en-shortcut]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_node.cpp#L409-L466
[s-en-palette-open]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_node.cpp#L433-L434
[s-en-palette-open2]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_node.cpp#L1676-L1678
[s-en-enum]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_node.h#L143-L228
[s-en-gui]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_node.cpp#L8665-L8677
[s-en-dialogs]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_node.cpp#L8891-L8896
[s-en-docks]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_node.cpp#L9169-L9191
[s-en-bottom]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_node.cpp#L9244-L9251
[s-en-quickopen]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_node.cpp#L9540-L9541
[s-en-menuopt]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_node.cpp#L2065-L2067
[s-en-open-esd]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_node.cpp#L3861-L3863
[s-en-open-psd]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_node.cpp#L3670-L3672
[s-en-editnode]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_node.cpp#L1728-L1734
[s-en-push]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_node.cpp#L3018-L3030
[s-en-history]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_node.cpp#L3096-L3112
[s-ms-select]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_main_screen.cpp#L157-L206
[s-ms-add]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_main_screen.cpp#L262-L280
[s-ms-2d]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/scene/canvas_item_editor_plugin.h#L645
[s-ms-3d]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/scene/3d/node_3d_editor_plugin.h#L1065
[s-ms-script]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/script/script_editor_plugin.h#L485
[s-ms-game]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/run/game_view_plugin.h#L315
[s-ms-asset]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/asset_library/asset_library_editor_plugin.h#L415
[s-palette-bind]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/settings/editor_command_palette.cpp#L156-L159
[s-palette-h]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/settings/editor_command_palette.h#L78-L100
[s-palette-open]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/settings/editor_command_palette.cpp#L194-L206
[s-palette-list]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/settings/editor_command_palette.cpp#L208-L212
[s-palette-exec]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/settings/editor_command_palette.cpp#L253-L270
[s-dock-bind]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/docks/editor_dock.cpp#L70-L127
[s-dock-api]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/docks/editor_dock.cpp#L151-L168
[s-dock-classes]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/docks/scene_tree_dock.h#L51
[s-dockmgr-open]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/docks/editor_dock_manager.cpp#L655-L683
[s-dockmgr-visible]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/docks/editor_dock_manager.cpp#L695-L716
[s-dockmgr-focus]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/docks/editor_dock_manager.cpp#L718-L732
[s-bottom-make]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/gui/editor_bottom_panel.cpp#L187-L200
[s-bottom-add]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/gui/editor_bottom_panel.cpp#L241-L260
[s-ep-bind]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/plugins/editor_plugin.cpp#L576-L582
[s-ep-adddock]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/plugins/editor_plugin.cpp#L132-L138
[s-esd-ctor]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/settings/editor_settings_dialog.cpp#L962-L1044
[s-esd-popup]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/settings/editor_settings_dialog.cpp#L213-L247
[s-esd-setsec]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/settings/editor_settings_dialog.cpp#L249-L251
[s-esd-bind]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/settings/editor_settings_dialog.cpp#L955-L960
[s-psd-popup]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/settings/project_settings_editor.cpp#L54-L88
[s-psd-general]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/settings/project_settings_editor.cpp#L110-L113
[s-psd-bind]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/settings/project_settings_editor.cpp#L691-L695
[s-sec-sel]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/inspector/editor_sectioned_inspector.cpp#L149-L158
[s-sec-set]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/inspector/editor_sectioned_inspector.cpp#L161-L167
[s-sec-conn]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/inspector/editor_sectioned_inspector.cpp#L385
[s-sec-meta]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/inspector/editor_sectioned_inspector.cpp#L269-L300
[s-insp-prop-bind]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/inspector/editor_inspector.cpp#L1611-L1632
[s-insp-prop-select]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/inspector/editor_inspector.cpp#L1089-L1112
[s-insp-bind]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/inspector/editor_inspector.cpp#L6222-L6243
[s-insp-expand]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/inspector/editor_inspector.cpp#L5403-L5413
[s-fsd-nav]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/docks/filesystem_dock.cpp#L874-L878
[s-fsd-select]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/docks/filesystem_dock.cpp#L3809-L3810
[s-settings-autoexpand]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/settings/editor_settings.cpp#L709
[s-settings-multiwin]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/settings/editor_settings.cpp#L652
[s-dialog-esc]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/scene/gui/dialogs.cpp#L39-L46
[s-dialog-ctor]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/scene/gui/dialogs.cpp#L468-L475
[s-win-consume]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/scene/main/window.cpp#L2000-L2002
[s-win-input]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/scene/main/window.cpp#L2004-L2031
[s-win-exclusive-err]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/scene/main/window.cpp#L1155-L1167
[s-vp-push]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/scene/main/viewport.cpp#L3489-L3551
[s-vp-subwin]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/scene/main/viewport.cpp#L3526-L3530
[s-vp-gui-focus]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/scene/main/viewport.cpp#L1974-L1993
[s-vp-shortcut]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/scene/main/viewport.cpp#L3583-L3615
[s-input-parse]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/core/input/input.cpp#L1519-L1558
[s-input-dispatch]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/core/input/input.cpp#L1045-L1049
[s-dsw-dispatch]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/platform/windows/display_server_windows.cpp#L5131-L5150
[s-dsh-dispatch]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/servers/display/display_server_headless.cpp#L44-L52
[s-popup-shortcut]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/scene/gui/popup_menu.cpp#L1908-L1916
[s-object-init]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/core/object/object.h#L292-L313
[s-object-call]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/core/object/object.cpp#L820-L826
[s-ttrc]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/core/string/ustring.h#L749

Godot 4.5 / 4.6 版本对照（对应 tag 的文档与源码）：

[d-dock46]: https://github.com/godotengine/godot/blob/4.6-stable/doc/classes/EditorDock.xml
[s45-enum]: https://github.com/godotengine/godot/blob/4.5-stable/editor/editor_node.h#L162-L183
[s46-enum]: https://github.com/godotengine/godot/blob/4.6-stable/editor/editor_node.h#L165-L186
[s45-scenetree]: https://github.com/godotengine/godot/blob/4.5-stable/editor/docks/scene_tree_dock.h#L47
[s45-fs]: https://github.com/godotengine/godot/blob/4.5-stable/editor/docks/filesystem_dock.h#L81
[s45-insp]: https://github.com/godotengine/godot/blob/4.5-stable/editor/docks/inspector_dock.h#L46
[s45-log]: https://github.com/godotengine/godot/blob/4.5-stable/editor/editor_log.h#L41
[s45-plugin]: https://github.com/godotengine/godot/blob/4.5-stable/editor/plugins/editor_plugin.cpp#L82-L90
[s46-plugin]: https://github.com/godotengine/godot/blob/4.6-stable/editor/plugins/editor_plugin.cpp#L125-L130
[s45-esd-bind]: https://github.com/godotengine/godot/blob/4.5-stable/editor/settings/editor_settings_dialog.cpp#L871-L874
[s46-esd-bind]: https://github.com/godotengine/godot/blob/4.6-stable/editor/settings/editor_settings_dialog.cpp#L918-L923
[s45-psd-bind]: https://github.com/godotengine/godot/blob/4.5-stable/editor/settings/project_settings_editor.cpp#L679-L683
[s46-psd-bind]: https://github.com/godotengine/godot/blob/4.6-stable/editor/settings/project_settings_editor.cpp#L679-L683
[s45-palette]: https://github.com/godotengine/godot/blob/4.5-stable/editor/settings/editor_command_palette.cpp#L156-L157
[s45-sec]: https://github.com/godotengine/godot/blob/4.5-stable/editor/inspector/editor_sectioned_inspector.h#L68-L80
[s45-ustring]: https://github.com/godotengine/godot/blob/4.5-stable/core/string/ustring.h#L730
[s46-ustring]: https://github.com/godotengine/godot/blob/4.6-stable/core/string/ustring.h#L751

仓库内先例与配方：

[d-e2e]: docs/agents/editor-e2e.md
