extends GutTest

const KoharuTheme := preload("res://addons/koharu/core/koharu_theme.gd")
const KoharuDiagramBuilder := preload("res://addons/koharu/core/koharu_diagram_builder.gd")
const KoharuBeatPlayer := preload("res://addons/koharu/core/koharu_beat_player.gd")
const KoharuDiagramView := preload("res://addons/koharu/ui/koharu_diagram_view.gd")

var _theme: KoharuTheme
var _builder: KoharuDiagramBuilder
var _output: Dictionary


func before_each() -> void:
	_theme = KoharuTheme.derive(Color("#252723"), Color("#699CE8"))
	_builder = KoharuDiagramBuilder.new()
	_output = _builder.build_output({
		"editor": "godot",
		"error": {
			"file": "res://scripts/pot.gd",
			"line": 42,
			"message": 'Identifier "Pot" not declared in the current scope.',
			"error_type": "script",
			"category": "undeclared_missing_member",
		},
	}, "note")


func _anchor(category: String = "undeclared_missing_member") -> Dictionary:
	return {
		"editor": "godot",
		"error": {
			"file": "res://scripts/pot.gd",
			"line": 42,
			"message": 'Identifier "Pot" not declared in the current scope.',
			"error_type": "script",
			"category": category,
		},
	}


func _build(category: String, theme_id: String) -> Dictionary:
	return _builder.build_output(_anchor(category), theme_id)


func _mount_output(output: Dictionary, theme_id: String, labels: Dictionary) -> KoharuDiagramView:
	var view := KoharuDiagramView.new()
	add_child_autofree(view)
	view.setup(_theme, PackedStringArray(["LXGW WenKai", "KaiTi"]))
	view.load_output(output, _builder.kickers(theme_id), _builder.controls(theme_id), labels)
	view.open()
	return view


func _mount_view(output: Dictionary = {}, theme_id: String = "note", with_labels: bool = true) -> KoharuDiagramView:
	var chosen := output if not output.is_empty() else _build("undeclared_missing_member", theme_id)
	var labels := _builder.beat_labels(_anchor(), theme_id) if with_labels else {}
	return _mount_output(chosen, theme_id, labels)


func _click_control(view: KoharuDiagramView, control_id: String) -> void:
	var rect := view.get_control_rect(control_id)
	assert_gt(rect.size.x, 0.0, "control rect exists: %s" % control_id)
	view.handle_click(rect.get_center())


func test_view_opens_with_four_beats_and_first_beat_current() -> void:
	var view := _mount_view()
	assert_true(view.visible)
	assert_eq(view.beats().size(), 4)
	assert_eq(view.beat_index(), 0)
	assert_false(view.is_auto_playing())
	assert_eq(view.current_beat()["text"], "先看这里。它不认识这个名字。")
	assert_eq(view.beat_state(0), "current")
	assert_eq(view.beat_state(1), "future")
	assert_almost_eq(view.beat_alpha(0), 1.0, 0.001)
	assert_almost_eq(view.beat_alpha(1), 0.0, 0.001)
	var size := view.get_diagram_size()
	assert_gt(size.x, 300.0)
	assert_gt(size.y, 250.0)


func test_view_is_non_modal_passthrough_outside_and_never_grabs_focus() -> void:
	var view := _mount_view()
	assert_eq(view.mouse_filter, Control.MOUSE_FILTER_STOP, "clicks inside diagram are handled")
	assert_eq(view.focus_mode, Control.FOCUS_NONE)
	assert_eq(view.find_children("*", "Window", true, false).size(), 0, "no popup windows")
	assert_eq(view.find_children("*", "AcceptDialog", true, false).size(), 0, "no modal dialogs")
	assert_eq(view.find_children("*", "Control", true, false).size(), 0, "controls are self-drawn, not focusable widgets")
	view.handle_click(view.get_content_rect().get_center())
	assert_ne(view.get_viewport().gui_get_focus_owner(), view, "clicking diagram must not steal focus")


func test_next_prev_dots_and_body_click_advance_beats_with_three_states() -> void:
	var view := _mount_view()
	view.next_beat()
	assert_eq(view.beat_index(), 1)
	assert_eq(view.beat_state(0), "past")
	assert_eq(view.beat_state(1), "current")
	assert_eq(view.beat_state(2), "future")
	assert_almost_eq(view.beat_alpha(0), 0.55, 0.001, "already-read beat dims to 0.55")
	assert_almost_eq(view.beat_alpha(1), 1.0, 0.001)
	assert_almost_eq(view.beat_alpha(2), 0.0, 0.001, "unread beat hidden")
	view.prev_beat()
	assert_eq(view.beat_index(), 0)
	_click_control(view, "dot_2")
	assert_eq(view.beat_index(), 2)
	assert_eq(view.beat_state(1), "past")
	assert_eq(view.beat_state(2), "current")
	view.handle_click(view.get_content_rect().get_center())
	assert_eq(view.beat_index(), 3, "clicking the diagram advances to the next beat")
	assert_eq(view.beat_state(3), "current")
	view.handle_click(view.get_content_rect().get_center())
	assert_eq(view.beat_index(), 3, "clicking at the last beat does nothing")


func test_control_buttons_drive_prev_next_replay_auto_and_collapse() -> void:
	var view := _mount_view()
	watch_signals(view)
	_click_control(view, "dot_2")
	assert_eq(view.beat_index(), 2)
	_click_control(view, "prev")
	assert_eq(view.beat_index(), 1)
	_click_control(view, "next")
	assert_eq(view.beat_index(), 2)
	_click_control(view, "dot_3")
	assert_eq(view.beat_index(), 3)
	_click_control(view, "next")
	assert_eq(view.beat_index(), 0, "next control becomes replay on the last beat")
	_click_control(view, "auto")
	assert_true(view.is_auto_playing())
	_click_control(view, "auto")
	assert_false(view.is_auto_playing(), "second click pauses")
	_click_control(view, "dot_2")
	view.toggle_auto()
	assert_true(view.is_auto_playing())
	view.replay()
	assert_eq(view.beat_index(), 0)
	assert_false(view.is_auto_playing())
	_click_control(view, "dot_2")
	_click_control(view, "collapse")
	assert_signal_emitted(view, "collapse_requested")
	assert_signal_emit_count(view, "collapse_requested", 1)


func test_auto_play_advances_every_2_4_seconds_and_stops_at_last_beat() -> void:
	var view := _mount_view()
	_click_control(view, "auto")
	assert_true(view.is_auto_playing())
	view.tick(2.3)
	assert_eq(view.beat_index(), 0)
	view.tick(0.11)
	assert_eq(view.beat_index(), 1)
	view.tick(2.4)
	assert_eq(view.beat_index(), 2)
	view.tick(2.4)
	assert_eq(view.beat_index(), 3)
	assert_false(view.is_auto_playing(), "autoplay stops itself at the last beat")
	view.tick(10.0)
	assert_eq(view.beat_index(), 3)
	_click_control(view, "auto")
	assert_eq(view.beat_index(), 0, "auto from last beat restarts from beat 1")
	assert_true(view.is_auto_playing())


func test_close_hides_and_pauses_while_open_reopens_same_beat() -> void:
	var view := _mount_view()
	_click_control(view, "auto")
	_click_control(view, "dot_2")
	view.close()
	assert_false(view.visible)
	assert_false(view.is_auto_playing(), "closing pauses autoplay")
	assert_eq(view.beat_index(), 2, "beat position is preserved for reopen")
	view.open()
	assert_true(view.visible)
	assert_eq(view.beat_index(), 2)
	assert_false(view.is_auto_playing())


func test_control_rects_stay_inside_view_and_are_clickable() -> void:
	var view := _mount_view()
	var bounds := Rect2(Vector2.ZERO, view.get_diagram_size())
	var ids: Array[String] = ["prev", "dot_0", "dot_1", "dot_2", "dot_3", "next", "auto", "collapse"]
	for id: String in ids:
		var rect := view.get_control_rect(id)
		assert_gt(rect.size.x, 0.0, "control %s has a rect" % id)
		assert_gt(rect.size.y, 0.0)
		assert_true(bounds.grow(1.0).encloses(rect), "control %s stays inside the view" % id)
	var prev_rect := view.get_control_rect("prev")
	var dots_rect := view.get_control_rect("dot_0")
	var next_rect := view.get_control_rect("next")
	assert_false(prev_rect.intersects(dots_rect))
	assert_false(dots_rect.intersects(next_rect))


func test_unknown_control_returns_empty_rect_and_handwriting_font_is_system_font() -> void:
	var view := _mount_view()
	assert_eq(view.get_control_rect("nope"), Rect2())
	var font := view.hand_font()
	assert_true(font is SystemFont)
	if font is SystemFont:
		assert_true((font as SystemFont).font_names.has("LXGW WenKai"))
		assert_true((font as SystemFont).font_names.has("KaiTi"))


func test_theme_can_change_live_without_losing_state() -> void:
	var view := _mount_view()
	view.next_beat()
	var light := KoharuTheme.derive(Color("#EBE8DF"), Color("#699CE8"))
	view.apply_theme(light)
	assert_eq(view.beat_index(), 1, "theme switch keeps the current beat")
	assert_true(view.visible)


func test_load_output_for_all_categories_produces_four_drawable_beats() -> void:
	for theme_id: String in ["note", "comic", "contrast"]:
		for category: String in ["parse_syntax", "undeclared_missing_member", "type_mismatch", "call_argument", "resource_engine", "fallback"]:
			var output := _builder.build_output(_anchor(category), theme_id)
			var view := _mount_output(output, theme_id, _builder.beat_labels(_anchor(category), theme_id))
			assert_eq(view.beats().size(), 4, "%s/%s renders four beats" % [theme_id, category])
			if theme_id == "comic":
				assert_gt(view.get_panel_rect(0).size.x, 0.0, "%s comic strip has panels" % category)
				assert_eq(view.get_card_rect("left"), Rect2(), "%s comic theme has no contrast cards" % category)
			elif theme_id == "contrast":
				assert_eq(view.get_panel_rect(0), Rect2(), "%s contrast theme has no comic panels" % category)
				assert_gt(view.get_card_rect("left").size.x, 0.0, "%s contrast has a left card" % category)
				assert_gt(view.get_card_rect("right").size.x, 0.0, "%s contrast has a right card" % category)
			else:
				assert_eq(view.get_panel_rect(0), Rect2(), "%s note theme has no comic panels" % category)
				assert_eq(view.get_card_rect("left"), Rect2(), "%s note theme has no contrast cards" % category)
			for i in 4:
				view.go_to_beat(i)
				assert_eq(view.beat_index(), i)
				assert_eq(view.beat_state(i), "current")
			view.set_placement_side("right")
			view.set_anchor_pointer(Vector2(-14.0, 11.0), true)
			view.set_placement_side("corner")
			view.set_anchor_pointer(Vector2.ZERO, false)
			view.queue_redraw()


func test_comic_view_opens_with_three_horizontal_panels_and_four_beats() -> void:
	var view := _mount_view(_build("undeclared_missing_member", "comic"), "comic")
	assert_true(view.visible)
	assert_eq(view.beats().size(), 4)
	assert_eq(view.beat_index(), 0)
	assert_eq(view.current_beat()["text"], "第 ① 格：你写下的名字。")
	var size := view.get_diagram_size()
	assert_gt(size.x, 500.0, "comic strip is wider than it is tall")
	assert_gt(size.y, 200.0)
	var bounds := Rect2(Vector2.ZERO, size)
	var content := view.get_content_rect()
	var previous: Rect2 = Rect2()
	var first: Rect2 = Rect2()
	for i in 3:
		var rect := view.get_panel_rect(i)
		assert_gt(rect.size.x, 0.0, "panel %d exists" % i)
		assert_gt(rect.size.y, 0.0)
		assert_true(bounds.encloses(rect), "panel %d stays inside the diagram" % i)
		assert_true(content.encloses(rect), "panel %d stays inside the content area" % i)
		if i == 0:
			first = rect
		else:
			assert_gt(rect.position.x, previous.end.x, "panel %d sits to the right of panel %d" % [i, i - 1])
			assert_false(rect.intersects(previous), "comic panels do not overlap")
		previous = rect
	assert_eq(first.position.y, view.get_panel_rect(1).position.y, "three panels are laid out horizontally")
	assert_eq(first.size.y, view.get_panel_rect(1).size.y)
	assert_eq(view.get_panel_rect(3), Rect2(), "there is no fourth panel")
	assert_eq(view.get_panel_rect(-1), Rect2())
	var controls_below := view.get_control_rect("prev")
	assert_gt(controls_below.position.y, previous.get_center().y, "controls sit below the strip")
	assert_eq(_mount_view().get_panel_rect(0), Rect2(), "note theme has no comic panels")


func test_comic_view_keeps_controls_and_three_beat_states() -> void:
	var view := _mount_view(_build("type_mismatch", "comic"), "comic")
	assert_eq(view.beat_state(0), "current")
	assert_eq(view.beat_state(1), "future")
	assert_almost_eq(view.beat_alpha(0), 1.0, 0.001)
	assert_almost_eq(view.beat_alpha(1), 0.0, 0.001)
	_click_control(view, "dot_1")
	assert_eq(view.beat_index(), 1)
	assert_eq(view.beat_state(0), "past")
	assert_eq(view.beat_state(1), "current")
	assert_almost_eq(view.beat_alpha(0), 0.55, 0.001)
	_click_control(view, "prev")
	assert_eq(view.beat_index(), 0)
	_click_control(view, "next")
	assert_eq(view.beat_index(), 1)
	_click_control(view, "dot_3")
	assert_eq(view.beat_index(), 3)
	var closing := view.current_beat()
	assert_eq(closing["focus"], "panel_1")
	assert_eq(closing["text"], "回第 ① 格：先看这个值是哪种类型。")
	_click_control(view, "next")
	assert_eq(view.beat_index(), 0, "next becomes replay on the last comic beat")
	_click_control(view, "auto")
	assert_true(view.is_auto_playing())
	view.tick(2.4)
	assert_eq(view.beat_index(), 1)
	view.close()
	assert_false(view.visible)
	assert_false(view.is_auto_playing())
	view.open()
	assert_true(view.visible)
	assert_eq(view.beat_index(), 1, "beat position survives collapse and reopen")
	view.handle_click(view.get_content_rect().get_center())
	assert_eq(view.beat_index(), 2, "clicking the strip advances to the next beat")
	watch_signals(view)
	_click_control(view, "collapse")
	assert_signal_emitted(view, "collapse_requested")


func test_comic_view_is_non_modal_with_no_focusable_children() -> void:
	var view := _mount_view(_build("resource_engine", "comic"), "comic")
	assert_eq(view.mouse_filter, Control.MOUSE_FILTER_STOP)
	assert_eq(view.focus_mode, Control.FOCUS_NONE)
	assert_eq(view.find_children("*", "Window", true, false).size(), 0)
	assert_eq(view.find_children("*", "AcceptDialog", true, false).size(), 0)
	assert_eq(view.find_children("*", "Control", true, false).size(), 0)
	view.handle_click(view.get_content_rect().get_center())
	assert_ne(view.get_viewport().gui_get_focus_owner(), view)


func test_comic_view_anchors_pointer_and_tolerates_missing_labels() -> void:
	var view := _mount_view(_build("parse_syntax", "comic"), "comic", false)
	assert_eq(view.beats().size(), 4)
	var pointer_cases := {
		"right": Vector2(-14.0, 11.0),
		"left": Vector2(view.get_diagram_size().x + 14.0, 11.0),
		"below": Vector2(40.0, -12.0),
		"above": Vector2(40.0, view.get_diagram_size().y + 12.0),
	}
	for side: String in pointer_cases:
		view.set_placement_side(side)
		view.set_anchor_pointer(pointer_cases[side], true)
		for i in 4:
			view.go_to_beat(i)
			view.queue_redraw()
	assert_gt(view.get_diagram_size().x, 500.0, "layout still works without labels")


func test_reloading_the_same_view_with_comic_and_back_to_note_replaces_layout() -> void:
	var view := _mount_view()
	view.next_beat()
	assert_eq(view.beat_index(), 1)
	var note_width := view.get_diagram_size().x
	var comic := _build("undeclared_missing_member", "comic")
	view.load_output(comic, _builder.kickers("comic"), _builder.controls("comic"), _builder.beat_labels(_anchor(), "comic"))
	assert_eq(view.beat_index(), 0, "loading a new theme starts from beat 1")
	assert_gt(view.get_panel_rect(0).size.x, 0.0, "comic layout replaces note cards")
	assert_ne(view.get_diagram_size().x, note_width)
	var note := _build("undeclared_missing_member", "note")
	view.load_output(note, _builder.kickers("note"), _builder.controls("note"), {})
	assert_eq(view.get_panel_rect(0), Rect2(), "switching back to note clears comic panels")
	assert_eq(view.beat_index(), 0)
	assert_gt(view.get_diagram_size().y, 250.0)


func test_contrast_view_opens_with_left_and_right_cards_and_four_beats() -> void:
	var view := _mount_view(_build("undeclared_missing_member", "contrast"), "contrast")
	assert_true(view.visible)
	assert_eq(view.beats().size(), 4)
	assert_eq(view.beat_index(), 0)
	assert_eq(view.current_beat()["text"], "没有叫 Pot 的东西")
	var size := view.get_diagram_size()
	assert_gt(size.x, 500.0, "two contrast cards sit side by side")
	assert_gt(size.y, 180.0)
	var bounds := Rect2(Vector2.ZERO, size)
	var content := view.get_content_rect()
	var left := view.get_card_rect("left")
	var right := view.get_card_rect("right")
	assert_gt(left.size.x, 150.0, "left card exists")
	assert_gt(right.size.x, 150.0, "right card exists")
	assert_eq(left.position.y, right.position.y, "cards share the top line")
	assert_eq(left.size.y, right.size.y, "cards have equal height")
	assert_false(left.intersects(right), "contrast cards do not overlap")
	assert_gt(right.position.x, left.end.x, "right card sits right of the left card")
	assert_true(bounds.encloses(left), "left card stays inside the diagram")
	assert_true(bounds.encloses(right), "right card stays inside the diagram")
	assert_true(content.encloses(left), "left card stays inside the content area")
	assert_true(content.encloses(right), "right card stays inside the content area")
	assert_gt(view.get_control_rect("prev").position.y, left.end.y, "controls sit below the cards")
	assert_eq(view.get_card_rect("nope"), Rect2())
	assert_eq(view.get_card_rect(""), Rect2())
	assert_eq(_mount_view(_build("parse_syntax", "comic"), "comic").get_card_rect("left"), Rect2(), "comic theme has no contrast cards")
	assert_eq(_mount_view().get_card_rect("right"), Rect2(), "note theme has no contrast cards")


func test_contrast_view_controls_three_beat_states_and_closing_sentence() -> void:
	var view := _mount_view(_build("parse_syntax", "contrast"), "contrast")
	assert_eq(view.beat_state(0), "current")
	assert_eq(view.beat_state(1), "future")
	assert_almost_eq(view.beat_alpha(0), 1.0, 0.001)
	assert_almost_eq(view.beat_alpha(1), 0.0, 0.001)
	_click_control(view, "dot_1")
	assert_eq(view.beat_index(), 1)
	assert_eq(view.beat_state(0), "past")
	assert_almost_eq(view.beat_alpha(0), 0.55, 0.001)
	assert_eq(view.current_beat()["text"], "括号成对出现")
	_click_control(view, "dot_2")
	assert_eq(view.beat_index(), 2)
	assert_eq(view.beat_state(1), "past")
	assert_eq(view.current_beat()["focus"], "diff")
	assert_eq(view.current_beat()["text"], "一个括号没闭上")
	_click_control(view, "dot_3")
	assert_eq(view.beat_index(), 3)
	assert_eq(view.current_beat()["text"], "先把这一行的括号数一遍。")
	_click_control(view, "next")
	assert_eq(view.beat_index(), 0, "next becomes replay on the last contrast beat")
	view.next_beat()
	assert_eq(view.beat_index(), 1)
	_click_control(view, "prev")
	assert_eq(view.beat_index(), 0)
	_click_control(view, "auto")
	assert_true(view.is_auto_playing())
	view.tick(2.4)
	assert_eq(view.beat_index(), 1)
	view.close()
	assert_false(view.visible)
	assert_false(view.is_auto_playing())
	view.open()
	assert_eq(view.beat_index(), 1, "beat position survives collapse and reopen")
	view.handle_click(view.get_content_rect().get_center())
	assert_eq(view.beat_index(), 2)
	watch_signals(view)
	_click_control(view, "collapse")
	assert_signal_emitted(view, "collapse_requested")


func test_contrast_view_is_non_modal_and_tolerates_missing_labels() -> void:
	var view := _mount_view(_build("call_argument", "contrast"), "contrast", false)
	assert_eq(view.mouse_filter, Control.MOUSE_FILTER_STOP)
	assert_eq(view.focus_mode, Control.FOCUS_NONE)
	assert_eq(view.find_children("*", "Window", true, false).size(), 0)
	assert_eq(view.find_children("*", "AcceptDialog", true, false).size(), 0)
	assert_eq(view.find_children("*", "Control", true, false).size(), 0)
	assert_eq(view.beats().size(), 4)
	assert_gt(view.get_card_rect("left").size.x, 0.0, "layout still works without card labels")
	for i in 4:
		view.go_to_beat(i)
		view.queue_redraw()
	view.handle_click(view.get_content_rect().get_center())
	assert_ne(view.get_viewport().gui_get_focus_owner(), view)


func test_reloading_view_with_contrast_and_back_replaces_layout() -> void:
	var view := _mount_view()
	view.next_beat()
	var contrast := _build("undeclared_missing_member", "contrast")
	view.load_output(contrast, _builder.kickers("contrast"), _builder.controls("contrast"), _builder.beat_labels(_anchor(), "contrast"))
	assert_eq(view.beat_index(), 0, "loading contrast starts from beat 1")
	assert_gt(view.get_card_rect("left").size.x, 0.0, "contrast layout replaces note cards")
	assert_eq(view.get_panel_rect(0), Rect2())
	var comic := _build("undeclared_missing_member", "comic")
	view.load_output(comic, _builder.kickers("comic"), _builder.controls("comic"), _builder.beat_labels(_anchor(), "comic"))
	assert_eq(view.get_card_rect("left"), Rect2(), "switching to comic clears contrast cards")
	assert_gt(view.get_panel_rect(0).size.x, 0.0)
	var note := _build("undeclared_missing_member", "note")
	view.load_output(note, _builder.kickers("note"), _builder.controls("note"), {})
	assert_eq(view.get_panel_rect(0), Rect2(), "switching back to note clears comic panels")
	assert_gt(view.get_diagram_size().y, 250.0)


func test_every_theme_offers_note_button_and_marks_noted_with_bookmark() -> void:
	for theme_id: String in ["note", "comic", "contrast"]:
		var view := _mount_view(_build("undeclared_missing_member", theme_id), theme_id)
		var note_rect := view.get_control_rect("note")
		assert_gt(note_rect.size.x, 0.0, "%s has a note button" % theme_id)
		assert_gt(note_rect.size.y, 0.0)
		var bounds := Rect2(Vector2.ZERO, view.get_diagram_size())
		assert_true(bounds.grow(1.0).encloses(note_rect), "%s note button stays inside the diagram" % theme_id)
		assert_false(note_rect.intersects(view.get_control_rect("auto")), "%s note button does not overlap auto" % theme_id)
		assert_false(note_rect.intersects(view.get_control_rect("collapse")), "%s note button does not overlap collapse" % theme_id)
		assert_false(view.is_noted())
		assert_eq(view.note_button_text(), "✎ 记下这个疑惑")
		var bookmark := view.get_bookmark_rect()
		assert_gt(bookmark.size.x, 0.0, "%s has a bookmark slot" % theme_id)
		assert_gt(bookmark.size.y, 0.0)
		assert_true(bounds.encloses(bookmark), "%s bookmark sits inside the diagram" % theme_id)
		watch_signals(view)
		view.handle_click(note_rect.get_center())
		assert_signal_emitted(view, "note_requested")
		assert_signal_emit_count(view, "note_requested", 1)
		assert_eq(view.beat_index(), 0, "%s clicking the note button does not advance the beat" % theme_id)
		assert_false(view.is_noted(), "%s view waits for the plugin to confirm the write" % theme_id)
		view.mark_noted()
		assert_true(view.is_noted())
		assert_eq(view.note_button_text(), "✓ 已记下")
		view.handle_click(note_rect.get_center())
		assert_signal_emit_count(view, "note_requested", 1, "%s noted button does not request another write" % theme_id)
		view.handle_click(view.get_content_rect().get_center())
		assert_eq(view.beat_index(), 1, "%s body click still advances the beat after noting" % theme_id)


func test_bookmark_position_follows_each_theme_template() -> void:
	var note_view := _mount_view(_build("undeclared_missing_member", "note"), "note")
	var comic_view := _mount_view(_build("undeclared_missing_member", "comic"), "comic")
	var contrast_view := _mount_view(_build("undeclared_missing_member", "contrast"), "contrast")
	var note_rect := note_view.get_bookmark_rect()
	var comic_rect := comic_view.get_bookmark_rect()
	var contrast_rect := contrast_view.get_bookmark_rect()
	assert_gt(note_rect.size.x, 0.0)
	assert_gt(comic_rect.size.x, 0.0)
	assert_gt(contrast_rect.size.x, 0.0)
	assert_ne(note_rect.position, comic_rect.position, "bookmark position depends on the theme layout")
	assert_ne(note_rect.position, contrast_rect.position)
	assert_ne(comic_rect.position, contrast_rect.position)
	assert_true(comic_rect.intersects(comic_view.get_panel_rect(0)), "comic bookmark pins to the first panel corner")
	assert_true(contrast_rect.intersects(contrast_view.get_card_rect("left")), "contrast bookmark pins to the left card corner")
	assert_gt(note_rect.position.x, note_view.get_diagram_size().x * 0.4, "note bookmark pins near the first card corner")
	assert_lt(note_rect.position.y, note_view.get_diagram_size().y * 0.2)


func test_noted_state_resets_when_new_output_is_loaded() -> void:
	var view := _mount_view(_build("undeclared_missing_member", "note"), "note")
	view.mark_noted()
	assert_true(view.is_noted())
	var comic := _build("undeclared_missing_member", "comic")
	view.load_output(comic, _builder.kickers("comic"), _builder.controls("comic"), _builder.beat_labels(_anchor(), "comic"))
	assert_false(view.is_noted(), "a reloaded diagram starts unnoted")
	assert_eq(view.note_button_text(), "✎ 记下这个疑惑")


func test_noting_does_not_resize_and_survives_collapse_reopen() -> void:
	var view := _mount_view(_build("parse_syntax", "comic"), "comic")
	var size_before := view.get_diagram_size()
	var controls_before := view.get_control_rect("note")
	view.mark_noted()
	assert_true(view.is_noted())
	assert_eq(view.get_diagram_size(), size_before, "noting does not reflow the diagram")
	assert_eq(view.get_control_rect("note"), controls_before)
	view.close()
	view.open()
	assert_true(view.is_noted(), "same cached diagram keeps its noted state after reopen")


func test_ui_scale_rescales_layout_fonts_and_bounds_across_themes() -> void:
	for theme_id: String in ["note", "comic", "contrast"]:
		var view := _mount_view(_build("undeclared_missing_member", theme_id), theme_id)
		var base_size := view.get_diagram_size()
		var base_note := view.get_control_rect("note")
		var base_bookmark := view.get_bookmark_rect()
		view.set_ui_scale(1.5)
		var scaled_size := view.get_diagram_size()
		var bounds := Rect2(Vector2.ZERO, scaled_size)
		assert_gt(scaled_size.x, base_size.x * 1.3, "%s width grows with ui scale" % theme_id)
		assert_gt(scaled_size.y, base_size.y * 1.3, "%s height grows with ui scale" % theme_id)
		assert_almost_eq(scaled_size.x / base_size.x, 1.5, 0.12, "%s width scales about 1.5x" % theme_id)
		assert_gt(view.get_control_rect("note").size.y, base_note.size.y * 1.3, "%s controls grow" % theme_id)
		assert_almost_eq(view.get_bookmark_rect().size.x, base_bookmark.size.x * 1.5, 0.01, "%s bookmark scales" % theme_id)
		assert_true(bounds.grow(1.0).encloses(view.get_control_rect("note")), "%s controls stay inside scaled diagram" % theme_id)
		assert_true(bounds.grow(1.0).encloses(view.get_bookmark_rect()), "%s bookmark stays inside scaled diagram" % theme_id)
		if theme_id == "comic":
			assert_true(bounds.encloses(view.get_panel_rect(2)), "comic panels stay inside scaled diagram")
		elif theme_id == "contrast":
			assert_true(bounds.encloses(view.get_card_rect("right")), "contrast cards stay inside scaled diagram")
		view.set_ui_scale(1.0)
		assert_eq(view.get_diagram_size(), base_size, "%s returning to 1.0 restores base layout" % theme_id)


func test_read_only_view_has_no_note_button_and_replays_beats_without_requests() -> void:
	for theme_id: String in ["note", "comic", "contrast"]:
		var view := _mount_view(_build("undeclared_missing_member", theme_id), theme_id)
		view.set_read_only(true)
		assert_eq(view.get_control_rect("note"), Rect2(), "%s read-only replay has no note control" % theme_id)
		assert_eq(view.note_button_text(), "", "%s read-only replay shows no note label" % theme_id)
		view.mark_noted()
		assert_false(view.is_noted(), "%s read-only replay never marks noted" % theme_id)
		assert_gt(view.get_control_rect("collapse").size.x, 0.0, "%s read-only replay keeps the collapse control" % theme_id)
		watch_signals(view)
		view.handle_click(view.get_control_rect("next").get_center())
		assert_eq(view.beat_index(), 1, "%s next still advances" % theme_id)
		view.handle_click(view.get_control_rect("auto").get_center())
		assert_true(view.is_auto_playing())
		view.tick(KoharuBeatPlayer.AUTO_BEAT_SECONDS * 3.0)
		assert_eq(view.beat_index(), 3, "%s autoplay advances to the last beat" % theme_id)
		assert_false(view.is_auto_playing(), "%s autoplay stops at the last beat" % theme_id)
		view.handle_click(view.get_control_rect("next").get_center())
		assert_eq(view.beat_index(), 0, "%s next at the last beat replays from the start" % theme_id)
		view.handle_click(view.get_control_rect("collapse").get_center())
		assert_signal_emit_count(view, "collapse_requested", 1, "%s collapse still works" % theme_id)
		assert_signal_emit_count(view, "note_requested", 0, "%s replay never requests a note write" % theme_id)
		view.set_read_only(false)
		view.handle_click(view.get_control_rect("note").get_center())
		assert_signal_emit_count(view, "note_requested", 1, "%s leaving read-only restores the note control" % theme_id)
