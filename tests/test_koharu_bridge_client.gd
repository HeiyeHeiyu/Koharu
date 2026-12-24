extends GutTest

const KoharuBridgeClient := preload("res://addons/koharu/core/koharu_bridge_client.gd")


class FakeTransport:
	extends RefCounted

	const STATE_CLOSED := 0
	const STATE_CONNECTING := 1
	const STATE_OPEN := 2

	var state: int = STATE_CLOSED
	var connect_calls: Array = []
	var sent: Array = []
	var inbox: Array = []
	var connect_result: int = OK
	var connect_state: int = STATE_CONNECTING
	var close_abort_calls: int = 0
	var close_clean_calls: Array = []

	func connect_to(url: String) -> int:
		connect_calls.append(url)
		if connect_result != OK:
			return connect_result
		state = connect_state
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
		close_abort_calls += 1
		state = STATE_CLOSED

	func close_clean(code: int, reason: String) -> void:
		close_clean_calls.append({"code": code, "reason": reason})
		state = STATE_CLOSED


var _transport: FakeTransport
var _clock: Array = [1000]
var _random_values: Array = []
var _client: KoharuBridgeClient


func before_each() -> void:
	_transport = FakeTransport.new()
	_clock = [1000]
	_random_values = []
	_client = KoharuBridgeClient.new(_transport, Callable(self, "_now_ms"), Callable(self, "_next_random"))


func _now_ms() -> int:
	return int(_clock[0])


func _next_random() -> float:
	if _random_values.is_empty():
		return 0.0
	return float(_random_values.pop_front())


func _last_sent_json() -> Dictionary:
	assert_gt(_transport.sent.size(), 0, "expected at least one sent message")
	var parsed: Variant = JSON.parse_string(str(_transport.sent.back()))
	assert_true(parsed is Dictionary, "sent message is a JSON object")
	return parsed as Dictionary


func _feed(message: Dictionary) -> void:
	_transport.inbox.append(JSON.stringify(message))


func _connect() -> void:
	_client.configure("token-abc")
	_client.begin(4000)
	_transport.state = FakeTransport.STATE_OPEN
	_client.tick()
	var hello := _last_sent_json()
	assert_eq(str(hello.get("type", "")), "hello", "handshake must start with hello")
	_feed({"id": hello["id"], "type": "hello_ok", "payload": {"runtime": "0.1.0", "protocol": 1}})
	_client.tick()
	assert_true(_client.is_ready(), "client should be ready after hello_ok")
	_client.poll_events()


func _dispatch_payload(timeout_ms: int = 0) -> Dictionary:
	var options := {"mode": "learn"}
	if timeout_ms > 0:
		options["timeout_ms"] = timeout_ms
	return {
		"anchor_ref": "q-1",
		"anchor": {"editor": "godot"},
		"question": {"text": "这里为什么是灰的？"},
		"context": {"editor_version": "4.7", "project_name": "Koharu"},
		"options": options,
	}


# ---------------------------------------------------------------- handshake

func test_begin_uses_loopback_ws_path_and_sends_hello_with_token_runtime_protocol() -> void:
	_client.configure("token-abc")
	_client.begin(4000)
	assert_eq(_transport.connect_calls, ["ws://127.0.0.1:4000/ws"])
	assert_eq(_client.get_state(), KoharuBridgeClient.State.CONNECTING)
	assert_false(_client.is_ready())
	var events := _client.poll_events()
	assert_true(_has_event(events, "state_changed"), "connecting transition is published")

	_transport.state = FakeTransport.STATE_OPEN
	_client.tick()
	assert_eq(_client.get_state(), KoharuBridgeClient.State.OPEN, "transport open moves to OPEN")
	assert_false(_client.is_ready(), "OPEN before hello_ok is not connected")
	var hello := _last_sent_json()
	assert_eq(str(hello["type"]), "hello")
	var hello_payload: Dictionary = hello["payload"]
	assert_eq(str(hello_payload.get("token", "")), "token-abc")
	assert_eq(str(hello_payload.get("runtime", "")), "0.1.0")
	assert_eq(int(hello_payload.get("protocol", 0)), 1)
	assert_eq(hello_payload.size(), 3)

	_feed({"id": hello["id"], "type": "hello_ok", "payload": {"runtime": "0.1.0", "protocol": 1}})
	_client.tick()
	assert_true(_client.is_ready(), "hello_ok is the only handshake success signal")
	var connected := _find_event(_client.poll_events(), "connected")
	assert_eq(connected.get("runtime", ""), "0.1.0")
	assert_eq(int(connected.get("protocol", 0)), 1)


func test_hello_ok_with_wrong_protocol_or_old_runtime_is_fatal_mismatch() -> void:
	_client.configure("token-abc")
	_client.begin(4000)
	_transport.state = FakeTransport.STATE_OPEN
	_client.tick()
	var hello := _last_sent_json()
	_client.poll_events()
	_feed({"id": hello["id"], "type": "hello_ok", "payload": {"runtime": "0.1.0", "protocol": 2}})
	_client.tick()
	assert_false(_client.is_ready())
	assert_eq(_client.get_state(), KoharuBridgeClient.State.IDLE)
	var events := _client.poll_events()
	assert_true(_has_event(events, "protocol_mismatch"))
	var connects_before := _transport.connect_calls.size()
	_clock[0] += 60000
	_client.tick()
	assert_eq(_transport.connect_calls.size(), connects_before, "mismatch must not reconnect")

	# 版本过旧同样判不兼容。
	var other_transport := FakeTransport.new()
	var client := KoharuBridgeClient.new(other_transport, Callable(self, "_now_ms"), Callable(self, "_next_random"))
	client.configure("token-abc", "0.1.0")
	client.begin(4001)
	other_transport.state = FakeTransport.STATE_OPEN
	client.tick()
	var other_hello := JSON.parse_string(str(other_transport.sent.back())) as Dictionary
	other_transport.inbox.append(JSON.stringify({"id": other_hello["id"], "type": "hello_ok", "payload": {"runtime": "0.0.9", "protocol": 1}}))
	client.tick()
	assert_false(client.is_ready())
	assert_true(_has_event(client.poll_events(), "protocol_mismatch"))


func test_hello_error_protocol_incompatible_is_mismatch_and_unauthorized_retries() -> void:
	_client.configure("token-abc")
	_client.begin(4000)
	_transport.state = FakeTransport.STATE_OPEN
	_client.tick()
	var hello := _last_sent_json()
	_client.poll_events()
	_feed({"id": hello["id"], "type": "error", "payload": {"code": "unauthorized", "message": "bad token"}})
	_client.tick()
	assert_false(_client.is_ready())
	assert_eq(_client.get_state(), KoharuBridgeClient.State.BACKOFF, "unauthorized is a failed handshake, not connected")
	assert_true(_has_event(_client.poll_events(), "disconnected"))

	var other_transport := FakeTransport.new()
	var client := KoharuBridgeClient.new(other_transport, Callable(self, "_now_ms"), Callable(self, "_next_random"))
	client.configure("token-abc")
	client.begin(4000)
	other_transport.state = FakeTransport.STATE_OPEN
	client.tick()
	var other_hello := JSON.parse_string(str(other_transport.sent.back())) as Dictionary
	other_transport.inbox.append(JSON.stringify({"id": other_hello["id"], "type": "error", "payload": {"code": "protocol_incompatible", "message": "need newer"}}))
	client.tick()
	assert_eq(client.get_state(), KoharuBridgeClient.State.IDLE)
	assert_true(_has_event(client.poll_events(), "protocol_mismatch"))
	assert_false(client.is_ready())


func test_connect_timeout_aborts_at_one_point_five_seconds_and_backs_off() -> void:
	_client.configure("token-abc")
	_client.begin(4000)
	var aborts_before := _transport.close_abort_calls
	_clock[0] += 1499
	_client.tick()
	assert_eq(_client.get_state(), KoharuBridgeClient.State.CONNECTING, "still connecting before 1.5s")
	assert_eq(_transport.close_abort_calls, aborts_before)
	_clock[0] += 1
	_client.tick()
	assert_eq(_client.get_state(), KoharuBridgeClient.State.BACKOFF)
	assert_eq(_transport.close_abort_calls, aborts_before + 1, "timed out attempt is aborted")
	var disconnected := _find_event(_client.poll_events(), "disconnected")
	assert_eq(str(disconnected.get("reason", "")), "connect_timeout")


func test_backoff_starts_between_quarter_and_half_second_with_jitter_then_caps_at_five_seconds() -> void:
	_random_values = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	_client.configure("token-abc")
	_client.begin(4000)
	_transport.state = FakeTransport.STATE_CLOSED
	_client.tick()
	var delays: Array = []
	for i in 7:
		delays.append(_advance_until_next_connect())
		_transport.state = FakeTransport.STATE_CLOSED
		_client.tick()
	assert_eq(delays, [250, 400, 800, 1600, 3200, 5000, 5000], "jitter low bound sequence caps at 5s")

	# 另一组随机值验证上界：首次 250–500 秒、之后 ±20% 抖动并同样封顶 5 秒。
	_transport = FakeTransport.new()
	_random_values = [1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0]
	_client = KoharuBridgeClient.new(_transport, Callable(self, "_now_ms"), Callable(self, "_next_random"))
	_client.configure("token-abc")
	_client.begin(4000)
	_transport.state = FakeTransport.STATE_CLOSED
	_client.tick()
	var upper: Array = []
	for i in 7:
		upper.append(_advance_until_next_connect())
		_transport.state = FakeTransport.STATE_CLOSED
		_client.tick()
	assert_eq(upper, [500, 600, 1200, 2400, 4800, 5000, 5000], "jitter high bound sequence caps at 5s")


func _advance_until_next_connect() -> int:
	var before := _transport.connect_calls.size()
	var waited := 0
	while _transport.connect_calls.size() == before:
		_clock[0] += 1
		waited += 1
		_client.tick()
		assert_lt(waited, 6000, "backoff must not exceed five seconds")
	return waited


func test_successful_handshake_resets_backoff() -> void:
	_random_values = [0.0, 0.0, 0.0, 0.0]
	_client.configure("token-abc")
	_client.begin(4000)
	_transport.state = FakeTransport.STATE_CLOSED
	_client.tick()
	_advance_until_next_connect()
	_transport.state = FakeTransport.STATE_CLOSED
	_client.tick()
	_advance_until_next_connect()
	_transport.state = FakeTransport.STATE_OPEN
	_client.tick()
	var hello := _last_sent_json()
	_feed({"id": hello["id"], "type": "hello_ok", "payload": {"runtime": "0.1.0", "protocol": 1}})
	_client.tick()
	assert_true(_client.is_ready())
	_transport.state = FakeTransport.STATE_CLOSED
	_client.tick()
	var delay := _advance_until_next_connect()
	assert_eq(delay, 250, "backoff restarts from the first step after a successful handshake")


# ---------------------------------------------------------------- dispatch lifecycle

func test_dispatch_envelope_local_single_flight_and_busy() -> void:
	_connect()
	var payload := _dispatch_payload()
	var first := _client.dispatch(payload)
	assert_true(bool(first.get("ok", false)))
	assert_eq(str(first.get("id", "")), "d-1")
	var sent := _last_sent_json()
	assert_eq(str(sent["type"]), "dispatch")
	assert_eq(str(sent["id"]), "d-1")
	assert_eq(sent["payload"], payload, "dispatch payload is sent as-is")
	assert_eq(_client.active_id(), "d-1")

	var sent_count := _transport.sent.size()
	var second := _client.dispatch(_dispatch_payload())
	assert_false(bool(second.get("ok", true)))
	assert_eq(str(second.get("reason", "")), "busy")
	assert_eq(str(second.get("active_id", "")), "d-1")
	assert_eq(_transport.sent.size(), sent_count, "busy dispatch does not send anything")


func test_dispatch_when_not_ready_returns_not_ready() -> void:
	var result := _client.dispatch(_dispatch_payload())
	assert_false(bool(result.get("ok", true)))
	assert_eq(str(result.get("reason", "")), "not_ready")
	assert_eq(_transport.sent.size(), 0)


func test_result_releases_single_flight_and_caches_current_session() -> void:
	_connect()
	var started := _client.dispatch(_dispatch_payload())
	var id := str(started["id"])
	assert_eq(_client.current_session(), {}, "no session before any result carries one")
	var output := {"kind": "explain", "anchor_ref": "q-1", "payload": {"concept": "a", "where": "b", "how": "c", "verify": "d", "next": "e"}}
	_feed({"id": id, "type": "result", "payload": {"output": output, "session": {"id": "ses-1", "message_id": "msg-2"}}})
	_client.tick()
	var events := _client.poll_events()
	var result_event := _find_event(events, "result")
	assert_eq(str(result_event.get("id", "")), id)
	assert_eq(result_event.get("output", {}), output)
	assert_eq(result_event.get("session", {}), {"id": "ses-1", "message_id": "msg-2"})
	assert_eq(_client.current_session(), {"id": "ses-1", "message_id": "msg-2"})
	assert_eq(_client.active_id(), "", "terminal response frees the single flight")

	var again := _client.dispatch(_dispatch_payload())
	assert_true(bool(again.get("ok", false)), "new dispatch allowed after terminal")
	# 下一条回答没带 session：保留上一次缓存。
	_feed({"id": str(again["id"]), "type": "result", "payload": {"output": {"kind": "hint", "anchor_ref": "q-1", "payload": {"text": "看看这里"}}}})
	_client.tick()
	var hint_event := _find_event(_client.poll_events(), "result")
	assert_false(hint_event.has("session"), "absent session is omitted from the event")
	assert_eq(_client.current_session(), {"id": "ses-1", "message_id": "msg-2"})


func test_configure_resets_cached_session() -> void:
	_connect()
	var started := _client.dispatch(_dispatch_payload())
	_feed({"id": str(started["id"]), "type": "result", "payload": {"output": {"kind": "hint", "anchor_ref": "q-1", "payload": {"text": "x"}}, "session": {"id": "ses-1"}}})
	_client.tick()
	assert_eq(_client.current_session(), {"id": "ses-1"})
	_client.configure("token-new")
	assert_eq(_client.current_session(), {}, "new runtime process starts without a cached session")


func test_error_terminal_normalizes_unknown_code_and_releases_single_flight() -> void:
	_connect()
	var started := _client.dispatch(_dispatch_payload())
	var id := str(started["id"])
	_feed({"id": id, "type": "error", "payload": {"code": "not_a_real_code", "message": "detail only in logs"}})
	_client.tick()
	var error_event := _find_event(_client.poll_events(), "error")
	assert_eq(str(error_event.get("code", "")), "internal", "unknown error codes map to internal")
	assert_eq(str(error_event.get("message", "")), "detail only in logs")
	assert_eq(_client.active_id(), "")
	_feed({"id": "d-999", "type": "error", "payload": {"code": "unavailable", "message": "late"}})
	_client.tick()
	assert_eq(_client.poll_events().size(), 0, "error for an unknown id is ignored")


func test_busy_response_is_a_terminal_response_for_active_dispatch() -> void:
	_connect()
	var started := _client.dispatch(_dispatch_payload())
	var id := str(started["id"])
	_feed({"id": id, "type": "busy", "payload": {"active_id": "d-other"}})
	_client.tick()
	var busy := _find_event(_client.poll_events(), "busy")
	assert_eq(str(busy.get("id", "")), id)
	assert_eq(str(busy.get("active_id", "")), "d-other")
	assert_eq(_client.active_id(), "", "busy is terminal and frees local single flight")


func test_late_duplicate_unknown_and_malformed_messages_are_ignored() -> void:
	_connect()
	var started := _client.dispatch(_dispatch_payload())
	var id := str(started["id"])
	_feed({"id": id, "type": "result", "payload": {"output": {"kind": "hint", "anchor_ref": "q-1", "payload": {"text": "x"}}}})
	_client.tick()
	assert_eq(_find_event(_client.poll_events(), "result").get("id", ""), id)
	for noise: Variant in [
		{"id": id, "type": "result", "payload": {"output": {"kind": "hint"}}},
		{"id": "unknown", "type": "error", "payload": {"code": "timeout", "message": ""}},
		{"id": "2", "type": "pong", "payload": {}},
		{"id": "x", "type": "progress", "payload": {"anything": true}},
		"not-an-object",
	]:
		if noise is Dictionary:
			_feed(noise as Dictionary)
	_transport.inbox.append("not json at all")
	_transport.inbox.append({"text": "binary payload", "is_text": false})
	_client.tick()
	assert_eq(_client.poll_events().size(), 0, "late/duplicate/unknown/malformed messages produce no events")
	assert_true(_client.is_ready(), "noise never breaks the connection")


func test_guard_timeout_is_request_timeout_plus_five_seconds() -> void:
	_connect()
	var started := _client.dispatch(_dispatch_payload(20000))
	var id := str(started["id"])
	_clock[0] += 24999
	_client.tick()
	assert_eq(_client.active_id(), id, "still waiting before timeout_ms + 5s")
	assert_eq(_client.poll_events().size(), 0)
	_clock[0] += 1
	_client.tick()
	var events := _client.poll_events()
	var timeout_event := _find_event(events, "error")
	assert_eq(str(timeout_event.get("id", "")), id)
	assert_eq(str(timeout_event.get("code", "")), "timeout")
	assert_eq(_client.active_id(), "")
	_feed({"id": id, "type": "result", "payload": {"output": {"kind": "hint", "anchor_ref": "q-1", "payload": {"text": "late"}}}})
	_client.tick()
	assert_eq(_client.poll_events().size(), 0, "late response after guard timeout is ignored")


func test_guard_timeout_defaults_to_sixty_seconds_when_option_missing() -> void:
	_connect()
	var started := _client.dispatch(_dispatch_payload())
	var id := str(started["id"])
	_clock[0] += 64999
	_client.tick()
	assert_eq(_client.active_id(), id)
	_clock[0] += 1
	_client.tick()
	var timeout_event := _find_event(_client.poll_events(), "error")
	assert_eq(str(timeout_event.get("code", "")), "timeout")


func test_cancel_sends_target_without_id_and_keeps_single_flight_until_cancelled_terminal() -> void:
	_connect()
	var started := _client.dispatch(_dispatch_payload())
	var id := str(started["id"])
	assert_false(_client.cancel("d-other"), "cancel only targets the active dispatch")
	var sent_before := _transport.sent.size()
	assert_true(_client.cancel(id))
	assert_eq(_transport.sent.size(), sent_before + 1)
	var cancel_message := _last_sent_json()
	assert_eq(str(cancel_message["type"]), "cancel")
	assert_false(cancel_message.has("id"), "cancel carries no id")
	assert_eq(cancel_message["payload"], {"target": id})
	assert_eq(_client.active_id(), id, "cancel is confirmed by the terminal response, not by sending")
	var second := _client.dispatch(_dispatch_payload())
	assert_eq(str(second.get("reason", "")), "busy", "cancelled request still occupies single flight")
	_feed({"id": id, "type": "error", "payload": {"code": "cancelled", "message": "aborted"}})
	_client.tick()
	var cancelled := _find_event(_client.poll_events(), "error")
	assert_eq(str(cancelled.get("code", "")), "cancelled")
	assert_eq(_client.active_id(), "")


# ---------------------------------------------------------------- heartbeat & connection loss

func test_heartbeat_pings_every_fifteen_seconds_and_pong_keeps_connection_alive() -> void:
	_connect()
	_clock[0] += 14999
	_client.tick()
	assert_eq(_transport.sent.size(), 1, "no ping before 15s")
	_clock[0] += 1
	_client.tick()
	var ping := _last_sent_json()
	assert_eq(str(ping["type"]), "ping")
	assert_eq(ping["payload"], {})
	assert_true(ping.has("id"))
	_clock[0] += 9999
	_client.tick()
	assert_true(_client.is_ready(), "pong deadline is 10 seconds")
	_feed({"id": str(ping["id"]), "type": "pong", "payload": {}})
	_client.tick()
	assert_true(_client.is_ready())
	_clock[0] += 5000
	_client.tick()
	assert_eq(_transport.sent.size(), 2, "next ping is not sent early")
	_clock[0] += 1
	_client.tick()
	assert_eq(_transport.sent.size(), 3, "next ping is sent 15 seconds after the previous one")


func test_missing_pong_fails_connection_after_ten_seconds_and_fails_active_request() -> void:
	_connect()
	var started := _client.dispatch(_dispatch_payload(60000))
	var id := str(started["id"])
	_clock[0] += 15000
	_client.tick()
	var ping := _last_sent_json()
	assert_eq(str(ping["type"]), "ping")
	_clock[0] += 10000
	_client.tick()
	assert_eq(_client.get_state(), KoharuBridgeClient.State.BACKOFF)
	assert_false(_client.is_ready())
	var events := _client.poll_events()
	var error_event := _find_event(events, "error")
	assert_eq(str(error_event.get("id", "")), id)
	assert_eq(str(error_event.get("code", "")), "unavailable")
	var disconnected := _find_event(events, "disconnected")
	assert_eq(str(disconnected.get("reason", "")), "heartbeat_timeout")


func test_connection_lost_fails_active_request_and_reconnects_with_backoff() -> void:
	_connect()
	var started := _client.dispatch(_dispatch_payload())
	var id := str(started["id"])
	_transport.state = FakeTransport.STATE_CLOSED
	_client.tick()
	var events := _client.poll_events()
	var error_event := _find_event(events, "error")
	assert_eq(str(error_event.get("id", "")), id)
	assert_eq(str(error_event.get("code", "")), "unavailable")
	assert_eq(_client.get_state(), KoharuBridgeClient.State.BACKOFF)
	_clock[0] += 500
	_client.tick()
	assert_eq(_transport.connect_calls.size(), 2, "reconnects after backoff")
	assert_eq(_client.get_state(), KoharuBridgeClient.State.CONNECTING)


func test_handshake_timeout_closes_and_backs_off() -> void:
	_client.configure("token-abc")
	_client.begin(4000)
	_transport.state = FakeTransport.STATE_OPEN
	_client.tick()
	assert_eq(_client.get_state(), KoharuBridgeClient.State.OPEN)
	_clock[0] += 4999
	_client.tick()
	assert_eq(_client.get_state(), KoharuBridgeClient.State.OPEN, "runtime gets 5 seconds to answer hello")
	_clock[0] += 1
	_client.tick()
	assert_eq(_client.get_state(), KoharuBridgeClient.State.BACKOFF)
	assert_true(_has_event(_client.poll_events(), "disconnected"))


# ---------------------------------------------------------------- shutdown & inbox

func test_shutdown_sequence_sends_shutdown_closes_clean_and_does_not_reconnect() -> void:
	_connect()
	var started := _client.dispatch(_dispatch_payload())
	var id := str(started["id"])
	_client.stop_graceful()
	var shutdown := _last_sent_json()
	assert_eq(str(shutdown["type"]), "shutdown")
	assert_false(shutdown.has("id"), "shutdown carries no id")
	assert_eq(shutdown["payload"], {})
	assert_eq(_transport.close_clean_calls.size(), 1)
	assert_eq(int(_transport.close_clean_calls[0]["code"]), 1001)
	var events := _client.poll_events()
	var error_event := _find_event(events, "error")
	assert_eq(str(error_event.get("id", "")), id)
	assert_eq(str(error_event.get("code", "")), "cancelled")
	assert_eq(_client.get_state(), KoharuBridgeClient.State.IDLE)
	assert_false(_client.is_ready())
	var connects_before := _transport.connect_calls.size()
	_clock[0] += 60000
	_client.tick()
	assert_eq(_transport.connect_calls.size(), connects_before, "stopped client never reconnects")


func test_process_exit_notifies_and_releases_active_request() -> void:
	_connect()
	var started := _client.dispatch(_dispatch_payload())
	_client.notify_process_exited()
	var events := _client.poll_events()
	var error_event := _find_event(events, "error")
	assert_eq(str(error_event.get("id", "")), str(started["id"]))
	assert_eq(str(error_event.get("code", "")), "unavailable")
	assert_eq(_client.get_state(), KoharuBridgeClient.State.IDLE)
	assert_eq(_client.active_id(), "")


func test_inbox_queue_only_enqueues_until_tick_and_events_are_drained_once() -> void:
	_connect()
	var started := _client.dispatch(_dispatch_payload())
	var id := str(started["id"])
	var result_text := JSON.stringify({"id": id, "type": "result", "payload": {"output": {"kind": "hint", "anchor_ref": "q-1", "payload": {"text": "看看"}}}})
	_client.enqueue_incoming(result_text, true)
	assert_true(_client.is_ready(), "enqueue alone does not touch state")
	assert_eq(_client.active_id(), id, "enqueue alone does not consume the message")
	assert_eq(_client.pending_incoming_count(), 1)
	assert_eq(_client.poll_events().size(), 0, "enqueue emits no events before tick")
	_client.tick()
	assert_eq(_client.pending_incoming_count(), 0)
	assert_eq(_client.active_id(), "")
	var first_batch := _client.poll_events()
	assert_eq(_find_event(first_batch, "result").get("id", ""), id)
	assert_eq(_client.poll_events().size(), 0, "polling again returns nothing")
	_client.tick()
	assert_eq(_client.poll_events().size(), 0, "already consumed inbox is not replayed")


func test_begin_after_active_request_fails_old_request_before_reconnecting() -> void:
	_connect()
	var started := _client.dispatch(_dispatch_payload())
	var id := str(started["id"])
	_clock[0] += 3000
	_client.begin(4001)
	var events := _client.poll_events()
	var error_event := _find_event(events, "error")
	assert_eq(str(error_event.get("id", "")), id)
	assert_eq(str(error_event.get("code", "")), "cancelled")
	assert_eq(_transport.connect_calls.back(), "ws://127.0.0.1:4001/ws")
	assert_eq(_client.get_state(), KoharuBridgeClient.State.CONNECTING)
	assert_eq(_client.active_id(), "")


func test_version_at_least_and_effective_timeout_helpers() -> void:
	assert_true(KoharuBridgeClient.version_at_least("0.1.0", "0.1.0"))
	assert_true(KoharuBridgeClient.version_at_least("0.2.0", "0.1.9"))
	assert_true(KoharuBridgeClient.version_at_least("1.0.0", "0.9.9"))
	assert_true(KoharuBridgeClient.version_at_least("v0.1.0", "0.1.0"))
	assert_false(KoharuBridgeClient.version_at_least("0.0.9", "0.1.0"))
	assert_false(KoharuBridgeClient.version_at_least("0.1.0-rc1", "0.1.0"))
	assert_false(KoharuBridgeClient.version_at_least("garbage", "0.1.0"))
	assert_eq(KoharuBridgeClient.effective_timeout_ms({"options": {"mode": "learn", "timeout_ms": 12345}}), 12345)
	assert_eq(KoharuBridgeClient.effective_timeout_ms({"options": {"mode": "learn"}}), 60000)
	assert_eq(KoharuBridgeClient.effective_timeout_ms({}), 60000)


func _has_event(events: Array, event_type: String) -> bool:
	return not _find_event(events, event_type).is_empty()


func _find_event(events: Array, event_type: String) -> Dictionary:
	for event: Variant in events:
		if event is Dictionary and str((event as Dictionary).get("type", "")) == event_type:
			return event as Dictionary
	return {}
