@tool
class_name KoharuDiagramPlacement
extends RefCounted

## 图示落点计算（纯逻辑）：贴着报错行附近展开、不遮住那一行；优先右侧，其次左侧、
## 下方、上方，放不下时夹回编辑器区域并尽量避开报错行。报错行定位不可得时退到
## 角落小春旁，同样不遮挡角色与不越界。

const GAP := 14.0
const MARGIN := 12.0
const LINE_CLEARANCE := 2.0
const CORNER_LIFT := 24.0
const CORNER_FALLBACK_LIFT := 80.0


## 返回 `{ "rect": Rect2, "side": "right" | "left" | "below" | "above" | "corner" }`。
static func place(
		diagram_size: Vector2,
		anchor_known: bool,
		anchor_rect: Rect2,
		corner_rect: Rect2,
		bounds: Rect2,
		gap: float = GAP,
		margin: float = MARGIN) -> Dictionary:
	var inset := _inset(bounds, margin)
	if anchor_known and anchor_rect.size.x > 0.0 and anchor_rect.size.y > 0.0:
		return _place_near_line(diagram_size, anchor_rect, inset, gap)
	return _place_near_corner(diagram_size, corner_rect, inset, gap)


static func _place_near_line(diagram_size: Vector2, anchor_rect: Rect2, inset: Rect2, gap: float) -> Dictionary:
	var clear_rect := anchor_rect.grow(LINE_CLEARANCE)
	var candidates: Array[Dictionary] = [
		{"side": "right", "pos": Vector2(anchor_rect.end.x + gap, anchor_rect.position.y)},
		{"side": "left", "pos": Vector2(anchor_rect.position.x - gap - diagram_size.x, anchor_rect.position.y)},
		{"side": "below", "pos": Vector2(anchor_rect.position.x, anchor_rect.end.y + gap)},
		{"side": "above", "pos": Vector2(anchor_rect.position.x, anchor_rect.position.y - gap - diagram_size.y)},
	]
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


static func _place_near_corner(diagram_size: Vector2, corner_rect: Rect2, inset: Rect2, gap: float) -> Dictionary:
	if corner_rect.size.x > 0.0 and corner_rect.size.y > 0.0:
		var clear_rect := corner_rect.grow(LINE_CLEARANCE)
		var candidates: Array[Vector2] = [
			Vector2(corner_rect.position.x - gap - diagram_size.x, corner_rect.end.y - diagram_size.y - CORNER_LIFT),
			Vector2(corner_rect.position.x - gap - diagram_size.x, corner_rect.position.y),
			Vector2(corner_rect.position.x + corner_rect.size.x - diagram_size.x, corner_rect.position.y - gap - diagram_size.y),
		]
		for position: Vector2 in candidates:
			var rect := Rect2(position, diagram_size)
			if _fits(inset, rect) and not rect.intersects(clear_rect):
				return {"rect": rect, "side": "corner"}
		for position: Vector2 in candidates:
			var clamped := Rect2(_clamp_pos(position, diagram_size, inset), diagram_size)
			if not clamped.intersects(clear_rect):
				return {"rect": clamped, "side": "corner"}
	var fallback_pos := _clamp_pos(
		Vector2(inset.end.x - diagram_size.x, inset.end.y - diagram_size.y - CORNER_FALLBACK_LIFT),
		diagram_size,
		inset)
	return {"rect": Rect2(fallback_pos, diagram_size), "side": "corner"}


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
