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
- **找插件实例**：`base.get_tree().root.find_children("*", "", true, false)` 里找 `has_method("_open_settings_panel")` 的节点，可直接调插件方法（如打开设置窗口）。检查工具菜单项：遍历 `find_children("*", "PopupMenu", true, false)` 找文本 `"小春设置…"`。
- **截图**：编辑器根视口 `get_viewport().get_texture().get_image()`（2560×1334，含角落角色与图示）；设置窗口是独立 `Window`，用 `panel.get_texture().get_image()` 截（尺寸 = 窗口大小）。按 `base.size` 坐标裁剪局部图（本机 scale=1.0）。
- **插件启停**：`EditorInterface.set_plugin_enabled("res://addons/koharu/plugin.cfg", false/true)`（用插件路径，不是插件名）；停用后等 15 帧、启用后等 30 帧再断言节点。
- **触发报错**：`push_error('Identifier "Pot" not declared in the current scope.')`；解析错用 `ResourceLoader.load("res://addons/_probe/broken.gd", "", ResourceLoader.CACHE_MODE_IGNORE)`（文件内容 `func _ready(:`，不同文件 / 不同行号 = 不同出场预算键）。
- **显示缩放**：本机 2K 屏隔离默认 `EditorInterface.get_editor_scale()` 返回 **1.5**；浅色主题把 `interface/theme/color_preset` 设为 `"Light"` 后重启编辑器（`base_color` 变约 `(0.9,0.9,0.9)`）。

## 旧版 `EditorSettings` 迁移的种子配方

`--import` 会加载插件并可能提前触发迁移；`get_tree().quit()` 也不一定把 `add_shortcut` 落盘。最稳的写法：

1. 副本里先**只启用探针插件**（不启用 koharu），`--import` 后正常退出（`--quit-after 200`，探针只等待不 `quit`）生成 `%TEMP%/koharu_appdata/Godot/editor_settings-4.7.tres`。
2. 用 Python 直接改这个 tres：
   - 在 `shortcuts = [{` 前插入旧键：`koharu/character_visible = true`、`koharu/diagram_theme = 1`、`koharu/cooldown_seconds = 12.5`、`koharu/overlay_size = 1`；
   - 在 `[resource]` 前插入 `[sub_resource type="InputEventKey" id="InputEventKey_koharuj"]`（`keycode = 74`、`physical_keycode = 74`、`ctrl_pressed = true`、`alt_pressed = true`）；
   - 在 `shortcuts` 数组追加 `{ "name": "koharu/toggle_diagram", "shortcuts": [SubResource("InputEventKey_koharuj")] }`。
3. 删掉 `%TEMP%/koharu_appdata/Godot/koharu/settings.cfg`（若有），把 koharu 加回 `[editor_plugins] enabled`，**不要再跑 `--import`**，直接启动编辑器跑验证探针。
4. 断言：`settings.cfg` 出现迁移值（theme=1 / cooldown=12.5 / overlay=1 / shortcuts.toggle=J），`EditorSettings` 的 `has_setting("koharu/*")` 为 false、`get_property_list()` 与 `get_shortcut_list()` 里 koharu 计数为 0，面板显示对应状态。

## 不写进自动化测试的部分

SubViewport 透明背景、光照融合、自绘像素外观、真实焦点 / 鼠标穿透、设置窗口布局——靠上面的真实编辑器截图核对；GUT 只测行为与布局查询。
