extends GutTest

const FinderCatalog := preload("res://addons/koharu/core/koharu_finder_catalog.gd")


func _bring_entry(id: String = "panel.output") -> Dictionary:
	return {
		"id": id,
		"category": "panel",
		"name_zh": "输出面板",
		"name_en": "Output Panel",
		"purpose": "查看打印信息与报错日志。",
		"how_to": ["点底部 Output 标签打开。"],
		"aliases": ["控制台日志"],
		"navigation": "bring",
		"entry": {"panel_name": "Output"},
		"actions": [{"type": "open_dock", "dock_class": "EditorLog"}],
		"sources": ["4.7-stable:editor/editor_log.cpp:488"],
		"verification": "source",
	}


func _guide_entry(id: String = "scene.new") -> Dictionary:
	return {
		"id": id,
		"category": "menu",
		"name_zh": "新建场景入口",
		"name_en": "New Scene Entry",
		"purpose": "新建一个空场景。",
		"how_to": ["点 Scene > New Scene。"],
		"aliases": ["新建关卡文件"],
		"navigation": "guide_only",
		"guide_reason": "execute",
		"entry": {"menu_path": ["Scene", "New Scene"]},
		"sources": ["https://docs.godotengine.org/en/4.7/tutorials/editor/index.html"],
		"verification": "source",
	}


func _valid_doc() -> Dictionary:
	return {"version": 1, "entries": [_bring_entry(), _guide_entry()]}


func test_normalize_text_nfkc_lower_punctuation_and_whitespace() -> void:
	var cases := [
		{"input": "  Ｅｄｉｔｏｒ　Ｓｅｔｔｉｎｇｓ．．． ", "expected": "editor settings"},
		{"input": "Ctrl+Shift+P", "expected": "ctrl shift p"},
		{"input": "改窗口大小，怎么改？", "expected": "改窗口大小 怎么改"},
		{"input": "Ｆ５　运行", "expected": "f5 运行"},
		{"input": "①号ﬁle", "expected": "1号file"},
		{"input": "Editor／Settings", "expected": "editor settings"},
	]
	for c: Dictionary in cases:
		assert_eq(FinderCatalog.normalize_text(str(c["input"])), str(c["expected"]), "input=%s" % c["input"])


func test_validate_accepts_minimal_valid_catalog() -> void:
	var errors: PackedStringArray = FinderCatalog.validate_catalog(_valid_doc())
	assert_eq(errors.size(), 0, "expected valid fixture, got: %s" % ", ".join(errors))


func test_validate_rejects_bad_root_and_entry_shapes() -> void:
	var cases: Array[Dictionary] = []
	var bad_version := _valid_doc()
	bad_version["version"] = 2
	cases.append({"label": "version != 1", "doc": bad_version})
	var missing_entries := _valid_doc()
	missing_entries.erase("entries")
	cases.append({"label": "missing entries", "doc": missing_entries})
	var empty_entries := {"version": 1, "entries": []}
	cases.append({"label": "empty entries", "doc": empty_entries})
	for c: Dictionary in cases:
		assert_gt(FinderCatalog.validate_catalog(c["doc"]).size(), 0, str(c["label"]))


func test_validate_rejects_id_rule_and_duplicates() -> void:
	var mutations := [
		{"label": "bad id chars", "field": "id", "value": "Panel.Output"},
		{"label": "digit leading id", "field": "id", "value": "2d.panel"},
		{"label": "empty id", "field": "id", "value": ""},
	]
	for m: Dictionary in mutations:
		var doc := _valid_doc()
		doc["entries"][0][str(m["field"])] = m["value"]
		assert_gt(FinderCatalog.validate_catalog(doc).size(), 0, str(m["label"]))
	var dup_id := _valid_doc()
	dup_id["entries"][1]["id"] = "panel.output"
	assert_gt(FinderCatalog.validate_catalog(dup_id).size(), 0, "duplicate id")


func test_validate_rejects_missing_or_bad_required_fields() -> void:
	for field: String in ["id", "category", "name_zh", "name_en", "purpose", "how_to", "aliases", "navigation", "entry", "sources", "verification"]:
		var doc := _valid_doc()
		doc["entries"][0].erase(field)
		assert_gt(FinderCatalog.validate_catalog(doc).size(), 0, "missing %s" % field)
	for bad in [
		{"category": "unknown"},
		{"navigation": "auto"},
		{"verification": "guessed"},
		{"purpose": "  "},
		{"name_zh": ""},
		{"name_en": ""},
		{"how_to": []},
		{"how_to": ["a", "b", "c", "d"]},
		{"aliases": []},
		{"sources": []},
	]:
		var doc := _valid_doc()
		for key: Variant in (bad as Dictionary).keys():
			doc["entries"][0][key] = bad[key]
		assert_gt(FinderCatalog.validate_catalog(doc).size(), 0, "bad field case %s" % str(bad))


func test_validate_guide_only_and_bring_action_rules() -> void:
	var g1 := _valid_doc()
	g1["entries"][1].erase("guide_reason")
	assert_gt(FinderCatalog.validate_catalog(g1).size(), 0, "guide_only missing guide_reason")
	var g2 := _valid_doc()
	g2["entries"][1]["guide_reason"] = "weird"
	assert_gt(FinderCatalog.validate_catalog(g2).size(), 0, "bad guide_reason enum")
	var g3 := _valid_doc()
	g3["entries"][1]["actions"] = []
	assert_gt(FinderCatalog.validate_catalog(g3).size(), 0, "guide_only must not carry actions")
	var b0 := _valid_doc()
	b0["entries"][0]["actions"] = []
	assert_gt(FinderCatalog.validate_catalog(b0).size(), 0, "bring needs >=1 action")
	var b1 := _valid_doc()
	b1["entries"][0]["guide_reason"] = "execute"
	assert_gt(FinderCatalog.validate_catalog(b1).size(), 0, "bring must not carry guide_reason")

	var bad_actions: Array = [
		[{"type": "execute_command", "command": "editor/new_scene"}],
		[{"type": "main_screen", "name": "AssetLib"}],
		[{"type": "open_dock", "dock_class": "NodeDock"}],
		[{"type": "open_dock", "dock_class": "EditorLog", "node_path": "@VBox@1"}],
		[{"type": "open_editor_settings", "tab": "Bogus", "section": ""}],
		[{"type": "open_editor_settings", "tab": "General", "section": "nope/nope"}],
		[{"type": "open_editor_settings", "tab": "Shortcuts", "section": "interface/editor"}],
		[{"type": "open_project_settings", "tab": "General", "section": "bogus/section"}],
		[{"type": "open_project_settings", "tab": "Input Map", "section": "application/run"}],
		[{"type": "open_project_settings", "tab": "General"}],
	]
	for actions: Array in bad_actions:
		var doc := _valid_doc()
		doc["entries"][0]["actions"] = actions
		assert_gt(FinderCatalog.validate_catalog(doc).size(), 0, "bad actions %s" % str(actions))


func test_validate_aliases_uniqueness_and_length_rules() -> void:
	var short_alias := _valid_doc()
	short_alias["entries"][0]["aliases"] = ["窗"]
	assert_gt(FinderCatalog.validate_catalog(short_alias).size(), 0, "single-char alias forbidden")
	var cross_alias := _valid_doc()
	cross_alias["entries"][1]["aliases"] = ["控制台日志"]
	assert_gt(FinderCatalog.validate_catalog(cross_alias).size(), 0, "alias shared across entries")
	var punct_dup := _valid_doc()
	punct_dup["entries"][1]["aliases"] = ["Console-Log"]
	punct_dup["entries"][0]["aliases"] = ["console log"]
	assert_gt(FinderCatalog.validate_catalog(punct_dup).size(), 0, "normalized alias collision")
	var alias_vs_name := _valid_doc()
	alias_vs_name["entries"][1]["aliases"] = ["输出面板"]
	assert_gt(FinderCatalog.validate_catalog(alias_vs_name).size(), 0, "alias collides with other entry name")
	var alias_vs_cat := _valid_doc()
	alias_vs_cat["entries"][0]["aliases"] = ["控制台", "面板"]
	assert_gt(FinderCatalog.validate_catalog(alias_vs_cat).size(), 0, "alias must not equal category label")
	var alias_vs_en_cat := _valid_doc()
	alias_vs_en_cat["entries"][0]["aliases"] = ["快捷键大全", "panel"]
	assert_gt(FinderCatalog.validate_catalog(alias_vs_en_cat).size(), 0, "alias must not equal English category enum name")
	var within_dup := _valid_doc()
	within_dup["entries"][0]["aliases"] = ["Console Log", "console   log"]
	assert_gt(FinderCatalog.validate_catalog(within_dup).size(), 0, "duplicate alias within entry")


func test_validate_sources_min_version_and_optional_fields() -> void:
	for bad_source in ["editor/editor_log.cpp:488", "4.5-stable:editor/editor_log.cpp:488", "4.7-stable:editor/editor_log.cpp:0", "https://docs.godotengine.org/en/stable/", "https://example.com/en/4.7/x"]:
		var doc := _valid_doc()
		doc["entries"][0]["sources"] = [bad_source]
		assert_gt(FinderCatalog.validate_catalog(doc).size(), 0, "bad source %s" % bad_source)
	for bad_min in ["4.4", "4.8", "5.0", ""]:
		var doc := _valid_doc()
		doc["entries"][0]["min_version"] = bad_min
		assert_gt(FinderCatalog.validate_catalog(doc).size(), 0, "bad min_version %s" % bad_min)
	var ok_doc := _valid_doc()
	ok_doc["entries"][0]["min_version"] = "4.6"
	ok_doc["entries"][0]["version_overrides"] = {"4.5": {"setting_key": "old/key", "shortcut_text": "Alt+O"}}
	ok_doc["entries"][0]["shortcuts"] = {"default": "Alt+O", "macos": "Cmd+O"}
	ok_doc["entries"][0]["notes"] = "注意重启"
	ok_doc["entries"][0]["derived_from_docs"] = true
	assert_eq(FinderCatalog.validate_catalog(ok_doc).size(), 0, "valid optional fields accepted")

	var bad_override := _valid_doc()
	bad_override["entries"][0]["version_overrides"] = {"4.7": {"setting_key": "x"}}
	assert_gt(FinderCatalog.validate_catalog(bad_override).size(), 0, "version_overrides only 4.5/4.6")
	var bad_shortcut := _valid_doc()
	bad_shortcut["entries"][0]["shortcuts"] = {"macos": "Cmd+O"}
	assert_gt(FinderCatalog.validate_catalog(bad_shortcut).size(), 0, "shortcuts requires default")
	var icon_field := _valid_doc()
	icon_field["entries"][0]["icon"] = "res://icon.svg"
	assert_gt(FinderCatalog.validate_catalog(icon_field).size(), 0, "icon field not in contract")


func _load_real_copy() -> Dictionary:
	return FinderCatalog.load_copy()


func test_real_catalog_loads_and_passes_all_validation_rules() -> void:
	var loaded: Dictionary = FinderCatalog.load_catalog()
	assert_eq(loaded["errors"].size(), 0, "real catalog validation errors: %s" % ", ".join(loaded["errors"]))
	assert_eq(int((loaded["data"] as Dictionary).get("version", 0)), 1)
	var entries: Array = loaded["entries"]
	assert_eq(entries.size(), 37, "catalog must contain exactly 37 entries")

	var expected_nav := {
		"scene.new": "guide_only", "scene.open": "guide_only", "scene.save": "guide_only",
		"scene.quick_open": "guide_only", "run.project": "guide_only",
		"project.settings": "bring", "editor.settings": "bring",
		"editor.command_palette": "guide_only", "project.find_in_files": "guide_only",
		"editor.docks_menu": "guide_only", "editor.help_search": "guide_only",
		"main_screen.2d": "bring", "main_screen.3d": "bring",
		"main_screen.script": "bring", "main_screen.game": "bring",
		"dock.scene": "bring", "dock.filesystem": "bring", "dock.inspector": "bring",
		"panel.output": "bring", "panel.debugger": "bring", "panel.audio": "bring",
		"panel.search_results": "bring", "panel.animation": "guide_only",
		"settings.editor.language": "bring", "settings.editor.display_scale": "bring",
		"settings.editor.font_size": "bring", "settings.editor.theme": "bring",
		"settings.editor.shortcuts": "bring",
		"settings.project.main_scene": "bring", "settings.project.window": "bring",
		"settings.project.renderer": "bring", "settings.project.input_map": "bring",
		"settings.project.autoload": "bring", "settings.project.physics": "bring",
		"guide.viewport_2d": "guide_only", "guide.viewport_3d": "guide_only",
		"guide.script_editor": "guide_only",
	}
	var expected_guide_reason := {
		"scene.new": "execute", "scene.open": "execute", "scene.save": "execute",
		"run.project": "execute",
		"scene.quick_open": "unsupported", "editor.command_palette": "unsupported",
		"project.find_in_files": "unsupported", "editor.docks_menu": "unsupported",
		"editor.help_search": "unsupported",
		"panel.animation": "context",
		"guide.viewport_2d": "context", "guide.viewport_3d": "context",
		"guide.script_editor": "context",
	}
	var cat_counts := {}
	var seen_ids := {}
	for raw: Variant in entries:
		var e: Dictionary = raw
		var id := str(e["id"])
		seen_ids[id] = true
		assert_eq(str(e["navigation"]), str(expected_nav.get(id, "MISSING")), "navigation for %s" % id)
		if str(e["navigation"]) == "guide_only":
			assert_eq(str(e.get("guide_reason", "")), str(expected_guide_reason.get(id, "MISSING")), "guide_reason for %s" % id)
		var cat := str(e["category"])
		cat_counts[cat] = int(cat_counts.get(cat, 0)) + 1
	assert_eq(seen_ids.size(), 37)
	for id_key: Variant in expected_nav.keys():
		assert_true(seen_ids.has(id_key), "missing expected id %s" % str(id_key))
	assert_eq(cat_counts, {"menu": 11, "main_screen": 4, "panel": 8, "editor_settings": 5, "project_settings": 6, "context": 3})
	# 条目按 category 枚举顺序分组书写。
	var last_cat_rank := -1
	for raw: Variant in entries:
		var rank: int = FinderCatalog.CATEGORIES.find(str((raw as Dictionary)["category"]))
		assert_gt(rank, last_cat_rank - 1, "categories grouped in enum order")
		assert_true(rank >= last_cat_rank, "category order monotonic")
		last_cat_rank = rank


func test_real_catalog_matches_protocol_grounding_subset_shape() -> void:
	var schema_text := FileAccess.get_file_as_string("res://protocol/koharu.schema.json")
	var schema: Dictionary = JSON.parse_string(schema_text)
	var finder_def: Dictionary = (schema["$defs"] as Dictionary)["finder_entry"]
	var entry_props: Dictionary = (finder_def["properties"]["entry"] as Dictionary)["properties"]
	var shortcut_props: Dictionary = (finder_def["properties"]["shortcuts"] as Dictionary)["properties"]
	var loaded: Dictionary = FinderCatalog.load_catalog()
	for raw: Variant in loaded["entries"]:
		var e: Dictionary = raw
		for k: String in ["id", "category", "name_zh", "name_en", "navigation", "purpose", "how_to", "aliases", "entry"]:
			assert_true(e.has(k), "%s has grounding field %s" % [e["id"], k])
		for ek: Variant in (e["entry"] as Dictionary).keys():
			assert_true(entry_props.has(str(ek)), "entry key %s declared in schema finder_entry" % str(ek))
		if e.has("shortcuts"):
			for sk: Variant in (e["shortcuts"] as Dictionary).keys():
				assert_true(shortcut_props.has(str(sk)), "shortcut key %s declared in schema" % str(sk))


func test_real_catalog_sources_and_derived_docs_are_well_formed() -> void:
	var notice_path := "res://addons/koharu/content/THIRD_PARTY_NOTICES.md"
	assert_true(FileAccess.file_exists(notice_path), "THIRD_PARTY_NOTICES.md exists")
	var notice := FileAccess.get_file_as_string(notice_path)
	for needle: String in [
		"Copyright (c) 2014-present Godot Engine contributors",
		"Copyright (c) 2007-2014 Juan Linietsky, Ariel Manzur",
		"Permission is hereby granted, free of charge",
		"CC BY 3.0",
		"https://creativecommons.org/licenses/by/3.0/",
		"zh_Hans.po",
	]:
		assert_true(notice.contains(needle), "NOTICE contains %s" % needle)
	var loaded: Dictionary = FinderCatalog.load_catalog()
	for raw: Variant in loaded["entries"]:
		var e: Dictionary = raw
		if bool(e.get("derived_from_docs", false)):
			var has_doc_url := false
			for s: Variant in e["sources"]:
				if str(s).contains("/en/4.7/"):
					has_doc_url = true
			assert_true(has_doc_url, "%s derived_from_docs has a 4.7 docs source" % e["id"])


func test_finder_json_has_all_v1_copy_keys_and_clean_tone() -> void:
	var copy := _load_real_copy()
	assert_eq(int(copy.get("version", 0)), 1)
	var categories: Dictionary = copy.get("categories", {})
	for cat: String in FinderCatalog.CATEGORIES:
		assert_true(categories.has(cat) and not str(categories[cat]).is_empty(), "category label %s" % cat)
	var required_strings := [
		"placeholder", "input_hint",
		"waiting", "slow_waiting", "cancelled", "degraded", "busy",
		"badge_bring", "badge_guide_only", "badge_unlisted",
		"unlisted_notice", "uncertain_label", "uncertain_hint", "modal_notice",
		"title_bring", "title_guide",
		"label_what", "label_when", "label_entry", "label_how", "label_cautions",
		"empty_title", "empty_hint", "local_category_row", "category_title",
		"button_retry", "button_close_hint",
	]
	for key: String in required_strings:
		assert_true(copy.get(key) is String and not str(copy.get(key, "")).strip_edges().is_empty(), "copy key %s non-empty string" % key)
		var text := str(copy.get(key, ""))
		assert_false(text.contains("!") or text.contains("！"), "no exclamation in %s" % key)
		assert_false(text.contains("主人") or text.contains("您"), "tone rule in %s" % key)
	var suggestions: Variant = copy.get("empty_suggestions")
	assert_true(suggestions is Array and suggestions.size() >= 2 and suggestions.size() <= 4, "2..4 clickable empty suggestions")
	var reasons: Variant = copy.get("reasons")
	assert_true(reasons is Dictionary, "reasons map present")
	for rkey: String in ["execute", "context", "unsupported", "min_version", "no_editor_dock", "exclusive_window"]:
		assert_true((reasons as Dictionary).get(rkey) is String and not str(reasons.get(rkey, "")).is_empty(), "reason template %s" % rkey)
	assert_true(str(reasons["min_version"]).contains("{min_version}"), "min_version placeholder in template")
	assert_eq(str(copy.get("waiting")), "找着呢，我看看…")
	assert_eq(str(copy.get("slow_waiting")), "找得有点绕，我换个说法再找找…")
	assert_eq(str(copy.get("cancelled")), "好，先不找了。")
	assert_eq(str(copy.get("degraded")), "AI 暂时没接上，先用本地找的。")
	assert_eq(str(copy.get("busy")), "小春还在想上一个问题，先给你本地找的。")
	assert_eq(str(copy.get("unlisted_notice")), "未收录 · 仅供参考，可能随版本变化")


func test_settings_json_has_finder_shortcut_action_name() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://addons/koharu/content/settings.json"))
	assert_true(parsed is Dictionary)
	assert_true((parsed as Dictionary).get("shortcut_finder") is String and not str((parsed as Dictionary)["shortcut_finder"]).is_empty(), "settings.json shortcut_finder label")


func _match_entry(id: String, category: String, name_zh: String, name_en: String, aliases: Array, purpose: String = "无关说明文字") -> Dictionary:
	return {
		"id": id, "category": category, "name_zh": name_zh, "name_en": name_en,
		"purpose": purpose, "how_to": ["无关步骤"], "aliases": aliases,
		"navigation": "guide_only", "guide_reason": "unsupported",
		"entry": {"shortcut_text": "Ctrl+X"}, "sources": ["4.7-stable:editor/editor_node.cpp:1"],
		"verification": "source",
	}


func test_match_catalog_real_queries_table_driven() -> void:
	var entries: Array = FinderCatalog.load_catalog()["entries"]
	var cases := [
		{"query": "改窗口大小", "first": "settings.project.window"},
		{"query": "打开输出", "first": "panel.output"},
		{"query": "换编辑器主题", "first": "settings.editor.theme"},
		{"query": "新建场景", "first": "scene.new"},
		{"query": "Inspector", "first": "dock.inspector"},
		{"query": "ＩＮＳＰＥＣＴＯＲ", "first": "dock.inspector"},
		{"query": "ＡＬＴ＋ＳＨＩＦＴ＋Ｏ", "first": "scene.quick_open"},
		{"query": "f5", "first": "run.project"},
		{"query": "重力", "first": "settings.project.physics"},
	]
	for c: Dictionary in cases:
		var result: Array = FinderCatalog.match_catalog(entries, str(c["query"]))
		assert_gt(result.size(), 0, "query '%s' should match" % c["query"])
		if result.size() > 0:
			assert_eq(str(result[0]["id"]), str(c["first"]), "query '%s' top result" % c["query"])
		assert_lte(result.size(), 5, "at most 5 results")


func test_match_catalog_exact_beats_prefix_beats_substring_and_field_weights() -> void:
	var exact_name := _match_entry("a_exact_name", "menu", "目标功能", "Target Tool", ["精确别名"])
	var exact_alias := _match_entry("b_exact_alias", "menu", "另一个名字", "Other Name", ["目标功能"])
	var prefix_name := _match_entry("c_prefix_name", "menu", "目标功能扩展", "Target Extra", ["其它称呼"])
	var substr_name := _match_entry("d_substr_name", "menu", "某处目标功能处", "Place Target Here", ["别的词"])
	var prefix_alias := _match_entry("e_prefix_alias", "menu", "无关丙", "Unrelated C", ["目标功能之外"])
	var body_hit := _match_entry("f_body", "menu", "冷门条目", "Obscure", ["偏门别名"], "这里专门讲目标功能怎么用")
	var input: Array = [substr_name, prefix_alias, exact_alias, prefix_name, exact_name]
	var result: Array = FinderCatalog.match_catalog(input, "目标功能")
	var order := []
	for r: Dictionary in result:
		order.append(str(r["id"]))
	assert_eq(order, ["a_exact_name", "b_exact_alias", "c_prefix_name", "e_prefix_alias", "d_substr_name"], "exact > prefix > substring globally, name slightly above alias within tier")
	var body_pair: Array = FinderCatalog.match_catalog([body_hit, substr_name], "目标功能")
	assert_eq(str(body_pair[0]["id"]), "d_substr_name")
	assert_eq(str(body_pair[1]["id"]), "f_body", "name substring outranks low-weight purpose body match")


func test_match_catalog_word_boundary_and_no_match_and_threshold() -> void:
	var render_entry := _match_entry("r1", "menu", "渲染选项", "Render Option", ["渲染开关"])
	var partial_body := _match_entry("p1", "menu", "普通条目", "Plain", ["普通别名"], "gravity and mass settings")
	var entries: Array = [render_entry, partial_body]
	assert_eq(FinderCatalog.match_catalog(entries, "ender"), [], "pure English query must use word boundary, not inner substring")
	assert_eq(FinderCatalog.match_catalog(entries, "zzzznothing"), [], "no match returns empty array")
	assert_eq(FinderCatalog.match_catalog(entries, ""), [], "empty query returns empty")
	assert_eq(FinderCatalog.match_catalog(entries, "   ！！ ，。 "), [], "punctuation-only query returns empty")
	assert_eq(FinderCatalog.match_catalog(entries, "gravity nonexistentword"), [], "partial weak body word coverage below MIN_SCORE returns empty")
	var body_full: Array = FinderCatalog.match_catalog([partial_body], "gravity")
	assert_eq(body_full.size(), 1, "full word match in purpose passes threshold")


func test_match_catalog_category_fallback() -> void:
	var synthetic: Array = []
	for i: int in range(6):
		synthetic.append(_match_entry("p%d" % i, "panel", "项目%02d" % i, "Item%02d" % i, ["代号%02d" % i], "普通用途说明"))
	var panels: Array = FinderCatalog.match_catalog(synthetic, "面板")
	assert_eq(panels.size(), 5, "category label 面板 lists panel entries, capped at 5")
	for r: Dictionary in panels:
		assert_eq(str(r["category"]), "panel")

	var entries: Array = FinderCatalog.load_catalog()["entries"]
	var settings: Array = FinderCatalog.match_catalog(entries, "设置")
	assert_gt(settings.size(), 0, "设置 on real catalog returns results")
	assert_lte(settings.size(), 5)
	var english_cat: Array = FinderCatalog.match_catalog(synthetic, "panel")
	assert_eq(english_cat.size(), 5, "English category enum key also triggers category fallback")
	for r: Dictionary in english_cat:
		assert_eq(str(r["category"]), "panel")


func test_match_catalog_limit_five_and_category_order_tiebreak() -> void:
	var input: Array = [
		_match_entry("p1", "panel", "甲一", "N1", ["共享标签"]),
		_match_entry("p2", "panel", "甲二", "N2", ["共享标签"]),
		_match_entry("m1", "menu", "乙一", "N3", ["共享标签"]),
		_match_entry("m2", "menu", "乙二", "N4", ["共享标签"]),
		_match_entry("p3", "panel", "甲三", "N5", ["共享标签"]),
		_match_entry("s1", "main_screen", "丙一", "N6", ["共享标签"]),
		_match_entry("s2", "main_screen", "丙二", "N7", ["共享标签"]),
	]
	var snapshot: Array = input.duplicate(true)
	var result: Array = FinderCatalog.match_catalog(input, "共享标签")
	var ids := []
	for r: Dictionary in result:
		ids.append(str(r["id"]))
	assert_eq(ids, ["m1", "m2", "s1", "s2", "p1"], "same score breaks ties by category enum order then input order, capped at 5")
	assert_eq(input, snapshot, "match_catalog must not mutate input entries or array order")
	for r: Dictionary in result:
		assert_false(r.has("selected"), "does not auto-select candidates")
		assert_false(r.has("score"), "returns entry candidates without leaking internal score keys")


func _real_entry(id: String) -> Dictionary:
	for raw: Variant in FinderCatalog.load_catalog()["entries"]:
		var e: Dictionary = raw
		if str(e["id"]) == id:
			return e.duplicate(true)
	return {}


func test_entry_for_version_applies_overrides_without_mutating_source() -> void:
	var scale := _real_entry("settings.editor.display_scale")
	var snap := scale.duplicate(true)
	assert_eq(str(FinderCatalog.entry_for_version(scale, "4.7")["setting_key"]), "interface/editor/appearance/display_scale")
	assert_eq(str(FinderCatalog.entry_for_version(scale, "4.5")["setting_key"]), "interface/editor/display_scale")
	assert_eq(str(FinderCatalog.entry_for_version(scale, "4.5.2-stable (official)")["setting_key"]), "interface/editor/display_scale")
	assert_eq(str(FinderCatalog.entry_for_version(scale, "4.6")["setting_key"]), "interface/editor/display_scale")
	assert_eq(scale, snap, "entry_for_version does not mutate input")

	var vp3 := _real_entry("guide.viewport_3d")
	assert_eq(str(FinderCatalog.entry_for_version(vp3, "4.5")["entry"]["shortcut_text"]), "Q 选择 · W 移动 · E 旋转 · R 缩放")
	assert_eq(str(FinderCatalog.entry_for_version(vp3, "4.6")["entry"]["shortcut_text"]), "V 选择 · W 移动 · E 旋转 · R 缩放")
	var plain := _real_entry("scene.new")
	assert_eq(FinderCatalog.entry_for_version(plain, "4.5"), plain)


func test_plan_bring_guide_only_never_produces_steps() -> void:
	for id: String in ["scene.new", "panel.animation", "editor.command_palette", "guide.viewport_2d"]:
		var e := _real_entry(id)
		var plan: Dictionary = FinderCatalog.plan_bring(e, "4.7")
		assert_eq(str(plan["navigation"]), "guide_only")
		assert_eq(str(plan["reason_code"]), str(e["guide_reason"]))
		assert_true((plan["steps"] as Array).is_empty())
		assert_false(str(plan["reason"]).is_empty(), "guide_only reason text comes from finder.json")
		assert_eq(str(plan["navigation_label"]), "只指路")


func test_plan_bring_allows_valid_bring_and_keeps_action_order() -> void:
	var ms := _real_entry("main_screen.2d")
	for v: String in ["4.5", "4.6", "4.7"]:
		var plan: Dictionary = FinderCatalog.plan_bring(ms, v)
		assert_eq(str(plan["navigation"]), "bring")
		assert_eq(str(plan["reason_code"]), "")
		assert_eq(plan["steps"], ms["actions"])
		assert_eq(str(plan["navigation_label"]), "可带路")
	var multi := _bring_entry("multi")
	multi["actions"] = [
		{"type": "main_screen", "name": "Script"},
		{"type": "open_dock", "dock_class": "EditorLog"},
	]
	var multi_plan: Dictionary = FinderCatalog.plan_bring(multi, "4.7")
	assert_eq(multi_plan["steps"], multi["actions"], "steps preserve catalog action order")


func test_plan_bring_min_version_and_version_override_setting_key() -> void:
	var custom := _bring_entry("custom.min")
	custom["min_version"] = "4.6"
	for old_v: String in ["4.5", "4.5.1-stable"]:
		var p: Dictionary = FinderCatalog.plan_bring(custom, old_v)
		assert_eq(str(p["navigation"]), "guide_only")
		assert_eq(str(p["reason_code"]), "min_version")
		assert_true((p["steps"] as Array).is_empty())
		assert_true(str(p["reason"]).contains("4.6"), "reason names required min_version: %s" % p["reason"])
		assert_false(str(p["reason"]).contains("{min_version}"), "placeholder filled")
	assert_eq(str(FinderCatalog.plan_bring(custom, "4.6")["navigation"]), "bring")
	# 数值化 minor 比较：4.10 >= 4.7（不能按字符串比较把 "4.10" 排在 "4.7" 前面）。
	var high_minor := _bring_entry("custom.high")
	high_minor["min_version"] = "4.7"
	assert_eq(str(FinderCatalog.plan_bring(high_minor, "4.10-stable")["navigation"]), "bring")


func test_plan_bring_4_5_open_dock_downgrades_only_dock_entries() -> void:
	for dock_id: String in ["dock.scene", "panel.output", "panel.search_results"]:
		var p: Dictionary = FinderCatalog.plan_bring(_real_entry(dock_id), "4.5")
		assert_eq(str(p["navigation"]), "guide_only", "%s on 4.5 must downgrade" % dock_id)
		assert_eq(str(p["reason_code"]), "no_editor_dock")
		assert_true((p["steps"] as Array).is_empty())
		assert_false(str(p["reason"]).is_empty())
		assert_eq(str(FinderCatalog.plan_bring(_real_entry(dock_id), "4.6")["navigation"]), "bring")
	# 4.5 上切主屏与设置窗口仍可带路（不依赖 EditorDock）。
	for non_dock_id: String in ["main_screen.3d", "editor.settings", "project.settings"]:
		assert_eq(str(FinderCatalog.plan_bring(_real_entry(non_dock_id), "4.5")["navigation"]), "bring", "%s still bring on 4.5" % non_dock_id)


func test_plan_bring_exclusive_window_downgrades_with_reason() -> void:
	for id: String in ["editor.settings", "main_screen.2d", "panel.output"]:
		var p: Dictionary = FinderCatalog.plan_bring(_real_entry(id), "4.7", {"has_exclusive_window": true})
		assert_eq(str(p["navigation"]), "guide_only")
		assert_eq(str(p["reason_code"]), "exclusive_window")
		assert_true((p["steps"] as Array).is_empty())
		assert_false(str(p["reason"]).is_empty())
		var p2: Dictionary = FinderCatalog.plan_bring(_real_entry(id), "4.7", {"has_exclusive_window": false})
		assert_eq(str(p2["navigation"]), "bring")


func test_match_catalog_english_multi_word_and_official_zh_name() -> void:
	var entries: Array = FinderCatalog.load_catalog()["entries"]
	for q: String in ["window size", "editor theme", "window_size"]:
		var res: Array = FinderCatalog.match_catalog(entries, q)
		assert_gt(res.size(), 0, "english multi-word query '%s' must not return empty" % q)
		if res.size() > 0:
			var expected := "settings.project.window" if q != "editor theme" else "settings.editor.theme"
			assert_eq(str(res[0]["id"]), expected, "top result for '%s'" % q)
	var non_contig := _match_entry("wc", "panel", "窗模式", "Window Mode", ["窗模别名"])
	var matched: Array = FinderCatalog.match_catalog([non_contig], "mode window")
	assert_eq(matched.size(), 1, "all query words matching word-boundary in any order counts as word match")
	assert_eq(str(_real_entry("settings.editor.theme")["name_zh"]), "颜色预设", "official zh_Hans translation of Color Preset")


func test_version_shortcut_override_leaves_no_conflicting_carrier() -> void:
	var vp3 := _real_entry("guide.viewport_3d")
	var at45 := FinderCatalog.entry_for_version(vp3, "4.5")
	assert_false(at45.has("shortcuts"), "multi-tool summary entry omits single-binding shortcuts field")
	assert_true(str((at45["entry"] as Dictionary)["shortcut_text"]).begins_with("Q"))


func test_extra_degrade_and_step_failure_copy_keys_and_jargon_free_reasons() -> void:
	var copy := _load_real_copy()
	var reasons: Dictionary = copy["reasons"]
	assert_true(reasons.get("target_unavailable") is String and not str(reasons.get("target_unavailable", "")).is_empty(), "target_unavailable reason key")
	assert_true(reasons.get("step_failed") is String and str(reasons.get("step_failed", "")).contains("{step}"), "step_failed template with {step}")
	assert_false(str(reasons["no_editor_dock"]).contains("EditorDock"), "user-facing reason must not expose internal class name EditorDock")


func test_load_catalog_missing_file_returns_errors_and_empty_entries() -> void:
	var loaded: Dictionary = FinderCatalog.load_catalog("res://addons/koharu/content/definitely_missing_catalog.json")
	assert_gt((loaded["errors"] as PackedStringArray).size(), 0)
	assert_eq((loaded["entries"] as Array).size(), 0)


func test_finder_catalog_source_has_no_editor_api_network_or_file_write_calls() -> void:
	var src := FileAccess.get_file_as_string("res://addons/koharu/core/koharu_finder_catalog.gd")
	for forbidden: String in [
		"Editor" + "Interface",
		"Input.parse_input_event",
		"Viewport.push_input",
		"EditorUndoRedoManager",
		"HTTPRequest",
		"HTTPClient",
		"FileAccess.open(",
	]:
		assert_false(src.contains(forbidden), "pure logic must not reference %s" % forbidden)
