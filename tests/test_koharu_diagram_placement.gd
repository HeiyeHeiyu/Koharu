extends GutTest

const KoharuDiagramPlacement := preload("res://addons/koharu/core/koharu_diagram_placement.gd")

const BOUNDS := Rect2(0, 0, 1280, 720)
const DIAGRAM := Vector2(420, 410)
const CORNER := Rect2(1110, 548, 160, 160)


func _place(anchor_rect: Rect2, anchor_known: bool = true, bounds: Rect2 = BOUNDS, corner: Rect2 = CORNER, size: Vector2 = DIAGRAM) -> Dictionary:
	return KoharuDiagramPlacement.place(size, anchor_known, anchor_rect, corner, bounds)


func test_diagram_prefers_right_of_error_line() -> void:
	var line := Rect2(300, 200, 300, 20)
	var result := _place(line)
	var rect: Rect2 = result["rect"]
	assert_eq(result["side"], "right")
	assert_eq(rect.position, Vector2(614, 200))
	assert_false(rect.intersects(line), "must not cover the error line")


func test_diagram_flips_to_left_when_no_space_on_right() -> void:
	var line := Rect2(900, 200, 300, 20)
	var result := _place(line)
	var rect: Rect2 = result["rect"]
	assert_eq(result["side"], "left")
	assert_lte(rect.end.x, line.position.x, "left placement stays clear of the line")
	assert_false(rect.intersects(line))
	assert_gte(rect.position.x, 0.0)


func test_diagram_drops_below_then_above_when_sides_are_blocked() -> void:
	var narrow := Rect2(0, 0, 500, 600)
	var corner := Rect2(330, 430, 160, 160)
	var line := Rect2(40, 60, 300, 20)
	var below := _place(line, true, narrow, corner)
	assert_eq(below["side"], "below")
	assert_gte(below["rect"].position.y, line.end.y)
	assert_false(below["rect"].intersects(line))

	var line_low := Rect2(40, 540, 300, 20)
	var above := _place(line_low, true, narrow, corner)
	assert_eq(above["side"], "above")
	assert_lte(above["rect"].end.y, line_low.position.y)
	assert_false(above["rect"].intersects(line_low))


func test_known_anchor_placement_always_stays_inside_editor_bounds() -> void:
	for line_pos: Vector2 in [Vector2(20, 20), Vector2(1200, 20), Vector2(20, 660), Vector2(1180, 670), Vector2(640, 360)]:
		var line := Rect2(line_pos, Vector2(180, 20))
		var rect: Rect2 = _place(line)["rect"]
		assert_true(BOUNDS.encloses(rect), "placement %s must stay inside editor bounds: %s" % [str(line_pos), str(rect)])
		assert_false(rect.intersects(line), "placement %s must not cover the error line" % str(line_pos))


func test_unknown_anchor_falls_back_next_to_corner_character() -> void:
	var result := _place(Rect2(), false)
	var rect: Rect2 = result["rect"]
	assert_eq(result["side"], "corner")
	assert_true(BOUNDS.encloses(rect), "fallback placement stays inside editor bounds")
	assert_false(rect.intersects(CORNER), "fallback placement does not cover the corner character")
	assert_lte(rect.end.x, CORNER.position.x, "diagram sits beside the corner character")


func test_fallback_is_clamped_inside_small_bounds() -> void:
	var small := Rect2(0, 0, 820, 520)
	var corner := Rect2(650, 350, 160, 160)
	var result := _place(Rect2(), false, small, corner, Vector2(420, 410))
	var rect: Rect2 = result["rect"]
	assert_eq(result["side"], "corner")
	assert_true(small.encloses(rect), "fallback rect must remain within bounds: %s" % str(rect))
	assert_false(rect.intersects(corner), "fallback avoids covering the character")


func test_unknown_anchor_without_corner_still_returns_valid_rect() -> void:
	var result := _place(Rect2(), false, BOUNDS, Rect2())
	var rect: Rect2 = result["rect"]
	assert_eq(result["side"], "corner")
	assert_true(BOUNDS.encloses(rect))
	assert_eq(rect.size, DIAGRAM)


func test_wide_comic_strip_fits_beside_the_error_line_without_covering_it() -> void:
	# 实测漫画主题 4 拍图示尺寸（590×255，含记下按钮行与预留提示行，见 #7 渲染冒烟）；宽度远大于便签，用于验证侧放/回落。
	var comic_size := Vector2(590, 255)
	var line := Rect2(240, 200, 260, 20)
	var result := _place(line, true, BOUNDS, CORNER, comic_size)
	var rect: Rect2 = result["rect"]
	assert_eq(result["side"], "right")
	assert_true(BOUNDS.encloses(rect))
	assert_false(rect.intersects(line), "wide comic strip must stay clear of the error line")
	assert_gte(rect.position.x, line.end.x)
	var narrow := Rect2(0, 0, 820, 520)
	var below := _place(Rect2(40, 60, 300, 20), true, narrow, Rect2(), comic_size)
	assert_eq(below["side"], "below")
	assert_false(below["rect"].intersects(Rect2(40, 60, 300, 20)))
	assert_true(narrow.encloses(below["rect"]))


func test_line_area_restricts_placement_to_the_script_editor_and_falls_back_to_corner() -> void:
	var bounds := Rect2(0, 0, 2560, 1334)
	var editor_area := Rect2(0, 40, 1400, 700)
	var corner := Rect2(2390, 1164, 240, 240)
	var line_top := Rect2(200, 100, 300, 20)
	var inside := KoharuDiagramPlacement.place(Vector2(400, 300), true, line_top, corner, bounds, KoharuDiagramPlacement.GAP, KoharuDiagramPlacement.MARGIN, editor_area)
	assert_eq(inside["side"], "right")
	var inside_rect: Rect2 = inside["rect"]
	assert_true(editor_area.encloses(inside_rect), "near-line placement stays inside the script editor area")
	assert_false(inside_rect.intersects(line_top))
	var line_mid := Rect2(200, 200, 300, 20)
	var big := KoharuDiagramPlacement.place(Vector2(678, 598), true, line_mid, corner, bounds, KoharuDiagramPlacement.GAP, KoharuDiagramPlacement.MARGIN, editor_area)
	assert_eq(big["side"], "corner", "too large for the script editor area -> corner fallback")
	var big_rect: Rect2 = big["rect"]
	assert_true(bounds.encloses(big_rect), "corner fallback stays inside the editor")
	assert_false(big_rect.intersects(line_mid), "corner fallback still avoids the error line")
	assert_lte(big_rect.end.y, editor_area.end.y - KoharuDiagramPlacement.MARGIN + 0.01, "corner fallback prefers the band above the bottom panel")


func test_line_area_tries_left_below_and_above_when_right_is_blocked() -> void:
	var bounds := Rect2(0, 0, 2560, 1334)
	var editor_area := Rect2(0, 40, 1400, 700)
	var corner := Rect2(2390, 1164, 240, 240)
	var size := Vector2(400, 300)
	var left := KoharuDiagramPlacement.place(size, true, Rect2(1000, 100, 300, 20), corner, bounds, KoharuDiagramPlacement.GAP, KoharuDiagramPlacement.MARGIN, editor_area)
	assert_eq(left["side"], "left")
	assert_true(editor_area.encloses(left["rect"]))
	var below := KoharuDiagramPlacement.place(size, true, Rect2(100, 60, 1100, 20), corner, bounds, KoharuDiagramPlacement.GAP, KoharuDiagramPlacement.MARGIN, editor_area)
	assert_eq(below["side"], "below")
	assert_true(editor_area.encloses(below["rect"]))
	var above := KoharuDiagramPlacement.place(size, true, Rect2(100, 600, 1100, 20), corner, bounds, KoharuDiagramPlacement.GAP, KoharuDiagramPlacement.MARGIN, editor_area)
	assert_eq(above["side"], "above")
	assert_true(editor_area.encloses(above["rect"]))


func test_unknown_anchor_ignores_anchor_rect_in_corner_fallback() -> void:
	var result := KoharuDiagramPlacement.place(Vector2(420, 410), false, Rect2(100, 100, 300, 20), CORNER, BOUNDS)
	assert_eq(result["side"], "corner")
	assert_true(BOUNDS.encloses(result["rect"]))
	assert_false(result["rect"].intersects(CORNER))
