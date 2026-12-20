extends GutTest

const KoharuNotesStore := preload("res://addons/koharu/memory/koharu_notes_store.gd")
const SCHEMA_PATH := "res://protocol/koharu.schema.json"

var _data_dir: String = ""
var _store: KoharuNotesStore
var _schema: Dictionary


func before_each() -> void:
	_data_dir = OS.get_temp_dir().path_join("koharu_notes_test_%d_%d" % [OS.get_process_id(), randi()])
	DirAccess.make_dir_recursive_absolute(_data_dir)
	_store = KoharuNotesStore.new(_data_dir)
	_schema = JSON.parse_string(FileAccess.get_file_as_string(SCHEMA_PATH))


func after_each() -> void:
	var notes_dir := _data_dir.path_join("koharu")
	for file_name: String in ["notes.json", "notes.json.bak", "notes.json.tmp"]:
		var path := notes_dir.path_join(file_name)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	if DirAccess.dir_exists_absolute(notes_dir):
		DirAccess.remove_absolute(notes_dir)
	if DirAccess.dir_exists_absolute(_data_dir):
		DirAccess.remove_absolute(_data_dir)


func _notes_path() -> String:
	return _data_dir.path_join("koharu").path_join("notes.json")


func _anchor(line: int = 42) -> Dictionary:
	return {
		"editor": "godot",
		"error": {
			"file": "res://scripts/flower_pot.gd",
			"line": line,
			"function": "_ready",
			"message": 'Identifier "Pot" not declared in the current scope.',
			"error_type": "script",
			"category": "undeclared_missing_member",
		},
	}


func _beats(tag: String = "a") -> Array:
	return [
		{"id": "beat_1", "text": "先看这里。" + tag, "focus": "code_token", "code_ref": "error_line"},
		{"id": "beat_2", "text": "它去找「Pot」。" + tag, "focus": "sticky_2"},
		{"id": "beat_3", "text": "多半是拼错了。" + tag, "focus": "sticky_3"},
		{"id": "beat_4", "text": "先把名字拼对。" + tag, "focus": "freehand"},
	]


func _project_a() -> Dictionary:
	return {"name": "Demo", "path": "D:/work/Demo"}


func _read_file() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(_notes_path()))
	return parsed as Dictionary if parsed is Dictionary else {}


func test_store_starts_empty_and_does_not_create_notes_json_before_the_first_note() -> void:
	assert_false(FileAccess.file_exists(_notes_path()), "store must not create notes.json before the first note")
	assert_eq(_store.records(), [])
	assert_eq(_store.count_for_project(_project_a()), 0)


func test_add_memory_anchor_writes_schema_valid_v2_record_and_roundtrips() -> void:
	var anchor := _anchor()
	var beats := _beats()
	var record := _store.add_memory_anchor(anchor, "note", beats, _project_a())
	assert_false(record.is_empty())
	assert_true(FileAccess.file_exists(_notes_path()), "notes.json lives under the data dir, not the project")
	var document := _read_file()
	assert_eq(int(document.get("version", 0)), 2)
	assert_eq((document.get("records") as Array).size(), 1)
	var saved: Dictionary = (document.get("records") as Array)[0]
	assert_eq(saved.keys().size(), 7)
	assert_eq(str(saved["id"]), str(record["id"]), "generated id is persisted")
	assert_false(str(saved["id"]).is_empty())
	assert_eq(saved["type"], "memory_anchor")
	assert_eq(saved["theme"], "note")
	assert_eq(str(saved["created_at"]), str(record["created_at"]), "generated timestamp is persisted")
	assert_eq(int((saved["anchor"] as Dictionary)["error"]["line"]), 42, "JSON numbers parse as float; the stored line is still an integer value")
	assert_eq(saved["project"], _project_a())
	var roundtrip: Dictionary = _store.records()[0]
	assert_eq(roundtrip, record, "records() round-trips the saved record")
	assert_eq(roundtrip["anchor"], anchor)
	assert_eq(roundtrip["beats"], beats)

	var defs: Dictionary = _schema["$defs"]
	var notes_def: Dictionary = defs["notes_file"]
	var top_props: Dictionary = notes_def["properties"]
	for key: String in document.keys():
		assert_true(top_props.has(key), "notes.json top-level key not declared in schema: %s" % key)
	for required: String in notes_def["required"]:
		assert_true(document.has(required), "notes.json missing schema-required key: %s" % required)
	assert_eq(int(document["version"]), int(top_props["version"]["const"]))
	var record_def: Dictionary = defs["record"]
	var record_props: Dictionary = record_def["properties"]
	for key: String in saved.keys():
		assert_true(record_props.has(key), "record key not declared in schema: %s" % key)
	for required: String in record_def["required"]:
		assert_true(saved.has(required), "record missing schema-required key: %s" % required)
	assert_true(record_props["type"]["enum"].has(saved["type"]))
	assert_true(record_props["theme"]["enum"].has(saved["theme"]))
	var anchor_def: Dictionary = defs["anchor"]
	for key: String in saved["anchor"].keys():
		assert_true(anchor_def["properties"].has(key), "anchor key not declared in schema: %s" % key)
	for required: String in anchor_def["required"]:
		assert_true(saved["anchor"].has(required), "anchor missing schema-required key: %s" % required)
	var beat_def: Dictionary = defs["beat"]
	for beat: Dictionary in saved["beats"]:
		for key: String in beat.keys():
			assert_true(beat_def["properties"].has(key), "beat key not declared in schema: %s" % key)
		for required: String in beat_def["required"]:
			assert_true(beat.has(required), "beat missing schema-required key: %s" % required)
	var project_def: Dictionary = record_props["project"]
	for key: String in saved["project"].keys():
		assert_true(project_def["properties"].has(key), "project key not declared in schema: %s" % key)
	assert_true(saved["project"].has("name"))

	assert_eq(_store.records(), [record], "records() keeps returning the saved record")
	assert_eq(_store.count_for_project(_project_a()), 1)
	assert_false(FileAccess.file_exists(_data_dir.path_join("koharu").path_join("notes.json.tmp")), "temp file is renamed away")


func test_second_write_atomically_replaces_file_and_keeps_both_records() -> void:
	var first := _store.add_memory_anchor(_anchor(42), "note", _beats(), _project_a())
	var second := _store.add_memory_anchor(_anchor(43), "comic", _beats(), _project_a())
	assert_false(first.is_empty())
	assert_false(second.is_empty())
	assert_ne(str(first.get("id", "")), str(second.get("id", "")), "each new memory gets its own id")
	var records: Array = _read_file().get("records", [])
	assert_eq(records.size(), 2, "existing records are kept when a new one is appended")
	assert_eq(str(records[0]["id"]), str(first["id"]))
	assert_eq(str(records[1]["id"]), str(second["id"]))
	var leftovers := DirAccess.get_files_at(_data_dir.path_join("koharu"))
	assert_eq(leftovers, PackedStringArray(["notes.json"]), "only notes.json remains in the data folder after atomic rename")
	assert_eq(_store.records().size(), 2)


func test_adding_the_same_memory_anchor_again_does_not_write_a_duplicate() -> void:
	var first := _store.add_memory_anchor(_anchor(), "note", _beats(), _project_a())
	var again := _store.add_memory_anchor(_anchor(), "note", _beats(), _project_a())
	assert_eq(again.get("id", ""), first.get("id", ""), "duplicate click returns the already-saved record")
	assert_eq(_store.records().size(), 1, "same anchor + theme + beats is written once")
	var other_theme := _store.add_memory_anchor(_anchor(), "comic", _beats(), _project_a())
	assert_ne(other_theme.get("id", ""), first.get("id", ""), "a different theme is a different memory snapshot")
	assert_eq(_store.records().size(), 2)
	var other_beats := _store.add_memory_anchor(_anchor(), "comic", _beats("b"), _project_a())
	assert_ne(other_beats.get("id", ""), other_theme.get("id", ""))
	assert_eq(_store.records().size(), 3)
	var other_anchor := _store.add_memory_anchor(_anchor(99), "note", _beats(), _project_a())
	assert_ne(other_anchor.get("id", ""), first.get("id", ""))
	assert_eq(_store.records().size(), 4)


func test_same_anchor_in_another_project_is_a_separate_record() -> void:
	var first := _store.add_memory_anchor(_anchor(), "note", _beats(), _project_a())
	var other_project := {"name": "Other", "path": "D:/work/Other"}
	var second := _store.add_memory_anchor(_anchor(), "note", _beats(), other_project)
	assert_ne(second.get("id", ""), first.get("id", ""), "the same res:// error in another project is a new memory")
	assert_eq(_store.records().size(), 2)
	assert_eq(_store.count_for_project(_project_a()), 1)
	assert_eq(_store.count_for_project(other_project), 1)


func test_duplicate_detection_works_after_reloading_from_disk() -> void:
	var first := _store.add_memory_anchor(_anchor(), "contrast", _beats(), _project_a())
	var reloaded := KoharuNotesStore.new(_data_dir)
	var again := reloaded.add_memory_anchor(_anchor(), "contrast", _beats(), _project_a())
	assert_eq(again.get("id", ""), first.get("id", ""))
	assert_eq(reloaded.records().size(), 1)


func test_added_snapshot_is_decoupled_from_caller_mutations() -> void:
	var anchor := _anchor()
	var beats := _beats()
	_store.add_memory_anchor(anchor, "note", beats, _project_a())
	(anchor["error"] as Dictionary)["line"] = 999
	(beats[0] as Dictionary)["text"] = "mutated"
	var saved: Dictionary = _store.records()[0]
	assert_eq(int((saved["anchor"] as Dictionary)["error"]["line"]), 42)
	assert_eq(str((saved["beats"] as Array)[0]["text"]), "先看这里。a")


func test_count_for_project_matches_name_and_path_when_both_present() -> void:
	_store.add_memory_anchor(_anchor(1), "note", _beats(), {"name": "Demo", "path": "D:/work/Demo"})
	_store.add_memory_anchor(_anchor(2), "note", _beats(), {"name": "Demo", "path": "D:/work/Demo"})
	_store.add_memory_anchor(_anchor(3), "note", _beats(), {"name": "Other", "path": "D:/work/Other"})
	_store.add_memory_anchor(_anchor(4), "note", _beats(), {"name": "Demo", "path": "D:/work/Demo2"})
	assert_eq(_store.count_for_project({"name": "Demo", "path": "D:/work/Demo"}), 2)
	assert_eq(_store.count_for_project({"name": "Other", "path": "D:/work/Other"}), 1)
	assert_eq(_store.count_for_project({"name": "Missing", "path": "D:/work/Missing"}), 0)


func test_legacy_v1_records_load_as_memory_anchors_and_upgrade_with_backup() -> void:
	var notes_dir := _data_dir.path_join("koharu")
	DirAccess.make_dir_recursive_absolute(notes_dir)
	var legacy_text := JSON.stringify({
		"records": [
			{
				"id": "legacy-1",
				"anchor": _anchor(7),
				"theme": "note",
				"beats": _beats(),
				"created_at": "2026-12-20T10:00:00Z",
				"project": _project_a(),
			},
		],
	}, "  ")
	var file := FileAccess.open(_notes_path(), FileAccess.WRITE)
	file.store_string(legacy_text)
	file.close()

	var loaded := _store.records()
	assert_eq(loaded.size(), 1, "legacy v1 records are readable")
	assert_eq(loaded[0]["type"], "memory_anchor", "v1 records without type are read as memory anchors")
	assert_eq(loaded[0]["id"], "legacy-1")
	assert_eq(_store.count_for_project(_project_a()), 1, "legacy records count for their project")

	var added := _store.add_memory_anchor(_anchor(8), "comic", _beats(), _project_a())
	assert_false(added.is_empty())
	var backup_path := notes_dir.path_join("notes.json.bak")
	assert_true(FileAccess.file_exists(backup_path), "first v2 write backs up the legacy file")
	assert_eq(FileAccess.get_file_as_string(backup_path), legacy_text)
	var upgraded := _read_file()
	assert_eq(int(upgraded.get("version", 0)), 2)
	var records: Array = upgraded.get("records", [])
	assert_eq(records.size(), 2)
	for record: Dictionary in records:
		assert_eq(record.get("type"), "memory_anchor", "every record is upgraded to v2 with a type")
	assert_eq(str(records[0]["id"]), "legacy-1")
	assert_eq(str(records[1]["id"]), str(added["id"]))

	_store.add_memory_anchor(_anchor(9), "contrast", _beats(), _project_a())
	assert_eq(FileAccess.get_file_as_string(backup_path), legacy_text, "backup keeps the original legacy file and is not overwritten")


func test_default_timestamp_is_utc_iso8601_and_ids_differ() -> void:
	var first := _store.add_memory_anchor(_anchor(), "note", _beats(), _project_a())
	var second := _store.add_memory_anchor(_anchor(), "comic", _beats(), _project_a())
	var timestamp := str(first.get("created_at", ""))
	var regex := RegEx.new()
	assert_eq(regex.compile("^\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}Z$"), OK)
	assert_not_null(regex.search(timestamp), "created_at must be an ISO-8601 UTC timestamp: %s" % timestamp)
	assert_ne(str(first.get("id", "")), "", "id is generated")
	assert_ne(str(first.get("id", "")), str(second.get("id", "")), "a second record gets a different id")


func test_project_context_normalizes_name_and_path_and_falls_back_to_folder() -> void:
	assert_eq(KoharuNotesStore.project_context("Demo", "D:/work/Demo/"), {"name": "Demo", "path": "D:/work/Demo"})
	assert_eq(KoharuNotesStore.project_context("", "D:/work/MyProject/"), {"name": "MyProject", "path": "D:/work/MyProject"})
	var defaults := KoharuNotesStore.project_context()
	assert_eq(defaults.get("name", ""), str(ProjectSettings.get_setting("application/config/name")))
	assert_false(str(defaults.get("path", "")).is_empty())
	assert_false(str(defaults.get("path", "")).ends_with("/"), "trailing slash is trimmed")


func test_optional_theme_and_beats_are_omitted_when_empty() -> void:
	var record := _store.add_memory_anchor(_anchor(), "", [], _project_a())
	assert_false(record.has("theme"), "empty optional theme is omitted")
	assert_false(record.has("beats"), "empty optional beats are omitted")
	var saved: Dictionary = _store.records()[0]
	assert_false(saved.has("theme"))
	assert_false(saved.has("beats"))
	assert_eq(saved["anchor"], _anchor())
