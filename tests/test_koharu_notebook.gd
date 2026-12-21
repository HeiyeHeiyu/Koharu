extends GutTest

const KoharuNotebookCopy := preload("res://addons/koharu/core/koharu_notebook_copy.gd")
const KoharuNotebookPlan := preload("res://addons/koharu/core/koharu_notebook_plan.gd")
const KoharuDiagramBuilder := preload("res://addons/koharu/core/koharu_diagram_builder.gd")

var _copy: KoharuNotebookCopy


func before_each() -> void:
	_copy = KoharuNotebookCopy.new()


func _question_record(anchor: Dictionary, question: String, anchor_type: String = "") -> Dictionary:
	var record := {
		"id": "rec-question",
		"type": "question",
		"question": question,
		"anchor": anchor,
		"created_at": "2026-12-22T01:02:03Z",
		"project": {"name": "Koharu 小春", "path": "D:/BlaziumProject/Koharu 小春"},
	}
	var resolved_type := anchor_type if not anchor_type.is_empty() else KoharuAnchor.anchor_type_for(anchor)
	record["anchor_type"] = resolved_type
	return record


func _memory_record(anchor: Dictionary, created_at: String, beats: Array = []) -> Dictionary:
	var record := {
		"id": "rec-memory",
		"type": "memory_anchor",
		"anchor": anchor,
		"created_at": created_at,
		"project": {"name": "Koharu 小春"},
	}
	if not beats.is_empty():
		record["beats"] = beats
	return record


func test_copy_loads_notebook_labels_and_templates_from_content_data() -> void:
	assert_eq(_copy.text("title"), "小本子")
	assert_eq(_copy.text("close_label"), "收起")
	assert_ne(_copy.text("empty_text"), "")
	assert_ne(_copy.text("hint_text"), "")
	assert_eq(_copy.anchor_type_label("inspector"), "检查器")
	assert_eq(_copy.anchor_type_label("script"), "脚本")
	assert_eq(_copy.anchor_type_label("scene_tree"), "场景树")
	assert_eq(_copy.anchor_type_label("resource"), "资源")
	assert_eq(_copy.anchor_type_label("error"), "报错")
	assert_eq(_copy.anchor_type_label("viewport"), "视口")
	assert_ne(_copy.anchor_type_label("other"), "")
	assert_eq(_copy.record_type_label("question"), "疑问")
	assert_eq(_copy.record_type_label("memory_anchor"), "记忆锚点")
	assert_eq(_copy.region_label("inspector"), "检查器")
	assert_eq(_copy.region_label("viewport_2d"), "2D 视口")
	assert_eq(_copy.status_label("located"), "已找到原位置")
	assert_eq(_copy.status_label("partial"), "只找到附近")
	assert_eq(_copy.status_label("stale"), "原位置已变化")
	assert_eq(_copy.entry_tooltip("Ctrl+Alt+N"), "打开或收起小本子（Ctrl+Alt+N）")
	assert_eq(_copy.entry_tooltip(""), "打开或收起小本子")
	assert_eq(_copy.format("tag_located", {"type": "检查器"}), "疑问在这里 · 检查器")
	assert_eq(_copy.format("tag_located_memory", {"type": "场景树"}), "记下的位置 · 场景树")
	assert_eq(_copy.format("tag_partial", {"type": "视口"}), "只找到附近 · 视口")
	assert_eq(_copy.format("tag_area", {"type": "资源"}), "在这一带 · 资源")
	assert_gt(_copy.summary_limit(), 16)
	assert_ne(_copy.ellipsis(), "")
	for key: String in ["title", "close_label", "empty_text", "hint_text", "caption_summary", "caption_question", "no_question"]:
		var text := _copy.text(key)
		assert_ne(text, "", "notebook copy exists for %s" % key)
		assert_false(text.contains("！"), "notebook copy never uses exclamation marks: %s" % key)
		for banned: String in ["主人", "您", "让我来帮你"]:
			assert_false(text.contains(banned), "notebook copy avoids banned wording: %s" % key)


func test_anchor_summary_describes_each_anchor_type_in_plain_language() -> void:
	assert_eq(
		KoharuNotebookPlan.anchor_summary({"editor": "godot", "property": {"object_kind": "node", "object_ref": "Player", "property_path": "position"}}, _copy),
		"检查器 · Player 的 position")
	assert_eq(
		KoharuNotebookPlan.anchor_summary({"editor": "godot", "property": {"property_path": "position"}}, _copy),
		"检查器 · position")
	assert_eq(
		KoharuNotebookPlan.anchor_summary({"editor": "godot", "script": {"file": "res://player.gd", "line": 12, "column": 4, "line_text_hash": "h"}}, _copy),
		"脚本 · res://player.gd 第 12 行")
	assert_eq(
		KoharuNotebookPlan.anchor_summary({"editor": "godot", "scene_node": {"scene_file": "res://main.tscn", "node_path": "Player/Sprite2D", "class": "Sprite2D", "selected": true}}, _copy),
		"场景树 · res://main.tscn 的 Player/Sprite2D")
	assert_eq(
		KoharuNotebookPlan.anchor_summary({"editor": "godot", "resource": {"resource_path": "res://data.tres", "type": "Resource"}}, _copy),
		"资源 · res://data.tres（Resource）")
	assert_eq(
		KoharuNotebookPlan.anchor_summary({"editor": "godot", "resource": {"resource_path": "res://data.tres"}}, _copy),
		"资源 · res://data.tres")
	assert_eq(
		KoharuNotebookPlan.anchor_summary({"editor": "godot", "error": {"file": "res://a.gd", "line": 7, "message": "bad thing"}}, _copy),
		"报错 · res://a.gd 第 7 行：bad thing")
	assert_eq(
		KoharuNotebookPlan.anchor_summary({"editor": "godot", "region": {"name": "viewport_2d"}}, _copy),
		"区域 · 2D 视口")
	assert_eq(
		KoharuNotebookPlan.anchor_summary({"editor": "godot", "region": {"name": "unknown"}}, _copy),
		"区域 · 编辑器区域")
	assert_eq(
		KoharuNotebookPlan.anchor_summary({"editor": "godot", "scene": {"scene_file": "res://main.tscn"}}, _copy),
		"场景 · res://main.tscn")


func test_anchor_summary_clips_long_messages_and_falls_back_when_empty() -> void:
	var long_message := "x".repeat(120)
	var summary := KoharuNotebookPlan.anchor_summary({"editor": "godot", "error": {"file": "res://a.gd", "line": 7, "message": long_message}}, _copy)
	var clipped := "x".repeat(_copy.summary_limit() - 1) + _copy.ellipsis()
	assert_eq(summary, "报错 · res://a.gd 第 7 行：" + clipped)
	assert_eq(KoharuNotebookPlan.anchor_summary({}, _copy), "未记录具体位置")
	assert_eq(
		KoharuNotebookPlan.anchor_summary({
			"editor": "godot",
			"script": {"file": "res://a.gd", "line": 3},
			"property": {"object_ref": "Player", "property_path": "position"},
		}, _copy),
		"检查器 · Player 的 position",
		"inspector summary wins when several fields are present")


func test_build_list_maps_records_to_rows_without_blank_titles() -> void:
	var question := _question_record({
		"editor": "godot",
		"property": {"object_kind": "node", "object_ref": "Player", "property_path": "position"},
	}, "这里为什么是灰的？")
	var memory := _memory_record({"editor": "godot", "script": {"file": "res://player.gd", "line": 4, "line_text_hash": "h"}}, "2026-12-21T23:59:00Z", [{"id": "beat_1", "text": "先看这里。"}])
	var legacy := _memory_record({"editor": "godot", "error": {"message": "m", "error_type": "script", "category": "fallback"}}, "2026-12-20T08:30:00Z")
	legacy.erase("type")
	var items := KoharuNotebookPlan.build_list([question, memory, legacy], _copy)
	assert_eq(items.size(), 3)
	assert_eq(items[0].keys().size(), 4, "list rows carry only id / meta / title / record")
	assert_eq(items[0]["id"], "rec-question")
	assert_eq(items[0]["title"], "这里为什么是灰的？")
	assert_eq(items[0]["meta"], "疑问 · 检查器 · 2026-12-22 01:02")
	assert_eq(items[0]["record"], question)

	assert_eq(items[1]["title"], "脚本 · res://player.gd 第 4 行", "memory anchor without question falls back to its summary")
	assert_eq(items[1]["meta"], "记忆锚点 · 脚本 · 2026-12-21 23:59")
	assert_eq(items[1]["record"], memory)

	assert_eq(items[2]["meta"], "记忆锚点 · 报错 · 2026-12-20 08:30", "legacy record derives its anchor type")
	assert_eq(items[2]["record"], legacy)
	assert_ne(items[2]["title"], "")
	assert_eq(KoharuNotebookPlan.build_list([], _copy).size(), 0)


func test_time_label_keeps_unparseable_timestamps_readable() -> void:
	assert_eq(KoharuNotebookPlan.time_label("2026-12-22T01:02:03Z", _copy), "2026-12-22 01:02")
	assert_eq(KoharuNotebookPlan.time_label("2026-12-22", _copy), "2026-12-22")
	assert_eq(KoharuNotebookPlan.time_label("", _copy), "")


func test_replay_plan_located_picks_inspector_property_and_offers_summary_plus_question() -> void:
	var record := _question_record({
		"editor": "godot",
		"property": {"object_kind": "node", "object_ref": "Player", "property_path": "position"},
		"scene_node": {"scene_file": "res://main.tscn", "node_path": "Player"},
	}, "这里为什么是灰的？")
	var resolution := {
		"status": "located",
		"hits": ["property", "scene_node", "scene"],
		"misses": [],
		"targets": [
			{"field": "property", "object_kind": "node", "object_ref": "Player", "property_path": "position"},
			{"field": "scene_node", "scene_file": "res://main.tscn", "node_path": "Player"},
			{"field": "scene", "scene_file": "res://main.tscn"},
		],
	}
	var plan := KoharuNotebookPlan.replay_plan(record, resolution, _copy)
	assert_eq(plan["id"], "rec-question")
	assert_eq(plan["status"], "located")
	assert_eq(plan["status_label"], "已找到原位置")
	assert_false(plan["has_beats"])
	assert_eq(plan["anchor_type_label"], "检查器")
	assert_eq(plan["summary"], "检查器 · Player 的 position")
	assert_eq(plan["question_text"], "这里为什么是灰的？")
	var targets: Array = plan["targets"]
	assert_eq(targets.size(), 3)
	assert_eq(targets[0], {"field": "property", "object_kind": "node", "object_ref": "Player", "property_path": "position"})
	assert_eq((targets[1] as Dictionary)["field"], "scene_node")
	assert_eq((targets[2] as Dictionary)["field"], "scene")


func test_replay_plan_handles_partial_stale_and_missing_question() -> void:
	var anchor := {"editor": "godot", "region": {"name": "inspector"}, "scene": {"scene_file": "res://main.tscn"}}
	var record := _memory_record(anchor, "2026-12-21T23:59:00Z", [{"id": "beat_1", "text": "先看这里。"}])
	var partial := KoharuNotebookPlan.replay_plan(record, {
		"status": "partial",
		"hits": ["scene", "region"],
		"misses": [],
		"targets": [
			{"field": "scene", "scene_file": "res://main.tscn"},
			{"field": "region", "name": "inspector"},
		],
	}, _copy)
	assert_eq(partial["status"], "partial")
	assert_eq(partial["status_label"], "只找到附近")
	assert_true(partial["has_beats"])
	var partial_targets: Array = partial["targets"]
	assert_eq(partial_targets.size(), 2)
	assert_eq((partial_targets[0] as Dictionary)["field"], "region", "a usable region target beats scene context")
	assert_eq((partial_targets[1] as Dictionary)["field"], "scene")
	assert_eq(partial["summary"], "区域 · 检查器")
	assert_eq(partial["question_text"], _copy.text("no_question"), "a memory anchor without question still shows a sentence")
	assert_ne(partial["question_text"], "")

	var stale := KoharuNotebookPlan.replay_plan(record, {"status": "stale", "hits": [], "misses": ["region"], "targets": []}, _copy)
	assert_eq(stale["status"], "stale")
	assert_eq(stale["status_label"], "原位置已变化")
	assert_eq(stale["targets"], [])
	assert_eq(stale["summary"], "区域 · 检查器")
	assert_ne(stale["question_text"], "")
	assert_true(stale["has_beats"], "the beats flag comes from the record, not the status")

	var unknown := KoharuNotebookPlan.replay_plan(_question_record(anchor, "q"), {"status": "bogus", "hits": [], "misses": [], "targets": [{"field": "region", "name": "inspector"}]}, _copy)
	assert_eq(unknown["status"], "stale", "an unknown status degrades safely to stale")
	assert_eq(unknown["status_label"], "原位置已变化")
	assert_eq(unknown["targets"], [], "stale never offers a target to highlight")
	assert_eq(unknown["has_beats"], false)


func test_replay_plan_targets_are_ordered_by_exact_field_priority() -> void:
	var record := _question_record({"editor": "godot", "error": {"message": "m"}}, "q")
	var expected_order := ["property", "script", "scene_node", "resource", "error", "region", "scene"]
	for index in expected_order.size():
		var remaining: Array = []
		for field: String in expected_order.slice(index):
			remaining.append({"field": field})
		var plan := KoharuNotebookPlan.replay_plan(record, {"status": "located", "targets": remaining}, _copy)
		var targets: Array = plan["targets"]
		assert_eq(targets.size(), remaining.size())
		assert_eq((targets[0] as Dictionary).get("field"), expected_order[index])
	var none := KoharuNotebookPlan.replay_plan(record, {"status": "partial", "targets": [{"no_field": true}]}, _copy)
	assert_eq(none["targets"], [])
	var invalid_only := _memory_record({"editor": "godot", "error": {"message": "m"}}, "2026-12-21T23:59:00Z", [{"id": "", "text": "缺 id。"}, {"text": "也缺 id。"}])
	var invalid_plan := KoharuNotebookPlan.replay_plan(invalid_only, {"status": "located", "targets": []}, _copy)
	assert_false(invalid_plan["has_beats"], "beats without a usable id and text are not replayable")


func test_highlight_tag_distinguishes_record_type_precision_and_stale() -> void:
	var question := _question_record({"editor": "godot", "property": {"object_kind": "node", "object_ref": "Player", "property_path": "position"}}, "q")
	var memory := _memory_record({"editor": "godot", "scene_node": {"scene_file": "res://main.tscn", "node_path": "Player"}}, "2026-12-21T23:59:00Z")
	var located_question := KoharuNotebookPlan.highlight_tag(question, "located", true, _copy)
	assert_eq(located_question, {"text": "疑问在这里 · 检查器", "partial": false})
	var located_memory := KoharuNotebookPlan.highlight_tag(memory, "located", true, _copy)
	assert_eq(located_memory, {"text": "记下的位置 · 场景树", "partial": false})
	var legacy_memory := memory.duplicate(true)
	legacy_memory.erase("type")
	assert_eq(KoharuNotebookPlan.highlight_tag(legacy_memory, "located", true, _copy)["text"], "记下的位置 · 场景树", "legacy records without type read as memory anchors")
	var partial := KoharuNotebookPlan.highlight_tag(question, "partial", false, _copy)
	assert_eq(partial, {"text": "只找到附近 · 检查器", "partial": true})
	var area := KoharuNotebookPlan.highlight_tag(question, "located", false, _copy)
	assert_eq(area, {"text": "在这一带 · 检查器", "partial": true}, "a located record that only resolved to a dock area is shown as an area, not as exact")
	assert_eq(KoharuNotebookPlan.highlight_tag(question, "stale", true, _copy), {}, "stale never gets a highlight tag")


func test_legacy_v1_memory_anchor_with_beats_lists_and_replays_with_default_theme() -> void:
	var record := _memory_record({"editor": "godot", "error": {"file": "res://pot.gd", "line": 7, "message": 'Identifier "Pot" not declared in the current scope.', "error_type": "script", "category": "undeclared_missing_member"}}, "2026-12-20T08:30:00Z", [
		{"id": "beat_1", "text": "旧记录的第一拍。", "focus": "code_token", "code_ref": "error_line"},
		{"id": "beat_2", "text": "旧记录的第二拍。", "focus": "sticky_2"},
	])
	record.erase("type")
	record.erase("question")
	record.erase("anchor_type")
	var items := KoharuNotebookPlan.build_list([record], _copy)
	assert_eq(items.size(), 1)
	assert_eq(items[0]["meta"], "记忆锚点 · 报错 · 2026-12-20 08:30", "legacy records read as memory anchors")
	var plan := KoharuNotebookPlan.replay_plan(record, {"status": "located", "targets": [{"field": "error", "file": "res://pot.gd", "line": 7}]}, _copy)
	assert_true(plan["has_beats"])
	assert_eq(plan["question_text"], _copy.text("no_question"))
	var replay := KoharuDiagramBuilder.new().build_replay_output(record)
	var payload: Dictionary = replay["output"]["payload"]
	assert_eq(payload["theme"], "note", "a legacy record without theme replays in the default note theme")
	var beats: Array = payload["beats"]
	assert_eq(beats.size(), 2)
	assert_eq(beats[0]["text"], "旧记录的第一拍。", "legacy beats snapshot is replayed as recorded")
