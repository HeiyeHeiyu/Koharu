@tool
class_name KoharuGodotFinderNavigator
extends RefCounted

## 找功能白名单导航适配器（只在编辑器插件路径实例化）：
## 四个窄执行方法（`set_main_screen` / `make_dock_visible` / `open_editor_settings` / `open_project_settings`）
## + 独占窗与目标存在性预检 + 高亮目标矩形解析。
## 只用直接 API：切主屏 `set_main_screen_editor`、4.6+ `EditorDock.make_visible()`、主菜单白名单项 `id_pressed`、
## `TabContainer.current_tab` 与分区 Tree `select` + `cell_selected`。
## 绝不合成鼠标键盘输入、绝不改选中 / 检查器对象 / 脚本光标 / 设置值 / 项目文件，绝不关闭编辑器窗口。

const Catalog := preload("res://addons/koharu/core/koharu_finder_catalog.gd")
const Planner := preload("res://addons/koharu/core/koharu_finder_planner.gd")

const MENU_EDITOR_SETTINGS_PREFIX := "Editor Settings"
const MENU_PROJECT_SETTINGS_PREFIX := "Project Settings"


## 供纯规划器 `plan` 使用的编辑器状态快照（`state` 字典）。
func preflight_state(actions: Array) -> Dictionary:
	return {
		"has_exclusive_window": _has_exclusive_window(),
		"missing_targets": _missing_targets(actions),
	}


## 当前是否已有编辑器独占（exclusive）窗口开着（设置、项目设置、命令面板、快速打开等）。
func _has_exclusive_window() -> bool:
	var base := _base()
	if base == null or not base.is_inside_tree():
		return false
	for node: Node in base.find_children("*", "Window", true, false):
		var w := node as Window
		if w != null and w.visible and w.exclusive:
			return true
	var root := base.get_tree().root
	if root != null:
		for child: Node in root.get_children():
			if child is Window:
				var rw := child as Window
				if rw.visible and rw.exclusive and rw != root:
					return true
	return false


## 计算 actions 里当前编辑器里找不到目标的原语 key 列表（交给纯规划器降级）。
func _missing_targets(actions: Array) -> Array[String]:
	var missing: Array[String] = []
	for a: Variant in actions:
		if not a is Dictionary:
			continue
		var action: Dictionary = a
		var key := Planner.target_key_for_action(action)
		if key.is_empty() or missing.has(key):
			continue
		var found := true
		match str(action.get("type", "")):
			Catalog.ACTION_MAIN_SCREEN:
				var btn := _find_main_screen_button(str(action.get("name", "")))
				found = btn != null and btn.is_visible()
			Catalog.ACTION_OPEN_DOCK:
				found = _find_dock(str(action.get("dock_class", ""))) != null
			Catalog.ACTION_OPEN_EDITOR_SETTINGS:
				found = not _find_menu_item(MENU_EDITOR_SETTINGS_PREFIX).is_empty()
			Catalog.ACTION_OPEN_PROJECT_SETTINGS:
				found = not _find_menu_item(MENU_PROJECT_SETTINGS_PREFIX).is_empty()
		if not found:
			missing.append(key)
	return missing


func set_main_screen(name: String) -> bool:
	if name.is_empty():
		return false
	var btn := _find_main_screen_button(name)
	if btn == null or not btn.is_visible():
		return false
	EditorInterface.set_main_screen_editor(name)
	return true


func make_dock_visible(dock_class: String) -> bool:
	if dock_class.is_empty():
		return false
	var dock := _find_dock(dock_class)
	if dock == null or not dock.has_method("make_visible"):
		return false
	dock.call("make_visible")
	return true


func open_editor_settings(tab: String, section: String) -> bool:
	if _has_exclusive_window():
		return false
	if not _trigger_menu_item(MENU_EDITOR_SETTINGS_PREFIX):
		return false
	var dlg := _find_dialog("EditorSettingsDialog")
	if dlg == null or not dlg.visible:
		return false
	if not _select_tab(dlg, tab):
		return false
	if not section.is_empty() and not _select_tree_section(dlg, section):
		return false
	return true


func open_project_settings(tab: String, section: String) -> bool:
	if _has_exclusive_window():
		return false
	if not _trigger_menu_item(MENU_PROJECT_SETTINGS_PREFIX):
		return false
	var dlg := _find_dialog("ProjectSettingsEditor")
	if dlg == null or not dlg.visible:
		return false
	if not _select_tab(dlg, tab):
		return false
	if section.is_empty():
		return true
	if tab == "General":
		return _select_tree_section(dlg, section)
	if tab == "Globals":
		return _select_inner_tab(dlg, section)
	return true


## 把纯规划器的高亮描述符解析成 base 本地坐标矩形（只取普通 CanvasItem 区域；找不到返回空 Rect2）。
func highlight_rect_for(target: Dictionary, base_control: Control) -> Rect2:
	if base_control == null or target.is_empty():
		return Rect2()
	match str(target.get("kind", "")):
		"main_screen_button":
			var btn := _find_main_screen_button(str(target.get("name", "")))
			if btn != null and btn.is_visible_in_tree():
				return _to_base_rect(btn, base_control)
		"dock":
			var dock := _find_dock(str(target.get("dock_class", "")))
			if dock is Control and (dock as Control).is_visible_in_tree():
				return _to_base_rect(dock as Control, base_control)
		"menu_bar":
			var mb := _find_menu_bar()
			if mb != null and mb.is_visible_in_tree():
				return _menu_title_rect_in_base(mb, str(target.get("top_menu", "")), base_control)
		"named_panel":
			return _named_panel_rect(str(target.get("panel_name", "")), base_control)
	return Rect2()


static func _to_base_rect(ctrl: Control, base_control: Control) -> Rect2:
	if ctrl == null or base_control == null or not ctrl.is_inside_tree():
		return Rect2()
	return base_control.get_global_transform().affine_inverse() * ctrl.get_global_rect()


static func _menu_title_rect_in_base(mb: MenuBar, top_menu: String, base_control: Control) -> Rect2:
	var idx := -1
	var widths := PackedFloat64Array()
	var font := mb.get_theme_font("font")
	var fs := mb.get_theme_font_size("font_size")
	var sb := mb.get_theme_stylebox("normal")
	var pad_x := (sb.get_margin(SIDE_LEFT) + sb.get_margin(SIDE_RIGHT)) if sb != null else 0.0
	var total_count := mb.get_menu_count()
	for i: int in range(total_count):
		var title := mb.get_menu_title(i)
		if title.is_empty():
			title = str(mb.get_menu_popup(i).name) if mb.get_menu_popup(i) != null else ""
		var w := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + pad_x if font != null else (mb.size.x / maxf(float(total_count), 1.0))
		widths.append(w)
		if title == top_menu or str(mb.get_menu_popup(i).name) == top_menu:
			idx = i
	var seg := Planner.menu_tab_segment_rect(widths, idx, mb.size.y)
	if seg.size.x <= 0.0:
		return _to_base_rect(mb, base_control)
	return base_control.get_global_transform().affine_inverse() * mb.get_global_transform() * seg


static func _base() -> Control:
	return EditorInterface.get_base_control()


static func _find_dialog(class_name_str: String) -> Window:
	var base := _base()
	if base == null or class_name_str.is_empty():
		return null
	var nodes := base.find_children("*", class_name_str, true, false)
	if nodes.is_empty():
		return null
	return nodes[0] as Window


static func _find_dock(dock_class: String) -> Node:
	var base := _base()
	if base == null or dock_class.is_empty():
		return null
	var nodes := base.find_children("*", dock_class, true, false)
	if nodes.is_empty():
		return null
	return nodes[0]


static func _find_main_screen_button(name: String) -> Button:
	if name.is_empty():
		return null
	var base := _base()
	if base == null:
		return null
	var containers := base.find_children("EditorMainScreenButtons", "HBoxContainer", true, false)
	for container: Node in containers:
		for child: Node in container.get_children():
			if child is Button and (child as Button).text == name:
				return child as Button
	return null


static func _find_menu_bar() -> MenuBar:
	var base := _base()
	if base == null:
		return null
	var bars := base.find_children("*", "MenuBar", true, false)
	if bars.is_empty():
		return null
	return bars[0] as MenuBar


static func _find_menu_item(prefix: String) -> Dictionary:
	var mb := _find_menu_bar()
	if mb == null or prefix.is_empty():
		return {}
	for child: Node in mb.get_children():
		if not child is PopupMenu:
			continue
		var pm := child as PopupMenu
		for i: int in range(pm.item_count):
			if pm.is_item_separator(i):
				continue
			var text := pm.get_item_text(i)
			var sc: Shortcut = pm.get_item_shortcut(i)
			var res_name := sc.resource_name if sc != null else ""
			if text.begins_with(prefix) or res_name.begins_with(prefix):
				return {"menu": pm, "id": pm.get_item_id(i)}
	return {}


static func _trigger_menu_item(prefix: String) -> bool:
	var found := _find_menu_item(prefix)
	if found.is_empty():
		return false
	var pm: PopupMenu = found["menu"]
	var id := int(found["id"])
	pm.emit_signal("id_pressed", id)
	return true


static func _select_tab(dlg: Window, tab: String) -> bool:
	if dlg == null or tab.is_empty():
		return false
	for node: Node in dlg.find_children("*", "TabContainer", true, false):
		var tc := node as TabContainer
		var limit := mini(tc.get_tab_count(), tc.get_child_count())
		for i: int in range(limit):
			var child: Node = tc.get_child(i)
			if child is Control and (str(child.name) == tab or tc.get_tab_title(i) == tab):
				tc.current_tab = i
				return true
	return false


static func _select_inner_tab(dlg: Window, inner_name: String) -> bool:
	if dlg == null or inner_name.is_empty():
		return false
	for node: Node in dlg.find_children("*", "TabContainer", true, false):
		var tc := node as TabContainer
		var limit := mini(tc.get_tab_count(), tc.get_child_count())
		for i: int in range(limit):
			var child: Node = tc.get_child(i)
			if child is Control and str(child.name) == inner_name:
				tc.current_tab = i
				return true
	return false


static func _select_tree_section(dlg: Window, section: String) -> bool:
	if dlg == null or section.is_empty():
		return false
	for node: Node in dlg.find_children("*", "Tree", true, false):
		var tree := node as Tree
		var root_item := tree.get_root()
		if root_item == null:
			continue
		var item := _find_tree_item_by_meta(root_item, section)
		if item != null:
			item.select(0)
			tree.emit_signal("cell_selected")
			return item.is_selected(0)
	return false


static func _find_tree_item_by_meta(item: TreeItem, section: String) -> TreeItem:
	if item == null:
		return null
	var meta_value: Variant = item.get_metadata(0)
	if meta_value is String and str(meta_value) == section:
		return item
	for i: int in range(item.get_child_count()):
		var found := _find_tree_item_by_meta(item.get_child(i), section)
		if found != null:
			return found
	return null


static func _named_panel_rect(panel_name: String, base_control: Control) -> Rect2:
	if panel_name.is_empty():
		return Rect2()
	var candidates := base_control.find_children("*", "EditorDock", true, false)
	for node: Node in candidates:
		if node is Control and str(node.name) == panel_name and (node as Control).is_visible_in_tree():
			return _to_base_rect(node as Control, base_control)
	return Rect2()
