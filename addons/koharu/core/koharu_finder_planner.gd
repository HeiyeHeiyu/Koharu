@tool
class_name KoharuFinderPlanner
extends RefCounted

## 找功能 F2 纯函数规划、步骤驱动与高亮/讲解/落点计划（纯逻辑，不调用编辑器 API）。
## 步骤通过窄导航器对象的四个方法执行（切主屏 / 4.6+ 开面板 / 开编辑器设置 / 开项目设置），
## 多步失败即停、保留已完成状态、不回滚、不重试；设置对话框内部永不产生 overlay 高亮目标。

const Catalog := preload("res://addons/koharu/core/koharu_finder_catalog.gd")


static func target_key_for_action(action: Dictionary) -> String:
	match str(action.get("type", "")):
		Catalog.ACTION_MAIN_SCREEN:
			return "main_screen:" + str(action.get("name", ""))
		Catalog.ACTION_OPEN_DOCK:
			return "dock:" + str(action.get("dock_class", ""))
		Catalog.ACTION_OPEN_EDITOR_SETTINGS:
			return "menu:editor_settings"
		Catalog.ACTION_OPEN_PROJECT_SETTINGS:
			return "menu:project_settings"
	return ""


## 是否为「会打开编辑器自带模态设置窗口」的可带路条目（候选卡选中前提示用）。
static func is_modal_bring(entry: Dictionary) -> bool:
	if str(entry.get("navigation", "")) != Catalog.NAVIGATION_BRING:
		return false
	var raw_actions: Variant = entry.get("actions", [])
	if raw_actions is Array:
		for a: Variant in (raw_actions as Array):
			if a is Dictionary:
				var t := str((a as Dictionary).get("type", ""))
				if t == Catalog.ACTION_OPEN_EDITOR_SETTINGS or t == Catalog.ACTION_OPEN_PROJECT_SETTINGS:
					return true
	return false


## 入口摘要（纯分隔符拼接展示字段，不硬编码文案）：菜单路径 / 面板名 / 设置分组 / 快捷键。
static func entry_summary(entry: Dictionary) -> String:
	var entry_sub_value: Variant = entry.get("entry", {})
	var entry_sub: Dictionary = entry_sub_value if entry_sub_value is Dictionary else {}
	var parts := PackedStringArray()
	var menu_value: Variant = entry_sub.get("menu_path", [])
	if menu_value is Array and not (menu_value as Array).is_empty():
		var labels := PackedStringArray()
		for seg: Variant in (menu_value as Array):
			if not str(seg).strip_edges().is_empty():
				labels.append(str(seg))
		if not labels.is_empty():
			parts.append(" > ".join(labels))
	for key: String in ["panel_name", "settings_group", "shortcut_text"]:
		if entry_sub.get(key) is String and not str(entry_sub[key]).strip_edges().is_empty():
			parts.append(str(entry_sub[key]))
	return " · ".join(parts)


## 生成带路/只指路计划：复用 F1 版本与独占窗降级规则，再叠加「目标不存在 / 不可用」预检降级。
static func plan(entry: Dictionary, godot_version: String, state: Dictionary = {}) -> Dictionary:
	var base := Catalog.plan_bring(entry, godot_version, state)
	if str(base.get("navigation", "")) != Catalog.NAVIGATION_BRING:
		return base
	var missing_value: Variant = state.get("missing_targets", [])
	if missing_value is Array and not (missing_value as Array).is_empty():
		var missing := missing_value as Array
		var raw_actions: Variant = base.get("steps", [])
		if raw_actions is Array:
			for a: Variant in (raw_actions as Array):
				if a is Dictionary and missing.has(target_key_for_action(a)):
					var copy := Catalog.load_copy()
					var reasons: Dictionary = _sub_dict(copy, "reasons")
					base["navigation"] = Catalog.NAVIGATION_GUIDE_ONLY
					base["navigation_label"] = str(copy.get("badge_guide_only", ""))
					base["reason_code"] = "target_unavailable"
					base["reason"] = str(reasons.get("target_unavailable", ""))
					base["steps"] = []
					return base
	return base


## 顺序执行计划里的白名单步骤；任一步返回 false 立即停，保留已完成步骤与计数，不回滚不重试。
static func execute_plan(plan_data: Dictionary, navigator: Object) -> Dictionary:
	var copy := Catalog.load_copy()
	var raw_steps: Variant = plan_data.get("steps", [])
	var steps: Array = raw_steps if raw_steps is Array else []
	var entry_value: Variant = plan_data.get("entry", {})
	var plan_entry: Dictionary = entry_value if entry_value is Dictionary else {}
	if str(plan_data.get("navigation", "")) != Catalog.NAVIGATION_BRING or steps.is_empty():
		return {
			"status": "guide_only",
			"navigation_label": str(copy.get("badge_guide_only", "")),
			"reason_code": str(plan_data.get("reason_code", "")),
			"reason": str(plan_data.get("reason", "")),
			"completed_steps": 0,
			"total_steps": steps.size(),
			"failed_step_index": -1,
			"completed_actions": [],
			"entry": plan_entry,
		}

	var completed: Array[Dictionary] = []
	for i: int in range(steps.size()):
		var action: Dictionary = steps[i] if steps[i] is Dictionary else {}
		if not _run_action(navigator, action):
			var reasons := _sub_dict(copy, "reasons")
			var label := _step_label(action, _sub_dict(copy, "step_labels"))
			var text := str(reasons.get("step_failed", "")).replace("{step}", label)
			return {
				"status": "partial",
				"navigation_label": str(copy.get("badge_guide_only", "")),
				"reason_code": "step_failed",
				"reason": text,
				"completed_steps": i,
				"total_steps": steps.size(),
				"failed_step_index": i,
				"completed_actions": completed.duplicate(true),
				"entry": plan_entry,
			}
		completed.append(action)

	return {
		"status": "brought",
		"navigation_label": str(copy.get("badge_bring", "")),
		"reason_code": "",
		"reason": "",
		"completed_steps": steps.size(),
		"total_steps": steps.size(),
		"failed_step_index": -1,
		"completed_actions": completed,
		"entry": plan_entry,
	}


## 从已完成步骤推导可覆盖高亮目标（设置 / 项目设置对话框内部一律不产 overlay 目标）。
## 若没有任何步骤高亮目标且为只指路结果，按条目菜单路径或面板名给一个可达入口提示目标。
static func highlight_targets(exec_result: Dictionary, entry: Dictionary) -> Array[Dictionary]:
	var targets: Array[Dictionary] = []
	var seen := {}
	var raw_completed: Variant = exec_result.get("completed_actions", [])
	if raw_completed is Array:
		for a: Variant in (raw_completed as Array):
			if not a is Dictionary:
				continue
			var action: Dictionary = a
			var desc := {}
			match str(action.get("type", "")):
				Catalog.ACTION_MAIN_SCREEN:
					desc = {"kind": "main_screen_button", "name": str(action.get("name", ""))}
				Catalog.ACTION_OPEN_DOCK:
					desc = {"kind": "dock", "dock_class": str(action.get("dock_class", ""))}
				_:
					desc = {}
			if not desc.is_empty():
				var key := str(desc.get("kind", "")) + ":" + str(desc.get("name", desc.get("dock_class", "")))
				if not seen.has(key):
					seen[key] = true
					targets.append(desc)
	if not targets.is_empty():
		return targets

	if str(exec_result.get("status", "")) != "guide_only":
		return []
	var entry_sub_value: Variant = entry.get("entry", {})
	var entry_sub: Dictionary = entry_sub_value if entry_sub_value is Dictionary else {}
	var menu_value: Variant = entry_sub.get("menu_path", [])
	if menu_value is Array and not (menu_value as Array).is_empty():
		return [{"kind": "menu_bar", "top_menu": str((menu_value as Array)[0])}]
	if entry_sub.get("panel_name") is String and not str(entry_sub["panel_name"]).is_empty():
		return [{"kind": "named_panel", "panel_name": str(entry_sub["panel_name"])}]
	return []


## 把本地条目与执行结果整理成讲解卡视图模型（文案键全来自 `finder.json` / 目录）。
static func explain_view(entry: Dictionary, exec_result: Dictionary, copy: Dictionary = {}) -> Dictionary:
	var data := copy if not copy.is_empty() else Catalog.load_copy()
	var resolved_value: Variant = exec_result.get("entry", {})
	var resolved: Dictionary = resolved_value if (resolved_value is Dictionary and not (resolved_value as Dictionary).is_empty()) else entry
	var status := str(exec_result.get("status", "guide_only"))
	var brought := status == "brought"
	var name_zh := str(resolved.get("name_zh", ""))
	var name_en := str(resolved.get("name_en", ""))
	var title_tpl := str(data.get("title_bring" if brought else "title_guide", ""))
	var name_line := name_zh if name_en.is_empty() or name_en == name_zh else name_zh + "  " + name_en

	var how_lines := PackedStringArray()
	var how_value: Variant = resolved.get("how_to", [])
	if how_value is Array:
		for s: Variant in (how_value as Array):
			var text := str(s).strip_edges()
			if not text.is_empty():
				how_lines.append("- " + text)

	return {
		"status": status,
		"title": title_tpl.replace("{name}", name_zh),
		"name_line": name_line,
		"badge": str(data.get("badge_bring" if brought else "badge_guide_only", "")),
		"reason": str(exec_result.get("reason", "")),
		"what_label": str(data.get("label_what", "")),
		"what": str(resolved.get("purpose", "")),
		"entry_label": str(data.get("label_entry", "")),
		"entry": entry_summary(resolved),
		"how_label": str(data.get("label_how", "")),
		"how": "\n".join(how_lines),
		"cautions_label": str(data.get("label_cautions", "")),
		"cautions": str(resolved.get("notes", "")),
		"button_retry": str(data.get("button_retry", "")),
		"button_close_hint": str(data.get("button_close_hint", "")),
	}


## 输入卡落点：上方居中（给定 top_offset），限制在 bounds 内。
static func input_card_position(card_size: Vector2, bounds_size: Vector2, top_offset: float, margin: float) -> Vector2:
	var max_x := maxf(margin, bounds_size.x - card_size.x - margin)
	var max_y := maxf(margin, bounds_size.y - card_size.y - margin)
	var x := clampf((bounds_size.x - card_size.x) * 0.5, margin, max_x)
	var y := clampf(top_offset, margin, max_y)
	return Vector2(x, y)


## 讲解卡落点：默认贴角落小春左侧底部对齐；与小本子或角落相交时优先往左、再往上避让，最后夹回可视边界。
static func explain_card_position(card_size: Vector2, bounds_size: Vector2, corner_rect: Rect2, notebook_rect: Rect2, margin: float, gap: float) -> Vector2:
	var has_corner := corner_rect.size.x > 0.0 and corner_rect.size.y > 0.0
	var pos := Vector2(bounds_size.x - margin - card_size.x, bounds_size.y - margin - card_size.y)
	if has_corner:
		pos = Vector2(corner_rect.position.x - gap - card_size.x, corner_rect.end.y - card_size.y)

	if notebook_rect.size.x > 0.0 and notebook_rect.size.y > 0.0:
		var rect_nb := Rect2(pos, card_size)
		if rect_nb.intersects(notebook_rect):
			pos.x = notebook_rect.position.x - gap - card_size.x
			if pos.x < margin:
				pos.x = notebook_rect.end.x - card_size.x
				pos.y = notebook_rect.position.y - gap - card_size.y

	var max_x := maxf(margin, bounds_size.x - card_size.x - margin)
	var max_y := maxf(margin, bounds_size.y - card_size.y - margin)
	pos.x = clampf(pos.x, margin, max_x)
	pos.y = clampf(pos.y, margin, max_y)
	if has_corner and Rect2(pos, card_size).intersects(corner_rect):
		var above := Vector2(pos.x, corner_rect.position.y - gap - card_size.y)
		if above.y >= margin and not (notebook_rect.size.x > 0.0 and Rect2(above, card_size).intersects(notebook_rect)):
			pos.y = above.y
	return pos


static func _run_action(navigator: Object, action: Dictionary) -> bool:
	if navigator == null:
		return false
	match str(action.get("type", "")):
		Catalog.ACTION_MAIN_SCREEN:
			return bool(navigator.set_main_screen(str(action.get("name", ""))))
		Catalog.ACTION_OPEN_DOCK:
			return bool(navigator.make_dock_visible(str(action.get("dock_class", ""))))
		Catalog.ACTION_OPEN_EDITOR_SETTINGS:
			return bool(navigator.open_editor_settings(str(action.get("tab", "")), str(action.get("section", ""))))
		Catalog.ACTION_OPEN_PROJECT_SETTINGS:
			return bool(navigator.open_project_settings(str(action.get("tab", "")), str(action.get("section", ""))))
	return false


static func _step_label(action: Dictionary, labels: Dictionary) -> String:
	var t := str(action.get("type", ""))
	return str(labels.get(t, t))


static func _sub_dict(parent: Dictionary, key: String) -> Dictionary:
	var value: Variant = parent.get(key, {})
	return value if value is Dictionary else {}


## Esc 优先级（仅找功能内部）：输入/候选卡先收，其次讲解卡；都不开返回空串交还全局路由。
static func escape_layer(finder_input_open: bool, finder_explain_open: bool) -> String:
	if finder_input_open:
		return "input"
	if finder_explain_open:
		return "explain"
	return ""


## 菜单栏某个标题项的分段矩形（MenuBar 本地坐标）：按各菜单项占用宽度累加偏移，供 `top_menu` 精确高亮。
static func menu_tab_segment_rect(widths: PackedFloat64Array, index: int, height: float) -> Rect2:
	if index < 0 or index >= widths.size() or height <= 0.0:
		return Rect2()
	var x := 0.0
	for i: int in range(index):
		x += widths[i]
	return Rect2(x, 0.0, widths[index], height)
