@tool
class_name KoharuDiagramPlacement
extends RefCounted

## 图示落点计算（纯逻辑）：贴着报错行附近展开、不遮住那一行；优先右侧，其次左侧、
## 下方、上方。给出脚本编辑器可视区域 `line_area` 时，贴行落点只在该区域内寻找，
## 放不下就退到角落小春旁（优先底部面板上方，不遮小春）；未给出时保持旧行为：
## 夹回编辑器区域并尽量避开报错行。报错行定位不可得时退到角落小春旁，同样不遮挡角色与不越界。

const GAP := 14.0
const MARGIN := 12.0
const LINE_CLEARANCE := 2.0
const CORNER_LIFT := 24.0
const CORNER_FALLBACK_LIFT := 80.0


## 返回 `{ "rect": Rect2, "side": "right" | "left" | "below" | "above" | "corner" }`。
## `line_area` 是脚本编辑器可视区域（父控件坐标）；非空时贴行落点被限制在其中，
## 且角落兜底优先落在底部面板上方。
static func place(
		diagram_size: Vector2,
		anchor_known: bool,
		anchor_rect: Rect2,
		corner_rect: Rect2,
		bounds: Rect2,
		gap: float = GAP,
		margin: float = MARGIN,
		line_area: Rect2 = Rect2()) -> Dictionary:
	var inset := _inset(bounds, margin)
	var line_known := anchor_known and anchor_rect.size.x > 0.0 and anchor_rect.size.y > 0.0
	if line_known:
		if line_area.size.x > 0.0 and line_area.size.y > 0.0:
			var near := _place_near_line_in_area(diagram_size, anchor_rect, _inset(line_area, margin), gap)
			if not near.is_empty():
				return near
			return _place_near_corner(diagram_size, anchor_rect, corner_rect, inset, gap, line_area)
		return _place_near_line(diagram_size, anchor_rect, inset, gap)
	return _place_near_corner(diagram_size, Rect2(), corner_rect, inset, gap, line_area)


## 贴行放置（给定脚本编辑器可视区域）：只在该区域内按右 → 左 → 下 → 上找位，放不下返回空字典。
static func _place_near_line_in_area(diagram_size: Vector2, anchor_rect: Rect2, area_inset: Rect2, gap: float) -> Dictionary:
	if area_inset.size.x <= 0.0 or area_inset.size.y <= 0.0:
		return {}
	var clear_rect := anchor_rect.grow(LINE_CLEARANCE)
	for candidate: Dictionary in _line_candidates(anchor_rect, diagram_size, gap):
		var rect := Rect2(candidate["pos"], diagram_size)
		if _fits(area_inset, rect) and not rect.intersects(clear_rect):
			return {"rect": rect, "side": candidate["side"]}
	return {}


static func _line_candidates(anchor_rect: Rect2, diagram_size: Vector2, gap: float) -> Array[Dictionary]:
	return [
		{"side": "right", "pos": Vector2(anchor_rect.end.x + gap, anchor_rect.position.y)},
		{"side": "left", "pos": Vector2(anchor_rect.position.x - gap - diagram_size.x, anchor_rect.position.y)},
		{"side": "below", "pos": Vector2(anchor_rect.position.x, anchor_rect.end.y + gap)},
		{"side": "above", "pos": Vector2(anchor_rect.position.x, anchor_rect.position.y - gap - diagram_size.y)},
	]


static func _place_near_line(diagram_size: Vector2, anchor_rect: Rect2, inset: Rect2, gap: float) -> Dictionary:
	var clear_rect := anchor_rect.grow(LINE_CLEARANCE)
	var candidates := _line_candidates(anchor_rect, diagram_size, gap)
	var far_candidates: Array[Dictionary] = [
		{"side": "below", "pos": Vector2(anchor_rect.position.x, inset.end.y - diagram_size.y)},
		{"side": "above", "pos": Vector2(anchor_rect.position.x, inset.position.y)},
	]
	for candidate: Dictionary in candidates + far_candidates:
		var rect := Rect2(candidate["pos"], diagram_size)
		if _fits(inset, rect) and not rect.intersects(clear_rect):
			return {"rect": rect, "side": candidate["side"]}
	var best: Dictionary = {}
	var best_overlap := INF
	for candidate: Dictionary in candidates + far_candidates:
		var clamped := Rect2(_clamp_pos(candidate["pos"], diagram_size, inset), diagram_size)
		var overlap := _intersection_area(clamped, clear_rect)
		if overlap <= 0.0:
			return {"rect": clamped, "side": candidate["side"]}
		if overlap < best_overlap:
			best_overlap = overlap
			best = {"rect": clamped, "side": candidate["side"]}
	return best


static func _place_near_corner(
		diagram_size: Vector2,
		anchor_rect: Rect2,
		corner_rect: Rect2,
		inset: Rect2,
		gap: float,
		line_area: Rect2) -> Dictionary:
	var clears: Array[Rect2] = []
	if anchor_rect.size.x > 0.0 and anchor_rect.size.y > 0.0:
		clears.append(anchor_rect.grow(LINE_CLEARANCE))
	var candidates: Array[Vector2] = []
	if corner_rect.size.x > 0.0 and corner_rect.size.y > 0.0:
		clears.append(corner_rect.grow(LINE_CLEARANCE))
		candidates = [
			Vector2(corner_rect.position.x - gap - diagram_size.x, corner_rect.end.y - diagram_size.y - CORNER_LIFT),
			Vector2(corner_rect.position.x - gap - diagram_size.x, corner_rect.position.y),
			Vector2(corner_rect.position.x + corner_rect.size.x - diagram_size.x, corner_rect.position.y - gap - diagram_size.y),
		]
	# 优先放在底部面板上方：底部面板上沿取脚本编辑器可视区域下沿。
	if line_area.size.y > 0.0:
		var panel_top := minf(inset.end.y, line_area.end.y - MARGIN)
		if panel_top - inset.position.y >= diagram_size.y:
			var above_inset := Rect2(inset.position, Vector2(inset.size.x, panel_top - inset.position.y))
			for position: Vector2 in candidates:
				var clamped := Rect2(_clamp_pos(position, diagram_size, above_inset), diagram_size)
				if not _intersects_any(clamped, clears):
					return {"rect": clamped, "side": "corner"}
	for position: Vector2 in candidates:
		var rect := Rect2(position, diagram_size)
		if _fits(inset, rect) and not _intersects_any(rect, clears):
			return {"rect": rect, "side": "corner"}
	for position: Vector2 in candidates:
		var clamped := Rect2(_clamp_pos(position, diagram_size, inset), diagram_size)
		if not _intersects_any(clamped, clears):
			return {"rect": clamped, "side": "corner"}
	# 最后兜底：仍尽量避开小春与报错行，优先落在屏内边角。
	var edge_positions: Array[Vector2] = [
		Vector2(inset.position.x, inset.position.y),
		Vector2(inset.end.x - diagram_size.x, inset.position.y),
		Vector2(inset.position.x, inset.end.y - diagram_size.y),
		Vector2(inset.end.x - diagram_size.x, inset.end.y - diagram_size.y),
		Vector2(inset.position.x, inset.end.y - diagram_size.y - CORNER_FALLBACK_LIFT),
		Vector2(inset.end.x - diagram_size.x, inset.end.y - diagram_size.y - CORNER_FALLBACK_LIFT),
	]
	for position: Vector2 in edge_positions:
		var candidate := Rect2(_clamp_pos(position, diagram_size, inset), diagram_size)
		if not _intersects_any(candidate, clears):
			return {"rect": candidate, "side": "corner"}
	var fallback_pos := _clamp_pos(
		Vector2(inset.end.x - diagram_size.x, inset.end.y - diagram_size.y - CORNER_FALLBACK_LIFT),
		diagram_size,
		inset)
	return {"rect": Rect2(fallback_pos, diagram_size), "side": "corner"}


static func _intersects_any(rect: Rect2, clears: Array[Rect2]) -> bool:
	for clear: Rect2 in clears:
		if clear.size.x > 0.0 and clear.size.y > 0.0 and rect.intersects(clear):
			return true
	return false


static func _inset(bounds: Rect2, margin: float) -> Rect2:
	var inset := bounds.grow(-margin)
	if inset.size.x <= 0.0 or inset.size.y <= 0.0:
		return bounds
	return inset


static func _fits(inset: Rect2, rect: Rect2) -> bool:
	return rect.position.x >= inset.position.x \
		and rect.position.y >= inset.position.y \
		and rect.end.x <= inset.end.x \
		and rect.end.y <= inset.end.y


static func _intersection_area(a: Rect2, b: Rect2) -> float:
	var intersection := a.intersection(b)
	return intersection.size.x * intersection.size.y


static func _clamp_pos(position: Vector2, size: Vector2, inset: Rect2) -> Vector2:
	var max_x := maxf(inset.position.x, inset.end.x - size.x)
	var max_y := maxf(inset.position.y, inset.end.y - size.y)
	return Vector2(clampf(position.x, inset.position.x, max_x), clampf(position.y, inset.position.y, max_y))
