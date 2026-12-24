extends GutTest

## 协议 schema 守卫：protocol/koharu.schema.json 必须可解析、所有本地 #/$defs 引用可解析、
## v3 增补的定义在位（消息 / 载荷 / 回答 / 会话 / result.session）；找功能增补（find / finder）同。纯文档断言，随 GUT 闸门跑。

const SCHEMA_PATH := "res://protocol/koharu.schema.json"

var _schema: Dictionary = {}
var _defs: Dictionary = {}


func before_each() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SCHEMA_PATH))
	assert_true(parsed is Dictionary, "schema parses to an object")
	if parsed is Dictionary:
		_schema = parsed as Dictionary
		_defs = _schema.get("$defs", {})


func _collect_refs(value: Variant, out: Array[String]) -> void:
	if value is Dictionary:
		var dict := value as Dictionary
		for key: Variant in dict.keys():
			if str(key) == "$ref":
				out.append(str(dict[key]))
			else:
				_collect_refs(dict[key], out)
	elif value is Array:
		for item: Variant in (value as Array):
			_collect_refs(item, out)


func test_schema_parses_and_has_expected_defs() -> void:
	for name: String in [
			"anchor", "output", "record", "notes_file", "beat", "action",
			"answer", "session", "result_payload", "answer_payload", "hint_payload", "error_payload",
			"client_message", "server_message", "dispatch_payload",
			"finder_entry", "find_payload", "finder_explain", "finder_candidate", "finder_payload",
			"msg_hello", "msg_hello_ok", "msg_dispatch", "msg_find", "msg_cancel", "msg_ping", "msg_pong",
			"msg_shutdown", "msg_result", "msg_error", "msg_busy"]:
		assert_true(_defs.has(name), "missing $defs/%s" % name)


func test_all_local_refs_resolve() -> void:
	var refs: Array[String] = []
	_collect_refs(_schema, refs)
	assert_gt(refs.size(), 0, "schema has local $ref entries")
	for ref: String in refs:
		if ref.begins_with("#/$defs/"):
			var name := ref.trim_prefix("#/$defs/")
			assert_true(_defs.has(name), "unresolved $ref: %s" % ref)


func test_output_constrains_diagram_answer_and_hint_payloads() -> void:
	var refs: Array[String] = []
	_collect_refs(_defs["output"]["allOf"], refs)
	for expected: String in ["#/$defs/diagram_payload", "#/$defs/answer_payload", "#/$defs/hint_payload", "#/$defs/finder_payload"]:
		assert_true(refs.has(expected), "output allOf missing %s" % expected)


func test_result_payload_is_output_plus_optional_session() -> void:
	var result: Dictionary = _defs["result_payload"]
	assert_eq(result.get("required"), ["output"])
	var props: Dictionary = result.get("properties", {})
	assert_true(props.has("output"), "result.payload.output")
	assert_true(props.has("session"), "result.payload.session (optional)")
	assert_eq(props["session"].get("$ref", ""), "#/$defs/session")


func test_messages_are_grouped_into_client_and_server_unions() -> void:
	var client_types: Array[String] = []
	for item: Dictionary in _defs["client_message"]["oneOf"]:
		var message: Dictionary = _defs[str(item["$ref"]).trim_prefix("#/$defs/")]
		client_types.append(str(message["properties"]["type"]["const"]))
	assert_eq(client_types, ["hello", "dispatch", "find", "cancel", "ping", "shutdown"])
	var server_types: Array[String] = []
	for item: Dictionary in _defs["server_message"]["oneOf"]:
		var message: Dictionary = _defs[str(item["$ref"]).trim_prefix("#/$defs/")]
		server_types.append(str(message["properties"]["type"]["const"]))
	assert_eq(server_types, ["hello_ok", "result", "error", "busy", "pong"])
