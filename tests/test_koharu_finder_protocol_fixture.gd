extends GutTest

## 找功能协议双端契约对账（#74）：Go 侧 runtime/internal/protocol/find_fixture_test.go 与本测试读同一份
## protocol/fixtures/finder_protocol.json。本侧校验 fixture 符合 protocol/koharu.schema.json 的
## find_payload / finder_entry / finder_candidate / output 约束与 anchor_ref 条件必填规则，
## 并让真实 KoharuBridgeClient 解析 fixture 的 finder result，确认插件侧能原样消费。

const KoharuBridgeClient := preload("res://addons/koharu/core/koharu_bridge_client.gd")
const FIXTURE_PATH := "res://protocol/fixtures/finder_protocol.json"
const SCHEMA_PATH := "res://protocol/koharu.schema.json"

var _fixture: Dictionary = {}
var _defs: Dictionary = {}


class FakeTransport:
	extends RefCounted

	const STATE_CLOSED := 0
	const STATE_CONNECTING := 1
	const STATE_OPEN := 2

	var state: int = STATE_CLOSED
	var sent: Array = []
	var inbox: Array = []

	func connect_to(_url: String) -> int:
		state = STATE_CONNECTING
		return OK

	func poll() -> void:
		pass

	func get_state() -> int:
		return state

	func send_text(text: String) -> int:
		sent.append(text)
		return OK

	func take_messages() -> Array:
		var out: Array = inbox.duplicate()
		inbox.clear()
		return out

	func close_abort() -> void:
		state = STATE_CLOSED

	func close_clean(_code: int, _reason: String) -> void:
		state = STATE_CLOSED


func before_each() -> void:
	_fixture = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE_PATH))
	_defs = JSON.parse_string(FileAccess.get_file_as_string(SCHEMA_PATH)).get("$defs", {})


func test_find_fixtures_match_find_payload_schema() -> void:
	for key: String in ["find_message", "find_message_default_options"]:
		var msg: Dictionary = _fixture[key]
		assert_eq(str(msg.get("type")), "find", "%s type is find" % key)
		assert_true(not str(msg.get("id", "")).is_empty(), "%s id non-empty" % key)
		var errors := _validate(msg["payload"], _defs["find_payload"], key)
		assert_true(errors.is_empty(), "%s find_payload errors: %s" % [key, str(errors)])


func test_finder_result_fixtures_match_schema_and_anchor_ref_rules() -> void:
	var output_def: Dictionary = _defs["output"]
	var required: Array = output_def.get("required", [])
	assert_false(required.has("anchor_ref"), "output.required must not unconditionally require anchor_ref")
	assert_true(required.has("kind") and required.has("payload"), "output.required has kind and payload")

	var conditional_kinds: Array = []
	for branch: Dictionary in output_def.get("allOf", []):
		var then_block: Dictionary = branch.get("then", {})
		var then_req: Array = then_block.get("required", [])
		if then_req.has("anchor_ref"):
			var kind_cond: Dictionary = branch.get("if", {}).get("properties", {}).get("kind", {})
			conditional_kinds = kind_cond.get("enum", [])
	assert_eq(conditional_kinds.size(), 4, "exactly 4 kinds require anchor_ref")
	for kind: String in ["diagram", "explain", "steps", "hint"]:
		assert_true(conditional_kinds.has(kind), "%s must require anchor_ref" % kind)

	var finder_out: Dictionary = _fixture["finder_result_message"]["payload"]["output"]
	assert_false(finder_out.has("anchor_ref"), "finder output in fixture omits anchor_ref")
	var fixture_candidates: Array = finder_out["payload"]["candidates"]
	assert_false(fixture_candidates[0].has("uncertain"), "uncertain=false default is omitted per optional-field rule")
	assert_true(bool(fixture_candidates[1].get("uncertain", false)), "uncertain=true is explicit on uncertain candidate")
	var errors := _validate(finder_out, output_def, "finder_result")
	assert_true(errors.is_empty(), "finder result must match output schema: %s" % str(errors))

	# 对照 schema 条件规则本身：catalog 无 id 报错、model 带 id 报错。
	var bad_catalog: Dictionary = finder_out.duplicate(true)
	bad_catalog["payload"]["candidates"][0].erase("id")
	assert_false(_validate(bad_catalog, output_def, "bad_catalog").is_empty(), "catalog candidate without id must fail schema")
	var bad_model: Dictionary = finder_out.duplicate(true)
	bad_model["payload"]["candidates"][1]["id"] = "forbidden.id"
	assert_false(_validate(bad_model, output_def, "bad_model").is_empty(), "model candidate with id must fail schema")

	var empty_out: Dictionary = _fixture["finder_empty_result_message"]["payload"]["output"]
	var empty_errors := _validate(empty_out, output_def, "empty_finder")
	assert_true(empty_errors.is_empty(), "empty candidates result must match schema: %s" % str(empty_errors))

	var hint_out: Dictionary = _fixture["hint_result_with_anchor_ref"]["payload"]["output"]
	assert_eq(str(hint_out.get("anchor_ref")), "q-fixture", "non-finder fixture keeps anchor_ref")
	var hint_errors := _validate(hint_out, output_def, "hint_result")
	assert_true(hint_errors.is_empty(), "hint result must match schema: %s" % str(hint_errors))


func test_koharu_bridge_client_parses_fixture_results_end_to_end() -> void:
	var transport := FakeTransport.new()
	var client := KoharuBridgeClient.new(transport)
	client.configure("token-fixture")
	client.begin(4321)
	transport.state = FakeTransport.STATE_OPEN
	client.tick()
	var hello: Dictionary = JSON.parse_string(str(transport.sent.back()))
	transport.inbox.append(JSON.stringify({"id": hello["id"], "type": "hello_ok", "payload": {"runtime": "0.1.0", "protocol": 1}}))
	client.tick()
	assert_true(client.is_ready(), "bridge client ready")
	client.poll_events()

	# 1) finder 有候选结果：客户端不依赖 anchor_ref 也能完成在飞请求、缓存 session。
	var active_id := _start_client_request(client, transport)
	var finder_msg: Dictionary = _fixture["finder_result_message"].duplicate(true)
	finder_msg["id"] = active_id
	transport.inbox.append(JSON.stringify(finder_msg))
	client.tick()
	var result_events := _result_events(client.poll_events())
	assert_eq(result_events.size(), 1, "one result event emitted for finder result")
	if result_events.size() == 1:
		var out: Dictionary = result_events[0]["output"]
		assert_eq(str(out.get("kind")), "finder")
		assert_false(out.has("anchor_ref"), "client output keeps finder without anchor_ref")
		assert_eq(out["payload"]["candidates"].size(), 2)
	assert_eq(str(client.current_session().get("id", "")), "ses_fixture_1", "finder result.session cached")

	# 2) 空候选结果：客户端照常给空 candidates 数组。
	active_id = _start_client_request(client, transport)
	var empty_msg: Dictionary = _fixture["finder_empty_result_message"].duplicate(true)
	empty_msg["id"] = active_id
	transport.inbox.append(JSON.stringify(empty_msg))
	client.tick()
	result_events = _result_events(client.poll_events())
	assert_eq(result_events.size(), 1, "one result event for empty finder")
	if result_events.size() == 1:
		assert_eq(result_events[0]["output"]["payload"]["candidates"].size(), 0)

	# 3) v3 hint（带 anchor_ref）不回归：客户端原样交回 anchor_ref。
	active_id = _start_client_request(client, transport)
	var hint_msg: Dictionary = _fixture["hint_result_with_anchor_ref"].duplicate(true)
	hint_msg["id"] = active_id
	transport.inbox.append(JSON.stringify(hint_msg))
	client.tick()
	result_events = _result_events(client.poll_events())
	assert_eq(result_events.size(), 1)
	if result_events.size() == 1:
		assert_eq(str(result_events[0]["output"].get("anchor_ref", "")), "q-fixture")


func _start_client_request(client: KoharuBridgeClient, transport: FakeTransport) -> String:
	var started: Dictionary = client.dispatch({
		"anchor_ref": "q-fixture",
		"anchor": {"editor": "godot"},
		"question": {"text": "触发在飞以便对账 result"},
		"context": {"editor_version": "4.7", "project_name": "Koharu"},
		"options": {"mode": "learn", "timeout_ms": 30000},
	})
	assert_true(bool(started.get("ok", false)), "client request started")
	return str(started["id"])


func _result_events(events: Array) -> Array:
	var out: Array = []
	for ev: Dictionary in events:
		if str(ev.get("type", "")) == "result":
			out.append(ev)
	return out


# ---------------------------------------------------------------- schema 子集校验器（测试内用）

func _matches(value: Variant, schema: Dictionary) -> bool:
	return _validate(value, schema, "").is_empty()


func _type_ok(value: Variant, expected: String) -> bool:
	match expected:
		"object":
			return value is Dictionary
		"array":
			return value is Array
		"string":
			return value is String
		"boolean":
			return value is bool
		"integer":
			return value is int or (value is float and value == floorf(value))
		"number":
			return value is int or value is float
	return true


func _validate(value: Variant, schema: Dictionary, path: String) -> PackedStringArray:
	var errors := PackedStringArray()
	if schema.has("$ref"):
		var ref := str(schema["$ref"])
		if ref.begins_with("#/$defs/"):
			return _validate(value, _defs[ref.trim_prefix("#/$defs/")], path)
		return errors

	if schema.has("not") and _matches(value, schema["not"]):
		errors.append("%s: matched forbidden 'not' schema" % path)
	if schema.has("allOf"):
		for sub: Dictionary in schema["allOf"]:
			errors.append_array(_validate(value, sub, path))

	if schema.has("if"):
		var cond_schema: Dictionary = schema["if"]
		if _matches(value, cond_schema):
			if schema.has("then"):
				errors.append_array(_validate(value, schema["then"], path))
		elif schema.has("else"):
			errors.append_array(_validate(value, schema["else"], path))

	if schema.has("type") and not _type_ok(value, str(schema["type"])):
		errors.append("%s: type mismatch (want %s)" % [path, str(schema["type"])])
		return errors
	if schema.has("const") and value != schema["const"]:
		errors.append("%s: const mismatch" % path)
	if schema.has("enum"):
		var found := false
		for item: Variant in schema["enum"]:
			if value == item:
				found = true
				break
		if not found:
			errors.append("%s: not in enum" % path)

	if value is Dictionary:
		var dict: Dictionary = value
		for req: String in schema.get("required", []):
			if not dict.has(req):
				errors.append("%s: missing required %s" % [path, req])
		var props: Dictionary = schema.get("properties", {})
		if schema.get("additionalProperties", true) == false:
			for key: String in dict.keys():
				if not props.has(key):
					errors.append("%s: additional property %s not allowed" % [path, key])
		for key: String in props.keys():
			if dict.has(key):
				errors.append_array(_validate(dict[key], props[key], "%s.%s" % [path, key]))

	if value is Array:
		var arr: Array = value
		if schema.has("minItems") and arr.size() < int(schema["minItems"]):
			errors.append("%s: fewer than minItems" % path)
		if schema.has("maxItems") and arr.size() > int(schema["maxItems"]):
			errors.append("%s: more than maxItems" % path)
		if schema.has("items"):
			for i: int in range(arr.size()):
				errors.append_array(_validate(arr[i], schema["items"], "%s[%d]" % [path, i]))

	return errors
