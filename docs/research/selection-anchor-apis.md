# 选区 → 锚点：Godot 编辑器 API 边界

> **用途**：回答 wayfinder 研究票 #11「选区→锚点的编辑器 API 边界」，为 ADR 0001（以结构化锚点为桥）与项目脉络 §4「选区与元数据桥」、§8 锚点字段（`control_path` / `scene_node` / `resource` / `property` / `error` / `recent_actions`）划定可实现边界。`docs/research/` 为仓库新建目录，用于存放此类有出处的调研记录。

- **基线**：本机 Godot 4.7-stable。凡写「源码」均指 godotengine/godot `4.7-stable` 标签对应的 commit [`5b4e0cb0fd27`][s-4.7]（`Bump version to 4.7-stable`）；行号可在该 commit 的 GitHub 页面直接对照。
- **口径**：只采信一手来源——Godot 4.7 类参考（`doc/classes/*.xml` 生成的 [docs.godotengine.org/en/4.7][s-docs-47]）与 godotengine/godot 源码。版本可用性用 4.4 / 4.5 / 4.6 / 4.7 四个 tag 的 `doc/classes/*.xml` 逐方法比对得出。
- **判定**：✅ 确认可用（公开 API，文档与源码一致）｜🟡 需近似 / 有风险（只能拼装、依赖内部约定，或与编辑器真实行为有出入）｜❌ 不可用 / 拿不到。
- **未实测声明**：以下结论来自源码与类参考阅读，未在本机编辑器里跑探针；标「源码推断」的条目建议后续实机冒烟（见 §11）。

## 0. 结论速览

| 锚点元数据 | 公开 API / 路径 | 判定 |
| --- | --- | --- |
| 悬停控件类型与路径（Control 树） | `EditorInterface.get_base_control()` + `Viewport.gui_get_hovered_control()` → `get_class()` / `get_path()` / 父链 | 🟡 悬停可拿；路径是内部实现、点击/弹窗场景受限 |
| 选中节点（场景节点） | `EditorInterface.get_selection()` → `EditorSelection.get_selected_nodes()`；相对路径 `edited_scene_root.get_path_to(node)` | ✅ |
| 2D 视口鼠标下的场景节点 | 无公开拾取 API；编辑器内部 `find_canvas_items_at_pos` 依赖未暴露的 C++ 虚函数 | 🟡/❌ 只能自写近似拾取 |
| 3D 视口鼠标下的场景节点 | 无公开拾取 API；编辑器内部走 gizmo BVH | 🟡/❌ 只能物理射线或几何近似 |
| 当前编辑场景 | `get_edited_scene_root()` / `get_open_scenes()` / `get_open_scene_roots()`（4.5+） | ✅ |
| 当前检查器对象 | `get_inspector().get_edited_object()`（Node / Resource / 内部 `MultiNodeEdit`） | ✅（多选有坑） |
| 检查器属性名（选中） | `get_inspector().get_selected_path()` + `property_selected` / `property_edited` 信号 | ✅ |
| 检查器属性名（悬停） | 无悬停 API；用 `gui_get_hovered_control()` 或 `find_children("*","EditorProperty")` 读 `EditorProperty.get_edited_property()` | 🟡 近似 |
| 文件系统选中 / 当前目录 | `get_selected_paths()` / `get_current_path()` / `get_current_directory()`（注意：不是当前场景） | ✅（语义易误用） |
| 脚本编辑器光标行号与屏幕位置 | `get_script_editor().get_current_editor().get_base_editor()` → `TextEdit.get_caret_line()` / `get_rect_at_line_column()` | ✅（可见区/多光标/外部编辑器有边界） |
| 脚本编辑器点击处行列 | `TextEdit.get_line_column_at_pos(pos)` | ✅ |
| 最近操作历史 | `get_editor_undo_redo().get_history_undo_redo(id)` → `UndoRedo.get_action_name(i)` / `get_current_action()`；`history_changed` / `version_changed` | ✅（只有本地化名字，无对象/时间） |
| 当前编辑器主屏（2D/3D/Script/Game） | 只有 `EditorPlugin.main_screen_changed(screen_name)` 信号，无 getter；名字是本地化文本 | 🟡 |
| 报错位置：编辑器进程内脚本/引擎错误 | `Logger`（4.5+）+ `OS.add_logger()`，回调带 `file` / `line` / `error_type` | ✅（线程与仅首条语法错误等注意项） |
| 报错位置：运行中游戏的 Debugger / Output 面板 | `EditorDebuggerPlugin._capture()` 收不到内置 `error` / `output` 消息；`ScriptEditorDebugger` 未暴露 | ❌ |
| 通用覆盖层绘制 | `set_force_draw_over_forwarding_enabled()` + `_forward_canvas_force_draw_over_viewport(overlay)` / `_forward_3d_force_draw_over_viewport(overlay)` + `update_overlays()` | ✅ |
| 视口输入拦截 | `_forward_canvas_gui_input` / `_forward_3d_gui_input` 只对 `_handles()` 命中的插件生效（3D 可 `set_input_event_forwarding_always_enabled()`；2D 无等价物） | 🟡 |

## 1. 控件类型与路径（Control 树）

### 1.1 确认可用

- **编辑器 GUI 根**：`EditorInterface.get_base_control()` 返回编辑器主窗口的根容器 `Control`（实际是 `EditorNode` 下的一个全屏 `Panel`）。类参考警告只能拿它算尺寸/摆控件，释放它会让编辑器失效甚至崩溃。[文档][s-doc-ei]｜[editor_interface.cpp:410-412][s-ei-base]｜[editor_node.cpp:8665-8672][s-en-guibase]
- **当前悬停控件**：`Viewport.gui_get_hovered_control()` 返回「该 Viewport 内鼠标当前悬停的 Control」，通常是声明悬停的最深层子控件；可配合 `Node.is_ancestor_of()` 判断鼠标是否在某个区域内。[文档][s-doc-viewport]｜[viewport.cpp:3800-3803][s-vp-hover]
  - 插件节点是 `EditorNode` 的子节点，[editor_node.cpp:4365-4370][s-en-addplugin]，因此 `get_viewport()` 就是主窗口 Viewport；也可从 `EditorInterface.get_base_control().get_viewport()` 取同一个 Viewport。
  - 同一 Viewport 还提供 `gui_get_focus_owner()` 取键盘焦点控件。[viewport.cpp:3795-3798][s-vp-focus]
- **从悬停控件可得的元数据**（均为 `Node` / `Object` 公开方法）：`get_class()`（控件类型）、`get_path()`（在**编辑器 SceneTree** 里的绝对路径）、`name`、`get_parent()` 父链、是否 `EditorInspector` / `ScriptEditor` / `FileSystemDock` 等已知编辑器控件的后代（可用 `EditorInterface.get_inspector().is_ancestor_of(hovered)` 这种比较判断「鼠标在检查器里」）。`EditorInterface` 分别返回 `EditorInspector`、`ScriptEditor`、`FileSystemDock` 等实例。[文档 EditorInterface][s-doc-ei]

### 1.2 需近似 / 有风险

- **路径不是稳定锚点**：`get_path()` 是编辑器运行时 SceneTree 的绝对路径，必然包含 `EditorNode` 及编辑器内部控件层级；其中大量节点由编辑器代码 `memnew` 后直接 `add_child`，名字是自动生成的，跨 Godot 版本、编辑器主题或布局都可能变化。建议把 `control_path` 当作「当时的 UI 位置快照」，回放时重新校验并允许降级，不要跨版本当作唯一 ID。
- **「点击 / 按下」没有现成 API**：只能在插件里重写 `_input(event)`（见 §5.2）拿到主窗口事件，再结合 `gui_get_hovered_control()` 或鼠标坐标自己判定点了哪块；`_input` 在 GUI 之前调用（`_call_input_pause` 先于 `_gui_input_event`）。[viewport.cpp:3523-3543][s-vp-push]
- **弹出子窗口 / 菜单 / 对话框不在主 Viewport 里**：编辑器内嵌子窗口模式下，鼠标移到内嵌子窗口上时主 Viewport 的悬停控件会被清空，悬停只在子窗口自己的 Viewport 里维护；事件也在 `_sub_windows_forward_input` 分支提前处理并 `return`，不会走到主 Viewport 的 `_input` 派发。[viewport.cpp:3282-3319][s-vp-mouseover]｜[viewport.cpp:3526-3530][s-vp-push]｜[viewport.cpp:2938][s-vp-subwin] 所以对菜单项、弹出面板、独立对话框的「选区→控件」拿不到（除非插件另行挂到那个窗口）。多窗口模式（`interface/multi_window/enable`）下各窗口同样是独立原生窗口，插件只在自己所在的窗口 Viewport 里收事件。

### 1.3 不可用

- 没有「给任意屏幕坐标，返回该处控件」的公开 API；`gui_get_hovered_control()` 只能读**当前**悬停。想按坐标查控件，只能自己遍历 Control 树，用 `get_global_rect()`、`is_visible_in_tree()`、`mouse_filter` 等近似复刻（父子溢出裁剪、裁剪内容、自定义 `_has_point` 等规则会与引擎不一致）。
- 没有「用户在编辑器里点了/选了哪个控件」的编辑器级信号，也没有任何 API 把控件归到「检查器 / 场景树 / 文件系统 / 输出面板」这类语义 dock 名；只能拿已知实例做后代比较或靠控件类名推断。

## 2. 场景节点路径（2D / 3D 视口拾取）

### 2.1 选中节点（✅ 确认可用）

- `EditorInterface.get_selection()` 返回 `EditorSelection`，[editor_interface.cpp:98-100][s-ei-sel]；其方法：`get_selected_nodes()`、`get_top_selected_nodes()`、`get_transformable_selected_nodes()`，信号 `selection_changed`。[文档 EditorSelection][s-doc-sel]
- 语义路径应这样生成：`var root := EditorInterface.get_edited_scene_root(); var rel: NodePath = root.get_path_to(node)`，配合 `root.scene_file_path`（场景文件 `res://...`）、`node.get_class()`、`node.name`。不建议把 `node.get_path()` 存成锚点——那是编辑器 SceneTree 的绝对路径（含编辑器内部节点），不是场景内路径。[文档 Node（get_path_to / scene_file_path）][s-doc-node]
- `EditorSelection.add_node()` 不会自动在检查器里编辑该节点（文档明确说明，需要 `EditorInterface.edit_node()`）；反过来，检查器正在显示的对象以 §4 的 `get_edited_object()` 为准，两者不总是同一个东西。

### 2.2 2D 视口：悬停 / 点击 → 节点（🟡 近似 / ❌ 无直接 API）

- 编辑器自己的拾取在 `CanvasItemEditor::find_canvas_items_at_pos()`：遍历被编辑场景，用 `CanvasItem` 的 C++ 内部虚函数 `_edit_is_selected_on_click()`、`_edit_use_rect()`、`_edit_get_rect()` 判定命中，再叠加锁定节点、编组（`_edit_group_`）、实例化子场景等规则。[canvas_item_editor_plugin.cpp:644-692][s-c2d-find]｜[canvas_item_editor_plugin.cpp:682][s-c2d-find] 这些 `_edit_*` 虚函数**不在** `CanvasItem` 的类参考里，GDScript 无法调用，[canvas_item.h:280-284][s-ci-edit]｜[文档 CanvasItem][s-doc-canvasitem]，所以插件无法复用编辑器同款拾取。
- 可用的坐标换算：`EditorInterface.get_editor_viewport_2d()` 返回 2D 编辑器 `SubViewport`（即被编辑场景所在的 `scene_root`），文档说它没有相机，视图变换直接写在 `Viewport.global_canvas_transform` 上。[文档 EditorInterface][s-doc-ei]｜[editor_interface.cpp:422-424][s-ei-vp2d] `CanvasItemEditor::_draw_viewport()` 每次重绘都把缩放/平移写成 `scene_root.set_global_canvas_transform(transform)`。[canvas_item_editor_plugin.cpp:4282-4302][s-c2d-draw] 所以「视口像素 → 2D 画布坐标」可用该 `SubViewport.get_global_canvas_transform().affine_inverse()` 换算（**源码推断**，事件坐标空间待实测，见 §11）。
- 近似替代：(a) `get_world_2d().direct_space_state.intersect_point(PhysicsPointQueryParameters2D)` 只命中带碰撞形状的物理对象；[文档 PhysicsDirectSpaceState2D][s-doc-ps2d] (b) 自写遍历，对 `Sprite2D.get_rect()`、`Control.get_global_rect()` 等有公开包围盒的类型做变换后命中；都会漏掉/误中 Line2D、Polygon2D、TileMap、粒子、自定义 `_draw` 等，也不等价于编辑器的点击选择规则。
- 结论：**「光标下/点击处的场景节点」在 2D 视口没有公开的精确解**；可靠锚点应取 `EditorSelection`（用户点选后编辑器会更新选择）或把选区框坐标降级成「画布坐标 + 视口标识」。

### 2.3 3D 视口：悬停 / 点击 → 节点（🟡 近似 / ❌ 无直接 API）

- 编辑器内部：`Node3DEditorViewport::_find_items_at_pos()` 先射一条射线，用 `Node3DEditor::gizmo_bvh_ray_query()` 查 gizmo BVH，再遍历各节点 gizmo 求交。[node_3d_editor_plugin.cpp:1155-1180][s-3d-find] 这是内部实现，无脚本入口。
- 公开近似：拿 `Camera3D`（见下）的 `project_ray_origin()` / `project_ray_normal()` 构造射线，[文档 Camera3D][s-doc-camera3d] 再用被编辑世界 `get_world_3d().direct_space_state.intersect_ray()` 只命中物理体/Area；[文档 PhysicsDirectSpaceState3D][s-doc-ps3d] 或自写 AABB / Mesh 三角求交。与编辑器真实点击（可点无碰撞的 MeshInstance3D、图标、gizmo，且受锁定节点/编组规则影响）不一致。
- 可用的坐标/相机入口：`EditorInterface.get_editor_viewport_3d(idx)`（idx 0..3）返回对应 3D 视图 `SubViewport`，可 `get_camera_3d()` 取该视图相机。[文档 EditorInterface][s-doc-ei]｜[editor_interface.cpp:426-429][s-ei-vp3d]｜[node_3d_editor_plugin.h:536][s-3d-vpnode]
  - 坑：`_forward_3d_draw_over_viewport(overlay)` 只给 overlay 控件，**不给 `Camera3D` 也不给视图下标**；`_forward_3d_gui_input(camera, event)` 才带相机。[文档 EditorPlugin][s-doc-ep] 单视图布局可用 `get_editor_viewport_3d(0).get_camera_3d()`；四分屏时要缓存最近一次 gui_input 的 camera，或自行比对窗口几何（内部 `surface` 是 `Node3DEditorViewport` 里的 `Control`，其所属内部类未暴露）。[node_3d_editor_plugin.cpp:6763-6766][s-3d-surface]
- 正向绘制很有用：`camera.unproject_position(node3d.global_position)` 可把节点位置投到 overlay 像素坐标，在覆盖层上画高亮/箭头。[文档 Camera3D][s-doc-camera3d]

## 3. 当前打开的场景 / 资源 / 编辑器状态

确认可用（4.4 起的 `EditorInterface` 公开方法，[文档 EditorInterface][s-doc-ei]）：

| 想知道 | API | 说明 |
| --- | --- | --- |
| 当前编辑的场景根 | `EditorInterface.get_edited_scene_root()` | 当前场景标签页的根节点；无场景时为 `null`。[editor_interface.cpp][s-ei-getters] |
| 已打开的全部场景 | `get_open_scenes()`（路径数组）；`get_open_scene_roots()`（根节点数组，**4.5+**） | 4.5 新增方法见 [EditorInterface.xml@4.5][s-ei-xml-45] 与 4.4 的差集比对 |
| 未保存的场景 | `get_unsaved_scenes()`（**4.7+**） | 4.7 新增 |
| 当前正在播放的场景 | `is_playing_scene()` / `get_playing_scene()` | 文档：返回正在播放的场景**名字**，没有在播放时为空串 |
| 检查器正在编辑的对象 | `get_inspector().get_edited_object()` | 可能是 `Node`、`Resource`（取 `resource_path`），多选时是内部 `MultiNodeEdit`（见 §4.3） |
| 文件系统面板选中的文件/目录 | `get_selected_paths()` | `FileSystemDock` 的选择，不是检查器选择 |
| 文件系统面板当前浏览目录 | `get_current_path()` / `get_current_directory()` | ⚠️ 文档原文是「the current path being viewed in the FileSystemDock」，**不是**当前打开的场景/资源 |
| 文件系统整体 | `get_resource_filesystem()` → `EditorFileSystem` | 扫描/导入状态、目录树；[文档 EditorFileSystem][s-doc-fs] |
| 脚本编辑器当前脚本 | `get_script_editor().get_current_script()` / `get_open_scripts()` | 见 §5 |

- **主屏（2D / 3D / Script / Game / Asset Store）**（🟡）：没有「当前主屏是谁」的 getter。`EditorInterface.get_editor_main_screen()` 返回的是承载各主屏控件的 `VBoxContainer` 容器，不是当前模式。[文档 EditorInterface][s-doc-ei]｜[editor_interface.cpp:414-416][s-ei-main] 唯一公开通知是 `EditorPlugin.main_screen_changed(screen_name)` 信号，[文档 EditorPlugin][s-doc-ep]，由编辑器在切换时逐个插件调用 `notify_main_screen_changed(selected_plugin->get_plugin_name())`。[editor_main_screen.cpp:200-205][s-ms-select] 注意 `screen_name` 是插件名的本地化文本（`TTRC("2D")`、`TTRC("3D")`、`TTRC("Script")`），[canvas_item_editor_plugin.h:645][s-ms-2d]｜[node_3d_editor_plugin.h:1065][s-ms-3d]｜[script_editor_plugin.h:485][s-ms-script]，中文界面下不是英文串；也拿不到初始值，只能在首次切换后才拿到。若必须初始值，只能遍历工具栏按钮的 `button_pressed` 或 `get_editor_main_screen()` 的可见子节点（内部 UI，🟡 易碎，不建议做成协议字段）。
- **当前 2D/3D 工具**（选择/移动/旋转/缩放等）：没有任何公开 API。
- 版本补充：`get_editor_language()`、`get_node_3d_*_snap`、`is_object_edited()` 等为 4.6+ 新增。[EditorInterface.xml@4.7][s-ei-xml]

## 4. 检查器属性名

### 4.1 确认可用

- `EditorInterface.get_inspector()` 返回 `EditorInspector`（`ScrollContainer`）。[editor_interface.cpp:677-679][s-ei-insp]｜[文档 EditorInspector][s-doc-insp]
- `get_edited_object()`：当前检查器显示的对象；`get_selected_path()`：**最后被选中**的属性路径字符串。[文档 EditorInspector][s-doc-insp]
- 源码：`get_selected_path()` 直接返回 `property_selected`；它只在某行属性发出 `selected` 时被赋值并发出 `property_selected(property)` 信号；检查器 `_clear()`（切换检查对象/重建树时）把它清空。[editor_inspector.cpp:4037-4039][s-insp-sel]｜[editor_inspector.cpp:5788-5803][s-insp-sel]｜[editor_inspector.cpp:5215-5235][s-insp-clear]
- 可用信号：`property_selected(property)`、`property_edited(property)`、`edited_object_changed()`、`resource_selected(resource, path)`、`property_keyed` 等。[文档 EditorInspector][s-doc-insp]

### 4.2 悬停属性名（🟡 近似，无直接 API）

- 没有「鼠标悬停的属性名」getter 或信号；`get_selected_path()` 是「点选」不是「悬停」。
- 只用公开 API 的拼装法：
  1. 行定位：`EditorInterface.get_inspector().find_children("*", "EditorProperty", true, false)` 得到每个属性行的 `EditorProperty`（已注册类，[register_editor_types.cpp:191][s-reg]）；用 `ep.is_visible_in_tree()` 且 `ep.get_global_rect().has_point(ep.get_global_mouse_position())` 判断鼠标落在哪一行（`get_global_rect()` 来自 `Control`，`get_global_mouse_position()` 来自 `CanvasItem`）。[文档 Control][s-doc-control]｜[文档 CanvasItem][s-doc-canvasitem]
  2. 或从 `gui_get_hovered_control()` 沿 `get_parent()` 上溯，第一个 `is EditorProperty` 的祖先即所在行。
  3. 读取 `EditorProperty.get_edited_property()`（`StringName`）和 `get_edited_object()`。[文档 EditorProperty][s-doc-prop]
- 风险：这与编辑器 UI 的内部组织方式耦合（行容器是 `EditorProperty` 及其子编辑器，但分组标题 `EditorInspectorSection` 不是 `EditorProperty`；Resource / Dictionary / Array 等复杂属性会嵌套子检查器、行内再分 x/y 子组件），悬停到折叠箭头、分组标题、子组件时拿到的属性路径可能缺失或只是父路径；需逐类实测。

### 4.3 多选与对象类型（坑）

- 多选多个节点时，检查器编辑的是内部类 `MultiNodeEdit`（`RefCounted` 子类，源码有 `GDCLASS` 但**没有**出现在 `register_editor_types.cpp` 的注册列表里）；设置属性时会通过 `MultiNodeEdit` 分发到各节点。[multi_node_edit.h:35-36][s-mne]｜[editor_inspector.cpp:5523-5524][s-insp-multi]｜[register_editor_types.cpp][s-reg] GDScript 只能以 `Object` 持有它、用 `get_class() == "MultiNodeEdit"` 识别，不能当成 `Node`/`Resource`；此时应回退到 `EditorSelection.get_selected_nodes()` 记多个节点路径。
- `get_selected_path()` 返回属性路径字符串；对复合属性/子属性（如 `position:x` 一类）是否与 `Object.get()` 可直接对应，本调研未逐一验证，建议落盘前用 `object.get(prop)` 实测，失败则退化为「对象 + 属性名」两项。

## 5. 脚本编辑器：行号与屏幕位置

### 5.1 确认可用

- `EditorInterface.get_script_editor()` 返回 `ScriptEditor`（已注册抽象类）。[editor_interface.cpp:418-420][s-ei-se]｜[register_editor_types.cpp:173-174][s-reg]｜[文档 ScriptEditor][s-doc-se]
  - `get_current_editor()` → `ScriptEditorBase`；`get_current_script()` → `Script`；`get_open_scripts()` / `get_open_script_editors()` → 全部打开的脚本与编辑器；`goto_line(line_number)` 跳到当前脚本指定行；`get_breakpoints()`。[文档 ScriptEditor][s-doc-se]
  - 注意：`ScriptEditorBase` 只有 `get_base_editor()`（返回编辑用 `Control`，文本脚本是 `CodeEdit`）与少量信号，**没有**「这个编辑器对应哪个 Script」的 getter；只能可靠地拿当前编辑器 + 当前脚本。[文档 ScriptEditorBase][s-doc-seb]｜[register_editor_types.cpp:174][s-reg]
- 光标行：`var base := EditorInterface.get_script_editor().get_current_editor().get_base_editor()`，`base` 转成 `TextEdit`/`CodeEdit` 后调 `get_caret_line()`、`get_caret_column()`（可带 `caret_index`，4.x 有多光标）；另有 `get_caret_count()`、`get_selection_origin_line()` 等。[文档 TextEdit][s-doc-textedit]｜[文档 CodeEdit][s-doc-codeedit]
- 行 → 屏幕矩形：`TextEdit.get_rect_at_line_column(line, column)` 返回该字符在 **TextEdit 本地坐标**下的 `Rect2i`（`get_pos_at_line_column` 给的是行底边位置）；两者在行/列不可见时返回含 `-1` 的坐标。[文档 TextEdit][s-doc-textedit] 再用 `CanvasItem.get_screen_transform()`（或 `get_global_transform()`）换到窗口/屏幕坐标。[文档 CanvasItem][s-doc-canvasitem]
- 点击/鼠标位置 → 行列：`TextEdit.get_line_column_at_pos(position: Vector2i, clamp_line := true, clamp_column := true)` 返回 `Vector2i(x=列, y=行)`。[文档 TextEdit][s-doc-textedit] 坐标需先转成该 TextEdit 的本地坐标（`TextEdit.get_global_transform().affine_inverse() * 鼠标全局/画布坐标`）。
- 程序化跳转/重新定位：`ScriptEditor.goto_line(line)`；或 `EditorInterface.edit_script(script, line, column, grab_focus)`（文档提醒：会用用户配置的该语言编辑器打开，可能是外部编辑器）。[文档 EditorInterface][s-doc-ei]

### 5.2 边界与坑

- `get_rect_at_line_column()` 对滚动到可视区外的行返回 `-1`：要么先滚动（如 `scroll_vertical_center` 等 TextEdit 方法），要么把「不可见」当作降级信号。
- 主屏不在 Script 时脚本编辑器控件被隐藏/尺寸为零（源码推断，待实测）；`get_current_editor()` 可能为 `null`（尚未打开脚本）。
- 若用户配置了外部脚本编辑器，`edit_script` 不打开内嵌编辑器；`get_base_editor()` 得到的仍是内嵌控件，其几何不代表用户实际看到的窗口。
- 多光标时 `get_caret_line()` 默认取 0 号光标；需要遍历 `get_caret_count()`。
- 脚本编辑器里的**报错/警告波浪线**没有公开 API 读取（`ScriptEditor` 只有上面列出的方法）；只能走 §7 的 `Logger`。

## 6. 最近操作历史

### 6.1 确认可用

- 入口：`EditorInterface.get_editor_undo_redo()`（或 `EditorPlugin.get_undo_redo()`）返回 `EditorUndoRedoManager`。[editor_interface.cpp:110-112][s-ei-ur]｜[文档 EditorUndoRedoManager][s-doc-urm]
- 历史是分库的：`GLOBAL_HISTORY = 0`、`REMOTE_HISTORY = -9`、`INVALID_HISTORY = -99`，大于 0 的 id 对应各打开的场景标签页（不按标签顺序）。[editor_undo_redo_manager.h:44-49][s-urm-h]｜[文档 EditorUndoRedoManager][s-doc-urm]
- 取某对象所在历史：`get_object_history_id(object)`；取历史对象：`get_history_undo_redo(id)` → `UndoRedo`。源码中 `get_history_undo_redo` 对「该历史尚未创建」的 id 会 `ERR_FAIL_COND_V` 报错并返回 `null`，所以调用前要判空/先用已知存在的 id（如场景根的 history id 或 `0`）。[editor_undo_redo_manager.cpp:58-61][s-urm-cpp]
- 从 `UndoRedo` 读历史：`get_history_count()`（栈里动作数）、`get_action_name(id)`（第 id 个动作名字）、`get_current_action()`（当前游标下标）、`get_current_action_name()`、`has_undo()` / `has_redo()`、`get_version()`；这些在动作录制期间（action_level>0）会返回 `-1`/空串。[undo_redo.cpp:440-478][s-ur-cpp]｜[文档 UndoRedo][s-doc-ur]
- 变更通知：`EditorUndoRedoManager.history_changed`（「任一历史的动作列表变化：提交动作或清空历史」）与 `version_changed`（「undo/redo 导致版本变化」）；也可连 `UndoRedo.version_changed`。[文档 EditorUndoRedoManager][s-doc-urm]｜[editor_undo_redo_manager.cpp:298,327,380,393][s-urm-cpp]

### 6.2 限制（🟡）

- 只有**动作名字字符串**；动作涉及的对象、节点、属性、时间戳都拿不到（管理器内部 `Action` 有 `timestamp` 字段但未绑定到脚本，[editor_undo_redo_manager.h:52-60][s-urm-h]）。不能从历史反推「改了哪个节点/属性」。
- 动作名是编辑器本地化文本（编辑器内部用 `TTR` 生成），不要按英文关键字解析语义。
- 读历史是只读操作；类参考提醒直接操作 `UndoRedo` 对象可能影响编辑器稳定性，Koharu 只应调用只读 getter。
- 多个场景各有历史、外部资源在全局历史 0；要列「最近操作」时须自己决定合并哪些历史 id。

## 7. 报错位置

### 7.1 编辑器进程内的脚本/引擎错误（✅，Godot 4.5+ 的 `Logger`）

- `Logger`（`RefCounted`）是「接收内部错误/警告流的自定义日志器」，通过 `OS.add_logger(logger)` 注册、`OS.remove_logger(logger)` 移除。[文档 Logger][s-doc-logger]｜[文档 OS][s-doc-os] 4.4-stable 的 `doc/classes/` 下没有 `Logger.xml`，4.5-stable 起才有（对 tag 的类参考比对，[4.5 Logger.xml][s-logger-45]）。
- 重写 `_log_error(function, file, line, code, rationale, editor_notify, error_type, script_backtraces)`；`error_type` 取 `ERROR_TYPE_ERROR=0`、`ERROR_TYPE_WARNING=1`、`ERROR_TYPE_SCRIPT=2`、`ERROR_TYPE_SHADER=3`；`script_backtraces` 提供各脚本语言的栈（编辑器/调试构建默认保留）。[文档 Logger][s-doc-logger]
- 关键路径已核对：GDScript 重载时的语法错误、分析器错误、编译错误都经 `_err_print_error("GDScript::reload", 脚本路径, 行号, "Parse Error: …" / "Compile Error: …", ERR_HANDLER_SCRIPT)` 上报；[gdscript.cpp:824][s-gd-824]｜[gdscript.cpp:839][s-gd-839]｜[gdscript.cpp:853][s-gd-853] `_err_print_error` 把 `p_editor_notify` 与错误类型原样转给 `OS::print_error` → 日志器。[error_macros.cpp:126][s-em-126] `ErrorHandlerType` 枚举顺序（ERROR / WARNING / SCRIPT / SHADER）与 `Logger::ErrorType` 一致，[error_macros.h:38-43][s-em-h] 所以脚本错误会以 `error_type=2`、`file=脚本路径`、`line=行号`、`code="Parse Error: …"` 送达 `_log_error`。
- 因此 Koharu 可在插件 `_enter_tree()` 里注册自己的 `Logger`，把编辑器进程内的脚本解析/编译错误与引擎错误变成带 `file` / `line` 的锚点。

注意项（文档明写 + 源码事实）：

- 回调**可能来自其他线程**，文档要求自行加锁；回调里不要再用 `print` / `push_error`（递归风险）。[文档 Logger][s-doc-logger]
- 语法解析阶段只报**第一条**错误（`parser.get_errors().front()`），分析阶段才逐条报出全部；编译错误只报一条。[gdscript.cpp:824-853][s-gd-824]
- 只覆盖**编辑器进程自身**产生的错误：`@tool` 脚本在编辑器里的报错、插件自身错误、脚本重载失败等。用户点「运行」后游戏在独立进程里产生的错误不会经过编辑器的 `OS` 日志流。
- 是否有其他系统（如 LSP、脚本编辑器内嵌校验）也在编辑器里重复抛出同类错误，未验证。

### 7.2 运行中游戏的报错 / Debugger「错误」面板（❌ 公开 API 读不到）

- `ScriptEditorDebugger`（Debugger 底部面板、Errors 树、`error_selected` 信号、内部 `error_tree`）**没有**注册进脚本类表——[register_editor_types.cpp][s-reg] 的注册列表里没有它，类参考里也没有这个类，GDScript 无法访问。
- `EditorDebuggerPlugin._capture()` 也收不到内置消息：`ScriptEditorDebugger::_parse_message()` 先查内置处理表，命中（如 `"error"`、`"output"`、`"stack_dump"`、`"stack_frame_var"` 等）就直接调用内置处理函数，**只有未命中的消息**才走 `else` 分支交给 `plugins_capture()`。[script_editor_debugger.cpp:983-999][s-dbg-parse]｜[script_editor_debugger.cpp:1022][s-dbg-map]｜[script_editor_debugger.cpp:1015-1018][s-dbg-map] 内置 `_msg_error` 会反序列化 `DebuggerMarshalls::OutputError`（含 `source_file` / `source_line` 等）填到自己的树里，不向外转发。[script_editor_debugger.cpp:630-690][s-dbg-err]
- `plugins_capture()` 还要求消息名含 `:`（按第一个冒号切前缀与 `_has_capture(cap)` 比较）。[editor_debugger_node.cpp:946-959][s-dbg-cap] 所以 `EditorDebuggerPlugin` 只能收自定义前缀消息（文档也说 `_has_capture("my_message")` 匹配 `my_message:` 开头的消息）。[文档 EditorDebuggerPlugin][s-doc-dbgp]
- 结论：运行中游戏的报错（Debugger Errors / Output 面板内容）没有公开的编辑器侧 API 可读。`EditorDebuggerSession` 只暴露 `started` / `stopped` / `breaked` / `continued` 等会话信号和 `send_message()`，不带错误载荷。[文档 EditorDebuggerSession][s-doc-dbgs] 唯一路径是游戏侧配合：在游戏/插件里通过 `EngineDebugger.send_message("koharu:…", [...])` 主动上报（需要游戏进程内代码，超出「编辑器 API 反解」范围）；否则只能把「运行期报错锚点」划到 v1 之外。

### 7.3 编辑器 Output 面板文本 / Toast

- Output 面板的 `EditorLog` 与 `EditorToaster` 都不提供「读回已显示消息」的 API；`EditorInterface.get_editor_toaster()` 只能 `push_toast()`（写）。[文档 EditorInterface][s-doc-ei] 读错误流请统一走 §7.1 的 `Logger`。

## 8. 覆盖层绘制与输入拦截

### 8.1 钩子清单与真实触发条件

| 钩子（`EditorPlugin` 虚方法） | 触发前提（源码核实） | 文档 |
| --- | --- | --- |
| `_forward_canvas_gui_input(event) -> bool` | 仅当插件在 `editor_plugins_over` 列表（即当前编辑对象命中 `_handles()`），且在 2D 视口内发生输入；返回 `true` 消费事件，`false` 继续传递 | [文档][s-doc-ep]｜[editor_plugin.cpp:292-296][s-ep-fwd]｜[canvas_item_editor_plugin.cpp:2772][s-c2d-in] |
| `_forward_canvas_draw_over_viewport(overlay)` | 仅 `editor_plugins_over`；`overlay` 是 2D 编辑器视口控件（`CanvasItemEditorViewport`，`Control`） | [文档][s-doc-ep]｜[canvas_item_editor_plugin.cpp:4301][s-c2d-draw] |
| `_forward_canvas_force_draw_over_viewport(overlay)` | 调用 `set_force_draw_over_forwarding_enabled()` 后加入 `editor_plugins_force_over`，**每次** 2D 视口重绘都调 | [文档][s-doc-ep]｜[editor_plugin.cpp:262-265][s-ep-force]｜[canvas_item_editor_plugin.cpp:4302][s-c2d-draw] |
| `_forward_3d_gui_input(camera, event) -> AfterGUIInput` | `editor_plugins_over`（命中 `_handles`）**或**调用 `set_input_event_forwarding_always_enabled()` 后无条件；返回枚举 `AFTER_GUI_INPUT_PASS=0` / `STOP=1` / `CUSTOM=2` | [文档][s-doc-ep]｜[editor_plugin.cpp:257-260][s-ep-always]｜[node_3d_editor_plugin.cpp:2203,2217][s-3d-in] |
| `_forward_3d_draw_over_viewport(overlay)` | 仅 `editor_plugins_over`；`overlay` 是 `Node3DEditorViewport` 的 `surface` 控件 | [文档][s-doc-ep]｜[node_3d_editor_plugin.cpp:4066][s-3d-draw]｜[node_3d_editor_plugin.cpp:6763][s-3d-surface] |
| `_forward_3d_force_draw_over_viewport(overlay)` | 同 2D force：调用 `set_force_draw_over_forwarding_enabled()` 后每次 3D 视口重绘都调 | [文档][s-doc-ep]｜[node_3d_editor_plugin.cpp:4067][s-3d-draw] |
| `update_overlays()` | 主动触发：2D 时 `get_viewport_control().queue_redraw()`，3D 时对每个可见视图 `update_surface()`；返回值是更新数 | [editor_plugin.cpp:307-321][s-ep-upd] |

- 「`editor_plugins_over`」的真实含义：`EditorNode::edit_item()` → `_plugin_over_edit(plugin, object)` 只在对象的 `get_handling_sub_editors()` 列表里加入插件；该列表由 `EditorPlugin.handles()`（即 GDScript `_handles()` 的返回值）且**非**主屏插件（`!has_main_screen()`）筛出。[editor_node.cpp:1272-1285][s-en-over]｜[editor_node.cpp:2907-3010][s-en-edititem]｜[editor_data.cpp:272-280][s-ed-handling] 因此带 `_has_main_screen() == true` 的插件永远不会进 over 列表；未实现 `_handles()` 或恒返回 `false` 的通用插件也拿不到 over 钩子——这与文档中 `_handles` 的说明一致（「声明了 `_forward_canvas_gui_input` / `_forward_3d_gui_input` 这些方法后，它们会随之被调用」）。[文档 EditorPlugin][s-doc-ep]
- **列表分发**：`EditorPluginList::forward_gui_input` 遍历 over 列表；`forward_3d_gui_input` 先跑 force-input 列表（`p_serve_when_force_input_enabled=true`）、再跑 over 列表并跳过已启用 always 的插件；force-draw 列表只在 `forward_*_force_draw_over_viewport` 中遍历。[editor_plugin_list.cpp:33-86][s-epl]

### 8.2 推荐给 Koharu 的用法

- **通用覆盖层（不限于被编辑对象）**：在 `_enter_tree()` / `_enable_plugin()` 里调用一次 `set_force_draw_over_forwarding_enabled()`，然后实现 `_forward_canvas_force_draw_over_viewport(overlay)` 与 `_forward_3d_force_draw_over_viewport(overlay)`；状态变化（鼠标移动、锚点更新）时调 `update_overlays()`。这是官方为「不负责编辑对象的插件」留的常驻覆盖层入口（文档：调用一次后永久生效）。[文档 EditorPlugin][s-doc-ep]｜[editor_plugin.cpp:262-265][s-ep-force] 绘制方式照文档示例用 `overlay.draw_circle()` / `overlay.get_local_mouse_position()`，不要把常驻 `Control` 塞进场景视口。
- **输入**：
  - 3D：`set_input_event_forwarding_always_enabled()` + `_forward_3d_gui_input(camera, event)`——无条件收到 3D 视口输入，并直接拿到 `Camera3D`；[editor_plugin.cpp:257-260][s-ep-always]｜[node_3d_editor_plugin.cpp:2203][s-3d-in] 不选区时返回 `AFTER_GUI_INPUT_PASS`，不要吞掉编辑器导航/选择。
  - 2D：**没有** always 标志（源码里 `editor_plugins_force_input_forwarding` 只被 `Node3DEditorViewport` 读取，[node_3d_editor_plugin.cpp:2203][s-3d-in]；2D 只有 `forward_gui_input` 走 over 列表，[canvas_item_editor_plugin.cpp:2772][s-c2d-in]）。三条路：(a) 重写插件自己的 `_input(event)` 观察主窗口事件（插件是 `EditorNode` 子节点、主窗口 Viewport 的 `_vp_input` 组成员，`_input` 在 GUI 之前派发；文档说明重写 `_input` 时输入处理会自动开启），[editor_node.cpp:4370][s-en-addplugin]｜[viewport.cpp:3537][s-vp-push]｜[node.cpp:170-172][s-node-group]｜[文档 Node][s-doc-node] 不动编辑器状态，自己算「鼠标是否在 2D 视口内 + 画布坐标」；(b) 让 `_handles()` 命中被编辑对象（如 `Node2D`）以进入 over 列表，但会真的被编辑器当成子编辑器（会收到 `_edit` / `_make_visible`，文档要求一次只处理一种类型）[文档 EditorPlugin][s-doc-ep]，风险高；(c) 只在用户显式进入「选区模式」时启用 `_input` 处理（`set_process_input(true/false)`），选完即关。
  - 2D over 钩子的时机：`CanvasItemEditor::_gui_input_viewport()` 中 rulers/guides 处理后、编辑器自身的打开场景双击/缩放/枢轴/调整/旋转/移动/锚点/标尺/框选之前先调用 `forward_gui_input`。[canvas_item_editor_plugin.cpp:2768-2795][s-c2d-in] 3D 中 force-input 与 over 插件的转发发生在 `Node3DEditorViewport::_gui_input` 内，随后才是编辑器自身的 3D 导航逻辑。[node_3d_editor_plugin.cpp:2198-2226][s-3d-in]
- **绘制层级**（源码事实，与「最顶层」的文档措辞有出入）：2D 的 `_draw_viewport()` 顺序是：场景网格/选中框 → 插件 `draw_over` → 插件 `force_draw_over` → 编辑器自己的 rulers / guides / smart snapping / focus / hover / message。[canvas_item_editor_plugin.cpp:4282-4314][s-c2d-draw] 3D 的 `_draw()` 顺序是：插件 `draw_over` → 插件 `force_draw_over` → 焦点边框、光标提示等。[node_3d_editor_plugin.cpp:4065-4075][s-3d-draw] 也就是说 force 钩子能盖过场景内容与选区，但仍画在编辑器随后自绘的标尺/焦点框等之下。Koharu 的角标位置最好避开标尺与 3D 视图顶部的导航栏区域。

## 9. 已知坑与风险清单

1. **别把 `_forward_canvas_*`（非 force）当通用 API**：未实现或未命中 `_handles()` 时它们根本不会被调用（§8.1）；通用覆盖层必须 `set_force_draw_over_forwarding_enabled()` + `_forward_*_force_draw_over_viewport`。[editor_node.cpp:1272-1285][s-en-over]｜[editor_data.cpp:272-280][s-ed-handling]
2. **`_has_main_screen()` 的插件不进 over 列表**：`get_handling_sub_editors()` 显式排除主屏插件。[editor_data.cpp:275][s-ed-handling]
3. **2D 没有 always 输入转发**：`set_input_event_forwarding_always_enabled()` 只影响 3D（只有 `Node3DEditorViewport` 读取 force-input 列表）。[node_3d_editor_plugin.cpp:2203][s-3d-in] 2D 通用插件只能走 `_input` 或 `_handles`。
4. **`_input` 收不到内嵌子窗口/弹出菜单/其他窗口的事件**：内嵌子窗口在 `Viewport::push_input` 里先被 `_sub_windows_forward_input()` 拦截并 `return`，主窗口的 `_call_input_pause`（`_input`）不执行；多窗口模式下插件只属于自己窗口的 Viewport。[viewport.cpp:3489-3542][s-vp-push]｜[viewport.cpp:2938][s-vp-subwin]
5. **`gui_get_hovered_control()` 在鼠标位于内嵌子窗口时为主窗口返回空**：`_update_mouse_over()` 发现光标在 subwindow 内就 drop 掉主 Viewport 的 `mouse_over`，只更新子窗口自己的 Viewport。[viewport.cpp:3282-3319][s-vp-mouseover] 所以弹出菜单/对话框上的悬停与点击不在「主窗口悬停控件」里。
6. **hover 是「此刻」状态，不是可重放锚点**：`gui_get_hovered_control()` 由鼠标事件驱动，且无任意坐标查询；选中状态的锚点应优先用 `EditorSelection` / `EditorInspector` / `ScriptEditor` 等持久状态。[viewport.cpp:3800-3803][s-vp-hover]
7. **`get_path()` 的绝对路径含编辑器内部节点与自动命名**：跨版本/主题/布局不稳定，不要当持久 ID；场景内节点路径请用 `edited_scene_root.get_path_to(node)`。[文档 Node][s-doc-node]
8. **`get_editor_viewport_2d()` 返回的是 `scene_root` SubViewport**（无相机，靠 `global_canvas_transform`），不是可见的 `CanvasItemEditorViewport` overlay 控件；绘制请只用回调给的 overlay，坐标换算用该 SubViewport 的 `global_canvas_transform`。[editor_interface.cpp:422-424][s-ei-vp2d]｜[canvas_item_editor_plugin.cpp:4282-4302][s-c2d-draw]
9. **3D 绘制回调没有相机**：`_forward_3d_force_draw_over_viewport(overlay)` 只有 overlay；要 `unproject_position` 或做射线，需自己缓存 `_forward_3d_gui_input(camera, …)` 给过的 `Camera3D` 或单视图时取 `get_editor_viewport_3d(0).get_camera_3d()`；四分屏时 overlay↔camera 无公开映射。[文档 EditorPlugin][s-doc-ep]｜[文档 EditorInterface][s-doc-ei]
10. **2D/3D 视口「光标下节点」不是公开能力**：编辑器内部拾取分别依赖未暴露的 `_edit_is_selected_on_click` 与 gizmo BVH（§2.2、§2.3），自写近似与真实点击结果有出入；锚点语义上应降级为「选择集合」或「视口 + 画布坐标/射线」。[canvas_item.h:280-284][s-ci-edit]｜[node_3d_editor_plugin.cpp:1155-1180][s-3d-find]
11. **`get_current_path()` 容易被误当「当前打开资源」**：它实际是 FileSystemDock 当前浏览目录；当前检查对象用 `get_inspector().get_edited_object()`，当前场景用 `get_edited_scene_root()`。[文档 EditorInterface][s-doc-ei]｜[editor_interface.cpp:665-679][s-ei-getters]
12. **检查器多选返回内部 `MultiNodeEdit`**：不是 `Node`/`Resource`，未注册到脚本类表；不要直接 `as Node`，要回退到 `EditorSelection`。[multi_node_edit.h:35-36][s-mne]｜[register_editor_types.cpp][s-reg]
13. **`get_selected_path()` 会被清空、且只代表最后一次选中**：切换检查对象/重建树时会重置；要用它应监听 `property_selected` 并接受「可能为空」。[editor_inspector.cpp:5215-5235][s-insp-clear]｜[editor_inspector.cpp:5788-5803][s-insp-sel]
14. **悬停属性名只能靠遍历 `EditorProperty` 行**：分组标题、折叠按钮、复杂属性的子组件可能没有对应属性路径；这是对编辑器 UI 组织的耦合，升级 Godot 时要回归。[editor_inspector.cpp:4053-4061][s-insp-rows]｜[文档 EditorProperty][s-doc-prop]
15. **撤销历史只有本地化动作名**：无对象/时间戳；多库（全局 0 / 每场景 id>0 / REMOTE -9）；对未创建的历史调 `get_history_undo_redo(id)` 会报错并返回 `null`。[editor_undo_redo_manager.h:44-60][s-urm-h]｜[editor_undo_redo_manager.cpp:58-61][s-urm-cpp] 只把它当「最近动作名」提示，不要当结构化变更日志。
16. **`EditorDebuggerPlugin._capture()` 收不到 `error` / `output` 等内置调试消息**：内置处理表优先，`_capture` 只在 `else` 分支被调；且要求消息名带 `:`。运行期报错没有公开读取路径；编辑器内错误请用 `Logger`。[script_editor_debugger.cpp:983-999][s-dbg-parse]｜[editor_debugger_node.cpp:946-959][s-dbg-cap]
17. **`Logger` 的边界**：4.5+ 才有；回调可能来自任意线程，需加锁且不可在回调里打日志；GDScript 语法阶段只报第一条错误；只覆盖编辑器进程内错误，不含运行中游戏进程。[文档 Logger][s-doc-logger]｜[gdscript.cpp:824-853][s-gd-824]
18. **脚本位置换算的可见性边界**：`get_rect_at_line_column()` 在行不可见时返回 -1；需要先滚动；多光标默认只取 0 号；主屏不在 Script 或使用外部编辑器时没有可靠的屏幕矩形。[文档 TextEdit][s-doc-textedit]｜[文档 EditorInterface][s-doc-ei]
19. **`main_screen_changed` 的名字是本地化文本且无初始值**：`TTRC("2D")` 等经翻译后可能是「二维」；不要硬编码英文串做比较；只在切换时发信号。[canvas_item_editor_plugin.h:645][s-ms-2d]｜[script_editor_plugin.h:485][s-ms-script]｜[editor_main_screen.cpp:200-205][s-ms-select]
20. **版本门槛**：`Logger` 4.5+；`get_open_scene_roots()` 4.5+；`get_editor_language()` 等 4.6+；`get_unsaved_scenes()` 4.7+；本报告其余核心 API（`gui_get_hovered_control`、`get_editor_viewport_2d/3d`、`get_selected_path`、`get_history_undo_redo`、`set_force_draw_over_forwarding_enabled`、`set_input_event_forwarding_always_enabled` 等）在 4.4 已存在。[EditorInterface.xml@4.7][s-ei-xml]｜[EditorInterface.xml@4.5][s-ei-xml-45]｜[Logger.xml@4.5][s-logger-45]
21. **线程 / 生命周期**：这些编辑器对象都是主线程单例式对象，应在插件主线程回调里访问；`EditorInterface.get_base_control()`、`get_inspector()` 等文档反复警告不要释放/移除返回的节点，否则编辑器崩溃。[文档 EditorInterface][s-doc-ei] 锚点里保存的节点引用在场景关闭/重载后会失效，需要每次回放时用路径重新解析并检查 `is_instance_valid()`。

## 10. 对 Koharu 协议的落点建议（基于以上边界）

- `control_path`：存「控件类名 + 绝对路径 + 时间戳」即可，定位为**瞬时/可失效描述**；回放时先找同名同类控件，找不到就降级到「区域名」（检查器 / 场景树 / 文件系统 / 脚本编辑器 / 2D 视口 / 3D 视口，用已知 `EditorInterface` 实例做 `is_ancestor_of` 比较得出）。
- `scene_node`：首选 `EditorSelection`（选中节点集合 + `edited_scene_root.get_path_to()`）；「鼠标/选区下的节点」只能作为近似字段（2D/3D 都需自写拾取，标注 `confidence: approximate`），或干脆只记录视口名 + 画布坐标/相机射线作为降级锚点。
- `resource`：用 `get_inspector().get_edited_object()` 的 `Resource.resource_path` / 场景根 `scene_file_path`；文件系统选中的用 `get_selected_paths()`；不要把 `get_current_path()` 当资源锚点。
- `property`：用 `property_selected` 事件或 `get_selected_path()` 记录选中属性；悬停属性名作为近似字段（`EditorProperty` 行定位）。
- `error`：v1 的报错锚点走 `Logger`（编辑器进程内脚本/引擎错误，带 `file` / `line` / `error_type`）；运行中游戏的报错在公开编辑器 API 里拿不到，需要另票决定是否做游戏侧上报通道。
- `recent_actions`：`UndoRedo` 当前场景历史 + 全局历史的动作名列表（标注 `localized: true`，不含对象）。
- 覆盖层：`set_force_draw_over_forwarding_enabled()` + force 绘制钩子 + `update_overlays()` 为唯一稳妥的常驻绘制方案；输入侧 3D 用 always-enable，2D 用 `_input` 观察（不要在此期间吞事件）。

## 11. 未实测 / 待验证

- `_forward_canvas_gui_input(event)` 的 `event.position` 与 `_forward_canvas_force_draw_over_viewport(overlay)` 的 overlay 本地坐标是否严格都等于 2D SubViewport 像素，以及 `get_editor_viewport_2d().get_global_canvas_transform()` 的换算结果（源码推断一致，未跑实机）。
- `EditorProperty` 行悬停遍历在 Resource / Dictionary / Array / 向量子组件上的准确率。
- `Logger` 在 GDScript 插件里的回调线程、时序与是否有重复报错。
- Script 主屏未激活时 `get_base_editor()` 的几何有效性，以及多光标/外部编辑器场景。
- 3D 四分屏时 overlay 与 `Camera3D` 的对应关系。
- 本机 `Godot_v4.7-stable` 未运行探针；如需要，可加一个 `--headless --editor` 的最小插件冒烟脚本固化上述条目。

## 来源

文档（Godot 4.7 类参考；均为 `docs.godotengine.org/en/4.7/classes/` 页面）：

[s-docs-47]: https://docs.godotengine.org/en/4.7/
[s-doc-ei]: https://docs.godotengine.org/en/4.7/classes/class_editorinterface.html
[s-doc-ep]: https://docs.godotengine.org/en/4.7/classes/class_editorplugin.html
[s-doc-viewport]: https://docs.godotengine.org/en/4.7/classes/class_viewport.html
[s-doc-insp]: https://docs.godotengine.org/en/4.7/classes/class_editorinspector.html
[s-doc-prop]: https://docs.godotengine.org/en/4.7/classes/class_editorproperty.html
[s-doc-se]: https://docs.godotengine.org/en/4.7/classes/class_scripteditor.html
[s-doc-seb]: https://docs.godotengine.org/en/4.7/classes/class_scripteditorbase.html
[s-doc-textedit]: https://docs.godotengine.org/en/4.7/classes/class_textedit.html
[s-doc-codeedit]: https://docs.godotengine.org/en/4.7/classes/class_codeedit.html
[s-doc-sel]: https://docs.godotengine.org/en/4.7/classes/class_editorselection.html
[s-doc-urm]: https://docs.godotengine.org/en/4.7/classes/class_editorundoredomanager.html
[s-doc-ur]: https://docs.godotengine.org/en/4.7/classes/class_undoredo.html
[s-doc-dbgp]: https://docs.godotengine.org/en/4.7/classes/class_editordebuggerplugin.html
[s-doc-dbgs]: https://docs.godotengine.org/en/4.7/classes/class_editordebuggersession.html
[s-doc-logger]: https://docs.godotengine.org/en/4.7/classes/class_logger.html
[s-doc-os]: https://docs.godotengine.org/en/4.7/classes/class_os.html
[s-doc-node]: https://docs.godotengine.org/en/4.7/classes/class_node.html
[s-doc-canvasitem]: https://docs.godotengine.org/en/4.7/classes/class_canvasitem.html
[s-doc-control]: https://docs.godotengine.org/en/4.7/classes/class_control.html
[s-doc-camera3d]: https://docs.godotengine.org/en/4.7/classes/class_camera3d.html
[s-doc-ps2d]: https://docs.godotengine.org/en/4.7/classes/class_physicsdirectspacestate2d.html
[s-doc-ps3d]: https://docs.godotengine.org/en/4.7/classes/class_physicsdirectspacestate3d.html
[s-doc-fs]: https://docs.godotengine.org/en/4.7/classes/class_editorfilesystem.html

godotengine/godot 源码（`4.7-stable` = commit `5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88`）：

[s-4.7]: https://github.com/godotengine/godot/tree/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88
[s-ei-xml]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/doc/classes/EditorInterface.xml
[s-ei-xml-45]: https://github.com/godotengine/godot/blob/4.5-stable/doc/classes/EditorInterface.xml
[s-logger-45]: https://github.com/godotengine/godot/blob/4.5-stable/doc/classes/Logger.xml
[s-ei-sel]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_interface.cpp#L98-L100
[s-ei-ur]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_interface.cpp#L110-L112
[s-ei-base]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_interface.cpp#L410-L412
[s-ei-main]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_interface.cpp#L414-L416
[s-ei-se]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_interface.cpp#L418-L420
[s-ei-vp2d]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_interface.cpp#L422-L424
[s-ei-vp3d]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_interface.cpp#L426-L429
[s-ei-getters]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_interface.cpp#L665-L679
[s-ei-insp]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_interface.cpp#L677-L679
[s-en-guibase]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_node.cpp#L8665-L8672
[s-en-addplugin]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_node.cpp#L4365-L4370
[s-en-over]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_node.cpp#L1272-L1285
[s-en-edititem]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_node.cpp#L2907-L3010
[s-vp-hover]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/scene/main/viewport.cpp#L3800-L3803
[s-vp-focus]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/scene/main/viewport.cpp#L3795-L3798
[s-vp-push]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/scene/main/viewport.cpp#L3489-L3544
[s-vp-mouseover]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/scene/main/viewport.cpp#L3282-L3319
[s-vp-subwin]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/scene/main/viewport.cpp#L2938
[s-node-group]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/scene/main/node.cpp#L170-L172
[s-c2d-find]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/scene/canvas_item_editor_plugin.cpp#L644-L692
[s-c2d-draw]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/scene/canvas_item_editor_plugin.cpp#L4282-L4314
[s-c2d-in]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/scene/canvas_item_editor_plugin.cpp#L2768-L2795
[s-ci-edit]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/scene/main/canvas_item.h#L280-L284
[s-3d-find]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/scene/3d/node_3d_editor_plugin.cpp#L1155-L1180
[s-3d-in]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/scene/3d/node_3d_editor_plugin.cpp#L2198-L2226
[s-3d-draw]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/scene/3d/node_3d_editor_plugin.cpp#L4065-L4075
[s-3d-surface]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/scene/3d/node_3d_editor_plugin.cpp#L6763-L6766
[s-3d-vpnode]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/scene/3d/node_3d_editor_plugin.h#L536
[s-ep-force]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/plugins/editor_plugin.cpp#L262-L265
[s-ep-always]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/plugins/editor_plugin.cpp#L257-L260
[s-ep-fwd]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/plugins/editor_plugin.cpp#L292-L338
[s-ep-upd]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/plugins/editor_plugin.cpp#L307-L321
[s-epl]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/plugins/editor_plugin_list.cpp#L33-L86
[s-ed-handling]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_data.cpp#L272-L280
[s-insp-sel]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/inspector/editor_inspector.cpp#L5788-L5803
[s-insp-clear]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/inspector/editor_inspector.cpp#L5215-L5236
[s-insp-rows]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/inspector/editor_inspector.cpp#L4053-L4061
[s-insp-multi]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/inspector/editor_inspector.cpp#L5523-L5524
[s-mne]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/inspector/multi_node_edit.h#L35-L36
[s-reg]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/register_editor_types.cpp
[s-urm-h]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_undo_redo_manager.h#L44-L60
[s-urm-cpp]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_undo_redo_manager.cpp#L58-L61
[s-ur-cpp]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/core/object/undo_redo.cpp#L440-L478
[s-gd-824]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/modules/gdscript/gdscript.cpp#L824
[s-gd-839]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/modules/gdscript/gdscript.cpp#L839
[s-gd-853]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/modules/gdscript/gdscript.cpp#L853
[s-em-126]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/core/error/error_macros.cpp#L126
[s-em-h]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/core/error/error_macros.h#L38-L43
[s-dbg-parse]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/debugger/script_editor_debugger.cpp#L983-L999
[s-dbg-map]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/debugger/script_editor_debugger.cpp#L1015-L1022
[s-dbg-err]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/debugger/script_editor_debugger.cpp#L630-L690
[s-dbg-cap]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/debugger/editor_debugger_node.cpp#L946-L959
[s-ms-select]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/editor_main_screen.cpp#L200-L205
[s-ms-2d]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/scene/canvas_item_editor_plugin.h#L645
[s-ms-3d]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/scene/3d/node_3d_editor_plugin.h#L1065
[s-ms-script]: https://github.com/godotengine/godot/blob/5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88/editor/script/script_editor_plugin.h#L485
