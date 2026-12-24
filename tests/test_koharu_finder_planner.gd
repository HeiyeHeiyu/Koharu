extends GutTest

const Planner := preload("res://addons/koharu/core/koharu_finder_planner.gd")
const Catalog := preload("res://addons/koharu/core/koharu_finder_catalog.gd")
const FinderCard := preload("res://addons/koharu/ui/koharu_finder_card.gd")


class FakeNavigator:
	extends RefCounted
	var calls: Array[String] = []
	var fail_at_call: int = -1

	func set_main_screen(name: String) -> bool:
		return _record("set_main_screen:%s" % name)

	func make_dock_visible(dock_class: String) -> bool:
		return _record("make_dock_visible:%s" % dock_class)

	func open_editor_settings(tab: String, section: String) -> bool:
		return _record("open_editor_settings:%s:%s" % [tab, section])

	func open_project_settings(tab: String, section: String) -> bool:
		return _record("open_project_settings:%s:%s" % [tab, section])

	func _record(tag: String) -> bool:
		var idx := calls.size()
		calls.append(tag)
		return idx != fail_at_call


func _bring_entry(actions: Array, id: String = "custom.bring") -> Dictionary:
	return {
		"id": id, "category": "panel", "name_zh": "测试功能", "name_en": "Test Feature",
		"purpose": "测试用途说明。", "how_to": ["第一步：先选中节点。", "第二步：点对应入口。"],
		"aliases": ["测试别名"], "navigation": "bring",
		"entry": {"menu_path": ["Editor", "Editor Docks"], "panel_name": "Test", "shortcut_text": "Alt+T"},
		"actions": actions, "sources": ["4.7-stable:editor/editor_log.cpp:488"], "verification": "source",
		"notes": "测试注意事项。",
	}


func _action(type_name: String, extra: Dictionary) -> Dictionary:
	var d := {"type": type_name}
	for k: Variant in extra.keys():
		d[k] = extra[k]
	return d


func test_target_key_and_modal_bring_classification() -> void:
	assert_eq(Planner.target_key_for_action(_action("main_screen", {"name": "2D"})), "main_screen:2D")
	assert_eq(Planner.target_key_for_action(_action("open_dock", {"dock_class": "EditorLog"})), "dock:EditorLog")
	assert_eq(Planner.target_key_for_action(_action("open_editor_settings", {"tab": "General", "section": ""})), "menu:editor_settings")
	assert_eq(Planner.target_key_for_action(_action("open_project_settings", {"tab": "General", "section": ""})), "menu:project_settings")
	assert_true(Planner.is_modal_bring(_bring_entry([_action("open_editor_settings", {"tab": "General", "section": ""})])))
	assert_false(Planner.is_modal_bring(_bring_entry([_action("open_dock", {"dock_class": "EditorLog"})])))


func test_plan_preflight_missing_target_downgrades_to_guide_with_reason() -> void:
	var entry := _bring_entry([_action("open_dock", {"dock_class": "FindInFilesContainer"})])
	var plan: Dictionary = Planner.plan(entry, "4.7", {"missing_targets": ["dock:FindInFilesContainer"]})
	assert_eq(str(plan["navigation"]), "guide_only")
	assert_eq(str(plan["reason_code"]), "target_unavailable")
	assert_false(str(plan["reason"]).is_empty())
	assert_true((plan["steps"] as Array).is_empty())
	var ok_plan: Dictionary = Planner.plan(entry, "4.7", {"missing_targets": []})
	assert_eq(str(ok_plan["navigation"]), "bring")
	assert_eq(ok_plan["steps"].size(), 1)


func test_plan_inherits_guide_only_and_version_and_exclusive_rules() -> void:
	var ms := _bring_entry([_action("main_screen", {"name": "2D"})])
	var dock := _bring_entry([_action("open_dock", {"dock_class": "EditorLog"})])
	assert_eq(str(Planner.plan(dock, "4.5")["reason_code"]), "no_editor_dock")
	assert_eq(str(Planner.plan(ms, "4.5", {"has_exclusive_window": true})["reason_code"]), "exclusive_window")
	var g: Dictionary = {"id": "g", "category": "menu", "name_zh": "新建", "name_en": "New", "navigation": "guide_only", "guide_reason": "execute"}
	assert_eq(str(Planner.plan(g, "4.7")["navigation"]), "guide_only")


func test_execute_plan_success_calls_narrow_methods_in_order() -> void:
	var actions: Array = [
		_action("main_screen", {"name": "Script"}),
		_action("open_dock", {"dock_class": "EditorLog"}),
		_action("open_editor_settings", {"tab": "General", "section": "interface/theme"}),
		_action("open_project_settings", {"tab": "Globals", "section": "Autoload"}),
	]
	var plan: Dictionary = Planner.plan(_bring_entry(actions), "4.7")
	var nav := FakeNavigator.new()
	var result: Dictionary = Planner.execute_plan(plan, nav)
	assert_eq(str(result["status"]), "brought")
	assert_eq(result["completed_steps"], 4)
	assert_eq(result["total_steps"], 4)
	assert_eq(result["failed_step_index"], -1)
	assert_eq(nav.calls, [
		"set_main_screen:Script",
		"make_dock_visible:EditorLog",
		"open_editor_settings:General:interface/theme",
		"open_project_settings:Globals:Autoload",
	])


func test_execute_plan_partial_failure_stops_without_rollback_or_retry() -> void:
	var actions: Array = [
		_action("main_screen", {"name": "2D"}),
		_action("open_dock", {"dock_class": "EditorLog"}),
		_action("main_screen", {"name": "3D"}),
	]
	var plan: Dictionary = Planner.plan(_bring_entry(actions), "4.7")
	var nav := FakeNavigator.new()
	nav.fail_at_call = 1
	var result: Dictionary = Planner.execute_plan(plan, nav)
	assert_eq(str(result["status"]), "partial")
	assert_eq(result["completed_steps"], 1)
	assert_eq(result["total_steps"], 3)
	assert_eq(result["failed_step_index"], 1)
	assert_eq(nav.calls.size(), 2, "must stop immediately after first failure (no later steps, no rollback, no retry)")
	assert_eq(nav.calls, ["set_main_screen:2D", "make_dock_visible:EditorLog"])
	assert_true(str(result["reason"]).length() > 0, "failure reason text non-empty")
	var view: Dictionary = Planner.explain_view(_bring_entry(actions), result)
	assert_eq(str(view["title"]).substr(0, 5), "入口在这儿", "partial failure uses guide title, not arrived title")


func test_execute_plan_guide_only_never_calls_navigator() -> void:
	var g := {"navigation": "guide_only", "guide_reason": "context", "id": "g", "name_zh": "视口", "purpose": "用途", "how_to": ["前提"]}
	var plan: Dictionary = Planner.plan(g, "4.7")
	var nav := FakeNavigator.new()
	var result: Dictionary = Planner.execute_plan(plan, nav)
	assert_eq(str(result["status"]), "guide_only")
	assert_eq(nav.calls.size(), 0, "guide_only executes zero navigator calls")
	assert_false(str(result["reason"]).is_empty())


func test_highlight_targets_from_completed_steps_and_no_dialog_overlay() -> void:
	var res_both := {"status": "brought", "completed_actions": [
		_action("main_screen", {"name": "3D"}),
		_action("open_dock", {"dock_class": "EditorLog"}),
	]}
	var targets := Planner.highlight_targets(res_both, {})
	assert_eq(targets.size(), 2)
	assert_eq(str(targets[0]["kind"]), "main_screen_button")
	assert_eq(str(targets[1]["kind"]), "dock")

	var res_settings := {"status": "brought", "completed_actions": [
		_action("open_editor_settings", {"tab": "General", "section": "interface/theme"}),
	]}
	assert_true(Planner.highlight_targets(res_settings, {}) .is_empty(), "settings dialog interior never gets overlay")

	var res_partial := {"status": "partial", "completed_actions": [
		_action("main_screen", {"name": "2D"}),
	]}
	var ptargets := Planner.highlight_targets(res_partial, {})
	assert_eq(ptargets.size(), 1)
	assert_eq(str(ptargets[0]["kind"]), "main_screen_button", "partial highlight only completed steps")

	var g_entry := {"navigation": "guide_only", "entry": {"menu_path": ["Scene", "New Scene"]}}
	var g_targets := Planner.highlight_targets({"status": "guide_only", "completed_actions": []}, g_entry)
	assert_eq(g_targets.size(), 1)
	assert_eq(str(g_targets[0]["kind"]), "menu_bar")
	assert_eq(str(g_targets[0]["top_menu"]), "Scene")


func test_escape_layer_pure_routing_order() -> void:
	assert_eq(Planner.escape_layer(true, false), "input")
	assert_eq(Planner.escape_layer(true, true), "input", "even if both somehow open, first Esc only closes input card")
	assert_eq(Planner.escape_layer(false, true), "explain", "second Esc closes explain card")
	assert_eq(Planner.escape_layer(false, false), "", "no finder layer means Esc falls through to other overlays")


func test_nav_action_decision_pure_table() -> void:
	var cases: Array[Dictionary] = [
		{"key": KEY_DOWN, "no_mod": true, "nav": false, "cursor": -1, "count": 3, "ime": false, "expect_handled": true, "expect_kind": "move", "expect_index": 0},
		{"key": KEY_UP, "no_mod": true, "nav": false, "cursor": -1, "count": 3, "ime": false, "expect_handled": true, "expect_kind": "move", "expect_index": 2},
		{"key": KEY_ENTER, "no_mod": true, "nav": true, "cursor": 1, "count": 3, "ime": false, "expect_handled": true, "expect_kind": "choose", "expect_index": 1},
		{"key": KEY_ENTER, "no_mod": true, "nav": true, "cursor": 1, "count": 3, "ime": true, "expect_handled": false, "expect_kind": "", "expect_index": -1},
		{"key": KEY_ENTER, "no_mod": true, "nav": false, "cursor": -1, "count": 3, "ime": false, "expect_handled": false, "expect_kind": "", "expect_index": -1},
		{"key": KEY_2, "no_mod": true, "nav": true, "cursor": 0, "count": 3, "ime": false, "expect_handled": true, "expect_kind": "choose", "expect_index": 1},
		{"key": KEY_2, "no_mod": true, "nav": false, "cursor": 0, "count": 3, "ime": false, "expect_handled": false, "expect_kind": "", "expect_index": -1},
		{"key": KEY_5, "no_mod": true, "nav": true, "cursor": 0, "count": 3, "ime": false, "expect_handled": false, "expect_kind": "", "expect_index": -1},
		{"key": KEY_DOWN, "no_mod": false, "nav": false, "cursor": -1, "count": 3, "ime": false, "expect_handled": false, "expect_kind": "", "expect_index": -1},
	]
	for c: Dictionary in cases:
		var got: Dictionary = FinderCard.nav_action_for_key(int(c["key"]), bool(c["no_mod"]), bool(c["nav"]), int(c["cursor"]), int(c["count"]), bool(c["ime"]))
		assert_eq(bool(got["handled"]), bool(c["expect_handled"]), "handled for key %d" % c["key"])
		if bool(c["expect_handled"]):
			assert_eq(str(got["kind"]), str(c["expect_kind"]), "kind for key %d" % c["key"])
			assert_eq(int(got["index"]), int(c["expect_index"]), "index for key %d" % c["key"])


func test_menu_tab_segment_rect_pure_geometry() -> void:
	var rect: Rect2 = Planner.menu_tab_segment_rect(PackedFloat64Array([50.0, 60.0, 70.0]), 1, 28.0)
	assert_eq(rect, Rect2(50.0, 0.0, 60.0, 28.0))
	assert_eq(Planner.menu_tab_segment_rect(PackedFloat64Array([50.0]), -1, 28.0), Rect2())


func test_explain_view_uses_local_catalog_text_and_copy_labels() -> void:
	var entry := _bring_entry([_action("open_dock", {"dock_class": "EditorLog"})])
	var result: Dictionary = Planner.execute_plan(Planner.plan(entry, "4.7"), FakeNavigator.new())
	var view: Dictionary = Planner.explain_view(entry, result)
	assert_eq(str(view["title"]), "已到达：测试功能")
	assert_true(str(view["name_line"]).contains("Test Feature"))
	assert_eq(str(view["badge"]), "可带路")
	assert_eq(str(view["what_label"]), "做什么")
	assert_eq(str(view["what"]), "测试用途说明。")
	assert_eq(str(view["entry_label"]), "入口在哪")
	assert_true(str(view["entry"]).contains("Editor > Editor Docks"))
	assert_true(str(view["entry"]).contains("Alt+T"))
	assert_eq(str(view["how_label"]), "怎么操作")
	assert_true(str(view["how"]).contains("第一步：先选中节点。"))
	assert_eq(str(view["cautions_label"]), "注意点")
	assert_eq(str(view["cautions"]), "测试注意事项。")
	assert_eq(str(view["button_retry"]), "再找一次")
	assert_false(str(view["button_close_hint"]).is_empty())


func test_placement_helpers_top_center_and_avoidance() -> void:
	var bounds := Vector2(1600.0, 1000.0)
	var card := Vector2(520.0, 260.0)
	var pos: Vector2 = Planner.input_card_position(card, bounds, 48.0, 16.0)
	assert_almost_eq(pos.x + card.x * 0.5, bounds.x * 0.5, 0.5, "input card horizontally centered")
	assert_eq(pos.y, 48.0)

	var corner := Rect2(Vector2(1380, 760), Vector2(200, 220))
	var nb := Rect2(Vector2(980, 300), Vector2(380, 560))
	var epos: Vector2 = Planner.explain_card_position(card, bounds, corner, nb, 16.0, 14.0)
	var erect := Rect2(epos, card)
	assert_true(erect.position.x >= 16.0 and erect.end.x <= bounds.x - 16.0, "explain card inside horizontal bounds")
	assert_true(erect.position.y >= 16.0 and erect.end.y <= bounds.y - 16.0, "explain card inside vertical bounds")
	assert_false(erect.intersects(nb), "explain card avoids open notebook panel")
	assert_false(erect.intersects(corner), "explain card avoids corner character")


func test_settings_panel_shows_finder_shortcut_label_from_settings_json() -> void:
	var data_dir := OS.get_temp_dir().path_join("koharu_finder_label_%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(data_dir)
	var settings := KoharuSettings.new(data_dir)
	var panel := KoharuSettingsPanel.new()
	add_child_autofree(panel)
	panel.setup(settings, KoharuDiagramBuilder.new())
	var lbl := str(panel.call("_action_label", "finder"))
	assert_eq(lbl, "找功能", "finder shortcut row label comes from settings.json shortcut_finder")
	assert_eq(settings.copy("shortcut_finder"), "找功能")
	var finder_btn: Button = panel.get("_shortcut_buttons").get("finder")
	assert_not_null(finder_btn, "settings panel builds a shortcut record button for finder")
	assert_eq(finder_btn.text, "Ctrl+Alt+F")
	panel.hide()
	var dir := data_dir.path_join("koharu")
	if DirAccess.dir_exists_absolute(dir):
		for f: String in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir.path_join(f))
		DirAccess.remove_absolute(dir)
	DirAccess.remove_absolute(data_dir)
