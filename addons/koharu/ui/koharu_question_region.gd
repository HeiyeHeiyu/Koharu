@tool
class_name KoharuQuestionRegion
extends RefCounted

## 疑问模式的区域近似命中（场景树辅助，输出纯数据）：把选区点落到编辑器 UI 上最上层的
## 可见控件，沿祖先收集类名 / 脚本名 / 节点名线索，交给 [KoharuQuestionAnchor] 归类。
## 只做近似兜底（`region` + `confidence: approximate`）；悬停 / 精确语义采集不进这里。


## 在 `base` 下按绘制顺序（后加的子节点在上）找 `global_point`（全局坐标）处最深的可见控件；
## `skip` 里的控件（如临时覆盖层）整体跳过。返回
## `{ "region_name": String, "control_class": String, "control_path": String }`，
## `control_path` 是相对 `base` 的瞬时快照路径。
static func snapshot_at(base: Control, global_point: Vector2, skip: Array = []) -> Dictionary:
	if base == null:
		return _empty_snapshot()
	var hit := _control_at(base, global_point, skip)
	if hit == null:
		return _empty_snapshot()
	var hints := PackedStringArray()
	var node: Node = hit
	while node != null and node != base:
		if node is Control:
			_append_hints(hints, node as Control)
		node = node.get_parent()
	if hit == base:
		_append_hints(hints, base)
	return {
		"region_name": KoharuQuestionAnchor.region_name_for_hints(hints),
		"control_class": hit.get_class(),
		"control_path": str(base.get_path_to(hit)),
	}


## 按绘制顺序（后加的子节点在上）找 `global_point` 处最深的可见控件；`skip` 里的控件整体跳过。
static func control_at_point(base: Control, global_point: Vector2, skip: Array = []) -> Control:
	if base == null:
		return null
	return _control_at(base, global_point, skip)


static func _empty_snapshot() -> Dictionary:
	return {"region_name": KoharuQuestionAnchor.REGION_UNKNOWN, "control_class": "", "control_path": ""}


static func _append_hints(hints: PackedStringArray, control: Control) -> void:
	hints.append(control.get_class())
	hints.append(str(control.name))
	var script: Variant = control.get_script()
	if script is Script:
		var global_name := (script as Script).get_global_name()
		if not global_name.is_empty():
			hints.append(str(global_name))


## 后加的子节点画在上面，倒序找第一个包含该点、可见且不在 `skip` 里的控件，再往深处找。
static func _control_at(parent: Control, global_point: Vector2, skip: Array) -> Control:
	for index in range(parent.get_child_count() - 1, -1, -1):
		var child := parent.get_child(index)
		if not child is Control:
			continue
		var control := child as Control
		if skip.has(control) or not control.is_visible_in_tree():
			continue
		if not control.get_global_rect().has_point(global_point):
			continue
		var deeper := _control_at(control, global_point, skip)
		return deeper if deeper != null else control
	return null
