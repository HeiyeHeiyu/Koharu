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


func _mount_view(output: Dictionary = {}) -> KoharuDiagramView:
	var view := KoharuDiagramView.new()
	add_child_autofree(view)
	view.setup(_theme, PackedStringArray(["LXGW WenKai", "KaiTi"]))
	view.load_output(output if not output.is_empty() else _output, _builder.kickers("note"), _builder.controls("note"))
	view.open()
	return view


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
	for category: String in ["parse_syntax", "undeclared_missing_member", "type_mismatch", "call_argument", "resource_engine", "fallback"]:
		var output := _builder.build_output({
			"editor": "godot",
			"error": {"file": "res://a.gd", "line": 5, "message": "some message", "error_type": "error", "category": category},
		}, "note")
		var view := _mount_view(output)
		assert_eq(view.beats().size(), 4, "%s renders four beats" % category)
		for i in 4:
			view.go_to_beat(i)
			assert_eq(view.beat_index(), i)
			assert_eq(view.beat_state(i), "current")
		view.set_placement_side("right")
		view.set_anchor_pointer(Vector2(-14.0, 11.0), true)
		view.set_placement_side("corner")
		view.set_anchor_pointer(Vector2.ZERO, false)
		view.queue_redraw()
